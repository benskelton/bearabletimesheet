"""Admin favourites / affiliate catalogue helpers."""

from __future__ import annotations

import re
import socket
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor, wait
from datetime import datetime, timedelta, timezone

from google.cloud.firestore import Client
from firebase_admin import firestore

from firebase_functions import https_fn

from helpers import denied, invalid, not_found, require_active_admin
from logo_import import is_hosted_url, is_public_ip

TOOLS = "affiliateTools"
RECS = "affiliateRecommendations"
SUGGESTIONS = "affiliateSuggestions"
CLICKS = "affiliateClicks"
CLICK_DAYS = "days"
CLICK_RANGE_MAX_DAYS = 366
REC_WINDOW_DAYS = 365
LINK_UNKNOWN = "unknown"
LINK_LIVE = "live"
LINK_BROKEN = "broken"

# Well inside the app's 60s callable deadline, cold start included.
LINK_CHECK_BUDGET_SEC = 40

# Seed counts: Deel #1, Rippling #2, then lower so organic recs can move order.
SEED_TOOLS = (
    {
        "id": "deel",
        "name": "Deel",
        "slug": "deel",
        "blurb": "Pay contractors and teams across borders.",
        "affiliateUrl": "https://get.deel.com/29ibhb1us84x",
        "linkStatus": LINK_LIVE,
        "logoUrl": "/img/affiliates/deel.png",
        "seedCount": 42,
    },
    {
        "id": "rippling",
        "name": "Rippling",
        "slug": "rippling",
        "blurb": "Payroll, HR and IT in one place.",
        "affiliateUrl": "https://www.rippling.com/",
        "linkStatus": LINK_LIVE,
        "logoUrl": "/img/affiliates/rippling.png",
        "seedCount": 35,
    },
    {
        "id": "gusto",
        "name": "Gusto",
        "slug": "gusto",
        "blurb": "US payroll and HR without the theatre.",
        "affiliateUrl": "",
        "linkStatus": LINK_UNKNOWN,
        "logoUrl": "",  # brand rules need written approval: initial instead
        "seedCount": 18,
    },
    {
        "id": "remote",
        "name": "Remote",
        "slug": "remote",
        "blurb": "Employ people abroad without opening an office.",
        "affiliateUrl": "",
        "linkStatus": LINK_UNKNOWN,
        "logoUrl": "/img/affiliates/remote.png",
        "seedCount": 14,
    },
    {
        "id": "hibob",
        "name": "HiBob",
        "slug": "hibob",
        "blurb": "Modern HR for teams that have rather grown.",
        "affiliateUrl": "",
        "linkStatus": LINK_UNKNOWN,
        "logoUrl": "",  # brand rules need written approval: initial instead
        "seedCount": 11,
    },
)


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _window_start() -> datetime:
    return _now() - timedelta(days=REC_WINDOW_DAYS)


def slugify_tool_name(name: str) -> str:
    raw = re.sub(r"[^a-z0-9]+", "-", name.strip().lower())
    return raw.strip("-")[:64] or "tool"


def rec_doc_id(admin_uid: str, tool_id: str) -> str:
    return f"{admin_uid}_{tool_id}"


def require_workspace_admin(client: Client, uid: str) -> None:
    """Any active workspace admin may recommend / suggest.

    users/{uid}.memberships can lag a demotion or a suspended tenant.
    The live member doc and tenant status are the ones that count.
    """
    snap = client.collection("users").document(uid).get()
    if not snap.exists:
        raise denied("Workspace admin access required.")
    data = snap.to_dict() or {}
    seen: set[str] = set()
    for raw in data.get("memberships") or []:
        if not isinstance(raw, dict):
            continue
        tid = str(raw.get("tenantId") or "").strip()
        if not tid or tid in seen:
            continue
        seen.add(tid)
        try:
            require_active_admin(client, tid, uid)
            return
        except https_fn.HttpsError:
            continue
    raise denied("Workspace admin access required.")


def ensure_affiliate_seed(client: Client) -> None:
    """Idempotent seed of the five launch tools (seedCount lives on the tool)."""
    refs = {tool["id"]: client.collection(TOOLS).document(tool["id"]) for tool in SEED_TOOLS}
    # One batched read, not one get() per tool. get_all may reorder; key by id.
    existing = {snap.id for snap in client.get_all(list(refs.values())) if snap.exists}
    batch = client.batch()
    writes = 0
    for tool in SEED_TOOLS:
        if tool["id"] in existing:
            continue
        ref = refs[tool["id"]]
        batch.set(
            ref,
            {
                "name": tool["name"],
                "slug": tool["slug"],
                "blurb": tool["blurb"],
                "affiliateUrl": tool["affiliateUrl"],
                "logoUrl": tool["logoUrl"],
                "linkStatus": tool["linkStatus"],
                "seedCount": int(tool["seedCount"]),
                "archived": False,
                "createdAt": firestore.SERVER_TIMESTAMP,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            },
        )
        writes += 1
    if writes:
        batch.commit()


def _as_utc(value):
    if value is None:
        return None
    if hasattr(value, "tzinfo") and value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value


def _seed_bonus(data: dict, now: datetime) -> int:
    """Launch seed counts age out after 12 months with organic recommendations."""
    raw = int(data.get("seedCount") or 0)
    if raw <= 0:
        return 0
    created = _as_utc(data.get("createdAt"))
    if created is not None and created < now - timedelta(days=REC_WINDOW_DAYS):
        return 0
    return raw


def _active_rec_counts(client: Client) -> dict[str, int]:
    start = _window_start()
    counts: dict[str, int] = {}
    for doc in client.collection(RECS).where("createdAt", ">=", start).stream():
        data = doc.to_dict() or {}
        if data.get("seed"):
            continue
        created = _as_utc(data.get("createdAt"))
        if not isinstance(created, datetime) or created < start:
            continue
        tool_id = str(data.get("toolId") or "")
        if not tool_id:
            continue
        counts[tool_id] = counts.get(tool_id, 0) + 1
    return counts


def _tool_public(doc_id: str, data: dict, count: int, recommended: bool) -> dict:
    url = str(data.get("affiliateUrl") or "").strip()
    status = str(data.get("linkStatus") or LINK_UNKNOWN)
    live = bool(url) and status == LINK_LIVE
    blurb = str(data.get("blurb") or "").strip() if live else ""
    return {
        "id": doc_id,
        "name": str(data.get("name") or ""),
        "count": count,
        "recommendedByMe": recommended,
        "affiliate": live,
        "affiliateUrl": url if live else "",
        "blurb": blurb,
        "linkStatus": status,
        "logoUrl": str(data.get("logoUrl") or ""),
    }


def list_favourites_for_admin(client: Client, uid: str) -> dict:
    ensure_affiliate_seed(client)
    counts = _active_rec_counts(client)
    mine = set()
    for doc in (
        client.collection(RECS).where("adminUid", "==", uid).stream()
    ):
        data = doc.to_dict() or {}
        created = data.get("createdAt")
        if created is None:
            continue
        if hasattr(created, "tzinfo") and created.tzinfo is None:
            created = created.replace(tzinfo=timezone.utc)
        if created < _window_start():
            continue
        tool_id = str(data.get("toolId") or "")
        if tool_id:
            mine.add(tool_id)

    now = _now()
    tools = []
    for doc in client.collection(TOOLS).stream():
        data = doc.to_dict() or {}
        if data.get("archived"):
            continue
        total = counts.get(doc.id, 0) + _seed_bonus(data, now)
        tools.append(
            _tool_public(
                doc.id,
                data,
                total,
                doc.id in mine,
            )
        )
    tools.sort(key=lambda t: (-t["count"], t["name"].lower()))
    return {"tools": tools[:20], "stripLimit": 5}


def toggle_recommendation(client: Client, uid: str, tool_id: str) -> dict:
    tool_id = tool_id.strip()
    if not tool_id:
        raise invalid("toolId is required.")
    tool = client.collection(TOOLS).document(tool_id).get()
    if not tool.exists or (tool.to_dict() or {}).get("archived"):
        raise not_found("Tool not found.")
    ref = client.collection(RECS).document(rec_doc_id(uid, tool_id))
    snap = ref.get()
    if snap.exists:
        data = snap.to_dict() or {}
        created = data.get("createdAt")
        active = True
        if created is not None:
            if hasattr(created, "tzinfo") and created.tzinfo is None:
                created = created.replace(tzinfo=timezone.utc)
            active = created >= _window_start()
        if active:
            ref.delete()
            return {"recommended": False}
    ref.set(
        {
            "adminUid": uid,
            "toolId": tool_id,
            "createdAt": firestore.SERVER_TIMESTAMP,
            "seed": False,
        }
    )
    return {"recommended": True}


def enqueue_suggestion(
    client: Client,
    uid: str,
    *,
    raw_name: str,
    raw_url: str = "",
    why: str = "",
) -> dict:
    name = raw_name.strip()
    if not name:
        raise invalid("A name, at the least.")
    if len(name) > 120:
        raise invalid("Name is too long.")
    url = raw_url.strip()
    if url and (not url.startswith("https://") or len(url) > 2048):
        raise invalid("Website must be an https URL.")
    why = why.strip()
    if len(why) > 280:
        raise invalid("Why is too long.")
    ref = client.collection(SUGGESTIONS).document()
    ref.set(
        {
            "submittedByAdminUid": uid,
            "rawName": name,
            "rawUrl": url,
            "why": why,
            "status": "pending",
            "mergedIntoToolId": "",
            "createdAt": firestore.SERVER_TIMESTAMP,
        }
    )
    return {"ok": True, "id": ref.id}


def list_admin_catalogue(client: Client) -> dict:
    ensure_affiliate_seed(client)
    counts = _active_rec_counts(client)
    now = _now()
    tools = []
    for doc in client.collection(TOOLS).stream():
        data = doc.to_dict() or {}
        tools.append(
            {
                "id": doc.id,
                "name": str(data.get("name") or ""),
                "slug": str(data.get("slug") or ""),
                "blurb": str(data.get("blurb") or ""),
                "affiliateUrl": str(data.get("affiliateUrl") or ""),
                "logoUrl": str(data.get("logoUrl") or ""),
                "logoSourceUrl": str(data.get("logoSourceUrl") or ""),
                "linkStatus": str(data.get("linkStatus") or LINK_UNKNOWN),
                "archived": bool(data.get("archived")),
                "count": counts.get(doc.id, 0) + _seed_bonus(data, now),
                "seedCount": int(data.get("seedCount") or 0),
                # Real votes only: active admin recommendations, no seeds.
                "votes": counts.get(doc.id, 0),
            }
        )
    tools.sort(key=lambda t: (-t["count"], t["name"].lower()))
    queue = []
    for doc in client.collection(SUGGESTIONS).stream():
        data = doc.to_dict() or {}
        if data.get("status") != "pending":
            continue
        queue.append(
            {
                "id": doc.id,
                "rawName": str(data.get("rawName") or ""),
                "rawUrl": str(data.get("rawUrl") or ""),
                "why": str(data.get("why") or ""),
                "submittedByAdminUid": str(
                    data.get("submittedByAdminUid") or ""
                ),
            }
        )
    queue.sort(key=lambda q: q["rawName"].lower())
    return {"tools": tools, "queue": queue}


def _clean_logo_url(value: str) -> str:
    """A self-hosted path (/img/...) or an https URL; empty clears it."""
    value = value.strip()
    if not value:
        return ""
    if len(value) > 2048:
        raise invalid("Logo URL is too long.")
    if value.startswith("/img/") or value.startswith("https://"):
        return value
    raise invalid("Logo URL must be https or a /img/ path.")


def save_tool(
    client: Client,
    *,
    tool_id: str,
    name: str,
    blurb: str,
    affiliate_url: str,
    archived: bool,
    logo_url: str | None = None,
    logo_importer=None,
) -> dict:
    """[logo_importer](url, tool_id) -> hosted URL; external https logos are
    downloaded, shrunk and self-hosted, the original kept as logoSourceUrl."""
    name = name.strip()
    if not name:
        raise invalid("Display name is required.")
    if len(name) > 120:
        raise invalid("Display name is too long.")
    blurb = blurb.strip()
    if len(blurb) > 200:
        raise invalid("Blurb is too long.")
    affiliate_url = affiliate_url.strip()
    if affiliate_url and (
        not affiliate_url.startswith("https://") or len(affiliate_url) > 2048
    ):
        raise invalid("Affiliate URL must be https.")
    logo = None if logo_url is None else _clean_logo_url(logo_url)
    tool_id = tool_id.strip()

    def logo_fields(target_id: str, existing: dict) -> dict:
        if logo is None:
            return {}
        if not logo.startswith("https://") or logo_importer is None:
            return {"logoUrl": logo, "logoSourceUrl": ""}
        if logo == existing.get("logoUrl") or is_hosted_url(logo):
            return {"logoUrl": logo}
        return {
            "logoUrl": logo_importer(logo, target_id),
            "logoSourceUrl": logo,
        }

    if tool_id:
        ref = client.collection(TOOLS).document(tool_id)
        snap = ref.get()
        if not snap.exists:
            raise not_found("Tool not found.")
        payload = {
            "name": name,
            "slug": slugify_tool_name(name),
            "blurb": blurb,
            "affiliateUrl": affiliate_url,
            "archived": bool(archived),
            "updatedAt": firestore.SERVER_TIMESTAMP,
        }
        if not affiliate_url:
            payload["linkStatus"] = LINK_UNKNOWN
        payload.update(logo_fields(tool_id, snap.to_dict() or {}))
        ref.update(payload)
        return {"ok": True, "id": tool_id}
    slug = slugify_tool_name(name)
    ref = client.collection(TOOLS).document(slug)
    if ref.get().exists:
        raise invalid("A tool with that name already exists.")
    fields = logo_fields(slug, {})
    ref.set(
        {
            "name": name,
            "slug": slug,
            "blurb": blurb,
            "affiliateUrl": affiliate_url,
            "linkStatus": LINK_LIVE if affiliate_url else LINK_UNKNOWN,
            "logoUrl": fields.get("logoUrl", ""),
            "logoSourceUrl": fields.get("logoSourceUrl", ""),
            "archived": False,
            "createdAt": firestore.SERVER_TIMESTAMP,
            "updatedAt": firestore.SERVER_TIMESTAMP,
        }
    )
    return {"ok": True, "id": ref.id}


def moderate_suggestion(
    client: Client,
    *,
    suggestion_id: str,
    action: str,
    merge_into_tool_id: str = "",
    name: str = "",
    blurb: str = "",
    affiliate_url: str = "",
) -> dict:
    suggestion_id = suggestion_id.strip()
    if not suggestion_id:
        raise invalid("suggestionId is required.")
    ref = client.collection(SUGGESTIONS).document(suggestion_id)
    snap = ref.get()
    if not snap.exists:
        raise not_found("Suggestion not found.")
    data = snap.to_dict() or {}
    if data.get("status") != "pending":
        raise invalid("Suggestion is no longer pending.")
    submitter = str(data.get("submittedByAdminUid") or "")
    action = action.strip().lower()
    if action == "reject":
        ref.update({"status": "rejected", "updatedAt": firestore.SERVER_TIMESTAMP})
        return {"ok": True, "status": "rejected"}
    if action == "merge":
        target = merge_into_tool_id.strip()
        if not target:
            raise invalid("mergeIntoToolId is required.")
        tool = client.collection(TOOLS).document(target).get()
        if not tool.exists or (tool.to_dict() or {}).get("archived"):
            raise not_found("Merge target not found.")
        if submitter:
            _ensure_rec(client, submitter, target)
        ref.update(
            {
                "status": "merged",
                "mergedIntoToolId": target,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            }
        )
        return {"ok": True, "status": "merged", "toolId": target}
    if action == "approve":
        display = (name or str(data.get("rawName") or "")).strip()
        if not display or len(display) > 120:
            raise invalid("Display name is required.")
        url = (affiliate_url or str(data.get("rawUrl") or "")).strip()
        if url and (not url.startswith("https://") or len(url) > 2048):
            raise invalid("Affiliate URL must be https.")
        blurb_text = blurb.strip()
        if len(blurb_text) > 200:
            raise invalid("Blurb is too long.")
        slug = slugify_tool_name(display)
        tool_ref = client.collection(TOOLS).document(slug)
        if tool_ref.get().exists:
            raise invalid("A tool with that name already exists. Merge instead.")
        tool_ref.set(
            {
                "name": display,
                "slug": slug,
                "blurb": blurb_text,
                "affiliateUrl": url,
                "linkStatus": LINK_LIVE if url else LINK_UNKNOWN,
                "archived": False,
                "createdAt": firestore.SERVER_TIMESTAMP,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            }
        )
        if submitter:
            _ensure_rec(client, submitter, tool_ref.id)
        ref.update(
            {
                "status": "approved",
                "mergedIntoToolId": tool_ref.id,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            }
        )
        return {"ok": True, "status": "approved", "toolId": tool_ref.id}
    raise invalid("action must be approve, reject, or merge.")


def _ensure_rec(client: Client, admin_uid: str, tool_id: str) -> None:
    ref = client.collection(RECS).document(rec_doc_id(admin_uid, tool_id))
    if ref.get().exists:
        return
    ref.set(
        {
            "adminUid": admin_uid,
            "toolId": tool_id,
            "createdAt": firestore.SERVER_TIMESTAMP,
            "seed": False,
        }
    )


def _is_public_https_target(url: str, resolve=socket.getaddrinfo) -> bool:
    parts = urllib.parse.urlsplit(str(url or "").strip())
    if parts.scheme != "https" or not parts.hostname:
        return False
    if parts.username or parts.password or parts.port not in (None, 443):
        return False
    try:
        infos = resolve(parts.hostname, 443, proto=socket.IPPROTO_TCP)
    except OSError:
        return False
    addrs = {info[4][0] for info in infos}
    try:
        return bool(addrs) and all(is_public_ip(a) for a in addrs)
    except ValueError:
        return False


_REDIRECT_CODES = {301, 302, 303, 307, 308}
_PROBE_MAX_HOPS = 3


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    """Refuse automatic follows so each hop can be checked for a public https target."""

    def redirect_request(self, *args, **kwargs):  # noqa: D401
        return None


def _open_without_redirects(req, timeout=8):
    return urllib.request.build_opener(_NoRedirect).open(req, timeout=timeout)


def _probe_url(
    url: str, *, resolve=socket.getaddrinfo, urlopen=_open_without_redirects
) -> bool:
    if not _is_public_https_target(url, resolve):
        return False
    current = url
    for _ in range(_PROBE_MAX_HOPS + 1):
        if not _is_public_https_target(current, resolve):
            return False
        next_url = None
        for method in ("HEAD", "GET"):
            req = urllib.request.Request(
                current,
                method=method,
                headers={"User-Agent": "BearableTimesheet-LinkCheck/1.0"},
            )
            try:
                with urlopen(req, timeout=8) as resp:
                    final_url = getattr(resp, "geturl", lambda: current)() or current
                    if not _is_public_https_target(final_url, resolve):
                        return False
                    code = getattr(resp, "status", None) or resp.getcode()
                    if 200 <= int(code) < 400:
                        return True
            except urllib.error.HTTPError as e:
                loc = e.headers.get("Location") if e.headers else None
                if e.code in _REDIRECT_CODES and loc:
                    next_url = urllib.parse.urljoin(current, loc)
                    break
            except (
                urllib.error.URLError,
                TimeoutError,
                ValueError,
                OSError,
            ):
                pass
        if next_url:
            current = next_url
            continue
        return False
    return False


def test_affiliate_links(client: Client) -> dict:
    targets = []
    for doc in client.collection(TOOLS).stream():
        data = doc.to_dict() or {}
        if data.get("archived"):
            continue
        url = str(data.get("affiliateUrl") or "").strip()
        if url:
            targets.append((doc, url))
    # One host can take 8s a hop, four hops, twice over. The app gives up on
    # a callable at 60s, so stop at the budget and leave stragglers alone.
    pool = ThreadPoolExecutor(max_workers=8)
    futures = [(doc, pool.submit(_probe_url, url)) for doc, url in targets]
    wait([f for _, f in futures], timeout=LINK_CHECK_BUDGET_SEC)
    pool.shutdown(wait=False, cancel_futures=True)
    results = []
    for doc, fut in futures:
        if not fut.done() or fut.cancelled():
            continue
        try:
            live = bool(fut.result())
        except Exception:  # noqa: BLE001 - a probe that blew up is not live
            live = False
        status = LINK_LIVE if live else LINK_BROKEN
        doc.reference.update(
            {
                "linkStatus": status,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            }
        )
        results.append({"id": doc.id, "linkStatus": status})
    return {
        "checked": len(results),
        "unanswered": len(targets) - len(results),
        "results": results,
    }


def _ymd(value: str, field: str):
    try:
        return datetime.strptime(str(value), "%Y-%m-%d").date()
    except ValueError as exc:
        raise invalid(f"{field} must be YYYY-MM-DD.") from exc


def record_click(client: Client, tool_id: str, now: datetime | None = None) -> dict:
    """Count one click on a live affiliate link. No user data is stored."""
    tool_id = str(tool_id or "").strip()
    if not tool_id:
        raise invalid("toolId required.")
    snap = client.collection(TOOLS).document(tool_id).get()
    data = snap.to_dict() or {}
    if not snap.exists or data.get("archived"):
        raise not_found("Unknown tool.")
    url = str(data.get("affiliateUrl") or "").strip()
    status = str(data.get("linkStatus") or LINK_UNKNOWN)
    if not url or status != LINK_LIVE:
        raise invalid("That link is not live.")
    day = (now or _now()).astimezone(timezone.utc).strftime("%Y-%m-%d")
    parent = client.collection(CLICKS).document(tool_id)
    parent.set({"toolId": tool_id}, merge=True)
    parent.collection(CLICK_DAYS).document(day).set(
        {"date": day, "count": firestore.Increment(1)}, merge=True
    )
    return {"ok": True, "date": day}


def click_counts(client: Client, start: str, end: str) -> dict:
    """Clicks per tool for UTC days start..end inclusive."""
    start_d = _ymd(start, "start")
    end_d = _ymd(end, "end")
    if end_d < start_d:
        raise invalid("end is before start.")
    if (end_d - start_d).days + 1 > CLICK_RANGE_MAX_DAYS:
        raise invalid("Range is too long.")
    lo, hi = start_d.isoformat(), end_d.isoformat()
    counts: dict[str, int] = {}
    for tool in client.collection(TOOLS).stream():
        total = 0
        days = (
            client.collection(CLICKS)
            .document(tool.id)
            .collection(CLICK_DAYS)
            .where("date", ">=", lo)
            .where("date", "<=", hi)
            .stream()
        )
        for day in days:
            raw = (day.to_dict() or {}).get("count", 0)
            total += int(raw) if isinstance(raw, (int, float)) else 0
        counts[tool.id] = total
    return {"start": lo, "end": hi, "counts": counts}
