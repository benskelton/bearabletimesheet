"""Report requests: tenant admins ask for a report, platform admins triage."""

from __future__ import annotations

from datetime import datetime, timezone

from firebase_admin import firestore
from google.cloud.firestore import Client

from helpers import invalid, not_found, tenant_id_from_nested_doc

COLLECTION = "reportRequests"
PENDING = "PENDING"
IN_PROGRESS = "IN_PROGRESS"
DONE = "DONE"
REJECTED = "REJECTED"
# Triage order: open work first, then the finished pile.
STATUSES = (PENDING, IN_PROGRESS, DONE, REJECTED)
DESCRIPTION_MAX = 2000

_STATUS_RANK = {s: i for i, s in enumerate(STATUSES)}
_FAR_FUTURE = datetime.max.replace(tzinfo=timezone.utc)


def _as_utc(value) -> datetime | None:
    if not isinstance(value, datetime):
        return None
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value


def clean_description(raw: str) -> str:
    text = str(raw or "").strip()
    if not text:
        raise invalid("Describe exactly what the report should show.")
    if len(text) > DESCRIPTION_MAX:
        raise invalid(f"Keep it under {DESCRIPTION_MAX} characters.")
    return text


def create_report_request(
    client: Client,
    *,
    tenant_id: str,
    uid: str,
    description: str,
) -> dict:
    """Caller has already proved they are an active admin of tenant_id."""
    text = clean_description(description)
    ref = client.collection(COLLECTION).document()
    ref.set(
        {
            "tenantId": tenant_id,
            # Email is looked up from the member doc at list time, so leaving
            # or deleting an account drops it from here without a purge.
            "requesterUid": uid,
            "description": text,
            "status": PENDING,
            "createdAt": firestore.SERVER_TIMESTAMP,
            "updatedAt": firestore.SERVER_TIMESTAMP,
        }
    )
    return {"ok": True, "id": ref.id, "status": PENDING}


def triage_sort_key(row: dict) -> tuple:
    """Status order, then oldest first so the queue is first come, first served."""
    rank = _STATUS_RANK.get(str(row.get("status") or ""), len(STATUSES))
    created = _as_utc(row.get("_createdAt")) or _FAR_FUTURE
    return (rank, created, str(row.get("id") or ""))


def list_report_requests(client: Client) -> dict:
    rows: list[dict] = []
    for doc in client.collection(COLLECTION).stream():
        data = doc.to_dict() or {}
        created = _as_utc(data.get("createdAt"))
        rows.append(
            {
                "id": doc.id,
                "tenantId": str(data.get("tenantId") or ""),
                "requesterUid": str(data.get("requesterUid") or ""),
                "description": str(data.get("description") or ""),
                "status": str(data.get("status") or PENDING),
                "createdAt": created.isoformat() if created else "",
                "_createdAt": created,
            }
        )

    tenant_ids = sorted({r["tenantId"] for r in rows if r["tenantId"]})
    tenant_names: dict[str, str] = {}
    if tenant_ids:
        refs = [client.collection("tenants").document(t) for t in tenant_ids]
        for snap in client.get_all(refs):
            if getattr(snap, "exists", False):
                tenant_names[snap.id] = str((snap.to_dict() or {}).get("name") or "")

    pairs = sorted(
        {(r["tenantId"], r["requesterUid"]) for r in rows if r["tenantId"] and r["requesterUid"]}
    )
    emails: dict[tuple[str, str], str] = {}
    if pairs:
        pairs_set = set(pairs)
        refs = [
            client.collection("tenants").document(t).collection("members").document(u)
            for t, u in pairs
        ]
        for (tid, uid), snap in zip(pairs, client.get_all(refs)):
            if getattr(snap, "exists", False):
                snap_tid = tenant_id_from_nested_doc(snap)
                raw_uid = getattr(snap, "id", "")
                snap_uid = raw_uid if isinstance(raw_uid, str) else ""
                key = (
                    (snap_tid, snap_uid)
                    if (snap_tid, snap_uid) in pairs_set
                    else (tid, uid)
                )
                emails[key] = str((snap.to_dict() or {}).get("email") or "")

    rows.sort(key=triage_sort_key)
    for r in rows:
        r.pop("_createdAt", None)
        r["tenantName"] = tenant_names.get(r["tenantId"], "")
        r["requesterEmail"] = emails.get((r["tenantId"], r["requesterUid"]), "")
    return {"requests": rows, "statuses": list(STATUSES)}


def set_report_request_status(
    client: Client,
    *,
    request_id: str,
    status: str,
    actor_uid: str,
) -> dict:
    request_id = str(request_id or "").strip()
    status = str(status or "").strip().upper().replace(" ", "_")
    if not request_id:
        raise invalid("requestId is required.")
    if status not in STATUSES:
        raise invalid("status must be PENDING, IN PROGRESS, DONE or REJECTED.")
    ref = client.collection(COLLECTION).document(request_id)
    if not ref.get().exists:
        raise not_found("Report request not found.")
    ref.update(
        {
            "status": status,
            "statusBy": actor_uid,
            "updatedAt": firestore.SERVER_TIMESTAMP,
        }
    )
    return {"ok": True, "status": status}
