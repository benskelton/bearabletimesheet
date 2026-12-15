"""Unit tests for PII safeguards (F1, F2, F3, F5, F7, F9). F8 is intentionally untouched."""

from __future__ import annotations

import os
import unittest
from datetime import date, datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

from firebase_functions import https_fn

import helpers


def written_doc(client, ref):
    for call in client.transaction.return_value.set.call_args_list:
        if call.args and call.args[0] is ref:
            return call.args[1]
    raise AssertionError("document was not written in the transaction")


def _req(uid="u1", email="ada@paper.test", verified=True, name="Ada"):
    token = {"email": email, "name": name}
    if verified is not None:
        token["email_verified"] = verified
    auth = SimpleNamespace(uid=uid, token=token) if uid else None
    return SimpleNamespace(auth=auth)


class PiiSafeguardsTest(unittest.TestCase):
    def test_invite_ack_does_not_enumerate_accounts(self):
        known = helpers.invite_ack()
        unknown = helpers.invite_ack()
        self.assertEqual(known, unknown)
        self.assertFalse(helpers.leaks_account_state(known))
        self.assertNotIn("uid", known)
        self.assertNotIn("status", known)
        created = helpers.tenant_create_ack("t1")
        self.assertEqual(created, {"tenantId": "t1", "ok": True})
        self.assertFalse(helpers.leaks_account_state(created))
        self.assertTrue(helpers.leaks_account_state({"status": "added", "uid": "x"}))
        self.assertTrue(helpers.leaks_account_state({"status": "pending"}))

    def test_require_auth_needs_verified_email(self):
        uid, email, name = helpers.require_auth(_req())
        self.assertEqual((uid, email, name), ("u1", "ada@paper.test", "Ada"))
        with self.assertRaises(https_fn.HttpsError) as pending:
            helpers.require_auth(_req(verified=False))
        self.assertEqual(
            pending.exception.code,
            https_fn.FunctionsErrorCode.FAILED_PRECONDITION,
        )
        with self.assertRaises(https_fn.HttpsError):
            helpers.require_auth(_req(verified=None))
        with self.assertRaises(https_fn.HttpsError):
            helpers.require_auth(_req(uid=None))
        with self.assertRaises(https_fn.HttpsError):
            helpers.require_auth(_req(email=""))

    def test_email_doc_id_is_hashed_and_stable(self):
        a = helpers.email_doc_id("Ada@Paper.TEST")
        b = helpers.email_doc_id("ada@paper.test")
        self.assertEqual(a, b)
        self.assertEqual(len(a), 64)
        self.assertNotIn("@", a)
        self.assertNotEqual(a, helpers.email_key("ada@paper.test"))

    def test_read_email_index_prefers_hash_then_legacy(self):
        client = MagicMock()
        hashed = MagicMock()
        legacy = MagicMock()
        hashed_snap = MagicMock()
        hashed_snap.exists = True
        hashed_snap.to_dict.return_value = {"uid": "hashed"}
        hashed.get.return_value = hashed_snap
        client.collection.return_value.document.side_effect = lambda key: (
            hashed if len(key) == 64 else legacy
        )
        ref, data = helpers.read_email_index(client, "ada@paper.test")
        self.assertIs(ref, hashed)
        self.assertEqual(data["uid"], "hashed")

        hashed_snap.exists = False
        legacy_snap = MagicMock()
        legacy_snap.exists = True
        legacy_snap.to_dict.return_value = {"uid": "legacy"}
        legacy.get.return_value = legacy_snap
        ref, data = helpers.read_email_index(client, "ada@paper.test")
        self.assertIs(ref, hashed)
        self.assertEqual(data["uid"], "legacy")

    def test_upsert_email_index_pending_keeps_the_other_tenant(self):
        hashed = MagicMock()
        snap = MagicMock()
        snap.exists = True
        snap.to_dict.return_value = {
            "uid": "u1",
            "pending": [{"tenantId": "t1", "role": "worker"}],
        }
        hashed.get.return_value = snap
        client = MagicMock()
        client.transaction.return_value = MagicMock()
        client.collection.return_value.document.side_effect = lambda key: (
            hashed if len(key) == 64 else MagicMock()
        )
        pending = helpers.upsert_email_index_pending(
            client,
            "ada@paper.test",
            "t2",
            {"tenantId": "t2", "role": "admin"},
            "now",
        )
        self.assertEqual([row["tenantId"] for row in pending], ["t1", "t2"])
        written = hashed.set.call_args.args[0]
        self.assertEqual(written["uid"], "u1")
        self.assertEqual([row["tenantId"] for row in written["pending"]], ["t1", "t2"])

    def test_drop_email_index_pending_leaves_the_other_tenant(self):
        hashed = MagicMock()
        snap = MagicMock()
        snap.exists = True
        snap.to_dict.return_value = {
            "pending": [
                {"tenantId": "t1", "role": "worker"},
                {"tenantId": "t2", "role": "admin"},
            ]
        }
        hashed.get.return_value = snap
        client = MagicMock()
        client.transaction.return_value = MagicMock()
        client.collection.return_value.document.side_effect = lambda key: (
            hashed if len(key) == 64 else MagicMock()
        )
        pending = helpers.drop_email_index_pending(
            client, "ada@paper.test", "t1", "now", uid="u9"
        )
        self.assertEqual([row["tenantId"] for row in pending], ["t2"])
        written = hashed.set.call_args.args[0]
        self.assertEqual(written["uid"], "u9")
        self.assertEqual(written["pending"], [{"tenantId": "t2", "role": "admin"}])

    def test_rate_limit_blocks_after_max(self):
        now = datetime(2026, 9, 1, tzinfo=timezone.utc)
        self.assertEqual(helpers.rate_limit_next(None, now, 2, 3600), (1, now))
        self.assertEqual(
            helpers.rate_limit_next({"windowStart": now, "count": 1}, now, 2, 3600),
            (2, now),
        )
        self.assertIsNone(
            helpers.rate_limit_next({"windowStart": now, "count": 2}, now, 2, 3600)
        )
        later = now + timedelta(hours=2)
        self.assertEqual(
            helpers.rate_limit_next({"windowStart": now, "count": 2}, later, 2, 3600),
            (1, later),
        )
        client = MagicMock()
        ref = MagicMock()
        snap = MagicMock()
        snap.exists = False
        ref.get.return_value = snap
        client.collection.return_value.document.return_value = ref
        client.transaction.return_value = MagicMock()
        with patch("helpers.firestore.transactional", side_effect=lambda fn: fn):
            self.assertEqual(
                helpers.enforce_rate_limit(
                    client, "u", "create_workspace", 2, 3600, now
                ),
                1,
            )
            snap.exists = True
            snap.to_dict.return_value = {"windowStart": now, "count": 1}
            self.assertEqual(
                helpers.enforce_rate_limit(
                    client, "u", "create_workspace", 2, 3600, now
                ),
                2,
            )
            snap.to_dict.return_value = {"windowStart": now, "count": 2}
            with self.assertRaises(https_fn.HttpsError) as exhausted:
                helpers.enforce_rate_limit(
                    client, "u", "create_workspace", 2, 3600, now
                )
            self.assertEqual(
                exhausted.exception.code,
                https_fn.FunctionsErrorCode.RESOURCE_EXHAUSTED,
            )

    def test_platform_audit_writes_known_actions_only(self):
        client = MagicMock()
        col = MagicMock()
        doc = MagicMock()
        client.collection.return_value = col
        col.document.return_value = doc
        helpers.write_platform_audit(client, "root", helpers.AUDIT_SUPPORT_READ, "t1")
        helpers.write_platform_audit(client, "root", helpers.AUDIT_CSV_EXPORT, "t1")
        self.assertEqual(doc.set.call_count, 2)
        with self.assertRaises(https_fn.HttpsError):
            helpers.write_platform_audit(client, "root", "snoop", "t1")

    def test_last_admin_and_membership_drop(self):
        self.assertTrue(helpers.is_sole_active_admin(["u1"], "u1"))
        self.assertFalse(helpers.is_sole_active_admin(["u1", "u2"], "u1"))
        client = MagicMock()
        ref = MagicMock()
        snap = MagicMock()
        snap.exists = True
        snap.to_dict.return_value = {
            "memberships": [
                {"tenantId": "t1", "name": "Paper"},
                {"tenantId": "t2", "name": "Other"},
            ]
        }
        ref.get.return_value = snap
        client.collection.return_value.document.return_value = ref
        helpers.drop_user_membership(client, "u1", "t1")
        args = ref.update.call_args[0][0]
        self.assertEqual(len(args["memberships"]), 1)
        self.assertEqual(args["lastTenantId"], "t2")

    def test_refuse_if_last_admin_blocks_only_the_sole_admin(self):
        client = MagicMock()
        with patch("helpers.active_admin_ids", return_value=["u1"]):
            with self.assertRaises(https_fn.HttpsError) as raised:
                helpers.refuse_if_last_admin(client, "t1", "u1")
            self.assertEqual(raised.exception.message, helpers.LAST_ADMIN_MESSAGE)
        with patch("helpers.active_admin_ids", return_value=["u1", "u2"]):
            helpers.refuse_if_last_admin(client, "t1", "u1")

    def test_reinvite_as_worker_cannot_brick_the_last_admin(self):
        prior = MagicMock()
        prior.exists = True
        prior.to_dict.return_value = {"status": "active", "role": "admin"}
        client = MagicMock()
        with patch("helpers.active_admin_ids", return_value=["u1"]):
            with self.assertRaises(https_fn.HttpsError) as raised:
                helpers.guard_known_member_invite(
                    client, "t1", "u1", "worker", prior
                )
            self.assertEqual(raised.exception.message, helpers.LAST_ADMIN_MESSAGE)
        with patch("helpers.active_admin_ids", return_value=["u1", "u2"]):
            helpers.guard_known_member_invite(client, "t1", "u1", "worker", prior)
        helpers.guard_known_member_invite(client, "t1", "u1", "admin", prior)
        prior.to_dict.return_value = {"status": "deactivated", "role": "admin"}
        with self.assertRaises(https_fn.HttpsError) as deactivated:
            helpers.guard_known_member_invite(client, "t1", "u1", "admin", prior)
        self.assertIn("deactivated", deactivated.exception.message)

    def test_refuse_if_duplicate_invite_blocks_member_and_pending(self):
        def client_for(
            *, invite_status=None, member_status=None, legacy_invite_status=None
        ):
            def invite_doc(status):
                snap = MagicMock()
                snap.exists = status is not None
                snap.to_dict.return_value = (
                    {"status": status} if status is not None else {}
                )
                ref = MagicMock()
                ref.get.return_value = snap
                return ref

            invites = MagicMock()
            hashed_ref = invite_doc(invite_status)
            legacy_ref = invite_doc(legacy_invite_status)
            invites.document.side_effect = lambda doc_id: (
                hashed_ref
                if str(doc_id) == helpers.invite_doc_id("a@b.co")
                else legacy_ref
            )
            members = MagicMock()
            if member_status is None:
                members.where.return_value.limit.return_value.stream.return_value = []
            else:
                doc = MagicMock()
                doc.to_dict.return_value = {"status": member_status, "email": "a@b.co"}
                members.where.return_value.limit.return_value.stream.return_value = [
                    doc
                ]

            def tenant_col(name):
                if name == "invites":
                    return invites
                if name == "members":
                    return members
                return MagicMock()

            tenant_ref = MagicMock()
            tenant_ref.collection.side_effect = tenant_col
            client = MagicMock()
            client.collection.return_value.document.return_value = tenant_ref
            return client

        helpers.refuse_if_duplicate_invite(
            client_for(invite_status="accepted"), "t1", "a@b.co"
        )
        with self.assertRaises(https_fn.HttpsError) as pending:
            helpers.refuse_if_duplicate_invite(
                client_for(invite_status="pending"), "t1", "a@b.co"
            )
        self.assertEqual(
            pending.exception.message, helpers.ALREADY_INVITED_MESSAGE
        )
        with self.assertRaises(https_fn.HttpsError) as active:
            helpers.refuse_if_duplicate_invite(
                client_for(member_status="active"), "t1", "a@b.co"
            )
        self.assertEqual(active.exception.message, helpers.ALREADY_MEMBER_MESSAGE)
        with self.assertRaises(https_fn.HttpsError) as deactivated:
            helpers.refuse_if_duplicate_invite(
                client_for(member_status="deactivated"), "t1", "a@b.co"
            )
        self.assertEqual(
            deactivated.exception.message, helpers.DEACTIVATED_MEMBER_MESSAGE
        )
        with self.assertRaises(https_fn.HttpsError) as legacy:
            helpers.refuse_if_duplicate_invite(
                client_for(legacy_invite_status="pending"), "t1", "a@b.co"
            )
        self.assertEqual(
            legacy.exception.message, helpers.ALREADY_INVITED_MESSAGE
        )

    def test_app_check_off_in_emulator(self):
        os.environ["FUNCTIONS_EMULATOR"] = "true"
        self.assertFalse(helpers.app_check_enforced())
        os.environ.pop("FUNCTIONS_EMULATOR", None)
        self.assertTrue(helpers.app_check_enforced())

    def test_purge_membership_pii_deletes_entries_when_asked(self):
        client = MagicMock()
        tenant = MagicMock()
        members = MagicMock()
        personalization = MagicMock()
        entries = MagicMock()
        unlocks = MagicMock()
        entry_doc = MagicMock()
        unlock_doc = MagicMock()
        entries.where.return_value.stream.return_value = [entry_doc]
        unlocks.where.return_value.stream.return_value = [unlock_doc]
        tenant.collection.side_effect = lambda name: {
            "members": members,
            "personalization": personalization,
            "entries": entries,
            "dayUnlocks": unlocks,
        }[name]
        client.collection.return_value.document.return_value = tenant
        helpers.purge_membership_pii(client, "t1", "u1", delete_entries=True)
        members.document.return_value.delete.assert_called()
        personalization.document.return_value.delete.assert_called()
        entry_doc.reference.delete.assert_called()
        unlock_doc.reference.delete.assert_called()

    def test_delete_auth_user_delegates(self):
        with patch("firebase_admin.auth.delete_user") as delete_user:
            helpers.delete_auth_user("u1")
            delete_user.assert_called_once_with("u1")

    def test_callables_keep_the_pii_contracts(self):
        import inspect

        import main

        invite_returns = [
            line.strip()
            for line in inspect.getsource(main.invite_member).splitlines()
            if line.strip().startswith("return ")
        ]
        self.assertEqual(len(invite_returns), 1)
        for line in invite_returns:
            self.assertTrue(
                line.startswith("return invite_ack("),
                msg=line,
            )
            # Still a uniform ack — never branches on known vs unknown.
            self.assertNotIn("status", line)
            self.assertNotIn("uid", line)
        self.assertIn(
            "enforce_rate_limit", inspect.getsource(main.create_workspace)
        )
        self.assertIn(
            "enforce_rate_limit", inspect.getsource(main.invite_member)
        )
        self.assertIn(
            "enforce_rate_limit", inspect.getsource(main.create_tenant)
        )
        self.assertIn(
            "enforce_rate_limit", inspect.getsource(main.export_entries_csv)
        )
        self.assertIn(
            "discover_membership_tenant_ids",
            inspect.getsource(main.delete_account),
        )
        self.assertIn("delete_invite_docs", inspect.getsource(main.delete_account))
        self.assertTrue(hasattr(main, "save_entry"))
        self.assertIn("apply_save_entry", inspect.getsource(main.save_entry))
        self.assertTrue(hasattr(main, "delete_entry"))
        self.assertIn("apply_delete_entry", inspect.getsource(main.delete_entry))
        self.assertTrue(hasattr(main, "refresh_personalization"))
        self.assertFalse(hasattr(main, "set_billing_exempt"))
        self.assertFalse(hasattr(main, "start_billing_session"))
        self.assertFalse(hasattr(main, "creem_webhook"))
        self.assertFalse(hasattr(main, "sync_billing_units"))
        self.assertFalse(hasattr(main, "on_entry_written"))
        self.assertIn(
            "write_platform_audit", inspect.getsource(main.export_entries_csv)
        )
        self.assertIn(
            '_csv(d.get("description"))',
            inspect.getsource(main.export_entries_csv),
        )
        self.assertIn(
            "write_platform_audit",
            inspect.getsource(main.record_support_access),
        )
        self.assertTrue(hasattr(main, "leave_workspace"))
        self.assertTrue(hasattr(main, "delete_account"))
        self.assertTrue(hasattr(main, "sync_storage_claims"))
        self.assertIn(
            "preferred_storage_tenant", inspect.getsource(main.start_session)
        )
        self.assertIn(
            "refuse_if_last_admin", inspect.getsource(main.promote_tenant_admin)
        )
        self.assertIn(
            "guard_known_member_invite", inspect.getsource(main.invite_member)
        )
        self.assertIn(
            "refuse_if_duplicate_invite", inspect.getsource(main.invite_member)
        )
        self.assertIn(
            "sync_primary_admin_uid", inspect.getsource(main.invite_member)
        )
        self.assertGreaterEqual(
            inspect.getsource(main.invite_member).count('"expectedMinutes": expected'),
            2,
        )
        self.assertFalse(hasattr(main, "revoke_platform_admin"))
        self.assertFalse(hasattr(main, "platform_stats"))

    def test_csv_cells_do_not_keep_spreadsheet_formulas(self):
        import main

        self.assertEqual(main._csv("=1+1"), "'=1+1")
        self.assertEqual(main._csv("  =1+1"), "'  =1+1")
        self.assertEqual(main._csv("+cmd"), "'+cmd")
        self.assertEqual(main._csv("@sum"), "'@sum")
        self.assertEqual(main._csv("-1+2"), "'-1+2")
        self.assertEqual(main._csv("\t=1+1"), "'\t=1+1")
        self.assertEqual(main._csv("\tSUM(A1)"), "'\tSUM(A1)")
        self.assertEqual(main._csv("\r=1+1"), "\"'\r=1+1\"")
        self.assertEqual(main._csv("\ufeff=1+1"), "'\ufeff=1+1")
        self.assertEqual(main._csv("\ufeffSUM(A1)"), "'\ufeffSUM(A1)")
        self.assertEqual(main._csv("\x0b=1+1"), "'\x0b=1+1")
        self.assertEqual(main._csv("\x0cSUM(A1)"), "'\x0cSUM(A1)")
        self.assertEqual(main._csv("=1+1,x"), "\"'=1+1,x\"")
        self.assertEqual(main._csv("plain"), "plain")
        self.assertEqual(main._csv('say "hi"'), '"say ""hi"""')
        self.assertEqual(main._csv("\u200b=1+1"), "'\u200b=1+1")
        self.assertEqual(main._csv("\u00a0=cmd"), "'\u00a0=cmd")
        self.assertEqual(main._csv("\u202e=1+1"), "'\u202e=1+1")
        self.assertEqual(main._csv("\uff1d1+1"), "'\uff1d1+1")
        self.assertEqual(main._csv("\uff0bcmd"), "'\uff0bcmd")
        self.assertEqual(main._csv("\uff0d1+2"), "'\uff0d1+2")
        self.assertEqual(main._csv("\uff20sum"), "'\uff20sum")
        self.assertEqual(main._csv("\u22121+2"), "'\u22121+2")
        self.assertEqual(main._csv("|cmd"), "'|cmd")
        self.assertEqual(main._csv("\uff5ccmd"), "'\uff5ccmd")
        self.assertEqual(main._csv("`SUM"), "'`SUM")
        self.assertEqual(main._csv("\u20131+2"), "'\u20131+2")
        self.assertEqual(main._csv("\u20141+2"), "'\u20141+2")
        self.assertEqual(main._csv("\ufe631+2"), "'\ufe631+2")
        self.assertEqual(main._csv("\u20121+2"), "'\u20121+2")
        self.assertEqual(main._csv("\u20151+2"), "'\u20151+2")
        self.assertEqual(main._csv("\ufe581+2"), "'\ufe581+2")
        self.assertEqual(main._csv("\ufe661+1"), "'\ufe661+1")
        self.assertEqual(main._csv("\u207c1+1"), "'\u207c1+1")
        self.assertEqual(main._csv("\u00ad=1+1"), "'\u00ad=1+1")
        self.assertEqual(main._csv("\u00ad+cmd"), "'\u00ad+cmd")
        self.assertEqual(main._csv("\x00=1+1"), "'\x00=1+1")
        self.assertEqual(main._csv("\x00SUM"), "'\x00SUM")
        self.assertEqual(main._csv("\u3000=1+1"), "'\u3000=1+1")
        self.assertEqual(main._csv("\u3000=SUM(A1)"), "'\u3000=SUM(A1)")
        self.assertEqual(main._csv("\u202f=cmd"), "'\u202f=cmd")
        self.assertEqual(main._csv("\u205f=1+1"), "'\u205f=1+1")
        self.assertEqual(main._csv("\u2061=1+1"), "'\u2061=1+1")
        self.assertEqual(main._csv("\u2062+cmd"), "'\u2062+cmd")
        self.assertEqual(main._csv("\u2066=1+1"), "'\u2066=1+1")
        self.assertEqual(main._csv("\u061c@sum"), "'\u061c@sum")
        self.assertEqual(main._csv("\ufe62cmd"), "'\ufe62cmd")
        self.assertEqual(main._csv("\u207a1+1"), "'\u207a1+1")
        self.assertEqual(main._csv("\u2795cmd"), "'\u2795cmd")
        self.assertEqual(main._csv("\u27961+2"), "'\u27961+2")
        self.assertEqual(main._csv("\u22131+2"), "'\u22131+2")
        # NFKC / DDE lookalikes and masking prefixes.
        self.assertEqual(main._csv("\\SUM"), "'\\SUM")
        self.assertEqual(main._csv("\uff3cSUM"), "'\uff3cSUM")
        self.assertEqual(main._csv("\uff40SUM"), "'\uff40SUM")
        self.assertEqual(main._csv("\u208b1+2"), "'\u208b1+2")
        self.assertEqual(main._csv("\u02d71+2"), "'\u02d71+2")
        self.assertEqual(main._csv("\u2e3a1+2"), "'\u2e3a1+2")
        self.assertEqual(main._csv("\u2e3b1+2"), "'\u2e3b1+2")
        self.assertEqual(main._csv("\u0300=1+1"), "'\u0300=1+1")
        self.assertEqual(main._csv("\u0600=1+1"), "'\u0600=1+1")
        self.assertEqual(main._csv("\U000e0020=1+1"), "'\U000e0020=1+1")
        # Word hyphens and minus/plus lookalikes that do not NFKC to ASCII.
        self.assertEqual(main._csv("\u20101+2"), "'\u20101+2")
        self.assertEqual(main._csv("\u20111+2"), "'\u20111+2")
        self.assertEqual(main._csv("\u00b1cmd"), "'\u00b1cmd")
        self.assertEqual(main._csv("\u20521+2"), "'\u20521+2")
        self.assertEqual(main._csv("\u2216SUM"), "'\u2216SUM")
        # C0 controls and reverse-solidus / pipe lookalikes (no NFKC to ASCII).
        self.assertEqual(main._csv("\x1b=1+1"), "'\x1b=1+1")
        self.assertEqual(main._csv("\x1c=SUM"), "'\x1c=SUM")
        self.assertEqual(main._csv("\x7f=cmd"), "'\x7f=cmd")
        self.assertEqual(main._csv("\u29f5SUM"), "'\u29f5SUM")
        self.assertEqual(main._csv("\u29f9SUM"), "'\u29f9SUM")
        self.assertEqual(main._csv("\u2016cmd"), "'\u2016cmd")
        self.assertEqual(main._csv("\u01c0cmd"), "'\u01c0cmd")
        self.assertEqual(main._csv("\u01c1cmd"), "'\u01c1cmd")
        self.assertEqual(main._csv("\u2225cmd"), "'\u2225cmd")
        self.assertEqual(main._csv("\u00a6cmd"), "'\u00a6cmd")
        self.assertEqual(main._csv("\u2223cmd"), "'\u2223cmd")
        self.assertEqual(main._csv("\u23d0cmd"), "'\u23d0cmd")
        self.assertEqual(main._csv("\u2502cmd"), "'\u2502cmd")
        self.assertEqual(main._csv("\u2503cmd"), "'\u2503cmd")
        self.assertEqual(main._csv("\u2758cmd"), "'\u2758cmd")
        self.assertEqual(main._csv("\u237fcmd"), "'\u237fcmd")
        # Script / bullet hyphens, colon-equals, reversed prime (grave lookalike).
        self.assertEqual(main._csv("\u20431+2"), "'\u20431+2")
        self.assertEqual(main._csv("\u058a1+2"), "'\u058a1+2")
        self.assertEqual(main._csv("\u14001+2"), "'\u14001+2")
        self.assertEqual(main._csv("\u1806cmd"), "'\u1806cmd")
        self.assertEqual(main._csv("\u2254cmd"), "'\u2254cmd")
        self.assertEqual(main._csv("\u2035SUM"), "'\u2035SUM")
        # Hyphen / dash / grave lookalikes that do not NFKC to ASCII leads.
        self.assertEqual(main._csv("\u2e171+2"), "'\u2e171+2")
        self.assertEqual(main._csv("\u2e401+2"), "'\u2e401+2")
        self.assertEqual(main._csv("\u05be1+2"), "'\u05be1+2")
        self.assertEqual(main._csv("\u301c1+2"), "'\u301c1+2")
        self.assertEqual(main._csv("\u30301+2"), "'\u30301+2")
        self.assertEqual(main._csv("\u02cbSUM"), "'\u02cbSUM")
        self.assertEqual(main._csv("\u02ceSUM"), "'\u02ceSUM")
        self.assertEqual(main._csv("\u2032SUM"), "'\u2032SUM")

    def test_discover_memberships_uses_collection_group_not_tenant_scan(self):
        client = MagicMock()
        user_snap = MagicMock()
        user_snap.exists = True
        user_snap.to_dict.return_value = {"memberships": [{"tenantId": "t1"}]}
        missing = MagicMock()
        missing.exists = False
        extra = MagicMock()
        extra.reference.parent.parent.id = "t21"

        def collection(name):
            col = MagicMock()
            if name == "users":
                col.document.return_value.get.return_value = user_snap
            elif name == "emailIndex":
                col.document.return_value.get.return_value = missing
            elif name == "tenants":
                self.fail("must not scan tenants")
            return col

        def collection_group(name):
            cg = MagicMock()
            if name == "members":
                cg.where.return_value.stream.return_value = [extra]
            else:
                cg.where.return_value.stream.return_value = []
            return cg

        client.collection.side_effect = collection
        client.collection_group.side_effect = collection_group
        self.assertEqual(
            helpers.discover_membership_tenant_ids(client, "u1", "ada@paper.test"),
            ["t1", "t21"],
        )

    @patch("helpers.require_active_member")
    @patch("helpers.day_minutes", return_value=1410)
    def test_save_entry_rejects_over_quota_and_ignores_client_lock(
        self, _mins, require_member
    ):
        require_member.return_value = {
            "timezone": "UTC",
            "role": "admin",
            "assignedProjectIds": [],
        }
        now = datetime(2026, 9, 1, 15, tzinfo=timezone.utc)
        active = MagicMock()
        active.exists = True
        active.to_dict.return_value = {"active": True, "name": "Core"}
        unlock = MagicMock()
        unlock.exists = False
        entry_ref = MagicMock()
        entry_ref.id = "e9"
        tenant = MagicMock()

        def col(name):
            c = MagicMock()
            if name == "projects":
                c.document.return_value.get.return_value = active
                c.document.return_value.collection.return_value.document.return_value.get.return_value = (
                    active
                )
            elif name == "dayUnlocks":
                c.document.return_value.get.return_value = unlock
            elif name == "entries":
                c.document.return_value = entry_ref
            return c

        tenant.collection.side_effect = col
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant
        payload = {
            "tenantId": "t1",
            "workDate": "2026-09-01",
            "projectId": "p1",
            "categoryId": "c1",
            "projectName": "Core",
            "categoryName": "Build",
            "description": "Hours",
            "durationMinutes": 60,
            "editableUntil": "2099-01-01T00:00:00Z",
        }
        with self.assertRaises(https_fn.HttpsError) as raised:
            helpers.apply_save_entry(client, "u1", payload, now=now)
        self.assertEqual(raised.exception.message, helpers.DAY_TOO_LONG_MESSAGE)

        with patch("helpers.day_minutes", return_value=0):
            out = helpers.apply_save_entry(client, "u1", payload, now=now)
        self.assertEqual(out["entryId"], "e9")
        body = written_doc(client, entry_ref)
        self.assertEqual(
            body["editableUntil"],
            helpers.editable_until_utc(date(2026, 9, 1), "UTC"),
        )
        self.assertNotEqual(body["editableUntil"], payload["editableUntil"])
        guard_bodies = [
            call.args[1]
            for call in client.transaction.return_value.set.call_args_list
            if call.args and call.args[0] is not entry_ref
        ]
        self.assertEqual(len(guard_bodies), 1)
        self.assertEqual(guard_bodies[0]["uid"], "u1")
        self.assertEqual(guard_bodies[0]["workDate"], "2026-09-01")

        payload["workDate"] = "2099-01-01"
        with self.assertRaises(https_fn.HttpsError) as future:
            helpers.apply_save_entry(client, "u1", payload, now=now)
        self.assertEqual(future.exception.message, helpers.FUTURE_DAY_MESSAGE)

    def test_trusted_lock_prefers_an_active_unlock(self):
        work = date(2026, 8, 30)
        trusted = helpers.editable_until_utc(work, "UTC")
        later = trusted + timedelta(hours=10)
        self.assertEqual(helpers.trusted_lock_until(work, "UTC", None), trusted)
        self.assertEqual(helpers.trusted_lock_until(work, "UTC", later), later)
        self.assertFalse(
            helpers.entry_is_open(trusted, None, trusted + timedelta(minutes=1))
        )
        self.assertTrue(
            helpers.entry_is_open(trusted, later, trusted + timedelta(minutes=1))
        )

    def test_unlock_window_is_twenty_four_hours(self):
        self.assertEqual(helpers.UNLOCK_WINDOW, timedelta(hours=24))

    def test_unlock_until_requires_matching_worker_and_date(self):
        until = datetime(2026, 9, 8, 12, tzinfo=timezone.utc)
        snap = MagicMock()
        snap.exists = True
        snap.to_dict.return_value = {
            "uid": "u1",
            "workDate": "2026-08-30",
            "unlockedUntil": until,
        }
        client = MagicMock()
        (
            client.collection.return_value.document.return_value.collection.return_value.document.return_value.get.return_value
        ) = snap
        self.assertEqual(
            helpers.unlock_until_utc(client, "t1", "u1", "2026-08-30"),
            until,
        )
        snap.to_dict.return_value["uid"] = "other"
        self.assertIsNone(helpers.unlock_until_utc(client, "t1", "u1", "2026-08-30"))
        snap.to_dict.return_value["uid"] = "u1"
        snap.to_dict.return_value["workDate"] = "2026-08-29"
        self.assertIsNone(helpers.unlock_until_utc(client, "t1", "u1", "2026-08-30"))

    def test_unlock_does_not_open_the_day_after_twenty_four_hours(self):
        noon = datetime(2026, 8, 31, 12, tzinfo=timezone.utc)
        unlocked_at = datetime(2026, 9, 7, 10, tzinfo=timezone.utc)
        until = unlocked_at + helpers.UNLOCK_WINDOW
        self.assertTrue(helpers.entry_is_open(noon, until, unlocked_at))
        self.assertTrue(
            helpers.entry_is_open(noon, until, until - timedelta(seconds=1))
        )
        self.assertFalse(helpers.entry_is_open(noon, until, until))
        self.assertFalse(
            helpers.entry_is_open(noon, until, until + timedelta(seconds=1))
        )

    @patch("helpers.require_active_member")
    @patch("helpers.day_minutes", return_value=0)
    def test_save_entry_unlock_is_that_worker_date_and_twenty_four_hours(
        self, _mins, require_member
    ):
        require_member.return_value = {
            "timezone": "UTC",
            "role": "worker",
            "assignedProjectIds": ["p1"],
        }
        unlocked_at = datetime(2026, 9, 7, 10, tzinfo=timezone.utc)
        until = unlocked_at + helpers.UNLOCK_WINDOW
        noon = datetime(2026, 8, 31, 12, tzinfo=timezone.utc)
        existing = MagicMock()
        existing.exists = True
        existing.to_dict.return_value = {
            "uid": "u1",
            "workDate": "2026-08-30",
            "editableUntil": noon,
            "createdAt": noon,
        }
        active = MagicMock()
        active.exists = True
        active.to_dict.return_value = {"active": True, "name": "Core"}
        unlock = MagicMock()
        unlock.exists = True
        unlock.to_dict.return_value = {
            "uid": "u1",
            "workDate": "2026-08-30",
            "unlockedUntil": until,
        }
        entry_ref = MagicMock()
        tenant = MagicMock()

        def col(name):
            c = MagicMock()
            if name == "projects":
                c.document.return_value.get.return_value = active
                c.document.return_value.collection.return_value.document.return_value.get.return_value = (
                    active
                )
            elif name == "dayUnlocks":
                c.document.return_value.get.return_value = unlock
            elif name == "entries":
                c.document.return_value = entry_ref
                entry_ref.get.return_value = existing
            return c

        tenant.collection.side_effect = col
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant
        payload = {
            "tenantId": "t1",
            "entryId": "e1",
            "workDate": "2026-08-30",
            "projectId": "p1",
            "categoryId": "c1",
            "projectName": "Core",
            "categoryName": "Build",
            "description": "Hours",
            "durationMinutes": 60,
        }
        helpers.apply_save_entry(
            client, "u1", payload, now=unlocked_at + timedelta(hours=1)
        )
        self.assertEqual(written_doc(client, entry_ref)["durationMinutes"], 60)

        with self.assertRaises(https_fn.HttpsError) as expired:
            helpers.apply_save_entry(client, "u1", payload, now=until)
        self.assertEqual(expired.exception.message, helpers.DAY_LOCKED_MESSAGE)

        unlock.to_dict.return_value["uid"] = "other"
        with self.assertRaises(https_fn.HttpsError) as other_worker:
            helpers.apply_save_entry(
                client, "u1", payload, now=unlocked_at + timedelta(hours=1)
            )
        self.assertEqual(other_worker.exception.message, helpers.DAY_LOCKED_MESSAGE)

        unlock.to_dict.return_value["uid"] = "u1"
        unlock.to_dict.return_value["workDate"] = "2026-08-29"
        with self.assertRaises(https_fn.HttpsError) as other_day:
            helpers.apply_save_entry(
                client, "u1", payload, now=unlocked_at + timedelta(hours=1)
            )
        self.assertEqual(other_day.exception.message, helpers.DAY_LOCKED_MESSAGE)

    @patch("helpers.require_active_member")
    def test_delete_entry_uses_current_member_timezone(self, require_member):
        require_member.return_value = {
            "timezone": "America/Los_Angeles",
            "role": "worker",
            "assignedProjectIds": ["p1"],
        }
        # 8 Sep 03:00 UTC is still 7 Sep in Los Angeles (open) but 8 Sep in
        # UTC, the eighth day after 31 Aug (locked).
        now = datetime(2026, 9, 8, 3, tzinfo=timezone.utc)
        existing = MagicMock()
        existing.exists = True
        existing.to_dict.return_value = {
            "uid": "u1",
            "workDate": "2026-08-31",
            "editableUntil": datetime(2026, 9, 2, tzinfo=timezone.utc),
        }
        unlock = MagicMock()
        unlock.exists = False
        entry_ref = MagicMock()
        entry_ref.get.return_value = existing
        tenant = MagicMock()

        def col(name):
            c = MagicMock()
            if name == "dayUnlocks":
                c.document.return_value.get.return_value = unlock
            elif name == "entries":
                c.document.return_value = entry_ref
            return c

        tenant.collection.side_effect = col
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant
        out = helpers.apply_delete_entry(
            client, "u1", {"tenantId": "t1", "entryId": "e1"}, now=now
        )
        self.assertEqual(out, {"ok": True})
        client.transaction.return_value.delete.assert_not_called()
        client.transaction.return_value.update.assert_called_once()
        upd_args, _ = client.transaction.return_value.update.call_args
        self.assertEqual(upd_args[0], entry_ref)
        self.assertIn("deletedAt", upd_args[1])
        self.assertTrue(client.transaction.return_value.set.called)
        client.transaction.return_value.get.assert_called()

        require_member.return_value["timezone"] = "UTC"
        with self.assertRaises(https_fn.HttpsError) as locked:
            helpers.apply_delete_entry(
                client, "u1", {"tenantId": "t1", "entryId": "e1"}, now=now
            )
        self.assertEqual(locked.exception.message, helpers.DAY_LOCKED_MESSAGE)

    def test_entry_is_deleted_matches_deletedAt(self):
        self.assertFalse(helpers.entry_is_deleted(None))
        self.assertFalse(helpers.entry_is_deleted({}))
        self.assertFalse(helpers.entry_is_deleted({"durationMinutes": 60}))
        self.assertTrue(
            helpers.entry_is_deleted(
                {"durationMinutes": 60, "deletedAt": datetime.now(timezone.utc)}
            )
        )

    def test_day_minutes_skips_soft_deleted_rows(self):
        keep = MagicMock()
        keep.id = "keep"
        keep.to_dict.return_value = {"durationMinutes": 60}
        gone = MagicMock()
        gone.id = "gone"
        gone.to_dict.return_value = {
            "durationMinutes": 480,
            "deletedAt": datetime.now(timezone.utc),
        }
        transaction = MagicMock()
        transaction.get.return_value = [keep, gone]
        total = helpers.day_minutes(
            MagicMock(), "t1", "u1", "2026-09-01", transaction=transaction
        )
        self.assertEqual(total, 60)

    def test_day_minutes_reads_through_the_transaction(self):
        doc = MagicMock()
        doc.id = "e1"
        doc.to_dict.return_value = {"durationMinutes": 60}
        transaction = MagicMock()
        transaction.get.return_value = [doc]
        client = MagicMock()
        total = helpers.day_minutes(
            client, "t1", "u1", "2026-09-01", transaction=transaction
        )
        self.assertEqual(total, 60)
        transaction.get.assert_called_once()

    def test_day_minutes_skips_the_row_being_edited(self):
        keep = MagicMock()
        keep.id = "keep"
        keep.to_dict.return_value = {"durationMinutes": 60}
        edit = MagicMock()
        edit.id = "edit"
        edit.to_dict.return_value = {"durationMinutes": 90}
        client = MagicMock()
        stream = (
            client.collection.return_value.document.return_value.collection.return_value.where.return_value.where.return_value.stream
        )
        stream.return_value = [keep, edit]
        self.assertEqual(
            helpers.day_minutes(client, "t1", "u1", "2026-09-01", exclude_id="edit"),
            60,
        )
        stream.assert_called_once()

    def test_day_save_ref_is_per_worker_and_date(self):
        client = MagicMock()
        helpers.day_save_ref(client, "t1", "u1", "2026-09-01")
        client.collection.assert_called_with("tenants")
        client.collection.return_value.document.assert_called_with("t1")
        client.collection.return_value.document.return_value.collection.assert_called_with(
            "daySaves"
        )
        client.collection.return_value.document.return_value.collection.return_value.document.assert_called_with(
            "u1_2026-09-01"
        )

    def test_delete_entry_requires_ids_and_own_row(self):
        with self.assertRaises(https_fn.HttpsError) as missing:
            helpers.apply_delete_entry(MagicMock(), "u1", {})
        self.assertIn("tenantId and entryId", missing.exception.message)

        require = MagicMock()
        require.return_value = {"timezone": "UTC", "role": "worker"}
        missing_row = MagicMock()
        missing_row.exists = False
        client = MagicMock()
        (
            client.collection.return_value.document.return_value.collection.return_value.document.return_value.get.return_value
        ) = missing_row
        with patch("helpers.require_active_member", require):
            with self.assertRaises(https_fn.HttpsError) as absent:
                helpers.apply_delete_entry(
                    client, "u1", {"tenantId": "t1", "entryId": "e1"}
                )
        self.assertEqual(absent.exception.message, "Entry not found.")

        existing = MagicMock()
        existing.exists = True
        existing.to_dict.return_value = {"uid": "other", "workDate": "2026-09-01"}
        (
            client.collection.return_value.document.return_value.collection.return_value.document.return_value.get.return_value
        ) = existing
        with patch("helpers.require_active_member", require):
            with self.assertRaises(https_fn.HttpsError) as stolen:
                helpers.apply_delete_entry(
                    client, "u1", {"tenantId": "t1", "entryId": "e1"}
                )
        self.assertEqual(stolen.exception.message, "Own entries only.")

    @patch("helpers.require_active_member")
    def test_delete_entry_honours_an_active_unlock(self, require_member):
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
            "editableUntil": datetime(2026, 9, 1, tzinfo=timezone.utc),
        }
        unlock = MagicMock()
        unlock.exists = True
        unlock.to_dict.return_value = {
            "uid": "u1",
            "workDate": "2026-08-30",
            "unlockedUntil": until,
        }
        entry_ref = MagicMock()
        entry_ref.get.return_value = existing
        tenant = MagicMock()

        def col(name):
            c = MagicMock()
            if name == "dayUnlocks":
                c.document.return_value.get.return_value = unlock
            elif name == "entries":
                c.document.return_value = entry_ref
            return c

        tenant.collection.side_effect = col
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant
        out = helpers.apply_delete_entry(
            client,
            "u1",
            {"tenantId": "t1", "entryId": "e1"},
            now=unlocked_at + timedelta(hours=1),
        )
        self.assertEqual(out, {"ok": True})
        client.transaction.return_value.delete.assert_not_called()
        client.transaction.return_value.update.assert_called_once()
        upd_args, _ = client.transaction.return_value.update.call_args
        self.assertEqual(upd_args[0], entry_ref)
        self.assertIn("deletedAt", upd_args[1])

    @patch("helpers.require_active_member")
    @patch("helpers.day_minutes", return_value=0)
    def test_save_entry_does_not_recreate_a_deleted_row(self, _mins, require_member):
        require_member.return_value = {
            "timezone": "UTC",
            "role": "admin",
            "assignedProjectIds": [],
        }
        now = datetime(2026, 9, 1, 15, tzinfo=timezone.utc)
        existing = MagicMock()
        existing.exists = True
        existing.to_dict.return_value = {
            "uid": "u1",
            "workDate": "2026-09-01",
            "createdAt": now,
        }
        gone = MagicMock()
        gone.exists = False
        active = MagicMock()
        active.exists = True
        active.to_dict.return_value = {"active": True, "name": "Ledger"}
        unlock = MagicMock()
        unlock.exists = False
        entry_ref = MagicMock()
        entry_ref.get.side_effect = [existing, gone]
        tenant = MagicMock()

        def col(name):
            c = MagicMock()
            if name == "projects":
                c.document.return_value.get.return_value = active
                c.document.return_value.collection.return_value.document.return_value.get.return_value = (
                    active
                )
            elif name == "dayUnlocks":
                c.document.return_value.get.return_value = unlock
            elif name == "entries":
                c.document.return_value = entry_ref
            return c

        tenant.collection.side_effect = col
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant
        with self.assertRaises(https_fn.HttpsError) as raised:
            helpers.apply_save_entry(
                client,
                "u1",
                {
                    "tenantId": "t1",
                    "entryId": "e1",
                    "workDate": "2026-09-01",
                    "projectId": "p1",
                    "categoryId": "c1",
                    "projectName": "Core",
                    "categoryName": "Build",
                    "description": "Hours",
                    "durationMinutes": 60,
                },
                now=now,
            )
        self.assertEqual(raised.exception.message, "Entry not found.")
        client.transaction.return_value.set.assert_not_called()

    @patch("helpers.require_active_member")
    @patch("helpers.day_minutes", return_value=0)
    def test_save_entry_stores_names_from_the_project_docs(self, _mins, require_member):
        require_member.return_value = {
            "timezone": "UTC",
            "role": "admin",
            "assignedProjectIds": [],
        }
        now = datetime(2026, 9, 1, 15, tzinfo=timezone.utc)
        project = MagicMock()
        project.exists = True
        project.to_dict.return_value = {"active": True, "name": "Ledger"}
        category = MagicMock()
        category.exists = True
        category.to_dict.return_value = {"active": True, "name": "Review"}
        unlock = MagicMock()
        unlock.exists = False
        entry_ref = MagicMock()
        entry_ref.id = "e9"
        tenant = MagicMock()

        def col(name):
            c = MagicMock()
            if name == "projects":
                c.document.return_value.get.return_value = project
                c.document.return_value.collection.return_value.document.return_value.get.return_value = (
                    category
                )
            elif name == "dayUnlocks":
                c.document.return_value.get.return_value = unlock
            elif name == "entries":
                c.document.return_value = entry_ref
            return c

        tenant.collection.side_effect = col
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant
        helpers.apply_save_entry(
            client,
            "u1",
            {
                "tenantId": "t1",
                "workDate": "2026-09-01",
                "projectId": "p1",
                "categoryId": "c1",
                "projectName": "Spoofed",
                "categoryName": "Also spoofed",
                "description": "Hours",
                "durationMinutes": 60,
            },
            now=now,
        )
        body = written_doc(client, entry_ref)
        self.assertEqual(body["projectName"], "Ledger")
        self.assertEqual(body["categoryName"], "Review")

    @patch("helpers.require_active_member")
    @patch("helpers.day_minutes", return_value=0)
    def test_save_entry_refuses_blank_catalog_names(self, _mins, require_member):
        require_member.return_value = {
            "timezone": "UTC",
            "role": "admin",
            "assignedProjectIds": [],
        }
        now = datetime(2026, 9, 1, 15, tzinfo=timezone.utc)
        project = MagicMock()
        project.exists = True
        project.to_dict.return_value = {"active": True, "name": ""}
        category = MagicMock()
        category.exists = True
        category.to_dict.return_value = {"active": True, "name": "Review"}
        unlock = MagicMock()
        unlock.exists = False
        tenant = MagicMock()

        def col(name):
            c = MagicMock()
            if name == "projects":
                c.document.return_value.get.return_value = project
                c.document.return_value.collection.return_value.document.return_value.get.return_value = (
                    category
                )
            elif name == "dayUnlocks":
                c.document.return_value.get.return_value = unlock
            return c

        tenant.collection.side_effect = col
        client = MagicMock()
        client.collection.return_value.document.return_value = tenant
        with self.assertRaises(https_fn.HttpsError) as raised:
            helpers.apply_save_entry(
                client,
                "u1",
                {
                    "tenantId": "t1",
                    "workDate": "2026-09-01",
                    "projectId": "p1",
                    "categoryId": "c1",
                    "projectName": "Spoofed",
                    "categoryName": "Also spoofed",
                    "description": "Hours",
                    "durationMinutes": 60,
                },
                now=now,
            )
        self.assertEqual(
            raised.exception.message,
            "Project, category, and description are required.",
        )
        client.transaction.return_value.set.assert_not_called()


if __name__ == "__main__":
    unittest.main()


class AnonymiseMembershipPiiTests(unittest.TestCase):
    def test_placeholder_is_random_and_well_formed(self):
        a, b = helpers.deleted_user_email(), helpers.deleted_user_email()
        self.assertNotEqual(a, b)
        self.assertRegex(a, r"^deleted_user_[0-9a-f]{32}@deleted\.com$")

    def test_keeps_entries_and_replaces_identity(self):
        client = MagicMock()
        tenant = client.collection.return_value.document.return_value
        member = MagicMock()
        member.get.return_value.exists = True
        audit_row = MagicMock()

        def sub(name):
            col = MagicMock()
            if name == "members":
                col.document.return_value = member
            if name == "unlockAudit":
                col.where.return_value.stream.return_value = [audit_row]
            return col

        tenant.collection.side_effect = sub
        helpers.anonymise_membership_pii(client, "t1", "u1", "A@x.com", "p@deleted.com")
        upd = member.update.call_args.args[0]
        self.assertEqual(upd["email"], "p@deleted.com")
        self.assertEqual(upd["displayName"], helpers.DELETED_USER_NAME)
        self.assertEqual(upd["status"], "deactivated")
        self.assertIn("photoURL", upd)
        member.delete.assert_not_called()
        names = [c.args[0] for c in tenant.collection.call_args_list]
        self.assertNotIn("entries", names)
        audit_row.reference.update.assert_any_call({"workerEmail": "p@deleted.com"})
        audit_row.reference.update.assert_any_call({"unlockedByEmail": "p@deleted.com"})
