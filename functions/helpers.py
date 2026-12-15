"""Shared helpers for privileged Cloud Functions."""

from __future__ import annotations

import hashlib
import uuid
import unicodedata
import logging
import os
import re
from collections import Counter, defaultdict
from datetime import date, datetime, time, timedelta, timezone
from zoneinfo import ZoneInfo

from firebase_admin import firestore
from firebase_functions import https_fn
from google.cloud.firestore import Client
from google.cloud.firestore_v1.base_transaction import BaseTransaction

REGION = "us-central1"
UNLOCK_WINDOW = timedelta(hours=24)
WEEKDAYS = ("mon", "tue", "wed", "thu", "fri", "sat", "sun")
DEFAULT_EXPECTED = {
    "mon": 480,
    "tue": 480,
    "wed": 480,
    "thu": 480,
    "fri": 480,
    "sat": 0,
    "sun": 0,
}
PERSONALIZATION_LOOKBACK = timedelta(days=60)
RECENT_DESCRIPTION_LIMIT = 5
FREQUENT_DESCRIPTION_LIMIT = 10
LOGGER = logging.getLogger("helpers")
INVITE_UNSETTLED_MESSAGE = "The invitation did not settle."


def db() -> Client:
    return firestore.client()


def require_auth(req: https_fn.CallableRequest) -> tuple[str, str, str]:
    if req.auth is None:
        raise https_fn.HttpsError(
            code=https_fn.FunctionsErrorCode.UNAUTHENTICATED,
            message="Sign in required.",
        )
    uid = req.auth.uid
    token = req.auth.token or {}
    email = str(token.get("email") or "").strip().lower()
    name = str(token.get("name") or email)
    if not email:
        raise https_fn.HttpsError(
            code=https_fn.FunctionsErrorCode.FAILED_PRECONDITION,
            message="A Google account email is required.",
        )
    if token.get("email_verified") is not True:
        raise https_fn.HttpsError(
            code=https_fn.FunctionsErrorCode.FAILED_PRECONDITION,
            message="A verified Google account is required.",
        )
    return uid, email, name


def email_key(email: str) -> str:
    return email.strip().lower()


def tenant_admin_emails(
    primary_admin_uids: list | None,
    members: dict[str, dict],
    invites: list[dict] | None = None,
) -> list[str]:
    """Emails for tenant admins (members and pending admin invites)."""
    uids = {str(uid) for uid in (primary_admin_uids or []) if uid}
    emails: list[str] = []
    seen: set[str] = set()

    def add(raw: object) -> None:
        key = email_key(str(raw or ""))
        if "@" not in key or key in seen:
            return
        seen.add(key)
        emails.append(key)

    for uid, data in members.items():
        row = data or {}
        status = str(row.get("status") or "active")
        if status != "active" or row.get("deletedAccount"):
            continue
        if uid in uids or row.get("role") == "admin":
            add(row.get("email"))
    for invite in invites or []:
        if invite.get("role") != "admin":
            continue
        if invite.get("status") not in (None, "pending"):
            continue
        add(invite.get("email"))
    return emails


def tenant_id_from_nested_doc(doc) -> str:
    """Tenant id for tenants/{tid}/members|invites/{id} snapshots."""
    ref = getattr(doc, "reference", None)
    parent = getattr(ref, "parent", None)
    tenant_ref = getattr(parent, "parent", None)
    tid = getattr(tenant_ref, "id", "")
    return tid if isinstance(tid, str) else ""


def stream_collection_group(client: Client, collection_id: str, field: str, value: str):
    return client.collection_group(collection_id).where(field, "==", value).stream()


def admin_subdocs_by_tenant(
    client: Client,
) -> tuple[dict[str, dict[str, dict]], dict[str, list]]:
    """Admin members and admin invites, grouped by tenant, in two queries."""
    members_by_tenant: dict[str, dict[str, dict]] = {}
    for doc in stream_collection_group(client, "members", "role", "admin"):
        tid = tenant_id_from_nested_doc(doc)
        if not tid:
            continue
        members_by_tenant.setdefault(tid, {})[doc.id] = doc.to_dict() or {}
    invites_by_tenant: dict[str, list] = {}
    for doc in stream_collection_group(client, "invites", "role", "admin"):
        tid = tenant_id_from_nested_doc(doc)
        if not tid:
            continue
        invites_by_tenant.setdefault(tid, []).append(doc.to_dict() or {})
    return members_by_tenant, invites_by_tenant


def email_doc_id(email: str) -> str:
    return hashlib.sha256(email_key(email).encode("utf-8")).hexdigest()


def invite_ack(
    *,
    workspace_slug: str = "",
    invite_url: str = "",
    email_sent: bool | None = None,
) -> dict:
    """Same invite result whether the address was new or already known.

    Optional [workspace_slug] / [invite_url] are identical for known and unknown
    addresses so the ack never enumerates accounts. No mail is sent here.
    [email_sent] is set by the caller after the invite is already saved.
    """
    out: dict = {"ok": True}
    slug = str(workspace_slug or "").strip()
    url = str(invite_url or "").strip()
    if slug:
        out["workspaceSlug"] = slug
    if url:
        out["inviteUrl"] = url
    if email_sent is not None:
        out["emailSent"] = bool(email_sent)
    return out


def app_origin() -> str:
    """Public site origin for invite links (no trailing slash)."""
    raw = str(os.environ.get("APP_URL") or "https://bearabletimesheet.com").strip()
    return raw.rstrip("/") or "https://bearabletimesheet.com"


def invite_sign_in_url(workspace_slug: str) -> str:
    """Sign-in link with ?workspace=<slug> so the app can skip the picker."""
    slug = str(workspace_slug or "").strip()
    if not slug:
        return f"{app_origin()}/login"
    from urllib.parse import quote

    return f"{app_origin()}/login?workspace={quote(slug, safe='')}"


def slugify_workspace_name(name: str) -> str:
    """Lowercase hyphenated slug from a workspace name."""
    raw = unicodedata.normalize("NFKD", str(name or "").strip().lower())
    raw = "".join(c for c in raw if not unicodedata.combining(c))
    raw = re.sub(r"[^a-z0-9]+", "-", raw).strip("-")
    raw = re.sub(r"-{2,}", "-", raw)
    return (raw[:48] or "workspace")


def tenant_slug_for(name: str, tenant_id: str) -> str:
    """Stable unique-enough slug: name stem plus a short tenant id suffix."""
    base = slugify_workspace_name(name)
    suffix = re.sub(r"[^a-z0-9]", "", str(tenant_id or "").lower())[-6:]
    if not suffix:
        return base
    return f"{base}-{suffix}"


def ensure_tenant_slug(
    client: Client, tenant_id: str, name: str = ""
) -> str:
    """Return the tenant slug, writing one when missing."""
    if not tenant_id:
        return ""
    ref = client.collection("tenants").document(tenant_id)
    snap = ref.get()
    data = snap.to_dict() or {} if getattr(snap, "exists", False) else {}
    existing = str(data.get("slug") or "").strip()
    if existing:
        return existing
    label = name or str(data.get("name") or "Workspace")
    slug = tenant_slug_for(label, tenant_id)
    if getattr(snap, "exists", False):
        ref.update({"slug": slug})
    return slug


def tenant_create_ack(tenant_id: str) -> dict:
    return {"tenantId": tenant_id, "ok": True}


def leaks_account_state(payload: dict) -> bool:
    if "uid" in payload:
        return True
    return payload.get("status") in ("added", "pending")


def app_check_enforced() -> bool:
    return os.environ.get("FUNCTIONS_EMULATOR") != "true"


RATE_CREATE_WORKSPACE = (8, 3600)
RATE_INVITE_MEMBER = (45, 3600)
RATE_CREATE_TENANT = (15, 3600)
RATE_EXPORT_CSV = (15, 3600)
RATE_REPORT_REQUEST = (15, 3600)
RATE_MEMBER_RATES = (90, 3600)
RATE_SAVE_ENTRY = (900, 3600)
RATE_DELETE_ENTRY = (450, 3600)
RATE_UNLOCK_DAY = (180, 3600)
RATE_START_SESSION = (180, 3600)
RATE_SYNC_STORAGE_CLAIMS = (180, 3600)
RATE_REFRESH_PERSONALIZATION = (90, 3600)
RATE_AFFILIATE_RECOMMEND = (180, 3600)
RATE_AFFILIATE_SUGGEST = (15, 3600)
RATE_AFFILIATE_CLICK = (450, 3600)
RATE_DELETE_ACCOUNT = (8, 3600)
RATE_LEAVE_WORKSPACE = (30, 3600)
RATE_ADMIN_NOTE = (180, 3600)
RATE_OWNER_SETUP = (180, 3600)

# Document-id fields a client may send. Anything else (slashes, dots, huge
# strings, non-strings) would address a different Firestore path.
ID_FIELDS = (
    "tenantId", "uid", "workerUid", "entryId", "projectId", "categoryId",
    "toolId", "suggestionId", "mergeIntoToolId", "requestId",
)
_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,128}$")


def validate_payload_ids(payload: dict) -> dict:
    """Reject malformed document ids before any Firestore path is built."""
    for key in ID_FIELDS:
        if key not in payload:
            continue
        value = payload[key]
        if value is None or value == "":
            continue
        if not isinstance(value, str) or not _ID_RE.match(value.strip()):
            raise invalid(f"{key} is invalid.")
    return payload
AUDIT_CSV_EXPORT = "csv_export"
AUDIT_SUPPORT_READ = "support_read"
LAST_ADMIN_MESSAGE = "Cannot remove the last tenant admin."
DAY_TOO_LONG_MESSAGE = "Day total cannot exceed 24 hours."
DAY_LOCKED_MESSAGE = "This day is locked."
FUTURE_DAY_MESSAGE = "Tomorrow has not occurred."
ALREADY_MEMBER_MESSAGE = "They are already of this place."
ALREADY_INVITED_MESSAGE = "That invitation already stands."
INVITE_NOT_PENDING_MESSAGE = "That invitation is not pending."
DEACTIVATED_MEMBER_MESSAGE = (
    "Member is deactivated. Reactivate them, then invite."
)


def active_member_ids_by_tenant(
    client: Client, tenant_ids: list[str] | set[str] | None = None
) -> dict[str, set[str]]:
    """Active member uids keyed by tenant, via one collection-group query.

    When [tenant_ids] is given, only those tenants appear in the result (empty
    sets for tenants with no active members). When omitted, every tenant that
    has at least one active member is included.
    """
    wanted = None if tenant_ids is None else {t for t in tenant_ids if t}
    by_tenant: dict[str, set[str]] = {}
    for doc in stream_collection_group(client, "members", "status", "active"):
        tid = tenant_id_from_nested_doc(doc)
        if not tid:
            continue
        if wanted is not None and tid not in wanted:
            continue
        by_tenant.setdefault(tid, set()).add(doc.id)
    if wanted is not None:
        for tid in wanted:
            by_tenant.setdefault(tid, set())
    return by_tenant


def tenant_owner_uid(client: Client, tenant_id: str) -> str:
    """ownerUid on the tenant, else createdBy when no other owner is set."""
    if not tenant_id:
        return ""
    snap = client.collection("tenants").document(tenant_id).get()
    if not getattr(snap, "exists", False):
        return ""
    data = snap.to_dict() or {}
    owner = str(data.get("ownerUid") or "").strip()
    if owner:
        return owner
    return str(data.get("createdBy") or "").strip()


def ensure_owner_uid(client: Client, tenant_id: str, uid: str) -> None:
    """Set ownerUid once when a workspace still has none (e.g. pending tenant)."""
    if not tenant_id or not uid:
        return
    ref = client.collection("tenants").document(tenant_id)
    snap = ref.get()
    if not getattr(snap, "exists", False):
        return
    data = snap.to_dict() or {}
    if str(data.get("ownerUid") or ""):
        return
    ref.update({"ownerUid": uid})


def run_firestore_transaction(client: Client, fn):
    """Run fn(transaction). Tests that mock client.transaction skip the decorator."""
    transaction = client.transaction()
    if isinstance(transaction, BaseTransaction):
        return firestore.transactional(fn)(transaction)
    return fn(transaction)


def day_save_ref(client: Client, tenant_id: str, uid: str, work_date: str):
    return (
        client.collection("tenants")
        .document(tenant_id)
        .collection("daySaves")
        .document(f"{uid}_{work_date}")
    )


def _as_utc(value, fallback: datetime) -> datetime:
    if isinstance(value, datetime):
        if value.tzinfo is None:
            return value.replace(tzinfo=timezone.utc)
        return value.astimezone(timezone.utc)
    timestamp = getattr(value, "timestamp", None)
    if callable(timestamp):
        try:
            return datetime.fromtimestamp(timestamp(), tz=timezone.utc)
        except (OSError, OverflowError, TypeError, ValueError):
            return fallback
    return fallback


def rate_limit_next(
    data: dict | None,
    now: datetime,
    max_calls: int,
    window_seconds: int,
) -> tuple[int, datetime] | None:
    if not data:
        return 1, now
    window_start = _as_utc(data.get("windowStart"), now)
    count = int(data.get("count") or 0)
    if (now - window_start).total_seconds() >= window_seconds:
        return 1, now
    if count >= max_calls:
        return None
    return count + 1, window_start


def enforce_rate_limit(
    client: Client,
    uid: str,
    action: str,
    max_calls: int,
    window_seconds: int,
    now: datetime | None = None,
) -> int:
    now = now or datetime.now(timezone.utc)
    ref = client.collection("rateLimits").document(f"{uid}_{action}")
    transaction = client.transaction()

    @firestore.transactional
    def _apply(transaction):
        snap = ref.get(transaction=transaction)
        data = snap.to_dict() if getattr(snap, "exists", False) else None
        nxt = rate_limit_next(data, now, max_calls, window_seconds)
        if nxt is None:
            raise https_fn.HttpsError(
                code=https_fn.FunctionsErrorCode.RESOURCE_EXHAUSTED,
                message="Too many requests. Try again later.",
            )
        count, window_start = nxt
        transaction.set(
            ref,
            {
                "uid": uid,
                "action": action,
                "windowStart": window_start,
                "count": count,
            },
        )
        return count

    return _apply(transaction)


def write_platform_audit(
    client: Client,
    actor_uid: str,
    action: str,
    tenant_id: str,
    detail: str = "",
) -> None:
    if action not in (AUDIT_CSV_EXPORT, AUDIT_SUPPORT_READ):
        raise invalid("Unknown audit action.")
    client.collection("platformAudit").document().set(
        {
            "actorUid": actor_uid,
            "action": action,
            "tenantId": tenant_id,
            "detail": str(detail)[:500],
            "createdAt": firestore.SERVER_TIMESTAMP,
        }
    )


def is_sole_active_admin(admin_ids: list[str], uid: str) -> bool:
    return admin_ids == [uid]


def platform_admin_emails() -> set[str]:
    raw = os.environ.get("PLATFORM_ADMIN_EMAILS", "")
    return {part.strip().lower() for part in raw.split(",") if part.strip()}


def denied(message: str) -> https_fn.HttpsError:
    return https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.PERMISSION_DENIED, message=message
    )


def invalid(message: str) -> https_fn.HttpsError:
    return https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT, message=message
    )


def not_found(message: str) -> https_fn.HttpsError:
    return https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.NOT_FOUND, message=message
    )


def is_platform_admin(_client: Client, _uid: str, email: str) -> bool:
    """Env list is the source of truth. The Firestore doc is only a rules mirror."""
    return email in platform_admin_emails()


def sync_platform_admin_doc(client: Client, uid: str, email: str) -> None:
    ref = client.collection("platformAdmins").document(uid)
    if email in platform_admin_emails():
        ref.set(
            {"email": email, "createdAt": firestore.SERVER_TIMESTAMP},
            merge=True,
        )
        return
    ref.delete()


# Auth custom claims for Storage rules. Firestore App Check enforcement breaks
# Storage rules firestore.get()/exists() cross-service lookups (they 403), so
# icon upload/read authorization uses these claims instead. Keep under 1000
# bytes (Auth limit). Truncate after pinning the selected workspace so tenant 41+
# still works when it is the one in use.
_STORAGE_CLAIMS_TENANT_CAP = 40


def preferred_storage_tenant(
    memberships: list | None,
    *,
    last_tenant_id: str = "",
    workspace_slug: str = "",
) -> str:
    """Tenant to pin first in Storage claims: invite slug, else lastTenantId."""
    rows: list[dict] = []
    for raw in memberships or []:
        if not isinstance(raw, dict):
            continue
        if str(raw.get("status") or "") != "active":
            continue
        tid = str(raw.get("tenantId") or "").strip()
        if tid:
            rows.append({**raw, "tenantId": tid})
    if not rows:
        return ""
    slug = str(workspace_slug or "").strip()
    if slug:
        for row in rows:
            if str(row.get("slug") or "").strip() == slug:
                return row["tenantId"]
    remembered = str(last_tenant_id or "").strip()
    if remembered and any(row["tenantId"] == remembered for row in rows):
        return remembered
    if len(rows) == 1:
        return rows[0]["tenantId"]
    return ""


def _cap_storage_tenants(ids: list[str], preferred: str) -> list[str]:
    """Keep [preferred] inside the Auth claims byte budget when it is a member."""
    pin = str(preferred or "").strip()
    if pin and pin in ids:
        rest = [tid for tid in ids if tid != pin]
        ids = [pin, *rest]
    return ids[:_STORAGE_CLAIMS_TENANT_CAP]


def storage_auth_claims(
    email: str,
    memberships: list | None,
    preferred_tenant_id: str = "",
) -> dict:
    """Build Auth custom claims used by storage.rules for workspace icons."""
    admin_tenants: list[str] = []
    member_tenants: list[str] = []
    seen_admin: set[str] = set()
    seen_member: set[str] = set()
    for raw in memberships or []:
        if not isinstance(raw, dict):
            continue
        tid = str(raw.get("tenantId") or "").strip()
        if not tid:
            continue
        status = str(raw.get("status") or "")
        role = str(raw.get("role") or "")
        if status != "active":
            continue
        if tid not in seen_member:
            seen_member.add(tid)
            member_tenants.append(tid)
        if role == "admin" and tid not in seen_admin:
            seen_admin.add(tid)
            admin_tenants.append(tid)
    preferred = str(preferred_tenant_id or "").strip()
    return {
        "platformAdmin": email in platform_admin_emails(),
        "adminTenants": _cap_storage_tenants(admin_tenants, preferred),
        "memberTenants": _cap_storage_tenants(member_tenants, preferred),
    }


def sync_storage_auth_claims(
    uid: str,
    email: str,
    memberships: list | None,
    preferred_tenant_id: str = "",
) -> dict | None:
    """Write Storage-related Auth custom claims for [uid].

    Returns the claims set, or None when the Auth write did not happen.
    """
    from firebase_admin import auth

    claims = storage_auth_claims(email, memberships, preferred_tenant_id)
    try:
        auth.set_custom_user_claims(uid, claims)
    except Exception:  # noqa: BLE001 — do not fail caller when Auth Admin is offline
        LOGGER.warning("set_custom_user_claims failed")
        return None
    return claims


class StorageClaimsUnread(Exception):
    """A tenant doc could not be read. Callers must not replace Storage claims."""


def memberships_on_active_tenants(
    client: Client, memberships: list | None
) -> list:
    """Drop memberships whose workspace is missing or not active.

    Storage rules cannot read Firestore; claims must not list a suspended tenant.
    A failed read raises [StorageClaimsUnread] so the caller leaves the previous
    claims in place instead of dropping an unrelated workspace.
    """
    rows = [raw for raw in (memberships or []) if isinstance(raw, dict)]
    seen: set[str] = set()
    tids: list[str] = []
    for raw in rows:
        tid = str(raw.get("tenantId") or "").strip()
        if not tid or tid in seen:
            continue
        seen.add(tid)
        tids.append(tid)
    active: set[str] = set()
    unread: list[str] = []
    for tid in tids:
        try:
            snap = client.collection("tenants").document(tid).get()
        except Exception:  # noqa: BLE001
            LOGGER.warning("tenant status unread for %s", tid)
            unread.append(tid)
            continue
        if not getattr(snap, "exists", False):
            continue
        if (snap.to_dict() or {}).get("status") == "active":
            active.add(tid)
    if unread:
        raise StorageClaimsUnread()
    return [
        raw for raw in rows if str(raw.get("tenantId") or "").strip() in active
    ]


def sync_storage_claims_for_user(
    client: Client, uid: str, preferred_tenant_id: str = ""
) -> dict | None:
    """Read users/{uid} and sync Storage-related Auth custom claims.

    Returns None when claims were left unchanged.
    """
    try:
        snap = client.collection("users").document(uid).get()
        if not getattr(snap, "exists", False):
            return None
        data = snap.to_dict() or {}
        if not isinstance(data, dict):
            return None
    except Exception:  # noqa: BLE001
        return None
    email = email_key(str(data.get("email") or ""))
    memberships = data.get("memberships")
    if not isinstance(memberships, list):
        memberships = []
    try:
        active = memberships_on_active_tenants(client, memberships)
    except StorageClaimsUnread:
        return None
    preferred = str(preferred_tenant_id or data.get("lastTenantId") or "").strip()
    return sync_storage_auth_claims(
        uid,
        email,
        active,
        preferred,
    )


def member_snap(client: Client, tenant_id: str, uid: str):
    return (
        client.collection("tenants")
        .document(tenant_id)
        .collection("members")
        .document(uid)
        .get()
    )


def require_active_admin(client: Client, tenant_id: str, uid: str) -> dict:
    tenant = client.collection("tenants").document(tenant_id).get()
    if not tenant.exists:
        raise not_found("Workspace not found.")
    tdata = tenant.to_dict() or {}
    if tdata.get("status") != "active":
        raise denied("This workspace is suspended.")
    member = member_snap(client, tenant_id, uid)
    if not member.exists:
        raise denied("You are not a member of this workspace.")
    data = member.to_dict() or {}
    if data.get("status") != "active" or data.get("role") != "admin":
        raise denied("Tenant admin access required.")
    return data


def require_active_member(client: Client, tenant_id: str, uid: str) -> dict:
    tenant = client.collection("tenants").document(tenant_id).get()
    if not tenant.exists:
        raise not_found("Workspace not found.")
    tdata = tenant.to_dict() or {}
    if tdata.get("status") != "active":
        raise denied("This workspace is suspended.")
    member = member_snap(client, tenant_id, uid)
    if not member.exists:
        raise denied("You are not a member of this workspace.")
    data = member.to_dict() or {}
    if data.get("status") != "active":
        raise denied("Your membership is deactivated.")
    return data


def validate_expected(minutes: dict) -> dict:
    out = {}
    for day in WEEKDAYS:
        if day not in minutes:
            raise invalid(f"expectedMinutes missing {day}.")
        value = minutes[day]
        if not isinstance(value, (int, float)) or int(value) != value:
            raise invalid(f"expectedMinutes.{day} must be an integer.")
        value = int(value)
        if value < 0 or value > MAX_DAY_MINUTES or value % 15 != 0:
            raise invalid(
                f"expectedMinutes.{day} must be 0–{MAX_DAY_MINUTES} minutes "
                "in 15-minute steps."
            )
        out[day] = value
    return out


def expected_from_payload(minutes, *, strict: bool = True) -> dict:
    """Validate invite/member hours. Missing uses the weekday default."""
    if minutes is None or minutes == {}:
        return dict(DEFAULT_EXPECTED)
    if not isinstance(minutes, dict):
        if strict:
            raise invalid("expectedMinutes is invalid.")
        return dict(DEFAULT_EXPECTED)
    try:
        return validate_expected(minutes)
    except https_fn.HttpsError:
        if strict:
            raise
        return dict(DEFAULT_EXPECTED)


def valid_timezone(name: str) -> str:
    name = (name or "").strip()
    if not name or len(name) > 80:
        raise invalid("Timezone is required.")
    try:
        ZoneInfo(name)
    except Exception as exc:  # noqa: BLE001 — invalid IANA names
        raise invalid("Unknown timezone.") from exc
    return name


_CURRENCY_CODE = re.compile(r"^[A-Z]{3}$")


def valid_currency(value) -> str:
    """ISO 4217 shape: three uppercase letters. Required on new workspaces."""
    code = value.strip() if isinstance(value, str) else ""
    if not _CURRENCY_CODE.match(code):
        raise invalid("Pick a currency for the workspace.")
    return code


def currency_or_none(value) -> str | None:
    """The stored workspace currency, or None for older workspaces."""
    return value if isinstance(value, str) and _CURRENCY_CODE.match(value) else None


def money_header(base: str, currency: str | None) -> str:
    """billing_amount becomes billing_amount_usd once a currency is set."""
    return f"{base}_{currency.lower()}" if currency else base


def default_member_timezone(
    timezones: list[str], admin_timezone: str
) -> str:
    counts: dict[str, int] = {}
    for raw in timezones:
        name = (raw or "").strip()
        if not name:
            continue
        counts[name] = counts.get(name, 0) + 1
    fallback = (admin_timezone or "").strip() or "UTC"
    if not counts:
        return fallback
    top = max(counts.values())
    winners = [name for name, n in counts.items() if n == top]
    if len(winners) == 1:
        return winners[0]
    return fallback


# Most minutes one person can log on one day, and per-day expected hours.
MAX_DAY_MINUTES = 24 * 60


def exceeds_day_cap(logged: int, adding: int) -> bool:
    """True when adding to what is already logged that day passes 24 hours."""
    return logged + adding > MAX_DAY_MINUTES


def workspace_default_timezone(client: Client, tenant_id: str, admin_uid: str) -> str:
    admin_tz = "UTC"
    zones: list[str] = []
    for doc in (
        client.collection("tenants")
        .document(tenant_id)
        .collection("members")
        .stream()
    ):
        data = doc.to_dict() or {}
        if data.get("status") == "deactivated":
            continue
        tz_name = str(data.get("timezone") or "").strip()
        if not tz_name:
            continue
        zones.append(tz_name)
        if doc.id == admin_uid:
            admin_tz = tz_name
    return default_member_timezone(zones, admin_tz)


def iana_zone(tz_name: str | None) -> ZoneInfo:
    """Resolve a stored IANA name. Unknown values follow UTC so lock math
    does not raise into an INTERNAL callable error."""
    name = (tz_name or "").strip() or "UTC"
    if name in ("UTC", "GMT"):
        return ZoneInfo("UTC")
    try:
        return ZoneInfo(name)
    except Exception:  # noqa: BLE001 — invalid IANA names
        return ZoneInfo("UTC")


def local_today(tz_name: str, now: datetime | None = None) -> date:
    loc = iana_zone(tz_name)
    clock = now.astimezone(loc) if now is not None else datetime.now(loc)
    return clock.date()


def editable_until_utc(work: date, tz_name: str) -> datetime:
    """Local midnight eight calendar days after the work date.

    Open on the work date and the next seven days. Locked once that midnight
    has passed, so a day eight days ago is already closed.
    """
    loc = iana_zone(tz_name)
    lock_day = work + timedelta(days=8)
    midnight = datetime.combine(lock_day, time.min, tzinfo=loc)
    return midnight.astimezone(timezone.utc)


def entry_used_at(entry: dict, fallback: datetime) -> datetime:
    raw = entry.get("updatedAt") or entry.get("createdAt")
    if raw is not None:
        return _as_utc(raw, fallback)
    work = str(entry.get("workDate") or "")
    if WORK_DATE_RE.match(work):
        try:
            return datetime.combine(
                date.fromisoformat(work), time.min, tzinfo=timezone.utc
            )
        except ValueError:
            return fallback
    return fallback


def personalization_last_used(
    entries: list, now: datetime | None = None
) -> dict[str, datetime]:
    """Latest use per project and per project:category, from entry timestamps."""
    fallback = now or datetime.now(timezone.utc)
    last_used: dict[str, datetime] = {}
    for entry in entries:
        pid = str(entry.get("projectId") or "")
        cid = str(entry.get("categoryId") or "")
        used = entry_used_at(entry, fallback)
        for key in (pid, f"{pid}:{cid}"):
            prior = last_used.get(key)
            if prior is None or used > prior:
                last_used[key] = used
    return last_used


def personalization_last_duration_by_pair(entries: list) -> dict[str, int]:
    """Latest duration per project:category, in the order the entries are given."""
    out: dict[str, int] = {}
    for entry in entries:
        pid = str(entry.get("projectId") or "")
        cid = str(entry.get("categoryId") or "")
        if not pid or not cid:
            continue
        out[f"{pid}:{cid}"] = int(entry.get("durationMinutes") or 0)
    return out


WORK_DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")


def parse_work_date(value: str) -> date:
    if not WORK_DATE_RE.match(value or ""):
        raise invalid("workDate must be YYYY-MM-DD.")
    try:
        return date.fromisoformat(value)
    except ValueError as exc:
        raise invalid("workDate is not a valid calendar date.") from exc


def pair_description_chips(entries: list) -> tuple[dict, dict]:
    """Latest-five and most-frequent-ten descriptions per project:category."""
    indexed = []
    for i, entry in enumerate(entries):
        desc = (entry.get("description") or "").strip()
        if not desc:
            continue
        pair = f"{entry.get('projectId') or ''}:{entry.get('categoryId') or ''}"
        recency = entry_used_at(
            entry, datetime.min.replace(tzinfo=timezone.utc)
        )
        indexed.append((recency, i, pair, desc))
    indexed.sort()

    counts: dict[str, Counter[str]] = defaultdict(Counter)
    last_seen: dict[str, dict[str, datetime]] = defaultdict(dict)
    for recency, _, pair, desc in indexed:
        counts[pair][desc] += 1
        last_seen[pair][desc] = recency

    recent: dict[str, list] = defaultdict(list)
    seen_recent: dict[str, set[str]] = defaultdict(set)
    for _, _, pair, desc in reversed(indexed):
        if desc in seen_recent[pair] or len(recent[pair]) >= RECENT_DESCRIPTION_LIMIT:
            continue
        seen_recent[pair].add(desc)
        recent[pair].append({"text": desc})

    frequent = {}
    for pair, counter in counts.items():
        ranked = sorted(
            counter,
            key=lambda text: (
                counter[text],
                last_seen[pair].get(
                    text, datetime.min.replace(tzinfo=timezone.utc)
                ),
            ),
            reverse=True,
        )
        frequent[pair] = [{"text": text} for text in ranked[:FREQUENT_DESCRIPTION_LIMIT]]
    return dict(recent), frequent


def membership_summary(
    tenant_id: str, name: str, role: str, status: str, slug: str = ""
) -> dict:
    out = {
        "tenantId": tenant_id,
        "name": name,
        "role": role,
        "status": status,
    }
    cleaned = str(slug or "").strip()
    if cleaned:
        out["slug"] = cleaned
    return out


def ensure_membership_slugs(
    client: Client, memberships: list
) -> tuple[list, bool]:
    """Fill missing membership slug fields from each tenant. Returns (rows, changed)."""
    out: list = []
    changed = False
    for raw in memberships or []:
        if not isinstance(raw, dict):
            out.append(raw)
            continue
        row = dict(raw)
        tid = str(row.get("tenantId") or "")
        if tid and not str(row.get("slug") or "").strip():
            slug = ensure_tenant_slug(
                client, tid, str(row.get("name") or "Workspace")
            )
            if slug:
                row["slug"] = slug
                changed = True
        out.append(row)
    return out, changed


def upsert_user_membership(
    client: Client,
    uid: str,
    tenant_id: str,
    name: str,
    role: str,
    status: str,
    slug: str = "",
) -> None:
    ref = client.collection("users").document(uid)
    cleaned_slug = str(slug or "").strip()
    if not cleaned_slug and tenant_id:
        cleaned_slug = ensure_tenant_slug(client, tenant_id, name)
    summary = membership_summary(tenant_id, name, role, status, cleaned_slug)

    def _apply(transaction):
        use_tx = isinstance(transaction, BaseTransaction)
        snap = ref.get(transaction=transaction) if use_tx else ref.get()
        if not snap.exists:
            payload = {
                "memberships": [summary],
                "lastTenantId": tenant_id,
                "createdAt": firestore.SERVER_TIMESTAMP,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            }
            if use_tx:
                transaction.set(ref, payload, merge=True)
            else:
                ref.set(payload, merge=True)
            return
        data = snap.to_dict() or {}
        existing = list(data.get("memberships") or [])
        rest = [m for m in existing if m.get("tenantId") != tenant_id]
        rest.append(summary)
        payload = {
            "memberships": rest,
            "lastTenantId": tenant_id,
            "updatedAt": firestore.SERVER_TIMESTAMP,
        }
        if use_tx:
            transaction.update(ref, payload)
        else:
            ref.update(payload)

    run_firestore_transaction(client, _apply)


def drop_user_membership(client: Client, uid: str, tenant_id: str) -> None:
    ref = client.collection("users").document(uid)

    def _apply(transaction):
        use_tx = isinstance(transaction, BaseTransaction)
        snap = ref.get(transaction=transaction) if use_tx else ref.get()
        if not snap.exists:
            return
        data = snap.to_dict() or {}
        rest = [
            m
            for m in (data.get("memberships") or [])
            if m.get("tenantId") != tenant_id
        ]
        last = rest[-1]["tenantId"] if rest else None
        payload = {
            "memberships": rest,
            "lastTenantId": last,
            "updatedAt": firestore.SERVER_TIMESTAMP,
        }
        if use_tx:
            transaction.update(ref, payload)
        else:
            ref.update(payload)

    run_firestore_transaction(client, _apply)


def email_index_refs(client: Client, email: str):
    col = client.collection("emailIndex")
    return col.document(email_doc_id(email)), col.document(email_key(email))


def read_email_index(client: Client, email: str) -> tuple:
    hashed, legacy = email_index_refs(client, email)
    hashed_snap = hashed.get()
    if hashed_snap.exists:
        return hashed, hashed_snap.to_dict() or {}
    legacy_snap = legacy.get()
    if legacy_snap.exists:
        return hashed, legacy_snap.to_dict() or {}
    return hashed, {}


def write_email_index(client: Client, email: str, data: dict, merge: bool = True) -> None:
    hashed, legacy = email_index_refs(client, email)
    hashed.set(data, merge=merge)
    if getattr(legacy.get(), "exists", False):
        legacy.delete()


def _email_index_snapshot(hashed, legacy, transaction):
    use_tx = isinstance(transaction, BaseTransaction)
    hashed_snap = hashed.get(transaction=transaction) if use_tx else hashed.get()
    legacy_snap = None
    if getattr(hashed_snap, "exists", False):
        data = hashed_snap.to_dict() or {}
    else:
        legacy_snap = (
            legacy.get(transaction=transaction) if use_tx else legacy.get()
        )
        data = (
            legacy_snap.to_dict() or {}
            if getattr(legacy_snap, "exists", False)
            else {}
        )
    return data, legacy_snap


def _write_email_index_in_tx(hashed, legacy, legacy_snap, payload, transaction) -> None:
    use_tx = isinstance(transaction, BaseTransaction)
    if use_tx:
        transaction.set(hashed, payload, merge=True)
        if legacy_snap is not None and getattr(legacy_snap, "exists", False):
            transaction.delete(legacy)
        return
    hashed.set(payload, merge=True)
    if legacy_snap is not None and getattr(legacy_snap, "exists", False):
        legacy.delete()


def upsert_email_index_pending(
    client: Client, email: str, tenant_id: str, row: dict, now
) -> list:
    """Replace this tenant's pending row. Other tenants stay, even if a
    concurrent invite wrote between the caller's earlier read and this write."""
    hashed, legacy = email_index_refs(client, email)

    def _apply(transaction):
        data, legacy_snap = _email_index_snapshot(hashed, legacy, transaction)
        pending = [
            p
            for p in list(data.get("pending") or [])
            if isinstance(p, dict) and p.get("tenantId") != tenant_id
        ]
        pending.append(row)
        payload = {"pending": pending, "updatedAt": now}
        if data.get("uid"):
            payload["uid"] = data["uid"]
        _write_email_index_in_tx(hashed, legacy, legacy_snap, payload, transaction)
        return pending

    return run_firestore_transaction(client, _apply)


def drop_email_index_pending(
    client: Client, email: str, tenant_id: str, now, uid: str | None = None
) -> list:
    """Drop this tenant from pending. Other tenants stay. [uid] binds the index."""
    hashed, legacy = email_index_refs(client, email)

    def _apply(transaction):
        data, legacy_snap = _email_index_snapshot(hashed, legacy, transaction)
        pending = [
            p
            for p in list(data.get("pending") or [])
            if isinstance(p, dict) and p.get("tenantId") != tenant_id
        ]
        payload = {"pending": pending, "updatedAt": now}
        bound = uid if uid is not None else data.get("uid")
        if bound:
            payload["uid"] = bound
        _write_email_index_in_tx(hashed, legacy, legacy_snap, payload, transaction)
        return pending

    return run_firestore_transaction(client, _apply)


def claim_email_index_pending(client: Client, email: str, uid: str, now) -> list:
    """Atomically read and clear emailIndex/{id}.pending while binding uid."""
    hashed, legacy = email_index_refs(client, email)

    def _claim(transaction):
        use_tx = isinstance(transaction, BaseTransaction)
        hashed_snap = (
            hashed.get(transaction=transaction) if use_tx else hashed.get()
        )
        legacy_snap = None
        if getattr(hashed_snap, "exists", False):
            data = hashed_snap.to_dict() or {}
        else:
            legacy_snap = (
                legacy.get(transaction=transaction) if use_tx else legacy.get()
            )
            data = (
                legacy_snap.to_dict() or {}
                if getattr(legacy_snap, "exists", False)
                else {}
            )
        pending = list(data.get("pending") or [])
        payload = {"uid": uid, "pending": [], "updatedAt": now}
        if use_tx:
            transaction.set(hashed, payload, merge=True)
            if legacy_snap is not None and getattr(legacy_snap, "exists", False):
                transaction.delete(legacy)
        else:
            hashed.set(payload, merge=True)
            if legacy_snap is not None and getattr(legacy_snap, "exists", False):
                legacy.delete()
        return pending

    return run_firestore_transaction(client, _claim)


def restore_email_index_pending(
    client: Client, email: str, uid: str, failed_pending: list, now
) -> None:
    """Re-queue failed pending invites without clobbering concurrent additions."""
    if not failed_pending:
        return
    hashed, _ = email_index_refs(client, email)

    def _restore(transaction):
        use_tx = isinstance(transaction, BaseTransaction)
        snap = hashed.get(transaction=transaction) if use_tx else hashed.get()
        data = snap.to_dict() or {} if getattr(snap, "exists", False) else {}
        current = list(data.get("pending") or [])
        current_tids = {
            row.get("tenantId") for row in current if isinstance(row, dict)
        }
        merged = current + [
            row
            for row in failed_pending
            if isinstance(row, dict) and row.get("tenantId") not in current_tids
        ]
        payload = {"uid": uid, "pending": merged, "updatedAt": now}
        if use_tx:
            transaction.set(hashed, payload, merge=True)
        else:
            hashed.set(payload, merge=True)

    run_firestore_transaction(client, _restore)


def invite_doc_id(email: str) -> str:
    return email_doc_id(email)


def delete_invite_docs(client: Client, tenant_id: str, email: str) -> None:
    invites = (
        client.collection("tenants").document(tenant_id).collection("invites")
    )
    invites.document(email_doc_id(email)).delete()
    invites.document(email_key(email)).delete()


def active_admin_ids(client: Client, tenant_id: str) -> list[str]:
    docs = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("members")
        .where("role", "==", "admin")
        .where("status", "==", "active")
        .stream()
    )
    return [doc.id for doc in docs]


def refuse_if_last_admin(client: Client, tenant_id: str, uid: str) -> None:
    if is_sole_active_admin(active_admin_ids(client, tenant_id), uid):
        raise invalid(LAST_ADMIN_MESSAGE)


def sync_primary_admin_uid(client: Client, tenant_id: str, uid: str, role: str) -> None:
    field = (
        firestore.ArrayUnion([uid]) if role == "admin" else firestore.ArrayRemove([uid])
    )
    client.collection("tenants").document(tenant_id).update({"primaryAdminUids": field})


def guard_known_member_invite(
    client: Client, tenant_id: str, uid: str, role: str, prior
) -> None:
    """Re-invite of a known account must not demote the last active admin."""
    if getattr(prior, "exists", False) and (prior.to_dict() or {}).get(
        "status"
    ) == "deactivated":
        raise invalid(DEACTIVATED_MEMBER_MESSAGE)
    if role == "worker":
        refuse_if_last_admin(client, tenant_id, uid)


INVITE_TTL_DAYS = 30


def invite_created_at(data: dict | None) -> datetime | None:
    """createdAt as UTC, or None when the invite predates expiry (legacy)."""
    raw = (data or {}).get("createdAt")
    if raw is None:
        return None
    parsed = _as_utc(raw, datetime.min.replace(tzinfo=timezone.utc))
    return None if parsed.year == 1 else parsed


def invite_is_expired(data: dict | None, as_of: datetime) -> bool:
    """True once 30 days have passed. Legacy invites (no createdAt) are live."""
    created = invite_created_at(data)
    if created is None:
        return False
    return as_of - created > timedelta(days=INVITE_TTL_DAYS)


def refuse_if_duplicate_invite(client: Client, tenant_id: str, email: str) -> None:
    """Refuse when the address is already a member or a pending invite."""
    key = email_key(email)
    members = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("members")
        .where("email", "==", key)
        .limit(1)
        .stream()
    )
    for doc in members:
        status = (doc.to_dict() or {}).get("status")
        if status == "deactivated":
            raise invalid(DEACTIVATED_MEMBER_MESSAGE)
        raise invalid(ALREADY_MEMBER_MESSAGE)
    invites = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("invites")
    )
    now = datetime.now(timezone.utc)
    for snap in (
        invites.document(invite_doc_id(key)).get(),
        invites.document(key).get(),
    ):
        if not getattr(snap, "exists", False):
            continue
        data = snap.to_dict() or {}
        # An expired invite may be re-sent; invite_member refreshes it.
        if data.get("status") in (None, "pending") and not invite_is_expired(
            data, now
        ):
            raise invalid(ALREADY_INVITED_MESSAGE)


def purge_membership_pii(
    client: Client,
    tenant_id: str,
    uid: str,
    *,
    delete_entries: bool,
) -> None:
    tenant = client.collection("tenants").document(tenant_id)
    tenant.collection("members").document(uid).delete()
    tenant.collection("personalization").document(uid).delete()
    if delete_entries:
        for doc in tenant.collection("entries").where("uid", "==", uid).stream():
            doc.reference.delete()
    for doc in tenant.collection("dayUnlocks").where("uid", "==", uid).stream():
        doc.reference.delete()



DELETED_USER_NAME = "Deleted user"
MEMBER_PII_FIELDS = ("photoURL", "photoUrl", "phoneNumber", "givenName", "familyName")


def deleted_user_email() -> str:
    """Random placeholder that stands in for a deleted person's email."""
    return f"deleted_user_{uuid.uuid4().hex}@deleted.com"


def anonymise_membership_pii(
    client: Client,
    tenant_id: str,
    uid: str,
    email: str,
    placeholder: str,
) -> None:
    """Account deletion: keep hours on the ledger, replace identifying details.

    The member doc stays (deactivated) so reports and report requests show
    "Deleted user"; entries keep their uid only. Personalization and day
    unlocks are dropped, audit trails keep their rows with the email replaced.
    """
    tenant = client.collection("tenants").document(tenant_id)
    member = tenant.collection("members").document(uid)
    snap = member.get()
    if getattr(snap, "exists", False):
        prior = snap.to_dict() or {}
        update = {
            "email": placeholder,
            "displayName": DELETED_USER_NAME,
            "status": "deactivated",
            "deletedAccount": True,
            "updatedAt": firestore.SERVER_TIMESTAMP,
        }
        for field in MEMBER_PII_FIELDS:
            update[field] = firestore.DELETE_FIELD
        member.update(update)
        if prior.get("role") == "admin":
            sync_primary_admin_uid(client, tenant_id, uid, "worker")
    tenant.collection("personalization").document(uid).delete()
    for doc in tenant.collection("dayUnlocks").where("uid", "==", uid).stream():
        doc.reference.delete()
    audit = tenant.collection("unlockAudit")
    for doc in audit.where("workerUid", "==", uid).stream():
        doc.reference.update({"workerEmail": placeholder})
    for doc in audit.where("unlockedBy", "==", uid).stream():
        doc.reference.update({"unlockedByEmail": placeholder})

def discover_membership_tenant_ids(client: Client, uid: str, email: str) -> list[str]:
    """Tenants this person still touches, including docs the user array missed."""
    found: set[str] = set()
    user = client.collection("users").document(uid).get()
    if getattr(user, "exists", False):
        for row in (user.to_dict() or {}).get("memberships") or []:
            tenant_id = str(row.get("tenantId") or "")
            if tenant_id:
                found.add(tenant_id)
    _, index = read_email_index(client, email)
    for row in index.get("pending") or []:
        tenant_id = str(row.get("tenantId") or "")
        if tenant_id:
            found.add(tenant_id)
    key = email_key(email)
    for doc in stream_collection_group(client, "members", "email", key):
        tid = tenant_id_from_nested_doc(doc)
        if tid:
            found.add(tid)
    for doc in stream_collection_group(client, "invites", "email", key):
        tid = tenant_id_from_nested_doc(doc)
        if tid:
            found.add(tid)
    return sorted(found)


def entry_is_deleted(data: dict | None) -> bool:
    """True when the entry was soft-deleted (deletedAt set).

    Shared by CSV export, day totals, and personalization so soft-deleted
    rows stay out of every ledger read — same idea as the timesheet UI
    hiding a row after delete / undelete grace.
    """
    if not data:
        return False
    return data.get("deletedAt") is not None


def day_minutes(
    client: Client,
    tenant_id: str,
    uid: str,
    work_date: str,
    exclude_id: str | None = None,
    transaction=None,
) -> int:
    query = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("entries")
        .where("uid", "==", uid)
        .where("workDate", "==", work_date)
    )
    docs = transaction.get(query) if transaction is not None else query.stream()
    total = 0
    for doc in docs:
        if exclude_id and doc.id == exclude_id:
            continue
        data = doc.to_dict() or {}
        if entry_is_deleted(data):
            continue
        total += int(data.get("durationMinutes") or 0)
    return total


def unlock_until_utc(client: Client, tenant_id: str, uid: str, work_date: str):
    snap = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("dayUnlocks")
        .document(f"{uid}_{work_date}")
        .get()
    )
    if not getattr(snap, "exists", False):
        return None
    data = snap.to_dict() or {}
    if data.get("uid") != uid or data.get("workDate") != work_date:
        return None
    raw = data.get("unlockedUntil")
    if raw is None:
        return None
    return _as_utc(raw, datetime.now(timezone.utc))


def entry_is_open(editable_until, unlock_until, now: datetime) -> bool:
    if editable_until is not None and now < _as_utc(editable_until, now):
        return True
    return unlock_until is not None and now < unlock_until


def trusted_lock_until(work: date, tz_name: str, unlock_until):
    trusted = editable_until_utc(work, tz_name)
    if unlock_until is not None and unlock_until > trusted:
        return unlock_until
    return trusted


def consume_pending_invites(
    client: Client,
    uid: str,
    email: str,
    name: str,
    pending: list,
    now,
    as_of: datetime | None = None,
) -> tuple[list, str | None, bool]:
    """Apply pending invites. Failed rows stay queued; [2] is True if any threw.

    Expired rows are dropped: an admin resend queues a fresh one.
    """
    as_of = as_of or datetime.now(timezone.utc)
    remaining: list = []
    last_tenant = None
    failed = False
    for invite in pending:
        if invite_is_expired(invite, as_of):
            continue
        try:
            created = accept_pending_invite(
                client, uid, email, name, invite, now, as_of=as_of
            )
            if created:
                last_tenant = created
        except Exception:  # noqa: BLE001 — keep the invite queued for retry
            LOGGER.exception("pending invite failed")
            # Backfill legacy rows so they start their 30 days now.
            remaining.append(
                invite if invite.get("createdAt") else {**invite, "createdAt": as_of}
            )
            failed = True
    return remaining, last_tenant, failed


def admin_note_due(uid: str, owner_uid: str, member: dict | None) -> bool:
    """One-time "you're an admin here" note: invited admins only, until dismissed.

    Owners (ownerUid, else legacy createdBy, as [owner_uid]) and workers never
    see it. The dismissal lives on the member doc, so it follows the person
    across browsers.
    """
    m = member or {}
    if str(m.get("role") or "") != "admin" or str(m.get("status") or "") != "active":
        return False
    if not uid or uid == (owner_uid or ""):
        return False
    return not m.get("adminNoteDismissedAt")


def owner_setup_due(uid: str, owner_uid: str, tenant: dict | None) -> bool:
    """Owner checklist shows to the owner until the workspace is marked complete."""
    if not uid or uid != (owner_uid or ""):
        return False
    return not (tenant or {}).get("setupCompleteAt")


def workspace_setup_done(client: Client, tenant_id: str) -> bool:
    """A project, a category in any project, and an invite or another member."""
    tenant = client.collection("tenants").document(tenant_id)
    if not list(tenant.collection("projects").limit(1).stream()):
        return False
    if not list(
        client.collection_group("categories")
        .where("tenantId", "==", tenant_id)
        .limit(1)
        .stream()
    ):
        return False
    if list(tenant.collection("invites").limit(1).stream()):
        return True
    return len(list(tenant.collection("members").limit(2).stream())) > 1


# Report filter payload key -> entry field. Ids are checked by validate_payload_ids.
EXPORT_FILTER_FIELDS = {"workerUid": "uid", "projectId": "projectId", "categoryId": "categoryId"}


def export_filters(payload: dict) -> dict:
    """Optional person / project / category filters from an export request."""
    out = {}
    for key, field in EXPORT_FILTER_FIELDS.items():
        value = payload.get(key)
        if value is None or value == "":
            continue
        if not isinstance(value, str) or not _ID_RE.match(value.strip()):
            raise invalid(f"{key} is invalid.")
        out[field] = value.strip()
    return out


def entry_matches_filters(entry: dict, filters: dict) -> bool:
    return all(str(entry.get(field) or "") == want for field, want in filters.items())


# Hourly rates, one currency, stored as whole cents. Admin-only doc:
# tenants/{tid}/memberRates/{uid}. Never on member docs (workers read those).
RATE_FIELDS = {"billingRate": "billingRateCents", "payRate": "payRateCents"}
MAX_HOURLY_RATE = 100000


def parse_hourly_rate(value, label: str):
    """None (blank) or whole cents. Non-negative, at most 2 dp, capped."""
    if value is None or value == "":
        return None
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise invalid(f"{label} must be a number.")
    if value != value or value < 0 or value > MAX_HOURLY_RATE:
        raise invalid(f"{label} must be between 0 and {MAX_HOURLY_RATE}.")
    cents = round(value * 100)
    if abs(cents - value * 100) > 1e-6:
        raise invalid(f"{label} allows at most 2 decimal places.")
    return int(cents)


def rates_from_payload(payload: dict) -> dict:
    """{billingRateCents, payRateCents} for the keys present; absent keys skipped."""
    out = {}
    for key, field in RATE_FIELDS.items():
        if key in payload:
            out[field] = parse_hourly_rate(payload.get(key), key)
    return out


# Rate history: tenants/{tid}/memberRates/{uid} holds
# {history: [{from: YYYY-MM-DD, billingRateCents, payRateCents}], updatedAt},
# oldest first. Each entry applies from its date until the next one. A doc
# still holding the old flat fields reads as one entry from the earliest date.
EARLIEST_RATE_DATE = "0001-01-01"
MAX_RATE_HISTORY = 100
_YMD = re.compile(r"\d{4}-\d{2}-\d{2}")


def parse_rate_from(value, today: date | None = None) -> str:
    """A real YYYY-MM-DD from 2000 to a year ahead, or the earliest date."""
    if value == EARLIEST_RATE_DATE:
        return value
    if not isinstance(value, str) or not _YMD.fullmatch(value):
        raise invalid("from must be a date (YYYY-MM-DD).")
    try:
        day = date.fromisoformat(value)
    except ValueError:
        raise invalid("from must be a real date.") from None
    today = today or datetime.now(timezone.utc).date()
    if day.year < 2000 or day > today + timedelta(days=366):
        raise invalid("from must be from 2000 to a year from now.")
    return value


def _cents_or_none(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    return int(round(value))


def rate_history(data) -> list[dict]:
    """The stored history, oldest first; old flat docs become one entry."""
    if not isinstance(data, dict):
        return []
    raw = data.get("history")
    if isinstance(raw, list):
        out = [
            {
                "from": r["from"],
                "billingRateCents": _cents_or_none(r.get("billingRateCents")),
                "payRateCents": _cents_or_none(r.get("payRateCents")),
            }
            for r in raw
            if isinstance(r, dict) and isinstance(r.get("from"), str)
        ]
    else:
        flat = {f: _cents_or_none(data.get(f)) for f in RATE_FIELDS.values()}
        out = (
            [{"from": EARLIEST_RATE_DATE, **flat}]
            if any(v is not None for v in flat.values())
            else []
        )
    return sorted(out, key=lambda r: r["from"])


def rate_on(history: list[dict], ymd: str) -> dict:
    """The entry in force on ymd, or {} before the first one."""
    hit: dict = {}
    for r in history:
        if r["from"] > ymd:
            break
        hit = r
    return hit


def upsert_rate(history: list[dict], from_ymd: str, rates: dict) -> list[dict]:
    """Adds or replaces the entry starting on from_ymd. Absent keys keep the
    replaced entry's value; a new entry leaves them unset."""
    prior = next((r for r in history if r["from"] == from_ymd), {})
    entry = {
        "from": from_ymd,
        **{f: rates.get(f, prior.get(f)) for f in RATE_FIELDS.values()},
    }
    out = sorted(
        [r for r in history if r["from"] != from_ymd] + [entry],
        key=lambda r: r["from"],
    )
    if len(out) > MAX_RATE_HISTORY:
        raise invalid(f"At most {MAX_RATE_HISTORY} rate changes per person.")
    return out


def remove_rate(history: list[dict], from_ymd: str) -> list[dict]:
    if not any(r["from"] == from_ymd for r in history):
        raise not_found("No rate starts on that date.")
    return [r for r in history if r["from"] != from_ymd]


def write_member_rates(
    client,
    tenant_id: str,
    uid: str,
    rates: dict,
    now,
    from_ymd: str = EARLIEST_RATE_DATE,
    delete: bool = False,
) -> None:
    """Adds, replaces or (delete) removes the entry starting on from_ymd.
    Rewrites the doc as history only, which also migrates an old flat doc."""
    if not rates and not delete:
        return
    ref = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("memberRates")
        .document(uid)
    )

    # Read and write in one transaction: two admins saving at once both land,
    # because a conflicting attempt is retried against the fresh history.
    def _apply(transaction):
        snap = ref.get(transaction=transaction)
        data = snap.to_dict() if getattr(snap, "exists", False) is True else {}
        history = rate_history(data)
        history = (
            remove_rate(history, from_ymd)
            if delete
            else upsert_rate(history, from_ymd, rates)
        )
        transaction.set(ref, {"history": history, "updatedAt": now})
        return history

    run_firestore_transaction(client, _apply)


def amount_cents(minutes, rate_cents):
    """Minutes at an hourly rate in cents, or None when the rate is unknown."""
    if rate_cents is None:
        return None
    return round((minutes or 0) * rate_cents / 60)


def money(cents) -> str:
    return "" if cents is None else f"{cents / 100:.2f}"


def invite_mismatch(slug, memberships) -> bool:
    """True when sign-in came from an invite link but the account has no workspace.

    [slug] is the client's `?workspace=` hint. It grants nothing; it only
    decides whether to show "this invite went to a different email" instead
    of Create workspace. Only active memberships count.
    """
    if not isinstance(slug, str) or not slug.strip() or len(slug) > 200:
        return False
    for m in memberships or []:
        if isinstance(m, dict) and str(m.get("status") or "active") == "active":
            return False
    return True


def raise_if_invite_unsettled(invite_failed: bool, memberships) -> None:
    if invite_failed and not memberships:
        raise https_fn.HttpsError(
            code=https_fn.FunctionsErrorCode.FAILED_PRECONDITION,
            message=INVITE_UNSETTLED_MESSAGE,
        )


def accept_pending_invite(
    client: Client,
    uid: str,
    email: str,
    name: str,
    invite: dict,
    now,
    as_of: datetime | None = None,
) -> str | None:
    """Consume a pending invite. Returns tenant_id only when a member doc is created.

    An existing member (active or deactivated) keeps their stored role and status.
    Re-invites of known accounts go through invite_member, not this path.
    """
    tenant_id = str(invite.get("tenantId") or "")
    if not tenant_id:
        return None
    as_of = as_of or datetime.now(timezone.utc)
    if invite_is_expired(invite, as_of):
        return None
    if invite_created_at(invite) is None:
        # Legacy index row: the tenant invite doc has carried createdAt longer.
        doc = (
            client.collection("tenants")
            .document(tenant_id)
            .collection("invites")
            .document(invite_doc_id(email))
            .get()
        )
        if getattr(doc, "exists", False) and invite_is_expired(
            doc.to_dict() or {}, as_of
        ):
            return None
    tenant = client.collection("tenants").document(tenant_id).get()
    if not tenant.exists:
        return None
    tdata = tenant.to_dict() or {}
    role = invite.get("role") if invite.get("role") in ("admin", "worker") else "worker"
    assigned = list(invite.get("assignedProjectIds") or [])
    expected = expected_from_payload(invite.get("expectedMinutes"), strict=False)
    member_ref = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("members")
        .document(uid)
    )
    invited_by = str(invite.get("invitedBy") or "")
    if not member_ref.get().exists:
        member_tz = workspace_default_timezone(client, tenant_id, invited_by)
        member_ref.set(
            {
                "email": email,
                "displayName": name,
                "role": role,
                "status": "active",
                "assignedProjectIds": assigned[:50],
                "expectedMinutes": expected,
                "timezone": member_tz,
                "createdAt": now,
                "updatedAt": now,
            }
        )
        # Rates set on the invite carry over, stored admin-only, in force from
        # the day they accept (their local date): no work before then to price.
        write_member_rates(
            client,
            tenant_id,
            uid,
            {f: invite.get(f) for f in RATE_FIELDS.values() if f in invite},
            now,
            from_ymd=local_today(member_tz, as_of).isoformat(),
        )
        slug = ensure_tenant_slug(
            client, tenant_id, str(tdata.get("name") or "Workspace")
        )
        upsert_user_membership(
            client,
            uid,
            tenant_id,
            tdata.get("name") or "Workspace",
            role,
            "active",
            slug=slug,
        )
        if role == "admin":
            ensure_owner_uid(client, tenant_id, uid)
            sync_primary_admin_uid(client, tenant_id, uid, "admin")
        delete_invite_docs(client, tenant_id, email)
        return tenant_id
    delete_invite_docs(client, tenant_id, email)
    return None


def apply_save_entry(
    client: Client, uid: str, payload: dict, now: datetime | None = None
) -> dict:
    now = now or datetime.now(timezone.utc)
    tenant_id = str(payload.get("tenantId") or "")
    entry_id = str(payload.get("entryId") or "").strip()
    if not tenant_id:
        raise invalid("tenantId is required.")
    member = require_active_member(client, tenant_id, uid)
    tz_name = member.get("timezone") or "UTC"
    work = parse_work_date(str(payload.get("workDate") or ""))
    if work > local_today(tz_name, now=now):
        raise invalid(FUTURE_DAY_MESSAGE)
    project_id = str(payload.get("projectId") or "")
    category_id = str(payload.get("categoryId") or "")
    project_name = str(payload.get("projectName") or "").strip()
    category_name = str(payload.get("categoryName") or "").strip()
    description = str(payload.get("description") or "").strip()
    duration = payload.get("durationMinutes")
    if not isinstance(duration, (int, float)) or int(duration) != duration:
        raise invalid("durationMinutes must be an integer.")
    duration = int(duration)
    if duration < 15 or duration > MAX_DAY_MINUTES or duration % 15 != 0:
        raise invalid(
            f"durationMinutes must be 15–{MAX_DAY_MINUTES} in 15-minute steps."
        )
    if len(description) < 3:
        raise invalid("description must be at least 3 characters.")
    if len(description) > 200:
        raise invalid("description must be at most 200 characters.")
    if not project_id or not category_id or not project_name or not category_name:
        raise invalid("Project, category, and description are required.")
    if member.get("role") != "admin" and project_id not in (
        member.get("assignedProjectIds") or []
    ):
        raise denied("That project is not assigned.")

    tenant = client.collection("tenants").document(tenant_id)
    project = tenant.collection("projects").document(project_id).get()
    pdata = project.to_dict() or {}
    if not getattr(project, "exists", False) or not pdata.get("active"):
        raise invalid("Project is not active.")
    category = (
        tenant.collection("projects")
        .document(project_id)
        .collection("categories")
        .document(category_id)
        .get()
    )
    cdata = category.to_dict() or {}
    if not getattr(category, "exists", False) or not cdata.get("active"):
        raise invalid("Category is not active.")
    project_name = str(pdata.get("name") or "").strip()[:200]
    category_name = str(cdata.get("name") or "").strip()[:200]
    if not project_name or not category_name:
        raise invalid("Project, category, and description are required.")

    work_key = work.isoformat()
    unlock_until = unlock_until_utc(client, tenant_id, uid, work_key)
    calendar_until = editable_until_utc(work, tz_name)
    entries = tenant.collection("entries")
    if entry_id:
        existing = entries.document(entry_id).get()
        if not getattr(existing, "exists", False):
            raise not_found("Entry not found.")
        existing_data = existing.to_dict() or {}
        if existing_data.get("uid") != uid:
            raise denied("Own entries only.")
        if existing_data.get("workDate") != work_key:
            raise invalid("workDate cannot change.")
        if not entry_is_open(calendar_until, unlock_until, now):
            raise denied(DAY_LOCKED_MESSAGE)
        until = trusted_lock_until(work, tz_name, unlock_until)
        created_at = existing_data.get("createdAt")
        exclude_id = entry_id
        entry_ref = entries.document(entry_id)
    else:
        until = trusted_lock_until(work, tz_name, unlock_until)
        if not entry_is_open(calendar_until, unlock_until, now):
            raise denied(DAY_LOCKED_MESSAGE)
        created_at = firestore.SERVER_TIMESTAMP
        exclude_id = None
        entry_ref = entries.document()

    body = {
        "tenantId": tenant_id,
        "uid": uid,
        "workDate": work_key,
        "projectId": project_id,
        "categoryId": category_id,
        "projectName": project_name[:200],
        "categoryName": category_name[:200],
        "description": description,
        "durationMinutes": duration,
        "editableUntil": until,
        "createdAt": created_at,
        "updatedAt": firestore.SERVER_TIMESTAMP,
    }

    def _commit(transaction):
        guard = day_save_ref(client, tenant_id, uid, work_key)
        transaction.get(guard)
        if entry_id:
            live = entry_ref.get(transaction=transaction)
            if not getattr(live, "exists", False):
                raise not_found("Entry not found.")
            live_data = live.to_dict() or {}
            if live_data.get("uid") != uid:
                raise denied("Own entries only.")
            if live_data.get("workDate") != work_key:
                raise invalid("workDate cannot change.")
        logged = day_minutes(
            client,
            tenant_id,
            uid,
            work_key,
            exclude_id,
            transaction=transaction,
        )
        if exceeds_day_cap(logged, duration):
            raise invalid(DAY_TOO_LONG_MESSAGE)
        transaction.set(entry_ref, body)
        transaction.set(
            guard,
            {
                "uid": uid,
                "workDate": work_key,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            },
        )
        return entry_ref.id

    return {"entryId": run_firestore_transaction(client, _commit)}


def apply_delete_entry(
    client: Client, uid: str, payload: dict, now: datetime | None = None
) -> dict:
    now = now or datetime.now(timezone.utc)
    tenant_id = str(payload.get("tenantId") or "")
    entry_id = str(payload.get("entryId") or "").strip()
    if not tenant_id or not entry_id:
        raise invalid("tenantId and entryId are required.")
    member = require_active_member(client, tenant_id, uid)
    tz_name = member.get("timezone") or "UTC"
    tenant = client.collection("tenants").document(tenant_id)
    entry_ref = tenant.collection("entries").document(entry_id)
    existing = entry_ref.get()
    if not getattr(existing, "exists", False):
        raise not_found("Entry not found.")
    existing_data = existing.to_dict() or {}
    if existing_data.get("uid") != uid:
        raise denied("Own entries only.")
    work_key = str(existing_data.get("workDate") or "")
    work = parse_work_date(work_key)
    unlock_until = unlock_until_utc(client, tenant_id, uid, work_key)
    calendar_until = editable_until_utc(work, tz_name)
    if not entry_is_open(calendar_until, unlock_until, now):
        raise denied(DAY_LOCKED_MESSAGE)

    def _commit(transaction):
        guard = day_save_ref(client, tenant_id, uid, work_key)
        transaction.get(guard)
        # Soft-delete: keep the doc so undelete can restore, and so export /
        # list queries share entry_is_deleted rather than racing a hard delete.
        transaction.update(
            entry_ref,
            {
                "deletedAt": firestore.SERVER_TIMESTAMP,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            },
        )
        transaction.set(
            guard,
            {
                "uid": uid,
                "workDate": work_key,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            },
        )

    run_firestore_transaction(client, _commit)
    return {"ok": True}


def delete_auth_user(uid: str) -> None:
    from firebase_admin import auth

    auth.delete_user(uid)
