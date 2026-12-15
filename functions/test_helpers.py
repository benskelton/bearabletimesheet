"""Unit tests for privileged-function helpers that do not need live Firestore."""

from __future__ import annotations

import os
import unittest
from datetime import date, datetime, timedelta, timezone
from unittest.mock import MagicMock, patch
from zoneinfo import ZoneInfo

from firebase_functions import https_fn

import helpers



class HelpersTest(unittest.TestCase):
    def test_email_key_and_platform_admin_emails(self):
        self.assertEqual(helpers.email_key("  Ben@Example.COM "), "ben@example.com")
        os.environ["PLATFORM_ADMIN_EMAILS"] = "a@x.com, B@X.com,,"
        self.assertEqual(
            helpers.platform_admin_emails(),
            {"a@x.com", "b@x.com"},
        )
        os.environ["PLATFORM_ADMIN_EMAILS"] = ""
        self.assertEqual(helpers.platform_admin_emails(), set())

    def test_tenant_admin_emails_prefers_members_then_pending_invites(self):
        emails = helpers.tenant_admin_emails(
            ["u1"],
            {
                "u1": {"email": "Ada@Paper.test", "role": "admin"},
                "u2": {"email": "bev@paper.test", "role": "worker"},
            },
            [{"email": "pending@paper.test", "role": "admin", "status": "pending"}],
        )
        self.assertEqual(emails, ["ada@paper.test", "pending@paper.test"])
        pending_only = helpers.tenant_admin_emails(
            [],
            {"u2": {"email": "bev@paper.test", "role": "worker"}},
            [
                {"email": "Boss@Paper.test", "role": "admin", "status": "pending"},
                {"email": "skip@paper.test", "role": "worker", "status": "pending"},
            ],
        )
        self.assertEqual(pending_only, ["boss@paper.test"])
        deactivated = helpers.tenant_admin_emails(
            ["gone"],
            {
                "gone": {
                    "email": "deleted_user_abc@deleted.com",
                    "role": "admin",
                    "status": "deactivated",
                    "deletedAccount": True,
                },
                "u1": {"email": "ada@paper.test", "role": "admin", "status": "active"},
            },
        )
        self.assertEqual(deactivated, ["ada@paper.test"])

    def test_admin_subdocs_by_tenant_uses_two_collection_groups(self):
        member = MagicMock()
        member.id = "u1"
        member.to_dict.return_value = {"email": "ada@paper.test", "role": "admin"}
        member.reference.parent.parent.id = "t1"
        invite = MagicMock()
        invite.to_dict.return_value = {
            "email": "pending@paper.test",
            "role": "admin",
            "status": "pending",
        }
        invite.reference.parent.parent.id = "t1"
        client = MagicMock()

        def collection_group(name):
            cg = MagicMock()
            if name == "members":
                cg.where.return_value.stream.return_value = [member]
            elif name == "invites":
                cg.where.return_value.stream.return_value = [invite]
            else:
                self.fail(name)
            return cg

        client.collection_group.side_effect = collection_group
        members, invites = helpers.admin_subdocs_by_tenant(client)
        self.assertEqual(
            members["t1"]["u1"]["email"],
            "ada@paper.test",
        )
        self.assertEqual(invites["t1"][0]["email"], "pending@paper.test")
        self.assertEqual(client.collection_group.call_count, 2)

    def test_membership_summary(self):
        row = helpers.membership_summary("t1", "Paper", "admin", "active")
        self.assertEqual(row["tenantId"], "t1")
        self.assertEqual(row["role"], "admin")

    def test_parse_work_date(self):
        self.assertEqual(helpers.parse_work_date("2026-08-30"), date(2026, 8, 30))
        with self.assertRaises(https_fn.HttpsError):
            helpers.parse_work_date("08/30/2026")
        with self.assertRaises(https_fn.HttpsError):
            helpers.parse_work_date("2026-02-30")

    def test_valid_timezone(self):
        self.assertEqual(helpers.valid_timezone("America/Los_Angeles"), "America/Los_Angeles")
        with self.assertRaises(https_fn.HttpsError):
            helpers.valid_timezone("")
        with self.assertRaises(https_fn.HttpsError):
            helpers.valid_timezone("Not/AZone")

    def test_default_member_timezone_uses_the_unique_mode_else_admin(self):
        self.assertEqual(
            helpers.default_member_timezone(
                ["America/New_York", "America/New_York", "UTC"],
                "Europe/London",
            ),
            "America/New_York",
        )
        self.assertEqual(
            helpers.default_member_timezone([], "Asia/Manila"),
            "Asia/Manila",
        )
        self.assertEqual(
            helpers.default_member_timezone(
                ["UTC", "Europe/London"],
                "Asia/Manila",
            ),
            "Asia/Manila",
        )

    def test_validate_expected(self):
        ok = dict(helpers.DEFAULT_EXPECTED)
        self.assertEqual(helpers.validate_expected(ok)["sat"], 0)
        missing = dict(ok)
        missing.pop("mon")
        with self.assertRaises(https_fn.HttpsError):
            helpers.validate_expected(missing)
        bad = dict(ok)
        bad["mon"] = 7
        with self.assertRaises(https_fn.HttpsError):
            helpers.validate_expected(bad)
        not_int = dict(ok)
        not_int["mon"] = 30.5
        with self.assertRaises(https_fn.HttpsError):
            helpers.validate_expected(not_int)

    def test_expected_from_payload_defaults_and_validates(self):
        self.assertEqual(helpers.expected_from_payload(None), helpers.DEFAULT_EXPECTED)
        self.assertEqual(helpers.expected_from_payload({}), helpers.DEFAULT_EXPECTED)
        custom = dict(helpers.DEFAULT_EXPECTED)
        custom["fri"] = 360
        self.assertEqual(helpers.expected_from_payload(custom)["fri"], 360)
        with self.assertRaises(https_fn.HttpsError):
            helpers.expected_from_payload({"mon": 480})
        self.assertEqual(
            helpers.expected_from_payload({"mon": 7}, strict=False),
            helpers.DEFAULT_EXPECTED,
        )
        with self.assertRaises(https_fn.HttpsError):
            helpers.expected_from_payload("nope")
        self.assertEqual(
            helpers.expected_from_payload("nope", strict=False),
            helpers.DEFAULT_EXPECTED,
        )

    def test_editable_until_utc_is_midnight_eight_local_days_later(self):
        until = helpers.editable_until_utc(date(2026, 8, 24), "America/Los_Angeles")
        local = until.astimezone(ZoneInfo("America/Los_Angeles"))
        self.assertEqual(local.date(), date(2026, 9, 1))
        self.assertEqual(local.hour, 0)
        self.assertEqual(local.minute, 0)
        self.assertEqual(until.tzinfo, timezone.utc)

    def test_local_today_falls_back_on_unknown_zone(self):
        self.assertIsInstance(helpers.local_today("Not/AZone"), date)
        self.assertEqual(
            helpers.local_today("Not/AZone"),
            helpers.local_today("UTC"),
        )
        frozen = datetime(2026, 9, 12, 3, tzinfo=timezone.utc)
        self.assertEqual(
            helpers.local_today("UTC", now=frozen),
            date(2026, 9, 12),
        )

    def test_editable_until_utc_falls_back_on_unknown_zone(self):
        self.assertEqual(
            helpers.editable_until_utc(date(2026, 8, 24), "Not/AZone"),
            helpers.editable_until_utc(date(2026, 8, 24), "UTC"),
        )
        self.assertEqual(
            helpers.editable_until_utc(date(2026, 8, 24), "GMT"),
            helpers.editable_until_utc(date(2026, 8, 24), "UTC"),
        )

    def test_is_platform_admin_follows_env_not_the_doc(self):
        client = MagicMock()
        os.environ["PLATFORM_ADMIN_EMAILS"] = "root@example.com"
        self.assertTrue(
            helpers.is_platform_admin(client, "uid", "root@example.com")
        )
        self.assertFalse(helpers.is_platform_admin(client, "uid", "x@y.com"))
        os.environ["PLATFORM_ADMIN_EMAILS"] = ""
        self.assertFalse(
            helpers.is_platform_admin(client, "uid", "root@example.com")
        )

    def test_sync_platform_admin_doc_deletes_when_unlisted(self):
        client = MagicMock()
        ref = MagicMock()
        client.collection.return_value.document.return_value = ref
        os.environ["PLATFORM_ADMIN_EMAILS"] = "root@example.com"
        helpers.sync_platform_admin_doc(client, "uid", "root@example.com")
        ref.set.assert_called()
        os.environ["PLATFORM_ADMIN_EMAILS"] = ""
        helpers.sync_platform_admin_doc(client, "uid", "root@example.com")
        ref.delete.assert_called()

    def test_storage_auth_claims_from_memberships(self):
        os.environ["PLATFORM_ADMIN_EMAILS"] = "root@example.com"
        claims = helpers.storage_auth_claims(
            "root@example.com",
            [
                {"tenantId": "t1", "role": "admin", "status": "active"},
                {"tenantId": "t2", "role": "worker", "status": "active"},
                {"tenantId": "t3", "role": "admin", "status": "deactivated"},
                {"tenantId": "", "role": "admin", "status": "active"},
                "skip",
            ],
        )
        self.assertTrue(claims["platformAdmin"])
        self.assertEqual(claims["adminTenants"], ["t1"])
        self.assertEqual(claims["memberTenants"], ["t1", "t2"])
        os.environ["PLATFORM_ADMIN_EMAILS"] = ""
        claims2 = helpers.storage_auth_claims("nobody@example.com", None)
        self.assertFalse(claims2["platformAdmin"])
        self.assertEqual(claims2["adminTenants"], [])
        self.assertEqual(claims2["memberTenants"], [])

    def test_storage_auth_claims_pins_selected_tenant_inside_the_cap(self):
        rows = [
            {"tenantId": f"t{i}", "role": "admin", "status": "active"}
            for i in range(1, 42)
        ]
        unpinned = helpers.storage_auth_claims("a@b.com", rows)
        self.assertEqual(unpinned["memberTenants"][0], "t1")
        self.assertNotIn("t41", unpinned["memberTenants"])
        self.assertEqual(len(unpinned["memberTenants"]), 40)

        pinned = helpers.storage_auth_claims("a@b.com", rows, "t41")
        self.assertEqual(pinned["memberTenants"][0], "t41")
        self.assertEqual(pinned["adminTenants"][0], "t41")
        self.assertEqual(len(pinned["memberTenants"]), 40)
        self.assertNotIn("t40", pinned["memberTenants"])

        ignored = helpers.storage_auth_claims("a@b.com", rows, "missing")
        self.assertEqual(ignored["memberTenants"][0], "t1")
        self.assertNotIn("missing", ignored["memberTenants"])

    def test_memberships_on_active_tenants_drops_suspended(self):
        def collection(name):
            self.assertEqual(name, "tenants")
            col = MagicMock()

            def document(tid):
                snap = MagicMock()
                snap.exists = True
                snap.to_dict.return_value = {
                    "status": "suspended" if tid == "t2" else "active"
                }
                ref = MagicMock()
                ref.get.return_value = snap
                return ref

            col.document.side_effect = document
            return col

        client = MagicMock()
        client.collection.side_effect = collection
        kept = helpers.memberships_on_active_tenants(
            client,
            [
                {"tenantId": "t1", "role": "admin", "status": "active"},
                {"tenantId": "t2", "role": "worker", "status": "active"},
            ],
        )
        self.assertEqual(
            kept, [{"tenantId": "t1", "role": "admin", "status": "active"}]
        )

    def test_memberships_on_active_tenants_drops_missing_and_duplicates(self):
        def collection(name):
            col = MagicMock()

            def document(tid):
                snap = MagicMock()
                snap.exists = tid != "gone"
                snap.to_dict.return_value = {"status": "active"}
                ref = MagicMock()
                ref.get.return_value = snap
                return ref

            col.document.side_effect = document
            return col

        client = MagicMock()
        client.collection.side_effect = collection
        kept = helpers.memberships_on_active_tenants(
            client,
            [
                {"tenantId": "t1", "role": "admin", "status": "active"},
                {"tenantId": "t1", "role": "admin", "status": "active"},
                {"tenantId": "gone", "role": "worker", "status": "active"},
                "skip",
                {"tenantId": "  ", "role": "worker", "status": "active"},
            ],
        )
        self.assertEqual(
            kept,
            [
                {"tenantId": "t1", "role": "admin", "status": "active"},
                {"tenantId": "t1", "role": "admin", "status": "active"},
            ],
        )

    def test_memberships_on_active_tenants_raises_when_a_read_fails(self):
        def collection(name):
            col = MagicMock()

            def document(tid):
                ref = MagicMock()
                if tid == "t2":
                    ref.get.side_effect = RuntimeError("blip")
                else:
                    snap = MagicMock()
                    snap.exists = True
                    snap.to_dict.return_value = {"status": "active"}
                    ref.get.return_value = snap
                return ref

            col.document.side_effect = document
            return col

        client = MagicMock()
        client.collection.side_effect = collection
        with self.assertLogs("helpers", level="WARNING") as logs:
            with self.assertRaises(helpers.StorageClaimsUnread):
                helpers.memberships_on_active_tenants(
                    client,
                    [
                        {"tenantId": "t1", "role": "admin", "status": "active"},
                        {"tenantId": "t2", "role": "worker", "status": "active"},
                    ],
                )
        self.assertIn("t2", " ".join(logs.output))

    @patch("helpers.sync_storage_auth_claims")
    def test_sync_storage_claims_for_user_skips_write_when_unread(self, sync_claims):
        user_snap = MagicMock()
        user_snap.exists = True
        user_snap.to_dict.return_value = {
            "email": "a@b.com",
            "memberships": [
                {"tenantId": "t1", "role": "admin", "status": "active"},
            ],
        }

        def collection(name):
            col = MagicMock()
            if name == "users":
                col.document.return_value.get.return_value = user_snap
                return col
            ref = MagicMock()
            ref.get.side_effect = RuntimeError("blip")
            col.document.return_value = ref
            return col

        client = MagicMock()
        client.collection.side_effect = collection
        self.assertIsNone(helpers.sync_storage_claims_for_user(client, "u1"))
        sync_claims.assert_not_called()

    def test_preferred_storage_tenant_matches_slug_then_last(self):
        rows = [
            {
                "tenantId": "t1",
                "role": "admin",
                "status": "active",
                "slug": "paper",
            },
            {
                "tenantId": "t2",
                "role": "worker",
                "status": "active",
                "slug": "other",
            },
            {
                "tenantId": "t3",
                "role": "admin",
                "status": "deactivated",
                "slug": "gone",
            },
        ]
        self.assertEqual(
            helpers.preferred_storage_tenant(
                rows, last_tenant_id="t1", workspace_slug="other"
            ),
            "t2",
        )
        self.assertEqual(
            helpers.preferred_storage_tenant(rows, last_tenant_id="t2"),
            "t2",
        )
        self.assertEqual(
            helpers.preferred_storage_tenant(rows, last_tenant_id="t3"),
            "",
        )
        self.assertEqual(
            helpers.preferred_storage_tenant(
                [rows[0]], last_tenant_id="", workspace_slug=""
            ),
            "t1",
        )
        self.assertEqual(helpers.preferred_storage_tenant([], last_tenant_id="t1"), "")

    @patch("firebase_admin.auth.set_custom_user_claims")
    def test_sync_storage_auth_claims_writes_auth(self, set_claims):
        os.environ["PLATFORM_ADMIN_EMAILS"] = ""
        out = helpers.sync_storage_auth_claims(
            "uid1",
            "a@b.com",
            [{"tenantId": "t9", "role": "admin", "status": "active"}],
        )
        self.assertEqual(out["adminTenants"], ["t9"])
        set_claims.assert_called_once_with("uid1", out)

    @patch("firebase_admin.auth.set_custom_user_claims", side_effect=Exception("offline"))
    def test_sync_storage_auth_claims_failure_omits_uid(self, set_claims):
        with self.assertLogs("helpers", level="WARNING") as logs:
            helpers.sync_storage_auth_claims("uid-secret", "a@b.com", [])
        joined = " ".join(logs.output)
        self.assertIn("set_custom_user_claims failed", joined)
        self.assertNotIn("uid-secret", joined)

    def test_require_active_admin_and_member_denies(self):
        def client_with(tenant, member):
            c = MagicMock()
            tenant_ref = MagicMock()
            tenant_ref.get.return_value = tenant
            member_ref = MagicMock()
            member_ref.get.return_value = member
            tenant_ref.collection.return_value.document.return_value = member_ref
            c.collection.return_value.document.return_value = tenant_ref
            return c

        missing = MagicMock()
        missing.exists = False
        with self.assertRaises(https_fn.HttpsError):
            helpers.require_active_admin(client_with(missing, missing), "t1", "u")

        suspended = MagicMock()
        suspended.exists = True
        suspended.to_dict.return_value = {"status": "suspended"}
        with self.assertRaises(https_fn.HttpsError):
            helpers.require_active_member(client_with(suspended, missing), "t1", "u")

        active_tenant = MagicMock()
        active_tenant.exists = True
        active_tenant.to_dict.return_value = {"status": "active"}
        no_member = MagicMock()
        no_member.exists = False
        with self.assertRaises(https_fn.HttpsError):
            helpers.require_active_member(client_with(active_tenant, no_member), "t1", "u")
        with self.assertRaises(https_fn.HttpsError):
            helpers.require_active_admin(client_with(active_tenant, no_member), "t1", "u")

        worker = MagicMock()
        worker.exists = True
        worker.to_dict.return_value = {"status": "active", "role": "worker"}
        with self.assertRaises(https_fn.HttpsError):
            helpers.require_active_admin(client_with(active_tenant, worker), "t1", "u")

        deactivated = MagicMock()
        deactivated.exists = True
        deactivated.to_dict.return_value = {"status": "deactivated", "role": "admin"}
        with self.assertRaises(https_fn.HttpsError):
            helpers.require_active_member(client_with(active_tenant, deactivated), "t1", "u")

        admin = MagicMock()
        admin.exists = True
        admin.to_dict.return_value = {"status": "active", "role": "admin"}
        data = helpers.require_active_admin(client_with(active_tenant, admin), "t1", "u")
        self.assertEqual(data["role"], "admin")
        member = helpers.require_active_member(client_with(active_tenant, admin), "t1", "u")
        self.assertEqual(member["status"], "active")

    def test_upsert_user_membership_updates_existing(self):
        client = MagicMock()
        ref = MagicMock()
        snap = MagicMock()
        snap.exists = False
        ref.get.return_value = snap
        client.collection.return_value.document.return_value = ref
        helpers.upsert_user_membership(client, "u", "t1", "Paper", "admin", "active")
        ref.update.assert_not_called()
        created = ref.set.call_args[0][0]
        self.assertEqual(created["memberships"][0]["tenantId"], "t1")
        self.assertEqual(created["memberships"][0]["role"], "admin")
        self.assertEqual(created["lastTenantId"], "t1")

        snap.exists = True
        snap.to_dict.return_value = {
            "memberships": [{"tenantId": "t1", "name": "Old", "role": "worker", "status": "active"}]
        }
        helpers.upsert_user_membership(client, "u", "t1", "Paper", "admin", "active")
        args = ref.update.call_args[0][0]
        self.assertEqual(args["memberships"][0]["name"], "Paper")
        self.assertEqual(args["lastTenantId"], "t1")

    def test_upsert_keeps_more_than_twenty_memberships(self):
        client = MagicMock()
        ref = MagicMock()
        snap = MagicMock()
        snap.exists = True
        snap.to_dict.return_value = {
            "memberships": [
                {"tenantId": f"t{i}", "name": f"W{i}"} for i in range(20)
            ]
        }
        ref.get.return_value = snap
        client.collection.return_value.document.return_value = ref
        helpers.upsert_user_membership(client, "u", "t20", "More", "worker", "active")
        args = ref.update.call_args[0][0]
        self.assertEqual(len(args["memberships"]), 21)
        self.assertEqual(args["memberships"][-1]["tenantId"], "t20")

    def test_drop_keeps_more_than_twenty_memberships(self):
        client = MagicMock()
        ref = MagicMock()
        snap = MagicMock()
        snap.exists = True
        snap.to_dict.return_value = {
            "memberships": [{"tenantId": f"t{i}", "name": f"W{i}"} for i in range(22)]
        }
        ref.get.return_value = snap
        client.collection.return_value.document.return_value = ref
        helpers.drop_user_membership(client, "u", "t0")
        args = ref.update.call_args[0][0]
        self.assertEqual(len(args["memberships"]), 21)
        self.assertEqual(args["memberships"][0]["tenantId"], "t1")
        self.assertEqual(args["memberships"][-1]["tenantId"], "t21")

    def test_error_constructors(self):
        self.assertEqual(helpers.denied("x").code, https_fn.FunctionsErrorCode.PERMISSION_DENIED)
        self.assertEqual(helpers.invalid("x").code, https_fn.FunctionsErrorCode.INVALID_ARGUMENT)
        self.assertEqual(helpers.not_found("x").code, https_fn.FunctionsErrorCode.NOT_FOUND)

    def test_pair_description_chips_are_recent_then_frequent_for_that_pair(self):
        recent, frequent = helpers.pair_description_chips(
            [
                {
                    "projectId": "p1",
                    "categoryId": "c1",
                    "description": "Standup",
                    "workDate": "2026-07-01",
                },
                {
                    "projectId": "p1",
                    "categoryId": "c1",
                    "description": "Tickets",
                    "workDate": "2026-07-02",
                },
                {
                    "projectId": "p1",
                    "categoryId": "c1",
                    "description": "Standup",
                    "workDate": "2026-08-01",
                },
                {
                    "projectId": "p1",
                    "categoryId": "c1",
                    "description": "Planning",
                    "workDate": "2026-08-20",
                },
                {
                    "projectId": "p2",
                    "categoryId": "c9",
                    "description": "Other project",
                    "workDate": "2026-08-21",
                },
            ]
        )
        self.assertEqual(
            [row["text"] for row in recent["p1:c1"]],
            ["Planning", "Standup", "Tickets"],
        )
        self.assertEqual(
            [row["text"] for row in frequent["p1:c1"]],
            ["Standup", "Planning", "Tickets"],
        )
        self.assertEqual(
            [row["text"] for row in recent["p2:c9"]],
            ["Other project"],
        )
        self.assertNotIn("Other project", [row["text"] for row in recent["p1:c1"]])

    def test_pair_description_chips_cap_recent_and_frequent(self):
        entries = [
            {
                "projectId": "p1",
                "categoryId": "c1",
                "description": f"r{i}",
                "workDate": f"2026-08-{i + 1:02d}",
            }
            for i in range(8)
        ] + [
            {
                "projectId": "p1",
                "categoryId": "c1",
                "description": f"f{i}",
                "workDate": "2026-07-01",
            }
            for i in range(12)
            for _ in range(3)
        ]
        recent, frequent = helpers.pair_description_chips(entries)
        self.assertEqual(
            [row["text"] for row in recent["p1:c1"]],
            ["r7", "r6", "r5", "r4", "r3"],
        )
        self.assertEqual(
            [row["text"] for row in frequent["p1:c1"]],
            [f"f{i}" for i in range(10)],
        )

    def test_personalization_last_used_keys_projects_and_pairs(self):
        older = datetime(2026, 8, 1, tzinfo=timezone.utc)
        newer = datetime(2026, 8, 30, tzinfo=timezone.utc)
        last_used = helpers.personalization_last_used(
            [
                {
                    "projectId": "p1",
                    "categoryId": "c1",
                    "updatedAt": older,
                },
                {
                    "projectId": "p1",
                    "categoryId": "c2",
                    "updatedAt": newer,
                },
            ]
        )
        self.assertEqual(last_used["p1"], newer)
        self.assertEqual(last_used["p1:c1"], older)
        self.assertEqual(last_used["p1:c2"], newer)

    def test_personalization_last_duration_follows_the_pair(self):
        by_pair = helpers.personalization_last_duration_by_pair(
            [
                {
                    "projectId": "p1",
                    "categoryId": "c1",
                    "durationMinutes": 15,
                },
                {
                    "projectId": "p1",
                    "categoryId": "c1",
                    "durationMinutes": 30,
                },
                {
                    "projectId": "p1",
                    "categoryId": "c2",
                    "durationMinutes": 90,
                },
            ]
        )
        self.assertEqual(by_pair["p1:c1"], 30)
        self.assertEqual(by_pair["p1:c2"], 90)

    def _invite_client(self, *, member_exists: bool, tenant=None):
        tenant_snap = MagicMock()
        tenant_snap.exists = True
        tenant_snap.to_dict.return_value = tenant or {"name": "Paper"}
        member_snap = MagicMock()
        member_snap.exists = member_exists
        member_ref = MagicMock()
        member_ref.get.return_value = member_snap
        members = MagicMock()
        members.document.return_value = member_ref
        members.stream.return_value = []
        invites = MagicMock()
        invites.document.return_value.get.return_value.exists = False
        self.rates = MagicMock()
        tenant_ref = MagicMock()
        tenant_ref.get.return_value = tenant_snap

        def tenant_col(name):
            if name == "members":
                return members
            if name == "invites":
                return invites
            if name == "memberRates":
                return self.rates
            return MagicMock()

        tenant_ref.collection.side_effect = tenant_col
        user_snap = MagicMock()
        user_snap.exists = True
        user_snap.to_dict.return_value = {"memberships": []}
        user_ref = MagicMock()
        user_ref.get.return_value = user_snap

        def collection(name):
            col = MagicMock()
            if name == "tenants":
                col.document.return_value = tenant_ref
                return col
            if name == "users":
                col.document.return_value = user_ref
                return col
            return col

        client = MagicMock()
        client.collection.side_effect = collection
        return client, member_ref, user_ref

    def test_pending_invite_carries_rates_to_the_admin_only_doc(self):
        client, member_ref, _ = self._invite_client(member_exists=False)
        helpers.accept_pending_invite(
            client,
            "u1",
            "ada@paper.test",
            "Ada",
            {
                "tenantId": "t1",
                "role": "worker",
                "invitedBy": "u2",
                "billingRateCents": 9500,
                "payRateCents": None,
                "createdAt": datetime(2026, 10, 10, tzinfo=timezone.utc),
            },
            now="ts",
            as_of=datetime(2026, 10, 13, 20, tzinfo=timezone.utc),
        )
        self.rates.document.assert_called_with("u1")
        written = client.transaction.return_value.set.call_args[0][1]
        # In force from the day they accepted, not the day they were invited.
        self.assertEqual(
            written["history"],
            [{"from": "2026-10-13", "billingRateCents": 9500, "payRateCents": None}],
        )
        body = member_ref.set.call_args[0][0]
        self.assertNotIn("billingRateCents", body)
        self.assertNotIn("payRateCents", body)

    def test_pending_invite_without_rates_writes_none(self):
        client, _, _ = self._invite_client(member_exists=False)
        helpers.accept_pending_invite(
            client, "u1", "ada@paper.test", "Ada",
            {"tenantId": "t1", "role": "worker", "invitedBy": "u2"}, now="ts",
        )
        self.rates.document.return_value.set.assert_not_called()

    def test_pending_invite_creates_only_a_new_member(self):
        client, member_ref, user_ref = self._invite_client(member_exists=False)
        created = helpers.accept_pending_invite(
            client,
            "u1",
            "ada@paper.test",
            "Ada",
            {
                "tenantId": "t1",
                "role": "admin",
                "assignedProjectIds": ["p1"],
                "invitedBy": "u2",
            },
            now="ts",
        )
        self.assertEqual(created, "t1")
        body = member_ref.set.call_args[0][0]
        self.assertEqual(body["role"], "admin")
        self.assertEqual(body["status"], "active")
        user_ref.update.assert_called()

    @patch("helpers.accept_pending_invite")
    def test_failed_pending_invite_stays_queued(self, accept):
        accept.side_effect = [RuntimeError("down"), "t2"]
        remaining, last, failed = helpers.consume_pending_invites(
            MagicMock(),
            "u1",
            "ada@paper.test",
            "Ada",
            [{"tenantId": "t1"}, {"tenantId": "t2"}],
            now="ts",
            as_of=datetime(2026, 10, 11, tzinfo=timezone.utc),
        )
        self.assertTrue(failed)
        # Legacy row is backfilled so its 30 days start now.
        self.assertEqual(
            remaining,
            [{"tenantId": "t1", "createdAt": datetime(2026, 10, 11, tzinfo=timezone.utc)}],
        )
        self.assertEqual(last, "t2")

    def test_unsettled_invite_fails_session_only_without_memberships(self):
        with self.assertRaises(https_fn.HttpsError) as raised:
            helpers.raise_if_invite_unsettled(True, [])
        self.assertEqual(raised.exception.message, helpers.INVITE_UNSETTLED_MESSAGE)
        helpers.raise_if_invite_unsettled(True, [{"tenantId": "t1"}])
        helpers.raise_if_invite_unsettled(False, [])

    def test_pending_invite_does_not_rewrite_an_existing_member(self):
        client, member_ref, user_ref = self._invite_client(member_exists=True)
        created = helpers.accept_pending_invite(
            client,
            "u1",
            "ada@paper.test",
            "Ada",
            {
                "tenantId": "t1",
                "role": "admin",
                "assignedProjectIds": ["p1"],
            },
            now="ts",
        )
        self.assertIsNone(created)
        member_ref.set.assert_not_called()
        user_ref.update.assert_not_called()

    def test_pending_invite_ignores_legacy_billing_status(self):
        client, member_ref, user_ref = self._invite_client(
            member_exists=False,
            tenant={"name": "Paper", "billingStatus": "past_due"},
        )
        created = helpers.accept_pending_invite(
            client,
            "u1",
            "ada@paper.test",
            "Ada",
            {"tenantId": "t1", "role": "worker"},
            now="ts",
        )
        self.assertEqual(created, "t1")
        member_ref.set.assert_called()
        user_ref.update.assert_called()


class ActiveMemberIdsTests(unittest.TestCase):
    def test_active_member_ids_by_tenant_one_query(self):
        client = MagicMock()
        docs = []
        for tid, uid in (("t1", "a"), ("t1", "b"), ("t2", "b"), ("t2", "c")):
            d = MagicMock()
            d.id = uid
            d.to_dict.return_value = {"status": "active"}
            d.reference.parent.parent.id = tid
            docs.append(d)

        with patch.object(
            helpers, "stream_collection_group", return_value=docs
        ) as stream:
            by_tenant = helpers.active_member_ids_by_tenant(client, ["t1", "t2", "t3"])
        stream.assert_called_once_with(client, "members", "status", "active")
        self.assertEqual(by_tenant["t1"], {"a", "b"})
        self.assertEqual(by_tenant["t2"], {"b", "c"})
        self.assertEqual(by_tenant["t3"], set())


class WorkspaceSlugTests(unittest.TestCase):
    def test_slugify_and_invite_url(self):
        self.assertEqual(helpers.slugify_workspace_name("Paper Co!"), "paper-co")
        slug = helpers.tenant_slug_for("Paper Co", "abc123TENANT")
        self.assertTrue(slug.startswith("paper-co-"))
        self.assertIn("tenant", slug)
        url = helpers.invite_sign_in_url(slug)
        self.assertIn("/login?workspace=", url)
        self.assertIn(slug, url)
        ack = helpers.invite_ack(workspace_slug=slug, invite_url=url)
        self.assertEqual(ack["ok"], True)
        self.assertEqual(ack["workspaceSlug"], slug)
        self.assertEqual(ack["inviteUrl"], url)
        self.assertFalse(helpers.leaks_account_state(ack))


class InviteExpiryTest(unittest.TestCase):
    NOW = datetime(2026, 10, 11, 12, tzinfo=timezone.utc)

    def test_expiry_is_thirty_days_and_legacy_stays_live(self):
        fresh = {"createdAt": self.NOW - timedelta(days=29)}
        old = {"createdAt": self.NOW - timedelta(days=31)}
        self.assertFalse(helpers.invite_is_expired(fresh, self.NOW))
        self.assertTrue(helpers.invite_is_expired(old, self.NOW))
        self.assertFalse(helpers.invite_is_expired({}, self.NOW))

    @patch("helpers.accept_pending_invite")
    def test_expired_invite_is_not_accepted_and_is_dropped(self, accept):
        accept.return_value = "t2"
        remaining, last, failed = helpers.consume_pending_invites(
            MagicMock(),
            "u1",
            "ada@paper.test",
            "Ada",
            [
                {"tenantId": "t1", "createdAt": self.NOW - timedelta(days=40)},
                {"tenantId": "t2", "createdAt": self.NOW - timedelta(days=1)},
            ],
            now="ts",
            as_of=self.NOW,
        )
        self.assertEqual(last, "t2")
        self.assertEqual(remaining, [])
        self.assertFalse(failed)
        self.assertEqual(accept.call_count, 1)
        self.assertEqual(accept.call_args.args[4]["tenantId"], "t2")

    def test_accept_refuses_an_expired_row(self):
        out = helpers.accept_pending_invite(
            MagicMock(),
            "u1",
            "ada@paper.test",
            "Ada",
            {"tenantId": "t1", "createdAt": self.NOW - timedelta(days=31)},
            now="ts",
            as_of=self.NOW,
        )
        self.assertIsNone(out)

    def test_legacy_row_uses_the_tenant_invite_doc_date(self):
        client = MagicMock()
        doc = client.collection.return_value.document.return_value.collection.return_value.document.return_value.get.return_value
        doc.exists = True
        doc.to_dict.return_value = {"createdAt": self.NOW - timedelta(days=45)}
        out = helpers.accept_pending_invite(
            client, "u1", "ada@paper.test", "Ada", {"tenantId": "t1"}, now="ts",
            as_of=self.NOW,
        )
        self.assertIsNone(out)

    def test_expired_pending_invite_is_not_a_duplicate(self):
        def client_with(invite):
            client = MagicMock()
            tenant = client.collection.return_value.document.return_value
            members = MagicMock()
            members.where.return_value.limit.return_value.stream.return_value = []
            invites = MagicMock()
            snap = invites.document.return_value.get.return_value
            snap.exists = True
            snap.to_dict.return_value = invite
            tenant.collection.side_effect = lambda n: members if n == "members" else invites
            return client

        old = datetime.now(timezone.utc) - timedelta(days=31)
        helpers.refuse_if_duplicate_invite(
            client_with({"status": "pending", "createdAt": old}), "t1", "ada@paper.test"
        )
        with self.assertRaises(https_fn.HttpsError):
            helpers.refuse_if_duplicate_invite(
                client_with({"status": "pending", "createdAt": datetime.now(timezone.utc)}),
                "t1",
                "ada@paper.test",
            )


class DayCapTest(unittest.TestCase):
    def test_one_cap_for_the_day(self):
        self.assertEqual(helpers.MAX_DAY_MINUTES, 1440)
        self.assertFalse(helpers.exceeds_day_cap(1425, 15))
        self.assertTrue(helpers.exceeds_day_cap(1440, 15))
        self.assertTrue(helpers.exceeds_day_cap(0, 1455))

    def test_no_bare_1440_left_in_the_server(self):
        import pathlib
        import re as _re
        src = pathlib.Path(helpers.__file__).with_name("main.py").read_text()
        src += pathlib.Path(helpers.__file__).read_text()
        self.assertEqual(_re.findall(r"(?<![\w*])1440(?!\w)", src), [])


class RateHistoryTest(unittest.TestCase):
    H = [
        {"from": "2026-06-01", "billingRateCents": 8000, "payRateCents": 3000},
        {"from": "2026-11-01", "billingRateCents": 9000, "payRateCents": None},
    ]

    def test_flat_doc_migrates_to_one_earliest_entry(self):
        self.assertEqual(
            helpers.rate_history({"billingRateCents": 9500}),
            [{"from": helpers.EARLIEST_RATE_DATE, "billingRateCents": 9500, "payRateCents": None}],
        )
        self.assertEqual(helpers.rate_history({}), [])
        self.assertEqual(helpers.rate_history(None), [])
        self.assertEqual(
            [r["from"] for r in helpers.rate_history({"history": list(reversed(self.H)) + ["junk", {"x": 1}]})],
            ["2026-06-01", "2026-11-01"],
        )

    def test_rate_on_picks_the_entry_in_force(self):
        self.assertEqual(helpers.rate_on(self.H, "2026-05-31"), {})
        self.assertEqual(helpers.rate_on(self.H, "2026-06-01")["billingRateCents"], 8000)
        self.assertEqual(helpers.rate_on(self.H, "2026-10-31")["billingRateCents"], 8000)
        self.assertEqual(helpers.rate_on(self.H, "2026-11-01")["billingRateCents"], 9000)

    def test_upsert_replaces_same_day_and_keeps_order(self):
        out = helpers.upsert_rate(self.H, "2026-11-01", {"payRateCents": 3500})
        self.assertEqual(out[-1], {"from": "2026-11-01", "billingRateCents": 9000, "payRateCents": 3500})
        out = helpers.upsert_rate(self.H, "2026-01-01", {"payRateCents": 1})
        self.assertEqual([r["from"] for r in out], ["2026-01-01", "2026-06-01", "2026-11-01"])
        self.assertIsNone(out[0]["billingRateCents"])
        with self.assertRaises(https_fn.HttpsError):
            helpers.remove_rate(self.H, "2026-01-01")
        self.assertEqual(len(helpers.remove_rate(self.H, "2026-06-01")), 1)
        many = [{"from": f"2025-01-{d:02d}"} for d in range(1, 29)] * 4
        with self.assertRaises(https_fn.HttpsError):
            helpers.upsert_rate(many[:100], "2026-01-01", {"payRateCents": 1})

    def test_from_dates_are_validated(self):
        today = date(2026, 10, 13)
        for good in ("2026-10-13", "2000-01-01", "2027-10-13", helpers.EARLIEST_RATE_DATE):
            self.assertEqual(helpers.parse_rate_from(good, today), good)
        for bad in ("2026-02-30", "1999-12-31", "2027-10-15", "2026-1-1", "", None, 5):
            with self.assertRaises(https_fn.HttpsError, msg=repr(bad)):
                helpers.parse_rate_from(bad, today)


class HourlyRateTest(unittest.TestCase):
    def test_valid_rates_become_cents(self):
        self.assertEqual(helpers.parse_hourly_rate(95, "x"), 9500)
        self.assertEqual(helpers.parse_hourly_rate(12.5, "x"), 1250)
        self.assertEqual(helpers.parse_hourly_rate(0.07, "x"), 7)
        self.assertEqual(helpers.parse_hourly_rate(0, "x"), 0)
        self.assertEqual(helpers.parse_hourly_rate(100000, "x"), 10000000)
        self.assertIsNone(helpers.parse_hourly_rate(None, "x"))
        self.assertIsNone(helpers.parse_hourly_rate("", "x"))

    def test_bad_rates_are_refused(self):
        for bad in (-1, 100000.01, 1.234, "12", True, float("nan"), [1]):
            with self.assertRaises(https_fn.HttpsError, msg=repr(bad)):
                helpers.parse_hourly_rate(bad, "billingRate")

    def test_payload_only_reads_present_keys(self):
        self.assertEqual(helpers.rates_from_payload({}), {})
        self.assertEqual(
            helpers.rates_from_payload({"billingRate": 80, "payRate": None}),
            {"billingRateCents": 8000, "payRateCents": None},
        )

    def test_amounts(self):
        self.assertEqual(helpers.amount_cents(90, 8000), 12000)
        self.assertIsNone(helpers.amount_cents(90, None))
        self.assertEqual(helpers.money(12000), "120.00")
        self.assertEqual(helpers.money(None), "")


class InviteMismatchTest(unittest.TestCase):
    def test_slug_and_no_workspaces_is_a_mismatch(self):
        self.assertTrue(helpers.invite_mismatch("paper", []))
        self.assertTrue(helpers.invite_mismatch("paper", None))
        self.assertTrue(
            helpers.invite_mismatch(
                "paper", [{"tenantId": "t1", "status": "deactivated"}]
            )
        )

    def test_no_slug_is_never_a_mismatch(self):
        for slug in (None, "", "  ", 7, {"x": 1}, "a" * 201):
            self.assertFalse(helpers.invite_mismatch(slug, []))

    def test_any_active_workspace_is_not_a_mismatch(self):
        # Matched invite (now a member) or an existing member of other workspaces.
        self.assertFalse(
            helpers.invite_mismatch("paper", [{"tenantId": "t1", "status": "active"}])
        )
        self.assertFalse(helpers.invite_mismatch("other", [{"tenantId": "t9"}]))


class AdminNoteTest(unittest.TestCase):
    admin = {"role": "admin", "status": "active"}

    def test_invited_admin_sees_it(self):
        self.assertTrue(helpers.admin_note_due("u2", "u1", self.admin))

    def test_owner_never_sees_it(self):
        self.assertFalse(helpers.admin_note_due("u1", "u1", self.admin))

    def test_workers_and_deactivated_never_see_it(self):
        self.assertFalse(
            helpers.admin_note_due("u2", "u1", {"role": "worker", "status": "active"})
        )
        self.assertFalse(
            helpers.admin_note_due("u2", "u1", {"role": "admin", "status": "deactivated"})
        )
        self.assertFalse(helpers.admin_note_due("u2", "u1", None))

    def test_hidden_after_dismissal(self):
        done = dict(self.admin, adminNoteDismissedAt="2026-10-12T00:00:00Z")
        self.assertFalse(helpers.admin_note_due("u2", "u1", done))


class AdminNoteCallableTest(unittest.TestCase):
    def _run(self, data, member, owner="u1"):
        import main

        client = MagicMock()
        with patch.object(main, "db", return_value=client), patch.object(
            main, "enforce_rate_limit"
        ), patch.object(main, "require_active_member", return_value=member), patch.object(
            main, "tenant_owner_uid", return_value=owner
        ):
            fn = main.admin_note
            while hasattr(fn, "__wrapped__"):
                fn = fn.__wrapped__
            req = MagicMock()
            req.auth.uid = "u2"
            req.auth.token = {"email": "bev@paper.test", "email_verified": True}
            req.data = data
            return fn(req), client

    def test_mark_seen_shows_once_and_writes_member_doc(self):
        out, client = self._run(
            {"tenantId": "t1", "markSeen": True}, {"role": "admin", "status": "active"}
        )
        self.assertEqual(out, {"show": True})
        update = (
            client.collection.return_value.document.return_value.collection.return_value
            .document.return_value.update
        )
        update.assert_called_once()
        self.assertIn("adminNoteDismissedAt", update.call_args.args[0])

    def test_not_shown_again_once_seen(self):
        seen = {"role": "admin", "status": "active", "adminNoteDismissedAt": 1}
        out, client = self._run({"tenantId": "t1", "markSeen": True}, seen)
        self.assertEqual(out, {"show": False})
        client.collection.assert_not_called()

    def test_worker_gets_nothing(self):
        out, client = self._run(
            {"tenantId": "t1", "markSeen": True}, {"role": "worker", "status": "active"}
        )
        self.assertEqual(out, {"show": False})
        client.collection.assert_not_called()

    def test_owner_gets_no_note_and_no_write(self):
        out, client = self._run(
            {"tenantId": "t1", "markSeen": True},
            {"role": "admin", "status": "active"},
            owner="u2",
        )
        self.assertEqual(out, {"show": False})
        client.collection.assert_not_called()


class CurrencyTest(unittest.TestCase):
    def test_valid_currency_wants_three_uppercase_letters(self):
        self.assertEqual(helpers.valid_currency("USD"), "USD")
        self.assertEqual(helpers.valid_currency(" GBP "), "GBP")
        for bad in (None, "", "usd", "US", "USDX", "U$D", 840):
            with self.assertRaises(Exception):
                helpers.valid_currency(bad)

    def test_currency_or_none_and_headers(self):
        self.assertEqual(helpers.currency_or_none("EUR"), "EUR")
        self.assertIsNone(helpers.currency_or_none(None))
        self.assertIsNone(helpers.currency_or_none("eur"))
        self.assertEqual(
            helpers.money_header("pay_amount", "USD"), "pay_amount_usd"
        )
        self.assertEqual(helpers.money_header("pay_amount", None), "pay_amount")


class OwnerSetupTest(unittest.TestCase):
    def test_only_the_owner_until_complete(self):
        self.assertTrue(helpers.owner_setup_due("u1", "u1", {}))
        self.assertFalse(helpers.owner_setup_due("u2", "u1", {}))
        self.assertFalse(helpers.owner_setup_due("u1", "", {}))
        self.assertFalse(helpers.owner_setup_due("u1", "u1", {"setupCompleteAt": 1}))

    def _client(self, projects, cats, invites, members):
        client = MagicMock()
        tenant = client.collection.return_value.document.return_value
        cols = {
            "projects": ["p"] * projects,
            "invites": ["i"] * invites,
            "members": ["m"] * members,
        }

        def col(name):
            c = MagicMock()
            c.limit.return_value.stream.return_value = cols[name]
            return c

        tenant.collection.side_effect = col
        client.collection_group.return_value.where.return_value.limit.return_value.stream.return_value = (
            ["c"] if cats else []
        )
        return client

    def test_setup_done_needs_all_three(self):
        done = helpers.workspace_setup_done
        self.assertFalse(done(self._client(0, False, 1, 2), "t1"))
        self.assertFalse(done(self._client(1, False, 1, 2), "t1"))
        self.assertFalse(done(self._client(1, True, 0, 1), "t1"))
        self.assertTrue(done(self._client(1, True, 1, 1), "t1"))
        self.assertTrue(done(self._client(1, True, 0, 2), "t1"))

    def test_setup_done_uses_one_category_query(self):
        client = self._client(3, True, 1, 1)
        self.assertTrue(helpers.workspace_setup_done(client, "t1"))
        client.collection_group.assert_called_once_with("categories")


if __name__ == "__main__":
    unittest.main()
