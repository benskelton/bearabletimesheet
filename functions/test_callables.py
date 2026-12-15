"""Callable-level tests: last-admin, unlock, leave/delete, lock and day cap."""

from __future__ import annotations

import os
import unittest
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import ANY, MagicMock, patch

from firebase_functions import https_fn

import helpers
import main


def _fn(fn):
    while hasattr(fn, "__wrapped__"):
        fn = fn.__wrapped__
    return fn


def _req(uid="u1", email="ada@paper.test", data=None, verified=True):
    token = {"email": email, "name": "Ada"}
    if verified is not None:
        token["email_verified"] = verified
    return SimpleNamespace(
        auth=SimpleNamespace(uid=uid, token=token),
        data=data or {},
    )


def _admin_doc(doc_id):
    doc = MagicMock()
    doc.id = doc_id
    return doc


def _member_snap(exists=True, role="admin", status="active", email="bev@paper.test"):
    snap = MagicMock()
    snap.exists = exists
    snap.to_dict.return_value = {
        "role": role,
        "status": status,
        "email": email,
        "timezone": "UTC",
        "assignedProjectIds": ["p1"],
    }
    return snap


class CallablesTest(unittest.TestCase):
    def _tenant_client(self, *, members_col, extra_cols=None):
        cols = {"members": members_col}
        cols.update(extra_cols or {})
        tenant_ref = MagicMock()
        tenant_ref.collection.side_effect = lambda name: cols[name]
        tenant_snap = MagicMock()
        tenant_snap.exists = True
        tenant_snap.to_dict.return_value = {"name": "Paper", "status": "active"}
        tenant_ref.get.return_value = tenant_snap
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant_ref
        return client, tenant_ref

    @patch("main.require_active_admin")
    @patch("main.db")
    def test_set_member_role_refuses_demoting_the_last_admin(self, db, require_admin):
        require_admin.return_value = {}
        target = _member_snap(role="admin")
        members = MagicMock()
        members.document.return_value.get.return_value = target
        members.where.return_value.where.return_value.stream.return_value = [
            _admin_doc("u2")
        ]
        client, _ = self._tenant_client(members_col=members)
        db.return_value = client
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.set_member_role)(
                _req(data={"tenantId": "t1", "uid": "u2", "role": "worker"})
            )
        self.assertEqual(
            raised.exception.message, "Cannot demote the last tenant admin."
        )
        members.document.return_value.update.assert_not_called()

    def _tenant_status_client(self):
        snap = MagicMock()
        snap.exists = True
        ref = MagicMock()
        ref.get.return_value = snap
        members = []
        for uid in ("u1", "u2"):
            doc = MagicMock()
            doc.id = uid
            members.append(doc)
        ref.collection.return_value.where.return_value.stream.return_value = members
        client = MagicMock()
        client.collection.return_value.document.return_value = ref
        return client, ref

    @patch("main.sync_storage_claims_for_user", return_value={"ok": True})
    @patch("main.is_platform_admin", return_value=True)
    @patch("main.db")
    def test_set_tenant_status_remints_storage_claims(self, db, _plat, sync_claims):
        client, ref = self._tenant_status_client()
        db.return_value = client
        _fn(main.set_tenant_status)(
            _req(data={"tenantId": "t1", "status": "suspended"})
        )
        body = ref.update.call_args[0][0]
        self.assertEqual(body["status"], "suspended")
        self.assertIn("updatedAt", body)
        self.assertEqual(sync_claims.call_count, 2)
        sync_claims.assert_any_call(client, "u1")
        sync_claims.assert_any_call(client, "u2")
        ref.collection.assert_called_with("members")

    @patch("main.sync_storage_claims_for_user", return_value=None)
    @patch("main.is_platform_admin", return_value=True)
    @patch("main.db")
    def test_set_tenant_status_fails_when_claims_are_not_written(
        self, db, _plat, _sync
    ):
        client, ref = self._tenant_status_client()
        db.return_value = client
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.set_tenant_status)(
                _req(data={"tenantId": "t1", "status": "suspended"})
            )
        self.assertEqual(
            raised.exception.code, https_fn.FunctionsErrorCode.INTERNAL
        )
        self.assertEqual(raised.exception.message, "Storage access was not updated.")
        self.assertEqual(ref.update.call_args[0][0]["status"], "suspended")

    @patch("main.upsert_user_membership")
    @patch("main.require_active_admin")
    @patch("main.db")
    def test_set_member_role_demotes_when_another_admin_remains(
        self, db, require_admin, _upsert
    ):
        require_admin.return_value = {}
        target = _member_snap(role="admin")
        members = MagicMock()
        members.document.return_value.get.return_value = target
        members.where.return_value.where.return_value.stream.return_value = [
            _admin_doc("u1"),
            _admin_doc("u2"),
        ]
        client, tenant_ref = self._tenant_client(members_col=members)
        db.return_value = client
        out = _fn(main.set_member_role)(
            _req(data={"tenantId": "t1", "uid": "u2", "role": "worker"})
        )
        self.assertEqual(out, {"ok": True})
        members.document.return_value.update.assert_called()
        tenant_ref.update.assert_called()

    @patch("main.require_active_admin")
    @patch("main.db")
    def test_set_member_status_refuses_deactivating_the_last_admin(
        self, db, require_admin
    ):
        require_admin.return_value = {}
        target = _member_snap(role="admin")
        members = MagicMock()
        members.document.return_value.get.return_value = target
        members.where.return_value.where.return_value.stream.return_value = [
            _admin_doc("u2")
        ]
        client, _ = self._tenant_client(members_col=members)
        db.return_value = client
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.set_member_status)(
                _req(
                    data={
                        "tenantId": "t1",
                        "uid": "u2",
                        "status": "deactivated",
                    }
                )
            )
        self.assertEqual(
            raised.exception.message, "Cannot deactivate the last tenant admin."
        )
        members.document.return_value.update.assert_not_called()

    @patch("main.require_active_admin")
    @patch("main.db")
    def test_set_member_status_refuses_self_deactivation(self, db, require_admin):
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.set_member_status)(
                _req(data={"tenantId": "t1", "uid": "u1", "status": "deactivated"})
            )
        self.assertIn("cannot deactivate yourself", raised.exception.message.lower())
        db.assert_not_called()

    @patch("main.upsert_user_membership")
    @patch("main.sync_primary_admin_uid")
    @patch("main.require_active_admin")
    @patch("main.db")
    def test_set_member_status_deactivates_when_another_admin_remains(
        self, db, require_admin, _sync, _upsert
    ):
        require_admin.return_value = {}
        target = _member_snap(role="admin")
        members = MagicMock()
        members.document.return_value.get.return_value = target
        members.where.return_value.where.return_value.stream.return_value = [
            _admin_doc("u1"),
            _admin_doc("u2"),
        ]
        client, _ = self._tenant_client(members_col=members)
        db.return_value = client
        out = _fn(main.set_member_status)(
            _req(data={"tenantId": "t1", "uid": "u2", "status": "deactivated"})
        )
        self.assertEqual(out, {"ok": True})
        members.document.return_value.update.assert_called()


    @patch("main.require_active_admin")
    @patch("main.member_snap")
    @patch("main.db")
    def test_unlock_day_writes_day_unlock_and_twenty_four_hour_window(
        self, db, member_snap, require_admin
    ):
        require_admin.return_value = {}
        member_snap.return_value = _member_snap(role="worker")
        entry = MagicMock()
        entry.to_dict.return_value = {"editableUntil": "old"}
        entries = MagicMock()
        entries.where.return_value.where.return_value.stream.return_value = [entry]
        unlocks = MagicMock()
        audit = MagicMock()
        client, tenant_ref = self._tenant_client(
            members_col=MagicMock(),
            extra_cols={
                "entries": entries,
                "dayUnlocks": unlocks,
                "unlockAudit": audit,
            },
        )
        batch = MagicMock()
        client.batch.return_value = batch
        db.return_value = client
        frozen = datetime(2026, 9, 7, 10, tzinfo=timezone.utc)
        with patch("main.datetime") as dt:
            dt.now.return_value = frozen
            out = _fn(main.unlock_day)(
                _req(
                    data={
                        "tenantId": "t1",
                        "workerUid": "u2",
                        "workDate": "2026-08-30",
                    }
                )
            )
        until = frozen + helpers.UNLOCK_WINDOW
        self.assertEqual(out["unlockedUntil"], until.isoformat())
        self.assertEqual(helpers.UNLOCK_WINDOW, timedelta(hours=24))
        batch.update.assert_called_once_with(
            entry.reference, {"editableUntil": until}
        )
        unlock_bodies = [
            call.args[1]
            for call in batch.set.call_args_list
            if call.args and "uid" in call.args[1]
        ]
        self.assertEqual(len(unlock_bodies), 1)
        self.assertEqual(unlock_bodies[0]["uid"], "u2")
        self.assertEqual(unlock_bodies[0]["workDate"], "2026-08-30")
        self.assertEqual(unlock_bodies[0]["unlockedUntil"], until)
        batch.commit.assert_called()

    @patch("main.require_active_admin")
    @patch("main.member_snap")
    @patch("main.db")
    def test_unlock_day_skips_soft_deleted_entries(
        self, db, member_snap, require_admin
    ):
        require_admin.return_value = {}
        member_snap.return_value = _member_snap(role="worker")
        live = MagicMock()
        live.to_dict.return_value = {"editableUntil": "old"}
        gone = MagicMock()
        gone.to_dict.return_value = {
            "editableUntil": "gone",
            "deletedAt": datetime.now(timezone.utc),
        }
        entries = MagicMock()
        entries.where.return_value.where.return_value.stream.return_value = [
            gone,
            live,
        ]
        client, _ = self._tenant_client(
            members_col=MagicMock(),
            extra_cols={
                "entries": entries,
                "dayUnlocks": MagicMock(),
                "unlockAudit": MagicMock(),
            },
        )
        batch = MagicMock()
        client.batch.return_value = batch
        db.return_value = client
        _fn(main.unlock_day)(
            _req(
                data={
                    "tenantId": "t1",
                    "workerUid": "u2",
                    "workDate": "2026-08-30",
                }
            )
        )
        batch.update.assert_called_once_with(
            live.reference, {"editableUntil": ANY}
        )
        audit_bodies = [
            call.args[1]
            for call in batch.set.call_args_list
            if call.args and "previousEditableUntil" in call.args[1]
        ]
        self.assertEqual(audit_bodies[0]["previousEditableUntil"], "old")

    @patch("main.require_active_admin")
    @patch("main.member_snap")
    @patch("main.enforce_rate_limit")
    @patch("main.db")
    def test_unlock_day_refuses_a_deactivated_worker(
        self, db, _rate, member_snap, require_admin
    ):
        require_admin.return_value = {}
        member_snap.return_value = _member_snap(role="worker", status="deactivated")
        db.return_value = MagicMock()
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.unlock_day)(
                _req(
                    data={
                        "tenantId": "t1",
                        "workerUid": "u2",
                        "workDate": "2026-08-30",
                    }
                )
            )
        self.assertEqual(raised.exception.message, "Worker not found.")

    @patch("main.send_invite_email", return_value=True)
    @patch("main.upsert_email_index_pending")
    @patch("main.read_email_index")
    @patch("main.ensure_tenant_slug", return_value="paper")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.db")
    def test_resend_invite_preserves_billing_and_pay_rates(
        self, db, _admin, _rate, _slug, read_index, write_index, _send
    ):
        invite_snap = MagicMock()
        invite_snap.exists = True
        invite_snap.to_dict.return_value = {
            "email": "new@paper.test",
            "role": "worker",
            "assignedProjectIds": ["p1"],
            "expectedMinutes": {"mon": 480},
            "invitedBy": "u1",
            "status": "pending",
            "billingRateCents": 12500,
            "payRateCents": 6500,
        }
        invite_ref = MagicMock()
        invite_ref.get.return_value = invite_snap
        invites_col = MagicMock()
        invites_col.document.return_value = invite_ref
        client, _ = self._tenant_client(
            members_col=MagicMock(),
            extra_cols={"invites": invites_col},
        )
        db.return_value = client
        read_index.return_value = (None, {"pending": []})

        _fn(main.resend_invite)(
            _req(data={"tenantId": "t1", "email": "new@paper.test"})
        )

        refreshed_doc = invite_ref.set.call_args.args[0]
        self.assertEqual(refreshed_doc["billingRateCents"], 12500)
        self.assertEqual(refreshed_doc["payRateCents"], 6500)
        row = write_index.call_args.args[3]
        self.assertEqual(row["billingRateCents"], 12500)
        self.assertEqual(row["payRateCents"], 6500)

    @patch("helpers.sync_storage_auth_claims")
    def test_sync_storage_claims_for_user_reads_user_doc(self, sync_claims):
        user_snap = MagicMock()
        user_snap.exists = True
        user_snap.to_dict.return_value = {
            "email": "Ada@Paper.test",
            "lastTenantId": "t2",
            "memberships": [
                {"tenantId": "t1", "role": "admin", "status": "active"}
            ],
        }
        tenant_snap = MagicMock()
        tenant_snap.exists = True
        tenant_snap.to_dict.return_value = {"status": "active"}

        def collection(name):
            col = MagicMock()
            snap = user_snap if name == "users" else tenant_snap
            col.document.return_value.get.return_value = snap
            return col

        client = MagicMock()
        client.collection.side_effect = collection
        helpers.sync_storage_claims_for_user(client, "u1")
        sync_claims.assert_called_once_with(
            "u1",
            "ada@paper.test",
            [{"tenantId": "t1", "role": "admin", "status": "active"}],
            "t2",
        )
        sync_claims.reset_mock()
        helpers.sync_storage_claims_for_user(client, "u1", preferred_tenant_id="t1")
        sync_claims.assert_called_once_with(
            "u1",
            "ada@paper.test",
            [{"tenantId": "t1", "role": "admin", "status": "active"}],
            "t1",
        )

    @patch("main.sync_storage_claims_for_user")
    @patch("main.require_active_member")
    @patch("main.enforce_rate_limit")
    @patch("main.db")
    def test_sync_storage_claims_pins_selected_tenant(
        self, db, _rate, require_member, sync
    ):
        db.return_value = MagicMock()
        out = _fn(main.sync_storage_claims)(_req(data={"tenantId": "t2"}))
        self.assertEqual(out, {"ok": True})
        require_member.assert_called_once_with(db.return_value, "t2", "u1")
        sync.assert_called_once_with(
            db.return_value, "u1", preferred_tenant_id="t2"
        )

    @patch("main.sync_storage_claims_for_user")
    @patch("main.require_active_member")
    @patch("main.enforce_rate_limit")
    @patch("main.db")
    def test_sync_storage_claims_without_tenant_still_remints(
        self, db, _rate, require_member, sync
    ):
        db.return_value = MagicMock()
        out = _fn(main.sync_storage_claims)(_req())
        self.assertEqual(out, {"ok": True})
        require_member.assert_not_called()
        sync.assert_called_once_with(
            db.return_value, "u1", preferred_tenant_id=""
        )

    @patch("main.drop_user_membership")
    @patch("main.purge_membership_pii")
    @patch("main.refuse_if_last_admin")
    @patch("main.require_active_member")
    @patch("main.db")
    def test_leave_workspace_refuses_the_last_admin(
        self, db, require_member, refuse, purge, drop
    ):
        require_member.return_value = {"role": "admin", "status": "active"}
        refuse.side_effect = helpers.invalid(helpers.LAST_ADMIN_MESSAGE)
        db.return_value = MagicMock()
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.leave_workspace)(_req(data={"tenantId": "t1"}))
        self.assertEqual(raised.exception.message, helpers.LAST_ADMIN_MESSAGE)
        purge.assert_not_called()
        drop.assert_not_called()

    @patch("main.drop_user_membership")
    @patch("main.purge_membership_pii")
    @patch("main.refuse_if_last_admin")
    @patch("main.require_active_member")
    @patch("main.db")
    def test_leave_workspace_keeps_entries_for_a_worker(
        self, db, require_member, refuse, purge, drop
    ):
        require_member.return_value = {"role": "worker", "status": "active"}
        db.return_value = MagicMock()
        out = _fn(main.leave_workspace)(_req(data={"tenantId": "t1"}))
        self.assertEqual(out, {"ok": True})
        refuse.assert_called_once()
        purge.assert_called_once_with(
            db.return_value, "t1", "u1", delete_entries=False
        )
        drop.assert_called_once_with(db.return_value, "u1", "t1")

    @patch("main.sync_storage_claims_for_user")
    @patch("main.drop_user_membership")
    @patch("main.purge_membership_pii")
    @patch("main.sync_primary_admin_uid")
    @patch("main.refuse_if_last_admin")
    @patch("main.require_active_member")
    @patch("main.db")
    def test_leave_workspace_drops_admin_from_primary_list(
        self, db, require_member, refuse, sync_primary, purge, drop, _claims
    ):
        require_member.return_value = {"role": "admin", "status": "active"}
        db.return_value = MagicMock()
        out = _fn(main.leave_workspace)(_req(data={"tenantId": "t1"}))
        self.assertEqual(out, {"ok": True})
        sync_primary.assert_called_once_with(db.return_value, "t1", "u1", "worker")
        purge.assert_called_once()
        drop.assert_called_once()

    @patch("main.delete_auth_user")
    @patch("main.anonymise_membership_pii")
    @patch("main.discover_membership_tenant_ids", return_value=["t1"])
    @patch("main.refuse_if_last_admin")
    @patch("main.db")
    def test_delete_account_refuses_when_last_admin_of_any_workspace(
        self, db, refuse, _discover, purge, delete_auth
    ):
        refuse.side_effect = helpers.invalid(helpers.LAST_ADMIN_MESSAGE)
        user = MagicMock()
        user.exists = True
        client = MagicMock()
        client.collection.return_value.document.return_value.get.return_value = user
        db.return_value = client
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.delete_account)(_req())
        self.assertEqual(raised.exception.message, helpers.LAST_ADMIN_MESSAGE)
        purge.assert_not_called()
        delete_auth.assert_not_called()

    @patch("main.delete_auth_user")
    @patch("main.delete_invite_docs")
    @patch("main.anonymise_membership_pii")
    @patch("main.discover_membership_tenant_ids", return_value=["t1", "t2"])
    @patch("main.refuse_if_last_admin")
    @patch("main.email_index_refs")
    @patch("main.db")
    def test_delete_account_purges_every_workspace_then_auth(
        self, db, index_refs, refuse, _discover, purge, delete_invites, delete_auth
    ):
        hashed = MagicMock()
        legacy = MagicMock()
        legacy.get.return_value.exists = False
        index_refs.return_value = (hashed, legacy)
        user = MagicMock()
        user.exists = True
        client = MagicMock()
        client.collection.return_value.document.return_value.get.return_value = user
        db.return_value = client
        out = _fn(main.delete_account)(_req())
        self.assertEqual(out, {"ok": True})
        self.assertEqual(refuse.call_count, 2)
        self.assertEqual(purge.call_count, 2)
        placeholders = {c.args[4] for c in purge.call_args_list}
        self.assertEqual(len(placeholders), 1)
        self.assertRegex(placeholders.pop(), r"^deleted_user_[0-9a-f]{32}@deleted\.com$")
        self.assertEqual([c.args[1] for c in purge.call_args_list], ["t1", "t2"])
        delete_auth.assert_called_once_with("u1")
        hashed.delete.assert_called_once()

    @patch("main.delete_auth_user", side_effect=RuntimeError("auth down"))
    @patch("main.delete_invite_docs")
    @patch("main.anonymise_membership_pii")
    @patch("main.discover_membership_tenant_ids", return_value=["t1"])
    @patch("main.refuse_if_last_admin")
    @patch("main.email_index_refs")
    @patch("main.db")
    def test_delete_account_raises_when_auth_delete_fails(
        self, db, index_refs, refuse, _discover, purge, delete_invites, delete_auth
    ):
        hashed = MagicMock()
        legacy = MagicMock()
        legacy.get.return_value.exists = False
        index_refs.return_value = (hashed, legacy)
        user = MagicMock()
        user.exists = True
        client = MagicMock()
        client.collection.return_value.document.return_value.get.return_value = user
        db.return_value = client
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.delete_account)(_req())
        self.assertIn("Sign-in removal did not finish", raised.exception.message)
        purge.assert_called_once()
        delete_auth.assert_called_once_with("u1")



    @patch("main.enforce_rate_limit")
    @patch("main.db")
    def test_create_workspace_sets_owner_and_membership(self, db, _rate):
        client = MagicMock()
        tenant_ref = MagicMock()
        tenant_ref.id = "t-new"
        user_ref = MagicMock()
        user_snap = MagicMock()
        user_snap.exists = False
        user_ref.get.return_value = user_snap
        members = MagicMock()
        tenant_ref.collection.return_value = members

        def collection(name):
            col = MagicMock()
            if name == "tenants":
                col.document.return_value = tenant_ref
            elif name == "users":
                col.document.return_value = user_ref
            return col

        client.collection.side_effect = collection
        db.return_value = client
        with patch("main.upsert_user_membership") as upsert, patch(
            "main.write_email_index"
        ):
            out = _fn(main.create_workspace)(
                _req(data={"name": "Paper", "timezone": "UTC", "currency": "GBP"})
            )
        self.assertEqual(out["tenantId"], "t-new")
        self.assertTrue(out.get("slug"))
        payload = tenant_ref.set.call_args.args[0]
        self.assertEqual(payload["ownerUid"], "u1")
        self.assertEqual(payload["createdBy"], "u1")
        self.assertEqual(payload["slug"], out["slug"])
        self.assertEqual(payload["currency"], "GBP")
        upsert.assert_called()

    @patch("main.enforce_rate_limit")
    @patch("main.db")
    def test_create_workspace_requires_a_currency(self, db, _rate):
        for bad in (None, "", "usd", "US", "USDX", 840):
            data = {"name": "Paper"}
            if bad is not None:
                data["currency"] = bad
            with self.assertRaises(https_fn.HttpsError):
                _fn(main.create_workspace)(_req(data=data))
        db.assert_not_called()

    @patch("main.enforce_rate_limit")
    @patch("main.is_platform_admin", return_value=True)
    @patch("main.db")
    def test_create_tenant_does_not_make_platform_admin_owner(self, db, _pa, _rate):
        """Pending tenant: no ownerUid yet, and createdBy must not name the
        platform admin, or the legacy createdBy fallback makes them owner."""
        client = MagicMock()
        tenant_ref = MagicMock()
        tenant_ref.id = "t-pending"
        tenants = MagicMock()
        tenants.document.return_value = tenant_ref
        client.collection.side_effect = (
            lambda name: tenants if name == "tenants" else MagicMock()
        )
        db.return_value = client
        with patch("main.read_email_index", return_value=(None, {})), patch(
            "main.upsert_email_index_pending"
        ):
            _fn(main.create_tenant)(
                _req(
                    uid="root",
                    email="root@paper.test",
                    data={"name": "Paper", "adminEmail": "bev@paper.test"},
                )
            )
        payload = tenant_ref.set.call_args.args[0]
        self.assertNotIn("ownerUid", payload)
        # No currency: the invited admin picks it, once, on People.
        self.assertNotIn("currency", payload)
        self.assertEqual(payload["createdBy"], "")
        self.assertEqual(payload["createdByPlatformAdmin"], "root")

        snap = MagicMock()
        snap.exists = True
        snap.to_dict.return_value = payload
        owner_client = MagicMock()
        owner_client.collection.return_value.document.return_value.get.return_value = snap
        self.assertEqual(helpers.tenant_owner_uid(owner_client, "t-pending"), "")

    def test_tenant_owner_uid_keeps_legacy_created_by_fallback(self):
        snap = MagicMock()
        snap.exists = True
        snap.to_dict.return_value = {"createdBy": "legacy1"}
        client = MagicMock()
        client.collection.return_value.document.return_value.get.return_value = snap
        self.assertEqual(helpers.tenant_owner_uid(client, "t-old"), "legacy1")

    @patch("main.enforce_rate_limit")
    @patch("main.db")
    def test_create_workspace_allows_second_owned_workspace(self, db, _rate):
        """Ownership cap removed: a second create_workspace is allowed."""
        client = MagicMock()
        tenant_ref = MagicMock()
        tenant_ref.id = "t-two"
        user_ref = MagicMock()
        user_snap = MagicMock()
        user_snap.exists = True
        user_ref.get.return_value = user_snap
        tenant_ref.collection.return_value = MagicMock()

        def collection(name):
            col = MagicMock()
            if name == "tenants":
                col.document.return_value = tenant_ref
            elif name == "users":
                col.document.return_value = user_ref
            return col

        client.collection.side_effect = collection
        db.return_value = client
        with patch("main.upsert_user_membership"), patch("main.write_email_index"):
            out = _fn(main.create_workspace)(
                _req(data={"name": "Two", "currency": "USD"})
            )
        self.assertEqual(out["tenantId"], "t-two")
        self.assertIn("slug", out)


def _entry_client(*, existing=None, unlock=None, entry_ref=None):
    active = MagicMock()
    active.exists = True
    active.to_dict.return_value = {"active": True, "name": "Core"}
    unlock_snap = MagicMock()
    if unlock is None:
        unlock_snap.exists = False
    else:
        unlock_snap.exists = True
        unlock_snap.to_dict.return_value = unlock
    ref = entry_ref or MagicMock()
    if existing is not None:
        ref.get.return_value = existing
    if not getattr(ref, "id", None):
        ref.id = "e9"
    tenant = MagicMock()

    def col(name):
        c = MagicMock()
        if name == "projects":
            c.document.return_value.get.return_value = active
            c.document.return_value.collection.return_value.document.return_value.get.return_value = (
                active
            )
        elif name == "dayUnlocks":
            c.document.return_value.get.return_value = unlock_snap
        elif name == "entries":
            c.document.return_value = ref
        return c

    tenant.collection.side_effect = col
    client = MagicMock()
    client.collection.return_value.document.return_value = tenant
    return client, ref


def _freeze_helpers_now(now):
    class FrozenDateTime(datetime):
        @classmethod
        def now(cls, tz=None):
            return now

    return patch("helpers.datetime", FrozenDateTime)


SAVE_PAYLOAD = {
    "tenantId": "t1",
    "workDate": "2026-08-30",
    "projectId": "p1",
    "categoryId": "c1",
    "projectName": "Core",
    "categoryName": "Build",
    "description": "Hours",
    "durationMinutes": 60,
}

class SaveDeleteCallablesTest(unittest.TestCase):
    """Lock and 24h cap must hold on the HTTPS callables, not only helpers."""

    def setUp(self):
        # Rate limiting has its own tests; keep its transaction out of these.
        patcher = patch("main.enforce_rate_limit")
        patcher.start()
        self.addCleanup(patcher.stop)

    @patch("helpers.require_active_member")
    @patch("helpers.day_minutes", return_value=0)
    @patch("main.db")
    def test_save_entry_callable_refuses_a_locked_day(
        self, db, _mins, require_member
    ):
        require_member.return_value = {
            "timezone": "UTC",
            "role": "admin",
            "assignedProjectIds": [],
        }
        client, _ = _entry_client()
        db.return_value = client
        now = datetime(2026, 9, 8, 12, tzinfo=timezone.utc)
        with _freeze_helpers_now(now):
            with self.assertRaises(https_fn.HttpsError) as raised:
                _fn(main.save_entry)(_req(data=SAVE_PAYLOAD))
        self.assertEqual(raised.exception.message, helpers.DAY_LOCKED_MESSAGE)
        client.transaction.return_value.set.assert_not_called()

    @patch("helpers.require_active_member")
    @patch("helpers.day_minutes", return_value=0)
    @patch("main.db")
    def test_save_entry_callable_accepts_an_active_unlock(
        self, db, _mins, require_member
    ):
        require_member.return_value = {
            "timezone": "UTC",
            "role": "admin",
            "assignedProjectIds": [],
        }
        unlocked_at = datetime(2026, 9, 7, 10, tzinfo=timezone.utc)
        until = unlocked_at + helpers.UNLOCK_WINDOW
        client, ref = _entry_client(
            unlock={
                "uid": "u1",
                "workDate": "2026-08-30",
                "unlockedUntil": until,
            }
        )
        db.return_value = client
        with _freeze_helpers_now(unlocked_at + timedelta(hours=1)):
            out = _fn(main.save_entry)(_req(data=SAVE_PAYLOAD))
        self.assertEqual(out["entryId"], ref.id)

    @patch("helpers.require_active_member")
    @patch("helpers.day_minutes", return_value=1410)
    @patch("main.db")
    def test_save_entry_callable_refuses_a_day_over_twenty_four_hours(
        self, db, _mins, require_member
    ):
        require_member.return_value = {
            "timezone": "UTC",
            "role": "admin",
            "assignedProjectIds": [],
        }
        client, _ = _entry_client()
        db.return_value = client
        now = datetime(2026, 8, 30, 15, tzinfo=timezone.utc)
        with _freeze_helpers_now(now):
            with self.assertRaises(https_fn.HttpsError) as raised:
                _fn(main.save_entry)(_req(data=SAVE_PAYLOAD))
        self.assertEqual(raised.exception.message, helpers.DAY_TOO_LONG_MESSAGE)
        client.transaction.return_value.set.assert_not_called()

    @patch("helpers.require_active_member")
    @patch("main.db")
    def test_delete_entry_callable_refuses_a_locked_day(self, db, require_member):
        require_member.return_value = {
            "timezone": "UTC",
            "role": "worker",
            "assignedProjectIds": ["p1"],
        }
        existing = MagicMock()
        existing.exists = True
        existing.to_dict.return_value = {
            "uid": "u1",
            "workDate": "2026-08-30",
        }
        client, ref = _entry_client(existing=existing)
        db.return_value = client
        now = datetime(2026, 9, 8, 12, tzinfo=timezone.utc)
        with _freeze_helpers_now(now):
            with self.assertRaises(https_fn.HttpsError) as raised:
                _fn(main.delete_entry)(
                    _req(data={"tenantId": "t1", "entryId": "e1"})
                )
        self.assertEqual(raised.exception.message, helpers.DAY_LOCKED_MESSAGE)
        client.transaction.return_value.delete.assert_not_called()

    @patch("helpers.require_active_member")
    @patch("main.db")
    def test_delete_entry_callable_accepts_an_active_unlock(
        self, db, require_member
    ):
        require_member.return_value = {
            "timezone": "UTC",
            "role": "worker",
            "assignedProjectIds": ["p1"],
        }
        unlocked_at = datetime(2026, 9, 7, 10, tzinfo=timezone.utc)
        until = unlocked_at + helpers.UNLOCK_WINDOW
        existing = MagicMock()
        existing.exists = True
        existing.to_dict.return_value = {
            "uid": "u1",
            "workDate": "2026-08-30",
        }
        client, ref = _entry_client(
            existing=existing,
            unlock={
                "uid": "u1",
                "workDate": "2026-08-30",
                "unlockedUntil": until,
            },
        )
        db.return_value = client
        with _freeze_helpers_now(unlocked_at + timedelta(hours=1)):
            out = _fn(main.delete_entry)(
                _req(data={"tenantId": "t1", "entryId": "e1"})
            )
        self.assertEqual(out, {"ok": True})
        client.transaction.return_value.delete.assert_not_called()
        client.transaction.return_value.update.assert_called_once()
        upd_args, _ = client.transaction.return_value.update.call_args
        self.assertEqual(upd_args[0], ref)
        self.assertIn("deletedAt", upd_args[1])

    @patch("main.is_platform_admin", return_value=True)
    @patch("main.db")
    def test_list_tenants_does_not_stream_per_tenant_members(self, db, _admin):
        tenant = MagicMock()
        tenant.id = "t1"
        tenant.to_dict.return_value = {
            "name": "Paper",
            "status": "active",
            "primaryAdminUids": ["u1"],
        }
        tenants = MagicMock()
        tenants.stream.return_value = [tenant]
        member = MagicMock()
        member.id = "u1"
        member.to_dict.return_value = {"email": "ada@paper.test", "role": "admin"}
        member.reference.parent.parent.id = "t1"

        def collection(name):
            if name != "tenants":
                self.fail(name)
            return tenants

        def collection_group(name):
            cg = MagicMock()
            if name == "members":
                cg.where.return_value.stream.return_value = [member]
            else:
                cg.where.return_value.stream.return_value = []
            return cg

        client = MagicMock()
        client.collection.side_effect = collection
        client.collection_group.side_effect = collection_group
        db.return_value = client
        out = _fn(main.list_tenants)(_req())
        self.assertEqual(out["tenants"][0]["id"], "t1")
        self.assertEqual(out["tenants"][0]["adminEmails"], ["ada@paper.test"])
        self.assertEqual(out["tenants"][0]["activePeople"], 1)
        # Admin members, admin invites, then one active-members group — never
        # a per-tenant members stream.
        self.assertEqual(client.collection_group.call_count, 3)

    @patch("main.ensure_tenant_slug", return_value="paper")
    @patch("main.guard_known_member_invite")
    @patch("main.refuse_if_duplicate_invite")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.read_email_index", return_value=(None, {"uid": "u9"}))
    @patch("main.db")
    def test_invite_member_does_not_reset_an_active_member(
        self, db, _read, _admin, _rate, _dup, _guard, _slug
    ):
        prior = MagicMock()
        prior.exists = True
        prior.to_dict.return_value = {"status": "active", "role": "worker"}
        member_ref = MagicMock()
        member_ref.get.return_value = prior
        tenant_snap = MagicMock()
        tenant_snap.to_dict.return_value = {"name": "Paper", "status": "active"}
        tenant_ref = MagicMock()
        tenant_ref.get.return_value = tenant_snap

        def tenant_col(name):
            col = MagicMock()
            if name == "members":
                col.document.return_value = member_ref
            return col

        tenant_ref.collection.side_effect = tenant_col
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant_ref
        db.return_value = client
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.invite_member)(
                _req(
                    data={
                        "tenantId": "t1",
                        "email": "known@paper.test",
                        "role": "worker",
                        "assignedProjectIds": [],
                    }
                )
            )
        self.assertEqual(raised.exception.message, helpers.ALREADY_MEMBER_MESSAGE)
        member_ref.set.assert_not_called()


class IdorCallablesTest(unittest.TestCase):
    """Worker cannot mutate another uid's entries or admin another tenant."""

    def setUp(self):
        # Rate limiting has its own tests; keep its transaction out of these.
        patcher = patch("main.enforce_rate_limit")
        patcher.start()
        self.addCleanup(patcher.stop)

    @patch("helpers.require_active_member")
    @patch("helpers.day_minutes", return_value=0)
    @patch("main.db")
    def test_save_entry_refuses_another_users_entry(
        self, db, _mins, require_member
    ):
        require_member.return_value = {
            "timezone": "UTC",
            "role": "worker",
            "assignedProjectIds": ["p1"],
        }
        existing = MagicMock()
        existing.exists = True
        existing.to_dict.return_value = {
            "uid": "u2",
            "workDate": "2026-08-30",
        }
        client, _ = _entry_client(existing=existing)
        db.return_value = client
        now = datetime(2026, 8, 30, 15, tzinfo=timezone.utc)
        with _freeze_helpers_now(now):
            with self.assertRaises(https_fn.HttpsError) as raised:
                _fn(main.save_entry)(
                    _req(
                        uid="u1",
                        data={**SAVE_PAYLOAD, "entryId": "e-other"},
                    )
                )
        self.assertEqual(raised.exception.message, "Own entries only.")
        self.assertEqual(
            raised.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED
        )
        client.transaction.return_value.set.assert_not_called()

    @patch("helpers.require_active_member")
    @patch("main.db")
    def test_delete_entry_refuses_another_users_entry(self, db, require_member):
        require_member.return_value = {
            "timezone": "UTC",
            "role": "worker",
            "assignedProjectIds": ["p1"],
        }
        existing = MagicMock()
        existing.exists = True
        existing.to_dict.return_value = {
            "uid": "u2",
            "workDate": "2026-08-30",
        }
        client, _ = _entry_client(existing=existing)
        db.return_value = client
        now = datetime(2026, 8, 30, 15, tzinfo=timezone.utc)
        with _freeze_helpers_now(now):
            with self.assertRaises(https_fn.HttpsError) as raised:
                _fn(main.delete_entry)(
                    _req(uid="u1", data={"tenantId": "t1", "entryId": "e-other"})
                )
        self.assertEqual(raised.exception.message, "Own entries only.")
        self.assertEqual(
            raised.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED
        )
        client.transaction.return_value.delete.assert_not_called()

    @patch("main.db")
    def test_invite_member_refuses_admin_of_another_tenant(self, db):
        """Caller is admin of t1 only; invite on t2 must fail membership check."""
        tenant_snap = MagicMock()
        tenant_snap.exists = True
        tenant_snap.to_dict.return_value = {"status": "active", "name": "Two"}
        member_snap = MagicMock()
        member_snap.exists = False
        tenant_ref = MagicMock()
        tenant_ref.get.return_value = tenant_snap
        tenant_ref.collection.return_value.document.return_value.get.return_value = (
            member_snap
        )
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant_ref
        db.return_value = client
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.invite_member)(
                _req(
                    uid="u1",
                    data={
                        "tenantId": "t2",
                        "email": "new@paper.test",
                        "role": "worker",
                        "assignedProjectIds": [],
                    },
                )
            )
        self.assertEqual(
            raised.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED
        )
        self.assertEqual(
            raised.exception.message, "You are not a member of this workspace."
        )

    @patch("main.db")
    def test_set_member_role_refuses_admin_of_another_tenant(self, db):
        tenant_snap = MagicMock()
        tenant_snap.exists = True
        tenant_snap.to_dict.return_value = {"status": "active", "name": "Two"}
        member_snap = MagicMock()
        member_snap.exists = False
        tenant_ref = MagicMock()
        tenant_ref.get.return_value = tenant_snap
        tenant_ref.collection.return_value.document.return_value.get.return_value = (
            member_snap
        )
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant_ref
        db.return_value = client
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.set_member_role)(
                _req(
                    uid="u1",
                    data={"tenantId": "t2", "uid": "u9", "role": "admin"},
                )
            )
        self.assertEqual(
            raised.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED
        )
        self.assertEqual(
            raised.exception.message, "You are not a member of this workspace."
        )




    @patch("main.write_platform_audit")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.is_platform_admin", return_value=False)
    @patch("main.db")
    def test_export_entries_csv_skips_soft_deleted(
        self, db, _plat, _admin, _rate, _audit
    ):
        csv = self._export(db, {})
        self.assertIn("live row", csv)
        self.assertNotIn("QA_p7_amended", csv)
        self.assertNotIn("8.00", csv)
        self.assertIn("1.00", csv)

    @patch("main.write_platform_audit")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.is_platform_admin", return_value=False)
    @patch("main.db")
    def test_export_entries_csv_filters_person_project_category(
        self, db, _plat, admin, rate, audit
    ):
        csv = self._export(db, {"workerUid": "u2"})
        self.assertIn("bev row", csv)
        self.assertNotIn("live row", csv)
        csv = self._export(db, {"projectId": "p2"})
        self.assertIn("bev row", csv)
        self.assertNotIn("live row", csv)
        csv = self._export(db, {"projectId": "p1", "categoryId": "c1"})
        self.assertIn("live row", csv)
        self.assertNotIn("bev row", csv)
        csv = self._export(db, {"workerUid": "u1", "projectId": "p2"})
        self.assertEqual(
            csv,
            "worker,date,project,category,description,hours,"
            "billable,billing_amount,pay_amount\n",
        )
        # Auth, rate limit and audit still run on filtered exports.
        self.assertEqual(admin.call_count, 4)
        self.assertEqual(rate.call_count, 4)
        self.assertEqual(audit.call_count, 4)

    @patch("main.write_platform_audit")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.is_platform_admin", return_value=False)
    @patch("main.db")
    def test_export_entries_csv_adds_billable_and_amounts(
        self, db, _plat, _admin, _rate, _audit
    ):
        csv = self._export(db, {})
        self.assertIn(
            "billable,billing_amount,pay_amount\n", csv.splitlines(True)[0]
        )
        # Ada: 1h on billable Core at 80 / 30.
        self.assertIn("live row,1.00,yes,80.00,30.00", csv)
        # Bev: no rates on file, non-billable project: amounts blank.
        self.assertIn("bev row,0.50,no,,", csv)

    @patch("main.write_platform_audit")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.is_platform_admin", return_value=False)
    @patch("main.db")
    def test_export_puts_the_currency_code_in_the_money_headers(
        self, db, _plat, _admin, _rate, _audit
    ):
        csv = self._export(db, {}, tenant_doc={"currency": "PHP"})
        self.assertTrue(
            csv.splitlines()[0].endswith(
                "billable,billing_amount_php,pay_amount_php"
            )
        )
        # Numbers stay plain: no symbol in the cells.
        self.assertIn("live row,1.00,yes,80.00,30.00", csv)
        csv = self._export(db, {}, tenant_doc={"currency": "nonsense"})
        self.assertTrue(
            csv.splitlines()[0].endswith("billable,billing_amount,pay_amount")
        )

    @patch("main.write_platform_audit")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.is_platform_admin", return_value=False)
    @patch("main.db")
    def test_export_prices_each_entry_by_the_rate_on_its_date(
        self, db, _plat, _admin, _rate, _audit
    ):
        history = [
            {"from": "2026-08-01", "billingRateCents": 8000, "payRateCents": 3000},
            {"from": "2026-09-02", "billingRateCents": 9900, "payRateCents": 9900},
        ]
        csv = self._export(db, {}, rate_doc={"history": history})
        self.assertIn("live row,1.00,yes,80.00,30.00", csv)
        # A rate that only starts after the work date leaves it blank.
        csv = self._export(db, {}, rate_doc={"history": history[1:]})
        self.assertIn("live row,1.00,yes,,", csv)

    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.db")
    def test_set_member_rates_admin_only_and_validated(self, db, admin, rate):
        target = MagicMock()
        target.exists = True
        client = MagicMock()
        client.collection.return_value.document.return_value.collection.return_value.document.return_value.get.return_value = target
        db.return_value = client
        out = _fn(main.set_member_rates)(
            _req(data={"tenantId": "t1", "uid": "u2", "billingRate": 95.5, "payRate": None})
        )
        self.assertEqual(out, {"ok": True})
        admin.assert_called_once()
        doc = client.collection.return_value.document.return_value.collection.return_value.document.return_value
        txn = client.transaction.return_value
        # Read and write both go through the transaction.
        doc.get.assert_called_with(transaction=txn)
        written = txn.set.call_args[0][1]
        # No from: today (UTC), as one history entry; no flat fields.
        today = datetime.now(timezone.utc).date().isoformat()
        self.assertEqual(
            written["history"],
            [{"from": today, "billingRateCents": 9550, "payRateCents": None}],
        )
        self.assertNotIn("billingRateCents", written)
        # Backdated onto an old flat doc: the old rate migrates to the
        # earliest date and the new one starts on the given day.
        prior = MagicMock()
        prior.exists = True
        prior.to_dict.return_value = {"billingRateCents": 8000, "payRateCents": 3000}
        doc.get.return_value = prior
        _fn(main.set_member_rates)(
            _req(data={"tenantId": "t1", "uid": "u2", "from": "2026-09-01", "payRate": 35})
        )
        self.assertEqual(
            txn.set.call_args[0][1]["history"],
            [
                {"from": helpers.EARLIEST_RATE_DATE, "billingRateCents": 8000, "payRateCents": 3000},
                {"from": "2026-09-01", "billingRateCents": None, "payRateCents": 3500},
            ],
        )
        prior.to_dict.return_value = {
            "history": [{"from": "2026-09-01", "billingRateCents": 1, "payRateCents": 2}]
        }
        _fn(main.set_member_rates)(
            _req(data={"tenantId": "t1", "uid": "u2", "from": "2026-09-01", "delete": True})
        )
        self.assertEqual(txn.set.call_args[0][1]["history"], [])
        doc.set.assert_not_called()
        with self.assertRaises(https_fn.HttpsError):
            _fn(main.set_member_rates)(
                _req(data={"tenantId": "t1", "uid": "u2", "from": "2026-08-01", "delete": True})
            )
        for bad in (
            {"billingRate": -5},
            {"payRate": 1.001},
            {},
            {"payRate": 1, "from": "2026-02-30"},
            {"payRate": 1, "from": "1999-12-31"},
            {"payRate": 1, "from": "13/10/2026"},
            {"payRate": 1, "from": "2099-01-01"},
            {"payRate": 1, "from": 20261013},
        ):
            with self.assertRaises(https_fn.HttpsError):
                _fn(main.set_member_rates)(
                    _req(data={"tenantId": "t1", "uid": "u2", **bad})
                )
        admin.side_effect = https_fn.HttpsError(
            code=https_fn.FunctionsErrorCode.PERMISSION_DENIED, message="no"
        )
        with self.assertRaises(https_fn.HttpsError):
            _fn(main.set_member_rates)(
                _req(data={"tenantId": "t1", "uid": "u2", "payRate": 10})
            )

    @patch("main.write_platform_audit")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.is_platform_admin", return_value=False)
    @patch("main.db")
    def test_export_entries_csv_rejects_bad_filter_ids(
        self, db, _plat, _admin, rate, _audit
    ):
        for bad in ({"workerUid": "a/b"}, {"projectId": 7}, {"categoryId": "../x"}):
            with self.assertRaises(https_fn.HttpsError):
                self._export(db, bad)
        rate.assert_not_called()

    def test_concurrent_rate_saves_both_land(self):
        """Two admins save different dates at once. The loser's transaction is
        retried (as Firestore does on contention) and rebuilds from the
        winner's write, so neither entry is lost."""
        stored = {"history": []}
        ref = MagicMock()
        client = MagicMock()
        client.collection.return_value.document.return_value.collection.return_value.document.return_value = ref

        def snap():
            out = MagicMock()
            out.exists = True
            out.to_dict.return_value = {"history": list(stored["history"])}
            return out

        txn = MagicMock()
        txn.set.side_effect = lambda _ref, data: stored.update(data)
        ref.get.side_effect = lambda transaction=None: snap()
        attempts = []

        def contended(_client, fn):
            # Both read the same (empty) history before either commits.
            attempts.append(1)
            stale = snap()
            if len(attempts) == 1:
                ref.get.side_effect = lambda transaction=None: stale
                helpers.write_member_rates(
                    client, "t1", "u2", {"payRateCents": 2000}, "ts",
                    from_ymd="2026-09-01",
                )
                ref.get.side_effect = lambda transaction=None: snap()
                # Commit conflicts: retry against the fresh read.
                return fn(txn)
            return fn(txn)

        with patch("helpers.run_firestore_transaction", side_effect=contended):
            helpers.write_member_rates(
                client, "t1", "u2", {"payRateCents": 3000}, "ts",
                from_ymd="2026-10-01",
            )
        self.assertEqual(
            [r["from"] for r in stored["history"]], ["2026-09-01", "2026-10-01"]
        )

    @patch("main.sync_primary_admin_uid")
    @patch("main.upsert_user_membership")
    @patch("main.guard_known_member_invite")
    @patch("main.workspace_default_timezone", return_value="Asia/Manila")
    @patch("main.ensure_tenant_slug", return_value="paper")
    @patch("main.refuse_if_duplicate_invite")
    @patch("main.read_email_index", return_value=(None, {"uid": "u9"}))
    @patch("main.drop_email_index_pending")
    @patch("main.write_member_rates")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.db")
    def test_invite_that_joins_at_once_starts_rates_on_the_invite_day(
        self, db, _admin, _rate, write_rates, *_
    ):
        db.return_value = MagicMock()
        _fn(main.invite_member)(
            _req(
                data={
                    "tenantId": "t1",
                    "email": "known@paper.test",
                    "role": "worker",
                    "billingRate": 95,
                }
            )
        )
        args, kwargs = write_rates.call_args
        self.assertEqual(args[2], "u9")
        self.assertEqual(args[3], {"billingRateCents": 9500})
        # The member's local date (Manila), which is the day they joined.
        self.assertEqual(
            kwargs["from_ymd"],
            helpers.local_today("Asia/Manila").isoformat(),
        )

    def _export(self, db, filters, rate_doc=None, tenant_doc=None):
        active = MagicMock()
        active.to_dict.return_value = {
            "uid": "u1",
            "workDate": "2026-09-01",
            "projectId": "p1",
            "categoryId": "c1",
            "projectName": "Core",
            "categoryName": "Build",
            "description": "live row",
            "durationMinutes": 60,
        }
        soft = MagicMock()
        soft.to_dict.return_value = {
            "uid": "u1",
            "workDate": "2026-09-01",
            "projectName": "Core",
            "categoryName": "Build",
            "description": "QA_p7_amended",
            "durationMinutes": 480,
            "deletedAt": datetime.now(timezone.utc),
        }
        other = MagicMock()
        other.to_dict.return_value = {
            "uid": "u2",
            "workDate": "2026-09-01",
            "projectId": "p2",
            "categoryId": "c2",
            "projectName": "Admin",
            "categoryName": "Build",
            "description": "bev row",
            "durationMinutes": 30,
        }
        entries = MagicMock()
        entries.where.return_value.where.return_value.stream.return_value = [
            active,
            soft,
            other,
        ]
        member = MagicMock()
        member.id = "u1"
        member.to_dict.return_value = {"email": "ada@paper.test"}
        members = MagicMock()
        members.stream.return_value = [member]
        tenant_ref = MagicMock()
        tenant_snap = MagicMock()
        tenant_snap.exists = True
        if tenant_doc is not None:
            tenant_snap.to_dict.return_value = tenant_doc

        rate = MagicMock()
        rate.id = "u1"
        rate.to_dict.return_value = rate_doc or {
            "billingRateCents": 8000,
            "payRateCents": 3000,
        }
        rates = MagicMock()
        rates.stream.return_value = [rate]
        billable = MagicMock()
        billable.id = "p1"
        billable.to_dict.return_value = {"name": "Core", "billable": True}
        internal = MagicMock()
        internal.id = "p2"
        internal.to_dict.return_value = {"name": "Admin"}
        projects = MagicMock()
        projects.stream.return_value = [billable, internal]

        def col(name):
            if name == "entries":
                return entries
            if name == "members":
                return members
            if name == "memberRates":
                return rates
            if name == "projects":
                return projects
            return MagicMock()

        tenant_ref.collection.side_effect = col
        tenant_ref.get.return_value = tenant_snap
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant_ref
        db.return_value = client
        out = _fn(main.export_entries_csv)(
            _req(
                data={
                    "tenantId": "t1",
                    "startDate": "2026-09-01",
                    "endDate": "2026-09-01",
                    **filters,
                }
            )
        )
        return out["csv"]



if __name__ == "__main__":
    unittest.main()


class PayloadIdValidationTest(unittest.TestCase):
    """Ids in callable payloads must be plain document ids, never paths."""

    def test_rejects_path_like_and_non_string_ids(self):
        from helpers import validate_payload_ids
        from firebase_functions import https_fn

        for bad in ("t1/members/u2", "../x", "a.b", "x" * 129, 5, ["t1"], {"a": 1}):
            with self.assertRaises(https_fn.HttpsError):
                validate_payload_ids({"tenantId": bad})

    def test_accepts_firestore_and_auth_ids(self):
        from helpers import validate_payload_ids

        ok = {"tenantId": "aB3_x-9", "uid": "Zx9QwErTy12345678901234567890", "entryId": ""}
        self.assertEqual(validate_payload_ids(ok), ok)

    @patch("main.db")
    def test_callable_refuses_path_tenant_before_firestore(self, db):
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.refresh_personalization)(
                _req(data={"tenantId": "t1/members/u2"})
            )
        self.assertEqual(raised.exception.message, "tenantId is invalid.")
        db.assert_not_called()


class AdminCallablePermissionTest(unittest.TestCase):
    """A worker in the tenant must not pass require_active_admin on admin callables."""

    def _worker_db(self):
        tenant_snap = MagicMock()
        tenant_snap.exists = True
        tenant_snap.to_dict.return_value = {"status": "active", "name": "Paper"}
        member_snap = MagicMock()
        member_snap.exists = True
        member_snap.to_dict.return_value = {"role": "worker", "status": "active"}
        tenant_ref = MagicMock()
        tenant_ref.get.return_value = tenant_snap
        tenant_ref.collection.return_value.document.return_value.get.return_value = (
            member_snap
        )
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant_ref
        return client

    def _denied(self, fn, data, db):
        os.environ["PLATFORM_ADMIN_EMAILS"] = ""
        db.return_value = self._worker_db()
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(fn)(_req(uid="u1", data=data))
        self.assertEqual(
            raised.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED
        )
        self.assertEqual(raised.exception.message, "Tenant admin access required.")

    @patch("main.db")
    def test_invite_member_refuses_a_worker(self, db):
        self._denied(
            main.invite_member,
            {
                "tenantId": "t1",
                "email": "new@paper.test",
                "role": "worker",
                "assignedProjectIds": [],
            },
            db,
        )

    @patch("main.db")
    def test_resend_invite_refuses_a_worker(self, db):
        self._denied(
            main.resend_invite,
            {"tenantId": "t1", "email": "new@paper.test"},
            db,
        )

    @patch("main.db")
    def test_set_member_role_refuses_a_worker(self, db):
        self._denied(
            main.set_member_role,
            {"tenantId": "t1", "uid": "u2", "role": "admin"},
            db,
        )

    @patch("main.db")
    def test_set_member_status_refuses_a_worker(self, db):
        self._denied(
            main.set_member_status,
            {"tenantId": "t1", "uid": "u2", "status": "deactivated"},
            db,
        )

    @patch("main.db")
    def test_set_assignments_refuses_a_worker(self, db):
        self._denied(
            main.set_assignments,
            {"tenantId": "t1", "uid": "u2", "assignedProjectIds": ["p1"]},
            db,
        )

    @patch("main.db")
    def test_set_expected_hours_refuses_a_worker(self, db):
        self._denied(
            main.set_expected_hours,
            {"tenantId": "t1", "uid": "u2", "expectedMinutes": {}},
            db,
        )

    @patch("main.db")
    def test_unlock_day_refuses_a_worker(self, db):
        self._denied(
            main.unlock_day,
            {"tenantId": "t1", "workerUid": "u2", "workDate": "2026-08-30"},
            db,
        )

    @patch("main.db")
    def test_export_entries_csv_refuses_a_worker(self, db):
        self._denied(
            main.export_entries_csv,
            {
                "tenantId": "t1",
                "startDate": "2026-08-01",
                "endDate": "2026-08-07",
            },
            db,
        )

    @patch("main.db")
    def test_set_member_rates_refuses_a_worker(self, db):
        self._denied(
            main.set_member_rates,
            {"tenantId": "t1", "uid": "u2", "payRate": 10},
            db,
        )

    @patch("main.db")
    def test_submit_report_request_refuses_a_worker(self, db):
        self._denied(
            main.submit_report_request,
            {"tenantId": "t1", "description": "Weekly totals"},
            db,
        )

    @patch("main.db")
    def test_create_workspace_is_not_an_admin_gate(self, db):
        # Eleventh admin-gated surface is create_tenant (platform only).
        # A worker still cannot create a platform tenant.
        os.environ["PLATFORM_ADMIN_EMAILS"] = ""
        db.return_value = self._worker_db()
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.create_tenant)(
                _req(data={"name": "NewCo", "adminEmail": "boss@paper.test"})
            )
        self.assertEqual(
            raised.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED
        )
        self.assertEqual(raised.exception.message, "Platform superadmin required.")
