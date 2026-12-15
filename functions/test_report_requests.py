"""Report requests: submit validation, triage order, status changes, gating."""

from __future__ import annotations

import unittest
from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

from firebase_functions import https_fn

import main
import report_requests as rr


def _fn(fn):
    while hasattr(fn, "__wrapped__"):
        fn = fn.__wrapped__
    return fn


def _req(uid="u1", email="ada@paper.test", data=None):
    token = {"email": email, "name": "Ada", "email_verified": True}
    return SimpleNamespace(auth=SimpleNamespace(uid=uid, token=token), data=data or {})


def _doc(doc_id, data, exists=True):
    doc = MagicMock()
    doc.id = doc_id
    doc.exists = exists
    doc.to_dict.return_value = data
    return doc


def _at(day):
    return datetime(2026, 10, day, 9, 0, tzinfo=timezone.utc)


class ReportRequestsTest(unittest.TestCase):
    def test_blank_description_is_refused(self):
        for raw in ("", "   ", "\n\t"):
            with self.assertRaises(https_fn.HttpsError):
                rr.clean_description(raw)

    def test_overlong_description_is_refused(self):
        with self.assertRaises(https_fn.HttpsError):
            rr.clean_description("x" * (rr.DESCRIPTION_MAX + 1))

    def test_create_writes_pending_request_with_tenant_and_requester(self):
        client = MagicMock()
        ref = client.collection.return_value.document.return_value
        ref.id = "r1"
        out = rr.create_report_request(
            client, tenant_id="t1", uid="u1", description="  Hours per client per week  "
        )
        self.assertEqual(out, {"ok": True, "id": "r1", "status": "PENDING"})
        client.collection.assert_called_with("reportRequests")
        written = ref.set.call_args.args[0]
        self.assertEqual(written["tenantId"], "t1")
        self.assertEqual(written["requesterUid"], "u1")
        self.assertEqual(written["description"], "Hours per client per week")
        self.assertEqual(written["status"], "PENDING")
        self.assertIn("createdAt", written)
        self.assertNotIn("requesterEmail", written)

    def test_list_sorts_by_status_then_oldest_first(self):
        docs = [
            _doc("done-new", {"status": "DONE", "createdAt": _at(9), "tenantId": "t1"}),
            _doc("pend-new", {"status": "PENDING", "createdAt": _at(8), "tenantId": "t1"}),
            _doc("rej", {"status": "REJECTED", "createdAt": _at(1), "tenantId": "t1"}),
            _doc("prog", {"status": "IN_PROGRESS", "createdAt": _at(2), "tenantId": "t1"}),
            _doc("pend-old", {"status": "PENDING", "createdAt": _at(3), "tenantId": "t1",
                              "requesterUid": "u1", "description": "Overtime"}),
            _doc("done-old", {"status": "DONE", "createdAt": _at(4), "tenantId": "t1"}),
        ]
        client = MagicMock()
        client.collection.return_value.stream.return_value = docs

        # One tenant (t1) and one requester (t1, u1): each get_all sees one ref.
        client.get_all.side_effect = lambda refs: [
            _doc("t1", {"name": "Paper", "email": "ada@paper.test"})
        ]
        out = rr.list_report_requests(client)
        ids = [r["id"] for r in out["requests"]]
        self.assertEqual(
            ids, ["pend-old", "pend-new", "prog", "done-old", "done-new", "rej"]
        )
        first = out["requests"][0]
        self.assertEqual(first["tenantName"], "Paper")
        self.assertEqual(first["requesterEmail"], "ada@paper.test")
        self.assertEqual(first["description"], "Overtime")
        self.assertEqual(first["createdAt"], _at(3).isoformat())
        self.assertNotIn("_createdAt", first)
        self.assertEqual(
            out["statuses"], ["PENDING", "IN_PROGRESS", "DONE", "REJECTED"]
        )

    def test_list_matches_emails_when_get_all_returns_out_of_order(self):
        docs = [
            _doc("r1", {"status": "PENDING", "createdAt": _at(1), "tenantId": "t1", "requesterUid": "u1"}),
            _doc("r2", {"status": "PENDING", "createdAt": _at(2), "tenantId": "t2", "requesterUid": "u2"}),
        ]
        client = MagicMock()
        client.collection.return_value.stream.return_value = docs

        def member_snap(tid: str, uid: str, email: str):
            snap = _doc(uid, {"email": email})
            snap.reference.parent.parent.id = tid
            return snap

        calls = {"n": 0}

        def fake_get_all(refs):
            calls["n"] += 1
            if calls["n"] == 1:
                return [_doc("t1", {"name": "One"}), _doc("t2", {"name": "Two"})]
            # Reversed relative to sorted pairs [("t1", "u1"), ("t2", "u2")]
            return [
                member_snap("t2", "u2", "bob@two.test"),
                member_snap("t1", "u1", "ada@one.test"),
            ]

        client.get_all.side_effect = fake_get_all
        out = rr.list_report_requests(client)
        by_id = {r["id"]: r for r in out["requests"]}
        self.assertEqual(by_id["r1"]["requesterEmail"], "ada@one.test")
        self.assertEqual(by_id["r2"]["requesterEmail"], "bob@two.test")

    def test_set_status_accepts_the_four_states(self):
        for raw, stored in (
            ("PENDING", "PENDING"),
            ("IN PROGRESS", "IN_PROGRESS"),
            ("in_progress", "IN_PROGRESS"),
            ("DONE", "DONE"),
            ("REJECTED", "REJECTED"),
        ):
            client = MagicMock()
            ref = client.collection.return_value.document.return_value
            ref.get.return_value.exists = True
            out = rr.set_report_request_status(
                client, request_id="r1", status=raw, actor_uid="root"
            )
            self.assertEqual(out["status"], stored)
            self.assertEqual(ref.update.call_args.args[0]["status"], stored)

    def test_set_status_refuses_unknown_status_and_missing_doc(self):
        client = MagicMock()
        with self.assertRaises(https_fn.HttpsError):
            rr.set_report_request_status(
                client, request_id="r1", status="MAYBE", actor_uid="root"
            )
        client.collection.return_value.document.return_value.get.return_value.exists = False
        with self.assertRaises(https_fn.HttpsError):
            rr.set_report_request_status(
                client, request_id="r1", status="DONE", actor_uid="root"
            )

    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.db")
    def test_submit_requires_tenant_admin(self, db, require_admin, _rate):
        require_admin.side_effect = https_fn.HttpsError(
            code=https_fn.FunctionsErrorCode.PERMISSION_DENIED,
            message="Tenant admin access required.",
        )
        with self.assertRaises(https_fn.HttpsError):
            _fn(main.submit_report_request)(
                _req(data={"tenantId": "t1", "description": "Weekly totals"})
            )
        db.return_value.collection.return_value.document.return_value.set.assert_not_called()

    @patch("main.enforce_rate_limit")
    @patch("main.require_active_admin")
    @patch("main.db")
    def test_submit_creates_request_for_admin(self, db, require_admin, rate):
        require_admin.return_value = {}
        ref = db.return_value.collection.return_value.document.return_value
        ref.id = "r9"
        out = _fn(main.submit_report_request)(
            _req(data={"tenantId": "t1", "description": "Weekly totals"})
        )
        self.assertEqual(out["id"], "r9")
        require_admin.assert_called_once()
        rate.assert_called_once()

    @patch("main.is_platform_admin", return_value=False)
    @patch("main.db")
    def test_list_and_set_status_are_platform_only(self, _db, _admin):
        with self.assertRaises(https_fn.HttpsError):
            _fn(main.list_report_requests)(_req())
        with self.assertRaises(https_fn.HttpsError):
            _fn(main.set_report_request_status)(
                _req(data={"requestId": "r1", "status": "DONE"})
            )


if __name__ == "__main__":
    unittest.main()
