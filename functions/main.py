"""Python 2nd-gen Cloud Functions for bearabletimesheet (runtime python314)."""

from __future__ import annotations

import logging
import unicodedata
from collections import Counter
from datetime import datetime, timezone

from firebase_admin import firestore, get_app, initialize_app
from firebase_functions import https_fn, options

from invite_mail import send_invite_email
from logo_import import import_logo

from affiliates import (
    click_counts,
    record_click,
    enqueue_suggestion,
    list_admin_catalogue,
    list_favourites_for_admin,
    moderate_suggestion,
    require_workspace_admin,
    save_tool,
    test_affiliate_links as run_test_affiliate_links,
    toggle_recommendation,
)

from report_requests import (
    create_report_request,
    list_report_requests as list_report_request_rows,
    set_report_request_status as apply_report_request_status,
)

from helpers import (
    anonymise_membership_pii,
    deleted_user_email,
    AUDIT_CSV_EXPORT,
    AUDIT_SUPPORT_READ,
    DEFAULT_EXPECTED,
    RATE_CREATE_TENANT,
    RATE_CREATE_WORKSPACE,
    RATE_EXPORT_CSV,
    RATE_INVITE_MEMBER,
    RATE_REPORT_REQUEST,
    RATE_SAVE_ENTRY,
    RATE_DELETE_ENTRY,
    RATE_UNLOCK_DAY,
    RATE_START_SESSION,
    RATE_SYNC_STORAGE_CLAIMS,
    RATE_REFRESH_PERSONALIZATION,
    RATE_AFFILIATE_RECOMMEND,
    RATE_AFFILIATE_SUGGEST,
    RATE_AFFILIATE_CLICK,
    RATE_DELETE_ACCOUNT,
    RATE_LEAVE_WORKSPACE,
    RATE_ADMIN_NOTE,
    RATE_OWNER_SETUP,
    validate_payload_ids,
    REGION,
    UNLOCK_WINDOW,
    app_check_enforced,
    consume_pending_invites,
    ensure_tenant_slug,
    ensure_membership_slugs,
    invite_sign_in_url,
    tenant_owner_uid,
    tenant_slug_for,
    admin_subdocs_by_tenant,
    active_member_ids_by_tenant,
    is_sole_active_admin,
    memberships_on_active_tenants,
    StorageClaimsUnread,
    apply_save_entry,
    apply_delete_entry,
    entry_is_deleted,
    entry_used_at,
    db,
    delete_auth_user,
    delete_invite_docs,
    denied,
    discover_membership_tenant_ids,
    drop_user_membership,
    email_index_refs,
    email_key,
    guard_known_member_invite,
    enforce_rate_limit,
    expected_from_payload,
    invite_ack,
    invite_doc_id,
    ALREADY_MEMBER_MESSAGE,
    INVITE_NOT_PENDING_MESSAGE,
    invalid,
    refuse_if_duplicate_invite,
    is_platform_admin,
    member_snap,
    not_found,
    parse_work_date,
    pair_description_chips,
    PERSONALIZATION_LOOKBACK,
    personalization_last_duration_by_pair,
    personalization_last_used,
    purge_membership_pii,
    read_email_index,
    claim_email_index_pending,
    restore_email_index_pending,
    upsert_email_index_pending,
    drop_email_index_pending,
    raise_if_invite_unsettled,
    invite_mismatch,
    preferred_storage_tenant,
    RATE_FIELDS,
    rates_from_payload,
    write_member_rates,
    parse_rate_from,
    rate_history,
    rate_on,
    local_today,
    amount_cents,
    money,
    RATE_MEMBER_RATES,
    export_filters,
    entry_matches_filters,
    admin_note_due,
    owner_setup_due,
    workspace_setup_done,
    refuse_if_last_admin,
    require_active_admin,
    require_active_member,
    require_auth,
    sync_platform_admin_doc,
    sync_storage_auth_claims,
    sync_storage_claims_for_user,
    sync_primary_admin_uid,
    tenant_admin_emails,
    tenant_create_ack,
    upsert_user_membership,
    valid_currency,
    currency_or_none,
    money_header,
    valid_timezone,
    validate_expected,
    workspace_default_timezone,
    write_email_index,
    write_platform_audit,
)

LOGGER = logging.getLogger("main")

try:
    get_app()
except ValueError:
    initialize_app()
options.set_global_options(
    region=REGION,
    memory=options.MemoryOption.MB_256,
    enforce_app_check=app_check_enforced(),
)


def _data(req: https_fn.CallableRequest) -> dict:
    raw = req.data
    return validate_payload_ids(raw) if isinstance(raw, dict) else {}


@https_fn.on_call()
def start_session(req: https_fn.CallableRequest) -> dict:
    uid, email, name = require_auth(req)
    client = db()
    enforce_rate_limit(client, uid, "start_session", *RATE_START_SESSION)
    now = firestore.SERVER_TIMESTAMP
    user_ref = client.collection("users").document(uid)
    user_snap = user_ref.get()
    if user_snap.exists:
        user_ref.update(
            {"email": email, "displayName": name, "updatedAt": now}
        )
        memberships = list((user_snap.to_dict() or {}).get("memberships") or [])
        last_tenant = (user_snap.to_dict() or {}).get("lastTenantId")
    else:
        memberships = []
        last_tenant = None
        user_ref.set(
            {
                "email": email,
                "displayName": name,
                "lastTenantId": None,
                "memberships": [],
                "createdAt": now,
                "updatedAt": now,
            }
        )

    pending = claim_email_index_pending(client, email, uid, now)

    remaining, created_tenant, invite_failed = consume_pending_invites(
        client, uid, email, name, pending, now
    )
    if created_tenant:
        last_tenant = created_tenant

    if remaining:
        restore_email_index_pending(client, email, uid, remaining, now)

    sync_platform_admin_doc(client, uid, email)

    user_snap = user_ref.get()
    udata = user_snap.to_dict() or {}
    memberships_out = list(udata.get("memberships") or memberships)
    memberships_out, slugs_changed = ensure_membership_slugs(client, memberships_out)
    if slugs_changed:
        user_ref.update({"memberships": memberships_out, "updatedAt": now})
    raise_if_invite_unsettled(invite_failed, memberships_out)
    last_out = udata.get("lastTenantId") or last_tenant
    # Storage rules cannot firestore.get() while Firestore App Check is
    # enforced; mint Auth claims so icon upload/read still authorizes.
    # Pin from workspaces still active, so a suspended last workspace does
    # not take the slot. An unread tenant doc leaves the previous claims.
    try:
        active_memberships = memberships_on_active_tenants(client, memberships_out)
    except StorageClaimsUnread:
        active_memberships = None
    if active_memberships is not None:
        preferred = preferred_storage_tenant(
            active_memberships,
            last_tenant_id=str(last_out or ""),
            workspace_slug=str(_data(req).get("workspaceSlug") or ""),
        )
        sync_storage_auth_claims(uid, email, active_memberships, preferred)
    return {
        "uid": uid,
        "email": email,
        "displayName": name,
        "lastTenantId": last_out,
        "memberships": memberships_out,
        "platformAdmin": is_platform_admin(client, uid, email),
        "inviteMismatch": invite_mismatch(
            _data(req).get("workspaceSlug"), memberships_out
        ),
    }


@https_fn.on_call()
def sync_storage_claims(req: https_fn.CallableRequest) -> dict:
    """Remint Storage claims so the selected workspace stays inside the cap."""
    uid, _, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "").strip()
    client = db()
    enforce_rate_limit(client, uid, "sync_storage_claims", *RATE_SYNC_STORAGE_CLAIMS)
    if tenant_id:
        require_active_member(client, tenant_id, uid)
    sync_storage_claims_for_user(client, uid, preferred_tenant_id=tenant_id)
    return {"ok": True}


@https_fn.on_call()
def create_workspace(req: https_fn.CallableRequest) -> dict:
    uid, email, name = require_auth(req)
    payload = _data(req)
    workspace_name = str(payload.get("name") or "").strip()
    try:
        tz_name = valid_timezone(str(payload.get("timezone") or "UTC"))
    except https_fn.HttpsError:
        tz_name = "UTC"
    if len(workspace_name) < 2 or len(workspace_name) > 80:
        raise invalid("Workspace name must be 2–80 characters.")
    currency = valid_currency(payload.get("currency"))
    client = db()
    enforce_rate_limit(client, uid, "create_workspace", *RATE_CREATE_WORKSPACE)
    tenant_ref = client.collection("tenants").document()
    tenant_id = tenant_ref.id
    now = firestore.SERVER_TIMESTAMP
    slug = tenant_slug_for(workspace_name, tenant_id)
    tenant_ref.set(
        {
            "name": workspace_name,
            "slug": slug,
            "status": "active",
            "currency": currency,
            "createdAt": now,
            "createdBy": uid,
            "ownerUid": uid,
            "primaryAdminUids": [uid],
        }
    )
    tenant_ref.collection("members").document(uid).set(
        {
            "email": email,
            "displayName": name,
            "role": "admin",
            "status": "active",
            "assignedProjectIds": [],
            "expectedMinutes": DEFAULT_EXPECTED,
            "timezone": tz_name,
            "createdAt": now,
            "updatedAt": now,
        }
    )
    user_ref = client.collection("users").document(uid)
    if not user_ref.get().exists:
        user_ref.set(
            {
                "email": email,
                "displayName": name,
                "lastTenantId": tenant_id,
                "memberships": [],
                "createdAt": now,
                "updatedAt": now,
            }
        )
    upsert_user_membership(
        client, uid, tenant_id, workspace_name, "admin", "active", slug=slug
    )
    write_email_index(client, email, {"uid": uid, "updatedAt": now})
    sync_storage_claims_for_user(client, uid)
    return {"tenantId": tenant_id, "slug": slug}


# RESEND_API_KEY is set with: firebase functions:secrets:set RESEND_API_KEY
RESEND_SECRETS = ["RESEND_API_KEY"]


@https_fn.on_call(secrets=RESEND_SECRETS)
def invite_member(req: https_fn.CallableRequest) -> dict:
    uid, _, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    email = email_key(str(payload.get("email") or ""))
    role = payload.get("role") if payload.get("role") in ("admin", "worker") else None
    assigned = list(payload.get("assignedProjectIds") or [])
    expected = expected_from_payload(payload.get("expectedMinutes"))
    rates = rates_from_payload(payload)
    if not tenant_id or not email or "@" not in email or role is None:
        raise invalid("tenantId, email, and role (admin|worker) are required.")
    if len(assigned) > 50:
        raise invalid("Too many assigned projects.")
    client = db()
    require_active_admin(client, tenant_id, uid)
    enforce_rate_limit(client, uid, "invite_member", *RATE_INVITE_MEMBER)
    tenant = client.collection("tenants").document(tenant_id).get().to_dict() or {}
    refuse_if_duplicate_invite(client, tenant_id, email)
    now = firestore.SERVER_TIMESTAMP
    _, index_data = read_email_index(client, email)
    existing_uid = index_data.get("uid")
    workspace_name = str(tenant.get("name") or "Workspace")
    slug = ensure_tenant_slug(client, tenant_id, workspace_name)
    invite_url = invite_sign_in_url(slug)
    # A real time, not SERVER_TIMESTAMP: it also goes inside the pending array.
    created_at = datetime.now(timezone.utc)
    invite_doc = {
        "email": email,
        "role": role,
        "assignedProjectIds": assigned,
        "expectedMinutes": expected,
        "invitedBy": uid,
        "status": "pending",
        "workspaceSlug": slug,
        "inviteUrl": invite_url,
        "createdAt": created_at,
        **rates,
    }
    refuse_if_duplicate_invite(client, tenant_id, email)
    client.collection("tenants").document(tenant_id).collection("invites").document(
        invite_doc_id(email)
    ).set(invite_doc)

    if existing_uid:
        member_ref = (
            client.collection("tenants")
            .document(tenant_id)
            .collection("members")
            .document(existing_uid)
        )
        prior = member_ref.get()
        # Email-index uid can lag the member email; do not reset an active row.
        if getattr(prior, "exists", False) and (prior.to_dict() or {}).get(
            "status"
        ) == "active":
            raise invalid(ALREADY_MEMBER_MESSAGE)
        guard_known_member_invite(client, tenant_id, existing_uid, role, prior)
        body = {
            "email": email,
            "role": role,
            "status": "active",
            "assignedProjectIds": assigned,
            "expectedMinutes": expected,
            "updatedAt": now,
            "displayName": email,
            "timezone": workspace_default_timezone(client, tenant_id, uid),
            "createdAt": now,
        }
        member_ref.set(body)
        # Joins at once, so the invite date is the acceptance date.
        write_member_rates(
            client, tenant_id, existing_uid, rates, now,
            from_ymd=local_today(body["timezone"], created_at).isoformat(),
        )
        client.collection("tenants").document(tenant_id).collection("invites").document(
            invite_doc_id(email)
        ).set({**invite_doc, "status": "accepted"})
        upsert_user_membership(
            client,
            existing_uid,
            tenant_id,
            workspace_name,
            role,
            "active",
            slug=slug,
        )
        sync_primary_admin_uid(client, tenant_id, existing_uid, role)
        drop_email_index_pending(
            client, email, tenant_id, now, uid=existing_uid
        )
        sync_storage_claims_for_user(client, existing_uid)
    else:
        upsert_email_index_pending(
            client,
            email,
            tenant_id,
            {
                "tenantId": tenant_id,
                "role": role,
                "assignedProjectIds": assigned,
                "expectedMinutes": expected,
                "invitedBy": uid,
                "workspaceSlug": slug,
                "inviteUrl": invite_url,
                "createdAt": created_at,
                **rates,
            },
            now,
        )
    # Mail is after the write. A failure must not undo the invite or the join.
    try:
        email_sent = send_invite_email(
            to_email=email,
            workspace_name=workspace_name,
            invite_url=invite_url,
        )
    except Exception:
        LOGGER.warning("invite email failed after the invite was saved")
        email_sent = False
    return invite_ack(
        workspace_slug=slug, invite_url=invite_url, email_sent=email_sent
    )



@https_fn.on_call()
def admin_note(req: https_fn.CallableRequest) -> dict:
    """Invited-admin note, shown once. {markSeen: true} returns whether it is
    due and, if so, records it as seen on the member doc in the same call."""
    uid, _, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    if not tenant_id:
        raise invalid("tenantId is required.")
    mark_seen = payload.get("markSeen") is True or payload.get("dismiss") is True
    client = db()
    enforce_rate_limit(client, uid, "admin_note", *RATE_ADMIN_NOTE)
    member = require_active_member(client, tenant_id, uid)
    if not admin_note_due(uid, tenant_owner_uid(client, tenant_id), member):
        return {"show": False}
    if mark_seen:
        (
            client.collection("tenants")
            .document(tenant_id)
            .collection("members")
            .document(uid)
            .update({"adminNoteDismissedAt": firestore.SERVER_TIMESTAMP})
        )
    return {"show": True}


@https_fn.on_call()
def owner_setup(req: https_fn.CallableRequest) -> dict:
    """Owner checklist: {show}. {complete: true} marks the workspace set up for
    good, once the server confirms all three items. Never comes back after."""
    uid, _, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    if not tenant_id:
        raise invalid("tenantId is required.")
    client = db()
    enforce_rate_limit(client, uid, "owner_setup", *RATE_OWNER_SETUP)
    require_active_member(client, tenant_id, uid)
    ref = client.collection("tenants").document(tenant_id)
    tenant = ref.get().to_dict() or {}
    if not owner_setup_due(uid, tenant_owner_uid(client, tenant_id), tenant):
        return {"show": False}
    if payload.get("complete") is True and workspace_setup_done(client, tenant_id):
        ref.update({"setupCompleteAt": firestore.SERVER_TIMESTAMP})
        return {"show": False}
    return {"show": True}


@https_fn.on_call(secrets=RESEND_SECRETS)
def resend_invite(req: https_fn.CallableRequest) -> dict:
    """Send the invite email again. Does not add a member or a second invite."""
    uid, _, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    email = email_key(str(payload.get("email") or ""))
    if not tenant_id or not email or "@" not in email:
        raise invalid("tenantId and email are required.")
    client = db()
    require_active_admin(client, tenant_id, uid)
    enforce_rate_limit(client, uid, "resend_invite", *RATE_INVITE_MEMBER)
    tenant = client.collection("tenants").document(tenant_id).get().to_dict() or {}
    invite_ref = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("invites")
        .document(invite_doc_id(email))
    )
    snap = invite_ref.get()
    prior = snap.to_dict() or {} if getattr(snap, "exists", False) else {}
    if not getattr(snap, "exists", False) or prior.get("status") not in (None, "pending"):
        raise invalid(INVITE_NOT_PENDING_MESSAGE)
    workspace_name = str(tenant.get("name") or "Workspace")
    slug = ensure_tenant_slug(client, tenant_id, workspace_name)
    invite_url = invite_sign_in_url(slug)
    role = prior.get("role") if prior.get("role") in ("admin", "worker") else "worker"
    assigned = list(prior.get("assignedProjectIds") or [])
    expected = prior.get("expectedMinutes") if isinstance(prior.get("expectedMinutes"), dict) else {}
    _, index_data = read_email_index(client, email)
    prior_pending = next(
        (
            row
            for row in list(index_data.get("pending") or [])
            if isinstance(row, dict) and row.get("tenantId") == tenant_id
        ),
        {},
    )
    prior_rates = {
        field: val
        for field in RATE_FIELDS.values()
        for val in (prior.get(field, prior_pending.get(field)),)
        if isinstance(val, int) and not isinstance(val, bool)
    }
    now = firestore.SERVER_TIMESTAMP
    refreshed = {
        "email": email,
        "role": role,
        "assignedProjectIds": assigned,
        "expectedMinutes": expected,
        "invitedBy": prior.get("invitedBy") or uid,
        "status": "pending",
        "workspaceSlug": slug,
        "inviteUrl": invite_url,
        "updatedAt": now,
        **prior_rates,
    }
    # Resend restarts the 30 days, expired or not.
    created_at = datetime.now(timezone.utc)
    refreshed["createdAt"] = created_at
    invite_ref.set(refreshed, merge=True)
    # Transactional merge so a concurrent invite for another tenant stays.
    # A known uid on the index is left alone.
    upsert_email_index_pending(
        client,
        email,
        tenant_id,
        {
            "tenantId": tenant_id,
            "role": role,
            "assignedProjectIds": assigned,
            "expectedMinutes": expected,
            "invitedBy": refreshed["invitedBy"],
            "workspaceSlug": slug,
            "inviteUrl": invite_url,
            "createdAt": created_at,
            **prior_rates,
        },
        now,
    )
    try:
        email_sent = send_invite_email(
            to_email=email,
            workspace_name=workspace_name,
            invite_url=invite_url,
        )
    except Exception:
        LOGGER.warning("invite email failed after the invite was refreshed")
        email_sent = False
    return invite_ack(
        workspace_slug=slug, invite_url=invite_url, email_sent=email_sent
    )


@https_fn.on_call()
def set_member_role(req: https_fn.CallableRequest) -> dict:
    uid, _, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    target_uid = str(payload.get("uid") or "")
    role = payload.get("role")
    if role not in ("admin", "worker") or not tenant_id or not target_uid:
        raise invalid("tenantId, uid, and role are required.")
    client = db()
    require_active_admin(client, tenant_id, uid)
    member_ref = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("members")
        .document(target_uid)
    )
    member = member_ref.get()
    if not member.exists:
        raise not_found("Member not found.")
    if role == "worker":
        admins = (
            client.collection("tenants")
            .document(tenant_id)
            .collection("members")
            .where("role", "==", "admin")
            .where("status", "==", "active")
            .stream()
        )
        admin_ids = [doc.id for doc in admins]
        if is_sole_active_admin(admin_ids, target_uid):
            raise invalid("Cannot demote the last tenant admin.")
    member_ref.update({"role": role, "updatedAt": firestore.SERVER_TIMESTAMP})
    tenant = client.collection("tenants").document(tenant_id).get().to_dict() or {}
    status = (member.to_dict() or {}).get("status") or "active"
    upsert_user_membership(
        client, target_uid, tenant_id, tenant.get("name") or "Workspace", role, status
    )
    if role == "admin":
        client.collection("tenants").document(tenant_id).update(
            {"primaryAdminUids": firestore.ArrayUnion([target_uid])}
        )
    else:
        client.collection("tenants").document(tenant_id).update(
            {"primaryAdminUids": firestore.ArrayRemove([target_uid])}
        )
    sync_storage_claims_for_user(client, target_uid)
    return {"ok": True}


@https_fn.on_call()
def set_member_status(req: https_fn.CallableRequest) -> dict:
    uid, _, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    target_uid = str(payload.get("uid") or "")
    status = payload.get("status")
    if status not in ("active", "deactivated") or not tenant_id or not target_uid:
        raise invalid("tenantId, uid, and status are required.")
    if target_uid == uid and status == "deactivated":
        raise invalid("You cannot deactivate yourself.")
    client = db()
    require_active_admin(client, tenant_id, uid)
    member_ref = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("members")
        .document(target_uid)
    )
    member = member_ref.get()
    if not member.exists:
        raise not_found("Member not found.")
    mdata = member.to_dict() or {}
    if mdata.get("role") == "admin" and status == "deactivated":
        admins = list(
            client.collection("tenants")
            .document(tenant_id)
            .collection("members")
            .where("role", "==", "admin")
            .where("status", "==", "active")
            .stream()
        )
        if len(admins) <= 1:
            raise invalid("Cannot deactivate the last tenant admin.")
    member_ref.update({"status": status, "updatedAt": firestore.SERVER_TIMESTAMP})
    tenant = client.collection("tenants").document(tenant_id).get().to_dict() or {}
    upsert_user_membership(
        client,
        target_uid,
        tenant_id,
        tenant.get("name") or "Workspace",
        mdata.get("role") or "worker",
        status,
    )
    listed_role = (
        "admin"
        if status == "active" and mdata.get("role") == "admin"
        else "worker"
    )
    sync_primary_admin_uid(client, tenant_id, target_uid, listed_role)
    sync_storage_claims_for_user(client, target_uid)
    return {"ok": True}


@https_fn.on_call()
def set_assignments(req: https_fn.CallableRequest) -> dict:
    uid, _, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    target_uid = str(payload.get("uid") or "")
    assigned = list(payload.get("assignedProjectIds") or [])
    if not tenant_id or not target_uid:
        raise invalid("tenantId and uid are required.")
    if len(assigned) > 50 or any(not isinstance(p, str) or len(p) > 128 for p in assigned):
        raise invalid("assignedProjectIds is invalid.")
    client = db()
    require_active_admin(client, tenant_id, uid)
    member_ref = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("members")
        .document(target_uid)
    )
    if not member_ref.get().exists:
        raise not_found("Member not found.")
    member_ref.update(
        {"assignedProjectIds": assigned, "updatedAt": firestore.SERVER_TIMESTAMP}
    )
    return {"ok": True}


@https_fn.on_call()
def set_expected_hours(req: https_fn.CallableRequest) -> dict:
    uid, _, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    target_uid = str(payload.get("uid") or "")
    minutes = payload.get("expectedMinutes") or {}
    if not tenant_id or not target_uid or not isinstance(minutes, dict):
        raise invalid("tenantId, uid, and expectedMinutes are required.")
    client = db()
    require_active_admin(client, tenant_id, uid)
    expected = validate_expected(minutes)
    member_ref = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("members")
        .document(target_uid)
    )
    if not member_ref.get().exists:
        raise not_found("Member not found.")
    member_ref.update(
        {"expectedMinutes": expected, "updatedAt": firestore.SERVER_TIMESTAMP}
    )
    return {"ok": True}


@https_fn.on_call()
def unlock_day(req: https_fn.CallableRequest) -> dict:
    uid, actor_email, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    worker_uid = str(payload.get("workerUid") or "")
    work_date = parse_work_date(str(payload.get("workDate") or ""))
    if not tenant_id or not worker_uid:
        raise invalid("tenantId and workerUid are required.")
    client = db()
    require_active_admin(client, tenant_id, uid)
    enforce_rate_limit(client, uid, "unlock_day", *RATE_UNLOCK_DAY)
    worker = member_snap(client, tenant_id, worker_uid)
    worker_data = worker.to_dict() or {} if worker.exists else {}
    if not worker.exists or worker_data.get("status") != "active":
        raise not_found("Worker not found.")
    worker_email = str(worker_data.get("email") or "").strip()
    new_until = datetime.now(timezone.utc) + UNLOCK_WINDOW
    unlock_id = f"{worker_uid}_{work_date.isoformat()}"
    tenant_ref = client.collection("tenants").document(tenant_id)
    previous = None
    entries = (
        tenant_ref.collection("entries")
        .where("uid", "==", worker_uid)
        .where("workDate", "==", work_date.isoformat())
        .stream()
    )
    batch = client.batch()
    count = 0
    for doc in entries:
        data = doc.to_dict() or {}
        if entry_is_deleted(data):
            continue
        prev = data.get("editableUntil")
        if previous is None:
            previous = prev
        batch.update(doc.reference, {"editableUntil": new_until})
        count += 1
        if count >= 400:
            batch.commit()
            batch = client.batch()
            count = 0
    batch.set(
        tenant_ref.collection("dayUnlocks").document(unlock_id),
        {
            "uid": worker_uid,
            "workDate": work_date.isoformat(),
            "unlockedUntil": new_until,
            "unlockedBy": uid,
            "createdAt": firestore.SERVER_TIMESTAMP,
        },
    )
    batch.set(
        tenant_ref.collection("unlockAudit").document(),
        {
            "workerUid": worker_uid,
            "workerEmail": worker_email,
            "workDate": work_date.isoformat(),
            "unlockedBy": uid,
            "unlockedByEmail": actor_email,
            "previousEditableUntil": previous,
            "newEditableUntil": new_until,
            "createdAt": firestore.SERVER_TIMESTAMP,
        },
    )
    batch.commit()
    return {"unlockedUntil": new_until.isoformat()}


@https_fn.on_call()
def export_entries_csv(req: https_fn.CallableRequest) -> dict:
    uid, email, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    start = parse_work_date(str(payload.get("startDate") or ""))
    end = parse_work_date(str(payload.get("endDate") or ""))
    if end < start:
        raise invalid("endDate must be on or after startDate.")
    if (end - start).days > 366:
        raise invalid("Date range must be 366 days or less.")
    filters = export_filters(payload)
    client = db()
    if not is_platform_admin(client, uid, email):
        require_active_admin(client, tenant_id, uid)
    elif tenant_id:
        tenant = client.collection("tenants").document(tenant_id).get()
        if not tenant.exists:
            raise not_found("Workspace not found.")
    else:
        raise invalid("tenantId is required.")
    enforce_rate_limit(client, uid, "export_entries_csv", *RATE_EXPORT_CSV)
    write_platform_audit(client, uid, AUDIT_CSV_EXPORT, tenant_id)
    docs = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("entries")
        .where("workDate", ">=", start.isoformat())
        .where("workDate", "<=", end.isoformat())
        .stream()
    )
    members = {
        m.id: (m.to_dict() or {})
        for m in client.collection("tenants")
        .document(tenant_id)
        .collection("members")
        .stream()
    }
    tenant_ref = client.collection("tenants").document(tenant_id)
    rates = {
        r.id: rate_history(r.to_dict() or {})
        for r in tenant_ref.collection("memberRates").stream()
    }
    billable = {
        p.id for p in tenant_ref.collection("projects").stream()
        if (p.to_dict() or {}).get("billable") is True
    }
    tenant_snap = tenant_ref.get()
    currency = currency_or_none(
        (tenant_snap.to_dict() or {}).get("currency")
        if getattr(tenant_snap, "exists", False)
        else None
    )
    lines = [
        "worker,date,project,category,description,hours,billable,"
        f"{money_header('billing_amount', currency)},"
        f"{money_header('pay_amount', currency)}"
    ]
    for doc in docs:
        d = doc.to_dict() or {}
        if entry_is_deleted(d) or not entry_matches_filters(d, filters):
            continue
        hours = (d.get("durationMinutes") or 0) / 60
        worker = str(d.get("uid") or "")
        member = members.get(worker) or {}
        worker_label = member.get("email") or worker
        lines.append(
            ",".join(
                [
                    _csv(worker_label),
                    _csv(d.get("workDate")),
                    _csv(d.get("projectName") or d.get("projectId")),
                    _csv(d.get("categoryName") or d.get("categoryId")),
                    _csv(d.get("description")),
                    f"{hours:.2f}",
                    *_entry_money(
                        d,
                        rate_on(rates.get(worker) or [], str(d.get("workDate") or "")),
                        billable,
                    ),
                ]
            )
        )
    return {"csv": "\n".join(lines) + "\n"}


def _entry_money(d: dict, rate: dict, billable: set) -> list:
    """billable flag, billing amount (billable projects only), pay amount.
    rate is the entry in force on the work date; {} leaves both blank."""
    minutes = d.get("durationMinutes") or 0
    is_billable = str(d.get("projectId") or "") in billable
    bill = amount_cents(minutes, rate.get("billingRateCents"))
    if bill is not None and not is_billable:
        bill = 0
    return [
        "yes" if is_billable else "no",
        money(bill),
        money(amount_cents(minutes, rate.get("payRateCents"))),
    ]


@https_fn.on_call()
def set_member_rates(req: https_fn.CallableRequest) -> dict:
    """Admin adds or replaces a person's rate entry from a date, or removes it.

    Payload: tenantId, uid, from (YYYY-MM-DD; today UTC if absent), and
    billingRate / payRate (null leaves it unset), or delete: true.
    """
    uid, _, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    target = str(payload.get("uid") or "")
    if not tenant_id or not target:
        raise invalid("tenantId and uid are required.")
    today = datetime.now(timezone.utc).date()
    from_ymd = parse_rate_from(payload.get("from") or today.isoformat(), today)
    delete = payload.get("delete") is True
    rates = {} if delete else rates_from_payload(payload)
    if not delete and not rates:
        raise invalid("billingRate or payRate is required.")
    client = db()
    require_active_admin(client, tenant_id, uid)
    enforce_rate_limit(client, uid, "set_member_rates", *RATE_MEMBER_RATES)
    member = (
        client.collection("tenants").document(tenant_id)
        .collection("members").document(target).get()
    )
    if not member.exists:
        raise not_found("Member not found.")
    write_member_rates(
        client, tenant_id, target, rates, firestore.SERVER_TIMESTAMP,
        from_ymd=from_ymd, delete=delete,
    )
    return {"ok": True}


# Spaces, controls, and format/invisible chars that can hide a leading =+-@.
_CSV_LEAD_STRIP = (
    " \t\r\n\ufeff\x0b\x0c\x00"
    "\u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a"
    "\u200b\u200c\u200d\u200e\u200f\u2028\u2029\u202a\u202b\u202c\u202d\u202e\u2060"
    # Ideographic / narrow / math spaces (CJK IMEs and copy-paste).
    "\u202f\u205f\u3000"
    # Soft hyphen can hide a formula lead when the cell is displayed.
    "\u00ad"
    # Invisible math / bidi isolates that can hide a formula lead.
    "\u2061\u2062\u2063\u2064\u2066\u2067\u2068\u2069"
    # Arabic letter mark; Hangul / reserved fillers sometimes used to mask leads.
    "\u061c\u115f\u1160\u3164\uffa0\u034f\u17b4\u17b5\u180e"
    # Arabic number sign and other Cf marks that can prefix a formula lead.
    "\u0600\u0601\u0602\u0603\u0604\u0605\u06dd"
)
# ASCII formula / DDE leads (incl. backslash), plus fullwidth / Unicode lookalikes.
_CSV_FORMULA_LEADS = frozenset(
    "=+-@|`\\"
    "\uff1d\uff0b\uff0d\uff20\uff5c\uff3c\uff40"
    "\u2212\u2012\u2013\u2014\u2015\ufe58\ufe63"
    # Word/paste hyphens (do not NFKC to ASCII '-').
    "\u2010\u2011"
    # Script / bullet hyphens that sheets may treat like a leading minus.
    "\u2043\u058a\u1400\u1806"
    # Small / superscript equals (lookalikes that still open a formula in some sheets).
    "\ufe66\u207c"
    # Colon-equals and reversed-prime (grave) lookalikes.
    "\u2254\u2035"
    # Plus / minus lookalikes (small, super/subscript, heavy, modifier, em dashes).
    "\ufe62\u207a\u208a\u208b\u2795\u2796\u02d6\u02d7\u2213\u2e3a\u2e3b"
    # Plus-minus, commercial minus, set minus (solidus-like DDE neighbour).
    "\u00b1\u2052\u2216"
    # Reverse solidus / pipe lookalikes that do not NFKC to ASCII \\ or |.
    "\u29f5\u29f9\u2016\u01c0\u01c1\u2225\u00a6"
    # More vertical-bar neighbours (math divides, box drawings, ornament).
    "\u2223\u23d0\u2502\u2503\u2758\u237f"
    # Hyphen / dash / grave lookalikes that do not NFKC to ASCII leads.
    "\u2e17\u2e40\u05be\u301c\u3030\u02cb\u02ce\u2032"
)

_CSV_RAW_PREFIX_LEADS = _CSV_FORMULA_LEADS | {
    "\t",
    "\r",
    "\ufeff",
    "\x0b",
    "\x0c",
    "\x00",
}


def _lstrip_csv_noise(text: str) -> str:
    """Drop spaces/controls and leading format/combining/tag chars that mask a lead."""
    i = 0
    length = len(text)
    while i < length:
        ch = text[i]
        if ch in _CSV_LEAD_STRIP:
            i += 1
            continue
        category = unicodedata.category(ch)
        # Cc: ESC and other C0/C1 controls can prefix a formula lead.
        if category in ("Mn", "Me", "Cf", "Cc"):
            i += 1
            continue
        code = ord(ch)
        # Language-tag characters (U+E0000..E007F) used to hide a lead.
        if 0xE0000 <= code <= 0xE007F:
            i += 1
            continue
        break
    return text[i:]


def _is_csv_formula_lead(ch: str) -> bool:
    if not ch:
        return False
    if ch in _CSV_FORMULA_LEADS:
        return True
    # Fullwidth / compatibility forms fold to ASCII =+-@|`\\ under NFKC.
    return any(part in _CSV_FORMULA_LEADS for part in unicodedata.normalize("NFKC", ch))


def _csv(value) -> str:
    text = str(value or "")
    # Spreadsheet formula injection: =+-@|`\\, leading tab/CR/BOM/VT/FF/NUL (OWASP),
    # zero-width / bidi / combining / control / tag masks, and Unicode lookalikes.
    stripped = _lstrip_csv_noise(text)
    lead = stripped[:1]
    if _is_csv_formula_lead(lead) or text[:1] in _CSV_RAW_PREFIX_LEADS:
        text = "'" + text
    if any(ch in text for ch in [",", '"', "\n", "\r"]):
        return '"' + text.replace('"', '""') + '"'
    return text


@https_fn.on_call()
def create_tenant(req: https_fn.CallableRequest) -> dict:
    uid, email, _ = require_auth(req)
    payload = _data(req)
    workspace_name = str(payload.get("name") or "").strip()
    admin_email = email_key(str(payload.get("adminEmail") or ""))
    if len(workspace_name) < 2 or len(workspace_name) > 80 or "@" not in admin_email:
        raise invalid("name and adminEmail are required.")
    client = db()
    if not is_platform_admin(client, uid, email):
        raise denied("Platform superadmin required.")
    enforce_rate_limit(client, uid, "create_tenant", *RATE_CREATE_TENANT)
    tenant_ref = client.collection("tenants").document()
    now = firestore.SERVER_TIMESTAMP
    slug = tenant_slug_for(workspace_name, tenant_ref.id)
    invite_url = invite_sign_in_url(slug)
    created_at = datetime.now(timezone.utc)
    tenant_ref.set(
        {
            "name": workspace_name,
            "slug": slug,
            "status": "active",
            "createdAt": now,
            # Empty createdBy: the legacy owner fallback (createdBy when
            # ownerUid is unset) must not make the platform admin the owner
            # of a workspace they opened for someone else. ownerUid is set
            # when the invited admin joins. Keep the field present (rules
            # compare it on branding updates).
            "createdBy": "",
            "createdByPlatformAdmin": uid,
            "primaryAdminUids": [],
        }
    )
    invite_body = {
        "email": admin_email,
        "role": "admin",
        "assignedProjectIds": [],
        "invitedBy": uid,
        "status": "pending",
        "workspaceSlug": slug,
        "inviteUrl": invite_url,
        "createdAt": created_at,
    }
    tenant_ref.collection("invites").document(invite_doc_id(admin_email)).set(invite_body)
    _, index_data = read_email_index(client, admin_email)
    existing_uid = index_data.get("uid")
    if existing_uid:
        tenant_ref.collection("members").document(existing_uid).set(
            {
                "email": admin_email,
                "displayName": admin_email,
                "role": "admin",
                "status": "active",
                "assignedProjectIds": [],
                "expectedMinutes": DEFAULT_EXPECTED,
                "timezone": "UTC",
                "createdAt": now,
                "updatedAt": now,
            }
        )
        tenant_ref.update({"primaryAdminUids": [existing_uid], "ownerUid": existing_uid})
        upsert_user_membership(
            client,
            existing_uid,
            tenant_ref.id,
            workspace_name,
            "admin",
            "active",
            slug=slug,
        )
        delete_invite_docs(client, tenant_ref.id, admin_email)
        drop_email_index_pending(
            client, admin_email, tenant_ref.id, now, uid=existing_uid
        )
        sync_storage_claims_for_user(client, existing_uid)
        return tenant_create_ack(tenant_ref.id)
    upsert_email_index_pending(
        client,
        admin_email,
        tenant_ref.id,
        {
            "tenantId": tenant_ref.id,
            "role": "admin",
            "assignedProjectIds": [],
            "workspaceSlug": slug,
            "inviteUrl": invite_url,
            "createdAt": created_at,
        },
        now,
    )
    return tenant_create_ack(tenant_ref.id)


@https_fn.on_call()
def set_tenant_status(req: https_fn.CallableRequest) -> dict:
    uid, email, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    status = payload.get("status")
    if status not in ("active", "suspended") or not tenant_id:
        raise invalid("tenantId and status (active|suspended) are required.")
    client = db()
    if not is_platform_admin(client, uid, email):
        raise denied("Platform superadmin required.")
    ref = client.collection("tenants").document(tenant_id)
    if not ref.get().exists:
        raise not_found("Workspace not found.")
    ref.update({"status": status, "updatedAt": firestore.SERVER_TIMESTAMP})
    try:
        member_ids = [
            doc.id
            for doc in client.collection("tenants")
            .document(tenant_id)
            .collection("members")
            .where("status", "==", "active")
            .stream()
        ]
    except Exception:  # noqa: BLE001
        LOGGER.warning("active members unread for %s", tenant_id)
        raise https_fn.HttpsError(
            code=https_fn.FunctionsErrorCode.INTERNAL,
            message="Storage access was not updated.",
        ) from None
    missed = False
    for member_uid in member_ids:
        if sync_storage_claims_for_user(client, member_uid) is None:
            missed = True
    if missed:
        LOGGER.warning("storage claims were not updated for %s", tenant_id)
        raise https_fn.HttpsError(
            code=https_fn.FunctionsErrorCode.INTERNAL,
            message="Storage access was not updated.",
        )
    return {"ok": True}


@https_fn.on_call()
def promote_tenant_admin(req: https_fn.CallableRequest) -> dict:
    uid, email, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "")
    target_uid = str(payload.get("uid") or "")
    make_admin = bool(payload.get("admin", True))
    if not tenant_id or not target_uid:
        raise invalid("tenantId and uid are required.")
    client = db()
    if not is_platform_admin(client, uid, email):
        raise denied("Platform superadmin required.")
    role = "admin" if make_admin else "worker"
    member_ref = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("members")
        .document(target_uid)
    )
    member = member_ref.get()
    if not member.exists:
        raise not_found("Member not found.")
    if not make_admin:
        refuse_if_last_admin(client, tenant_id, target_uid)
    member_ref.update({"role": role, "updatedAt": firestore.SERVER_TIMESTAMP})
    tenant_ref = client.collection("tenants").document(tenant_id)
    tenant = tenant_ref.get().to_dict() or {}
    if make_admin:
        tenant_ref.update({"primaryAdminUids": firestore.ArrayUnion([target_uid])})
    else:
        tenant_ref.update({"primaryAdminUids": firestore.ArrayRemove([target_uid])})
    upsert_user_membership(
        client,
        target_uid,
        tenant_id,
        tenant.get("name") or "Workspace",
        role,
        (member.to_dict() or {}).get("status") or "active",
    )
    sync_storage_claims_for_user(client, target_uid)
    return {"ok": True}


@https_fn.on_call()
def list_tenants(req: https_fn.CallableRequest) -> dict:
    uid, email, _ = require_auth(req)
    client = db()
    if not is_platform_admin(client, uid, email):
        raise denied("Platform superadmin required.")
    members_by_tenant, invites_by_tenant = admin_subdocs_by_tenant(client)
    active_by_tenant = active_member_ids_by_tenant(client)
    out = []
    for doc in client.collection("tenants").stream():
        data = doc.to_dict() or {}
        out.append(
            {
                "id": doc.id,
                "name": data.get("name"),
                "status": data.get("status"),
                "adminEmails": tenant_admin_emails(
                    data.get("primaryAdminUids") or [],
                    members_by_tenant.get(doc.id, {}),
                    invites_by_tenant.get(doc.id, []),
                ),
                "activePeople": len(active_by_tenant.get(doc.id, set())),
            }
        )
    return {"tenants": out}


@https_fn.on_call()
def record_support_access(req: https_fn.CallableRequest) -> dict:
    uid, email, _ = require_auth(req)
    tenant_id = str(_data(req).get("tenantId") or "")
    if not tenant_id:
        raise invalid("tenantId is required.")
    client = db()
    if not is_platform_admin(client, uid, email):
        raise denied("Platform superadmin required.")
    tenant = client.collection("tenants").document(tenant_id).get()
    if not tenant.exists:
        raise not_found("Workspace not found.")
    write_platform_audit(client, uid, AUDIT_SUPPORT_READ, tenant_id)
    return {"ok": True}


@https_fn.on_call()
def leave_workspace(req: https_fn.CallableRequest) -> dict:
    uid, _, _ = require_auth(req)
    tenant_id = str(_data(req).get("tenantId") or "")
    if not tenant_id:
        raise invalid("tenantId is required.")
    client = db()
    member = require_active_member(client, tenant_id, uid)
    enforce_rate_limit(client, uid, "leave_workspace", *RATE_LEAVE_WORKSPACE)
    refuse_if_last_admin(client, tenant_id, uid)
    if member.get("role") == "admin":
        sync_primary_admin_uid(client, tenant_id, uid, "worker")
    purge_membership_pii(client, tenant_id, uid, delete_entries=False)
    drop_user_membership(client, uid, tenant_id)
    sync_storage_claims_for_user(client, uid)
    return {"ok": True}


@https_fn.on_call()
def delete_account(req: https_fn.CallableRequest) -> dict:
    uid, email, _ = require_auth(req)
    client = db()
    enforce_rate_limit(client, uid, "delete_account", *RATE_DELETE_ACCOUNT)
    user_snap = client.collection("users").document(uid).get()
    tenant_ids = discover_membership_tenant_ids(client, uid, email)
    for tenant_id in tenant_ids:
        refuse_if_last_admin(client, tenant_id, uid)
    placeholder = deleted_user_email()
    for tenant_id in tenant_ids:
        anonymise_membership_pii(client, tenant_id, uid, email, placeholder)
        delete_invite_docs(client, tenant_id, email)
    hashed, legacy = email_index_refs(client, email)
    hashed.delete()
    if getattr(legacy.get(), "exists", False):
        legacy.delete()
    if user_snap.exists:
        client.collection("users").document(uid).delete()
    client.collection("platformAdmins").document(uid).delete()
    try:
        delete_auth_user(uid)
    except Exception:
        LOGGER.exception("delete_auth_user failed after records were cleared")
        raise https_fn.HttpsError(
            code=https_fn.FunctionsErrorCode.INTERNAL,
            message="Account records were cleared. Sign-in removal did not finish.",
        ) from None
    return {"ok": True}



@https_fn.on_call()
def save_entry(req: https_fn.CallableRequest) -> dict:
    uid, _, _ = require_auth(req)
    payload = _data(req)
    client = db()
    enforce_rate_limit(client, uid, "save_entry", *RATE_SAVE_ENTRY)
    return apply_save_entry(client, uid, payload)


@https_fn.on_call()
def delete_entry(req: https_fn.CallableRequest) -> dict:
    uid, _, _ = require_auth(req)
    payload = _data(req)
    client = db()
    enforce_rate_limit(client, uid, "delete_entry", *RATE_DELETE_ENTRY)
    return apply_delete_entry(client, uid, payload)


@https_fn.on_call()
def refresh_personalization(req: https_fn.CallableRequest) -> dict:
    uid, _, _ = require_auth(req)
    tenant_id = str(_data(req).get("tenantId") or "")
    if not tenant_id:
        raise invalid("tenantId is required.")
    client = db()
    require_active_member(client, tenant_id, uid)
    enforce_rate_limit(
        client, uid, "refresh_personalization", *RATE_REFRESH_PERSONALIZATION
    )
    _recompute_personalization(client, tenant_id, uid)
    return {"ok": True}


def _recompute_personalization(client, tenant_id: str, uid: str) -> None:
    cutoff = (datetime.now(timezone.utc).date() - PERSONALIZATION_LOOKBACK).isoformat()
    docs = (
        client.collection("tenants")
        .document(tenant_id)
        .collection("entries")
        .where("uid", "==", uid)
        .where("workDate", ">=", cutoff)
        .stream()
    )
    entries = []
    for doc in docs:
        d = doc.to_dict() or {}
        if entry_is_deleted(d):
            continue
        d["id"] = doc.id
        entries.append(d)
    used_fallback = datetime.now(timezone.utc)
    entries.sort(key=lambda e: entry_used_at(e, used_fallback))
    project_counts: Counter[str] = Counter()
    category_counts: Counter[str] = Counter()
    last_used: dict[str, datetime] = personalization_last_used(entries)
    global_recent: list = []
    seen_global: set[str] = set()
    last_project = None
    last_category = None
    last_duration = None
    for e in entries:
        pid = e.get("projectId") or ""
        cid = e.get("categoryId") or ""
        desc = (e.get("description") or "").strip()
        mins = int(e.get("durationMinutes") or 0)
        project_counts[pid] += 1
        category_counts[f"{pid}:{cid}"] += 1
        last_project = pid
        last_category = cid
        last_duration = mins
        if desc and desc not in seen_global:
            global_recent.insert(0, {"text": desc})
            seen_global.add(desc)
            global_recent = global_recent[:8]
    recent_by_pair, frequent_by_pair = pair_description_chips(entries)
    payload = {
        "projectCounts": dict(project_counts),
        "categoryCounts": dict(category_counts),
        "lastProjectId": last_project,
        "lastCategoryId": last_category,
        "lastDurationMinutes": last_duration,
        "lastDurationByPair": personalization_last_duration_by_pair(entries),
        "lastUsedAt": {k: v for k, v in last_used.items()},
        "recentByPair": recent_by_pair,
        "frequentByPair": frequent_by_pair,
        "globalRecent": global_recent,
        "updatedAt": firestore.SERVER_TIMESTAMP,
    }
    client.collection("tenants").document(tenant_id).collection(
        "personalization"
    ).document(uid).set(payload)




@https_fn.on_call()
def list_affiliate_favourites(req: https_fn.CallableRequest) -> dict:
    """Workspace admin: ranked favourites for strip + recommend dialog."""
    uid, _, _ = require_auth(req)
    client = db()
    require_workspace_admin(client, uid)
    return list_favourites_for_admin(client, uid)


@https_fn.on_call()
def recommend_favourite(req: https_fn.CallableRequest) -> dict:
    uid, _, _ = require_auth(req)
    payload = _data(req)
    tool_id = str(payload.get("toolId") or "")
    client = db()
    require_workspace_admin(client, uid)
    enforce_rate_limit(client, uid, "recommend_favourite", *RATE_AFFILIATE_RECOMMEND)
    return toggle_recommendation(client, uid, tool_id)


@https_fn.on_call()
def suggest_favourite(req: https_fn.CallableRequest) -> dict:
    uid, _, _ = require_auth(req)
    payload = _data(req)
    client = db()
    require_workspace_admin(client, uid)
    enforce_rate_limit(client, uid, "suggest_favourite", *RATE_AFFILIATE_SUGGEST)
    return enqueue_suggestion(
        client,
        uid,
        raw_name=str(payload.get("name") or ""),
        raw_url=str(payload.get("url") or ""),
        why=str(payload.get("why") or ""),
    )


@https_fn.on_call()
def record_affiliate_click(req: https_fn.CallableRequest) -> dict:
    """Workspace admin clicked a live affiliate link. Counts only; no PII."""
    uid, _, _ = require_auth(req)
    payload = _data(req)
    client = db()
    require_workspace_admin(client, uid)
    enforce_rate_limit(client, uid, "affiliate_click", *RATE_AFFILIATE_CLICK)
    return record_click(client, str(payload.get("toolId") or ""))


@https_fn.on_call()
def affiliate_click_counts(req: https_fn.CallableRequest) -> dict:
    """Platform admin: clicks per affiliate for a UTC date range."""
    uid, email, _ = require_auth(req)
    payload = _data(req)
    client = db()
    if not is_platform_admin(client, uid, email):
        raise denied("Platform superadmin required.")
    return click_counts(
        client, str(payload.get("start") or ""), str(payload.get("end") or "")
    )


@https_fn.on_call()
def list_affiliate_admin(req: https_fn.CallableRequest) -> dict:
    """Platform admin: catalogue + pending suggestion queue."""
    uid, email, _ = require_auth(req)
    client = db()
    if not is_platform_admin(client, uid, email):
        raise denied("Platform superadmin required.")
    return list_admin_catalogue(client)


@https_fn.on_call(memory=options.MemoryOption.MB_512, timeout_sec=60)
def save_affiliate_tool(req: https_fn.CallableRequest) -> dict:
    uid, email, _ = require_auth(req)
    payload = _data(req)
    client = db()
    if not is_platform_admin(client, uid, email):
        raise denied("Platform superadmin required.")
    return save_tool(
        client,
        tool_id=str(payload.get("toolId") or ""),
        name=str(payload.get("name") or ""),
        blurb=str(payload.get("blurb") or ""),
        affiliate_url=str(payload.get("affiliateUrl") or ""),
        archived=bool(payload.get("archived")),
        logo_url=(
            str(payload.get("logoUrl") or "") if "logoUrl" in payload else None
        ),
        logo_importer=import_logo,
    )


@https_fn.on_call()
def moderate_affiliate_suggestion(req: https_fn.CallableRequest) -> dict:
    uid, email, _ = require_auth(req)
    payload = _data(req)
    client = db()
    if not is_platform_admin(client, uid, email):
        raise denied("Platform superadmin required.")
    return moderate_suggestion(
        client,
        suggestion_id=str(payload.get("suggestionId") or ""),
        action=str(payload.get("action") or ""),
        merge_into_tool_id=str(payload.get("mergeIntoToolId") or ""),
        name=str(payload.get("name") or ""),
        blurb=str(payload.get("blurb") or ""),
        affiliate_url=str(payload.get("affiliateUrl") or ""),
    )


@https_fn.on_call(timeout_sec=120)
def test_affiliate_links(req: https_fn.CallableRequest) -> dict:
    uid, email, _ = require_auth(req)
    client = db()
    if not is_platform_admin(client, uid, email):
        raise denied("Platform superadmin required.")
    return run_test_affiliate_links(client)


@https_fn.on_call()
def submit_report_request(req: https_fn.CallableRequest) -> dict:
    """Workspace admin: ask for a report that does not exist yet."""
    uid, _, _ = require_auth(req)
    payload = _data(req)
    tenant_id = str(payload.get("tenantId") or "").strip()
    if not tenant_id:
        raise invalid("tenantId is required.")
    client = db()
    require_active_admin(client, tenant_id, uid)
    enforce_rate_limit(client, uid, "submit_report_request", *RATE_REPORT_REQUEST)
    return create_report_request(
        client,
        tenant_id=tenant_id,
        uid=uid,
        description=str(payload.get("description") or ""),
    )


@https_fn.on_call()
def list_report_requests(req: https_fn.CallableRequest) -> dict:
    """Platform admin: every report request, in triage order."""
    uid, email, _ = require_auth(req)
    client = db()
    if not is_platform_admin(client, uid, email):
        raise denied("Platform superadmin required.")
    return list_report_request_rows(client)


@https_fn.on_call()
def set_report_request_status(req: https_fn.CallableRequest) -> dict:
    uid, email, _ = require_auth(req)
    payload = _data(req)
    client = db()
    if not is_platform_admin(client, uid, email):
        raise denied("Platform superadmin required.")
    return apply_report_request_status(
        client,
        request_id=str(payload.get("requestId") or ""),
        status=str(payload.get("status") or ""),
        actor_uid=uid,
    )




