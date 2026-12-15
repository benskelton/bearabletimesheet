"""Invite mail: Resend payload, and a failed send must keep the invite."""

from __future__ import annotations

import os
import unittest
from datetime import datetime
from unittest.mock import MagicMock, patch

import invite_mail
from firebase_functions import https_fn

import main
from test_callables import _fn, _req


def _invite_client(name="Paper Co", slug="paper-co-tenant"):
    tenant_snap = MagicMock()
    tenant_snap.exists = True
    tenant_snap.to_dict.return_value = {
        "name": name,
        "status": "active",
        "slug": slug,
    }
    tenant_ref = MagicMock()
    tenant_ref.get.return_value = tenant_snap
    client = MagicMock()
    client.collection.return_value.document.return_value = tenant_ref
    return client, tenant_ref


class InviteMailTest(unittest.TestCase):
    def tearDown(self):
        os.environ.pop("RESEND_API_KEY", None)

    def test_send_uses_contact_address_and_workspace_link(self):
        os.environ["RESEND_API_KEY"] = "test-key-not-a-secret"
        seen = {}

        def sender(payload):
            seen.update(payload)
            return {"id": "email_test"}

        url = "https://bearabletimesheet.com/login?workspace=paper-co-tenant"
        ok = invite_mail.send_invite_email(
            to_email="new@paper.test",
            workspace_name="Paper Co",
            invite_url=url,
            sender=sender,
        )
        self.assertTrue(ok)
        self.assertEqual(seen["from"], "contact@bearabletimesheet.com")
        self.assertEqual(seen["to"], "new@paper.test")
        self.assertEqual(seen["subject"], "Paper Co invitation to Bearable Timesheet.")
        self.assertIn("https://bearabletimesheet.com", seen["html"])
        self.assertIn("?workspace=paper-co-tenant", seen["html"])
        self.assertNotIn("test-key-not-a-secret", seen["html"])
        self.assertNotIn("<script", seen["html"])

    def test_subject_uses_workspace_name_or_fallback(self):
        self.assertEqual(
            invite_mail.invite_subject("Paper Co"),
            "Paper Co invitation to Bearable Timesheet.",
        )
        self.assertEqual(
            invite_mail.invite_subject("  "),
            "Workspace invitation to Bearable Timesheet.",
        )
        self.assertEqual(
            invite_mail.invite_subject(""),
            "Workspace invitation to Bearable Timesheet.",
        )
        self.assertEqual(
            invite_mail.invite_subject("Paper\nCo"),
            "Paper Co invitation to Bearable Timesheet.",
        )

    def test_send_failure_returns_false(self):
        os.environ["RESEND_API_KEY"] = "test-key-not-a-secret"

        def sender(_payload):
            raise RuntimeError("resend down")

        ok = invite_mail.send_invite_email(
            to_email="new@paper.test",
            workspace_name="Paper Co",
            invite_url="https://bearabletimesheet.com/login?workspace=paper-co",
            sender=sender,
        )
        self.assertFalse(ok)

    def test_missing_key_does_not_send(self):
        os.environ.pop("RESEND_API_KEY", None)
        called = {"n": 0}

        def sender(_payload):
            called["n"] += 1

        ok = invite_mail.send_invite_email(
            to_email="new@paper.test",
            workspace_name="Paper",
            invite_url="https://bearabletimesheet.com",
            sender=sender,
        )
        self.assertFalse(ok)
        self.assertEqual(called["n"], 0)

    def test_html_mentions_the_30_days(self):
        html = invite_mail.invite_html(
            workspace_name="Paper", invite_url="https://bearabletimesheet.com"
        )
        self.assertIn("within 30 days", html)
        self.assertNotIn("\u2014", html)

    def test_html_escapes_workspace_name(self):
        html = invite_mail.invite_html(
            workspace_name='<b>A & B</b>',
            invite_url="https://bearabletimesheet.com/login?workspace=ab",
        )
        self.assertIn("&lt;b&gt;A &amp; B&lt;/b&gt;", html)
        self.assertNotIn("<b>", html)

    @patch("main.sync_primary_admin_uid")
    @patch("main.upsert_user_membership")
    @patch("main.guard_known_member_invite")
    @patch("main.workspace_default_timezone", return_value="UTC")
    @patch("main.upsert_email_index_pending")
    @patch("main.read_email_index")
    @patch("main.refuse_if_duplicate_invite")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.send_invite_email", return_value=True)
    @patch("main.db")
    def test_pending_invite_sends_with_workspace_query(
        self,
        db,
        send,
        _admin,
        _rate,
        _dup,
        read_index,
        write_index,
        _tz,
        _guard,
        _upsert,
        _sync,
    ):
        client, tenant_ref = _invite_client()
        db.return_value = client
        read_index.return_value = (None, {})
        out = _fn(main.invite_member)(
            _req(
                data={
                    "tenantId": "t1",
                    "email": "New@Paper.test",
                    "role": "worker",
                    "assignedProjectIds": [],
                }
            )
        )
        self.assertTrue(out["ok"])
        self.assertTrue(out["emailSent"])
        self.assertIn("?workspace=", out["inviteUrl"])
        send.assert_called_once()
        kwargs = send.call_args.kwargs
        self.assertEqual(kwargs["to_email"], "new@paper.test")
        self.assertEqual(kwargs["workspace_name"], "Paper Co")
        self.assertIn("https://bearabletimesheet.com", kwargs["invite_url"])
        self.assertIn("?workspace=paper-co-tenant", kwargs["invite_url"])
        tenant_ref.collection.return_value.document.return_value.set.assert_called()
        write_index.assert_called_once()
        stored = tenant_ref.collection.return_value.document.return_value.set.call_args.args[0]
        self.assertEqual(stored["status"], "pending")

    @patch("main.upsert_email_index_pending")
    @patch("main.read_email_index", return_value=(None, {}))
    @patch("main.refuse_if_duplicate_invite")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.send_invite_email", side_effect=RuntimeError("resend down"))
    @patch("main.db")
    def test_send_failure_still_leaves_the_invite(
        self, db, send, _admin, _rate, _dup, _read, write_index
    ):
        client, tenant_ref = _invite_client()
        db.return_value = client
        out = _fn(main.invite_member)(
            _req(
                data={
                    "tenantId": "t1",
                    "email": "new@paper.test",
                    "role": "worker",
                    "assignedProjectIds": [],
                }
            )
        )
        self.assertTrue(out["ok"])
        self.assertFalse(out["emailSent"])
        send.assert_called_once()
        set_mock = tenant_ref.collection.return_value.document.return_value.set
        set_mock.assert_called()
        stored = set_mock.call_args.args[0]
        self.assertEqual(stored["status"], "pending")
        self.assertEqual(stored["email"], "new@paper.test")
        write_index.assert_called_once()
        # Nothing deletes the invite when mail fails.
        tenant_ref.collection.return_value.document.return_value.delete.assert_not_called()

    @patch("main.sync_primary_admin_uid")
    @patch("main.upsert_user_membership")
    @patch("main.guard_known_member_invite")
    @patch("main.workspace_default_timezone", return_value="UTC")
    @patch("main.drop_email_index_pending")
    @patch("main.read_email_index", return_value=(None, {"uid": "u9"}))
    @patch("main.refuse_if_duplicate_invite")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.send_invite_email", return_value=True)
    @patch("main.db")
    def test_known_account_sends_after_joining(
        self,
        db,
        send,
        _admin,
        _rate,
        _dup,
        _read,
        _write,
        _tz,
        _guard,
        _upsert,
        _sync,
    ):
        client, _tenant_ref = _invite_client()
        db.return_value = client
        payload = {
            "tenantId": "t1",
            "email": "known@paper.test",
            "role": "worker",
            "assignedProjectIds": [],
        }
        out = _fn(main.invite_member)(_req(data=payload))
        self.assertTrue(out["ok"])
        self.assertTrue(out["emailSent"])
        send.assert_called_once()
        self.assertEqual(send.call_args.kwargs["to_email"], "known@paper.test")
        self.assertEqual(send.call_args.kwargs["workspace_name"], "Paper Co")
        _write.assert_called_once()
        self.assertEqual(_write.call_args.args[1], "known@paper.test")
        self.assertEqual(_write.call_args.args[2], "t1")
        self.assertEqual(_write.call_args.kwargs["uid"], "u9")
        # A failed send still leaves the join in place.
        send.return_value = False
        send.reset_mock()
        _write.reset_mock()
        out = _fn(main.invite_member)(_req(data=payload))
        self.assertTrue(out["ok"])
        self.assertFalse(out["emailSent"])
        send.assert_called_once()
        _write.assert_called_once()


    @patch("main.upsert_user_membership")
    @patch("main.upsert_email_index_pending")
    @patch("main.read_email_index")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.send_invite_email", return_value=True)
    @patch("main.db")
    def test_resend_refreshes_pending_and_does_not_add_a_member(
        self, db, send, _admin, _rate, read_index, write_index, upsert
    ):
        client, _tenant_ref = _invite_client()
        db.return_value = client
        invite_doc = _tenant_ref.collection.return_value.document.return_value
        snap = MagicMock()
        snap.exists = True
        snap.to_dict.return_value = {
            "email": "new@paper.test",
            "role": "worker",
            "status": "pending",
            "assignedProjectIds": ["p1"],
            "expectedMinutes": {"mon": 480},
            "invitedBy": "admin-1",
            "createdAt": "then",
        }
        invite_doc.get.return_value = snap
        read_index.return_value = (
            None,
            {
                "uid": "u9",
                "pending": [
                    {"tenantId": "t1", "role": "worker"},
                    {"tenantId": "t1", "role": "admin"},
                    {"tenantId": "other", "role": "worker"},
                ],
            },
        )
        out = _fn(main.resend_invite)(
            _req(data={"tenantId": "t1", "email": "New@Paper.test"})
        )
        self.assertTrue(out["ok"])
        self.assertTrue(out["emailSent"])
        self.assertIn("?workspace=paper-co-tenant", out["inviteUrl"])
        send.assert_called_once()
        kwargs = send.call_args.kwargs
        self.assertEqual(kwargs["to_email"], "new@paper.test")
        self.assertEqual(kwargs["workspace_name"], "Paper Co")
        self.assertIn("?workspace=paper-co-tenant", kwargs["invite_url"])
        upsert.assert_not_called()
        stored = invite_doc.set.call_args.args[0]
        self.assertEqual(stored["status"], "pending")
        self.assertEqual(stored["role"], "worker")
        self.assertEqual(stored["assignedProjectIds"], ["p1"])
        self.assertEqual(stored["invitedBy"], "admin-1")
        # Resend restarts the 30 days on both records.
        self.assertIsInstance(stored["createdAt"], datetime)
        self.assertNotEqual(stored["createdAt"], "then")
        self.assertTrue(invite_doc.set.call_args.kwargs.get("merge"))
        invite_doc.delete.assert_not_called()
        row = write_index.call_args.args[3]
        self.assertEqual(row["tenantId"], "t1")
        self.assertEqual(row["role"], "worker")

    @patch("main.upsert_user_membership")
    @patch("main.upsert_email_index_pending")
    @patch("main.read_email_index", return_value=(None, {}))
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.send_invite_email", side_effect=RuntimeError("resend down"))
    @patch("main.db")
    def test_resend_keeps_invite_when_mail_fails(
        self, db, send, _admin, _rate, _read, write_index, upsert
    ):
        client, tenant_ref = _invite_client()
        db.return_value = client
        invite_doc = tenant_ref.collection.return_value.document.return_value
        snap = MagicMock()
        snap.exists = True
        snap.to_dict.return_value = {
            "email": "new@paper.test",
            "role": "admin",
            "status": "pending",
            "assignedProjectIds": [],
        }
        invite_doc.get.return_value = snap
        out = _fn(main.resend_invite)(
            _req(data={"tenantId": "t1", "email": "new@paper.test"})
        )
        self.assertTrue(out["ok"])
        self.assertFalse(out["emailSent"])
        send.assert_called_once()
        stored = invite_doc.set.call_args.args[0]
        self.assertEqual(stored["status"], "pending")
        invite_doc.delete.assert_not_called()
        write_index.assert_called_once()
        upsert.assert_not_called()

    @patch("main.upsert_user_membership")
    @patch("main.upsert_email_index_pending")
    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.send_invite_email", return_value=True)
    @patch("main.db")
    def test_resend_refuses_when_invite_is_not_pending(
        self, db, send, _admin, _rate, write_index, upsert
    ):
        client, tenant_ref = _invite_client()
        db.return_value = client
        invite_doc = tenant_ref.collection.return_value.document.return_value
        snap = MagicMock()
        snap.exists = False
        snap.to_dict.return_value = {}
        invite_doc.get.return_value = snap
        with self.assertRaises(https_fn.HttpsError) as raised:
            _fn(main.resend_invite)(
                _req(data={"tenantId": "t1", "email": "new@paper.test"})
            )
        self.assertEqual(raised.exception.code, https_fn.FunctionsErrorCode.INVALID_ARGUMENT)
        self.assertIn("not pending", raised.exception.message)
        send.assert_not_called()
        invite_doc.set.assert_not_called()
        write_index.assert_not_called()
        upsert.assert_not_called()



if __name__ == "__main__":
    unittest.main()
