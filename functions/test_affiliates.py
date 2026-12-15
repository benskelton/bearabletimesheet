"""Unit tests for admin favourites / affiliates helpers."""

from __future__ import annotations

import unittest
import urllib.error
from datetime import datetime, timezone
from unittest.mock import MagicMock, patch

from firebase_functions import https_fn

import affiliates


class _Snap:
    def __init__(self, exists=True, data=None, doc_id="x"):
        self.exists = exists
        self._data = data or {}
        self.id = doc_id
        self.reference = MagicMock()

    def to_dict(self):
        return dict(self._data)


class AffiliatesHelpersTest(unittest.TestCase):
    def test_slugify(self):
        self.assertEqual(affiliates.slugify_tool_name("HiBob"), "hibob")
        self.assertEqual(affiliates.slugify_tool_name("  Deel Pay "), "deel-pay")

    def test_seed_tools_exclude_notion(self):
        ids = [t["id"] for t in affiliates.SEED_TOOLS]
        self.assertEqual(ids, ["deel", "rippling", "gusto", "remote", "hibob"])
        self.assertGreater(
            affiliates.SEED_TOOLS[0]["seedCount"],
            affiliates.SEED_TOOLS[1]["seedCount"],
        )

    def _workspace_admin_client(
        self, *, user_role="admin", member_role="admin", tenant_status="active"
    ):
        user_snap = _Snap(
            data={
                "memberships": [
                    {"tenantId": "t1", "role": user_role, "status": "active"}
                ]
            }
        )
        tenant_snap = _Snap(data={"status": tenant_status})
        member_snap = _Snap(data={"role": member_role, "status": "active"})

        def collection(name):
            col = MagicMock()
            if name == "users":
                col.document.return_value.get.return_value = user_snap
            elif name == "tenants":
                tenant_doc = MagicMock()
                tenant_doc.get.return_value = tenant_snap
                members = MagicMock()
                members.document.return_value.get.return_value = member_snap
                tenant_doc.collection.return_value = members
                col.document.return_value = tenant_doc
            return col

        client = MagicMock()
        client.collection.side_effect = collection
        return client

    def test_require_workspace_admin_ok(self):
        affiliates.require_workspace_admin(self._workspace_admin_client(), "u1")

    def test_require_workspace_admin_denied(self):
        with self.assertRaises(https_fn.HttpsError):
            affiliates.require_workspace_admin(
                self._workspace_admin_client(member_role="worker"), "u1"
            )

    def test_require_workspace_admin_denied_when_user_doc_lags(self):
        with self.assertRaises(https_fn.HttpsError):
            affiliates.require_workspace_admin(
                self._workspace_admin_client(
                    user_role="admin", member_role="worker"
                ),
                "u1",
            )

    def test_require_workspace_admin_denied_when_tenant_is_suspended(self):
        with self.assertRaises(https_fn.HttpsError):
            affiliates.require_workspace_admin(
                self._workspace_admin_client(tenant_status="suspended"), "u1"
            )

    def test_toggle_adds_and_removes(self):
        tool_snap = _Snap(data={"name": "Deel", "archived": False})
        missing = _Snap(exists=False)
        client = MagicMock()

        def collection(name):
            col = MagicMock()
            if name == affiliates.TOOLS:
                col.document.return_value.get.return_value = tool_snap
            else:
                doc = MagicMock()
                doc.get.return_value = missing
                col.document.return_value = doc
            return col

        client.collection.side_effect = collection
        out = affiliates.toggle_recommendation(client, "u1", "deel")
        self.assertTrue(out["recommended"])

        existing = _Snap(
            data={
                "adminUid": "u1",
                "toolId": "deel",
                "createdAt": datetime.now(timezone.utc),
            }
        )

        def collection2(name):
            col = MagicMock()
            if name == affiliates.TOOLS:
                col.document.return_value.get.return_value = tool_snap
            else:
                doc = MagicMock()
                doc.get.return_value = existing
                col.document.return_value = doc
            return col

        client.collection.side_effect = collection2
        out2 = affiliates.toggle_recommendation(client, "u1", "deel")
        self.assertFalse(out2["recommended"])

    def test_enqueue_requires_name(self):
        client = MagicMock()
        with self.assertRaises(https_fn.HttpsError):
            affiliates.enqueue_suggestion(client, "u1", raw_name="  ")

    def test_public_tool_hides_blurb_without_live_url(self):
        row = affiliates._tool_public(
            "gusto",
            {
                "name": "Gusto",
                "blurb": "hidden",
                "affiliateUrl": "",
                "linkStatus": "unknown",
            },
            3,
            False,
        )
        self.assertEqual(row["blurb"], "")
        self.assertFalse(row["affiliate"])
        live = affiliates._tool_public(
            "deel",
            {
                "name": "Deel",
                "blurb": "Pay contractors",
                "affiliateUrl": "https://www.deel.com/",
                "linkStatus": "live",
            },
            5,
            True,
        )
        self.assertEqual(live["blurb"], "Pay contractors")
        self.assertTrue(live["affiliate"])



class AffiliateSeedTest(unittest.TestCase):
    def test_seed_reads_once_and_writes_only_missing(self):
        client = MagicMock()
        ids = [t["id"] for t in affiliates.SEED_TOOLS]
        present = set(ids[:-1])
        # Reordered on purpose: get_all does not promise request order.
        client.get_all.return_value = [
            _Snap(exists=i in present, doc_id=i) for i in reversed(ids)
        ]
        batch = client.batch.return_value
        affiliates.ensure_affiliate_seed(client)
        client.get_all.assert_called_once()
        self.assertEqual(len(client.get_all.call_args[0][0]), len(ids))
        client.collection.return_value.document.return_value.get.assert_not_called()
        self.assertEqual(batch.set.call_count, 1)
        batch.commit.assert_called_once()

    def test_seed_all_present_writes_nothing(self):
        client = MagicMock()
        client.get_all.return_value = [
            _Snap(doc_id=t["id"]) for t in affiliates.SEED_TOOLS
        ]
        affiliates.ensure_affiliate_seed(client)
        client.batch.return_value.commit.assert_not_called()


class AffiliateClicksTest(unittest.TestCase):
    def _client(self, tool_snap):
        client = MagicMock()
        tools = MagicMock()
        tools.document.return_value.get.return_value = tool_snap
        clicks = MagicMock()
        client.collection.side_effect = lambda name: (
            tools if name == affiliates.TOOLS else clicks
        )
        return client, tools, clicks

    def test_record_click_increments_utc_day_without_pii(self):
        client, _, clicks = self._client(
            _Snap(
                data={
                    "name": "Deel",
                    "affiliateUrl": "https://www.deel.com/",
                    "linkStatus": "live",
                }
            )
        )
        now = datetime(2026, 10, 10, 23, 30, tzinfo=timezone.utc)
        out = affiliates.record_click(client, "deel", now=now)
        self.assertEqual(out["date"], "2026-10-10")
        parent = clicks.document.return_value
        clicks.document.assert_called_with("deel")
        day_doc = parent.collection.return_value.document
        parent.collection.assert_called_with(affiliates.CLICK_DAYS)
        day_doc.assert_called_with("2026-10-10")
        written = day_doc.return_value.set.call_args[0][0]
        self.assertEqual(set(written), {"date", "count"})

    def test_record_click_rejects_unknown_or_archived(self):
        for snap in (_Snap(exists=False), _Snap(data={"archived": True})):
            client, _, _ = self._client(snap)
            with self.assertRaises(https_fn.HttpsError):
                affiliates.record_click(client, "deel")
        client, _, _ = self._client(_Snap())
        with self.assertRaises(https_fn.HttpsError):
            affiliates.record_click(client, "")

    def test_record_click_rejects_a_link_that_is_not_live(self):
        for data in (
            {"name": "Deel", "affiliateUrl": "", "linkStatus": "live"},
            {
                "name": "Deel",
                "affiliateUrl": "https://www.deel.com/",
                "linkStatus": "broken",
            },
            {
                "name": "Deel",
                "affiliateUrl": "https://www.deel.com/",
                "linkStatus": "unknown",
            },
        ):
            client, _, _ = self._client(_Snap(data=data))
            with self.assertRaises(https_fn.HttpsError) as raised:
                affiliates.record_click(client, "deel")
            self.assertIn("not live", raised.exception.message)

    def test_click_counts_sums_per_tool(self):
        client, tools, clicks = self._client(_Snap())
        tools.stream.return_value = [_Snap(doc_id="deel"), _Snap(doc_id="gusto")]
        q = (
            clicks.document.return_value.collection.return_value
            .where.return_value.where.return_value
        )
        q.stream.side_effect = [
            [_Snap(data={"count": 3}), _Snap(data={"count": 2})],
            [],
        ]
        out = affiliates.click_counts(client, "2026-09-10", "2026-10-10")
        self.assertEqual(out["counts"], {"deel": 5, "gusto": 0})
        self.assertEqual(out["start"], "2026-09-10")

    def test_click_counts_validates_range(self):
        client, _, _ = self._client(_Snap())
        for start, end in (
            ("bad", "2026-10-10"),
            ("2026-10-10", "2026-10-01"),
            ("2025-01-01", "2026-10-10"),
        ):
            with self.assertRaises(https_fn.HttpsError):
                affiliates.click_counts(client, start, end)



class AffiliateLogoTest(unittest.TestCase):
    def test_seed_tools_have_self_hosted_logos(self):
        logos = {t["id"]: t["logoUrl"] for t in affiliates.SEED_TOOLS}
        for tid in ("deel", "rippling", "remote"):
            self.assertEqual(logos[tid], f"/img/affiliates/{tid}.png")
        # Gusto and HiBob require written approval for their marks.
        self.assertEqual(logos["gusto"], "")
        self.assertEqual(logos["hibob"], "")

    def test_logo_url_accepts_https_and_img_paths(self):
        self.assertEqual(affiliates._clean_logo_url(" /img/affiliates/x.png "), "/img/affiliates/x.png")
        self.assertEqual(affiliates._clean_logo_url("https://a.test/l.png"), "https://a.test/l.png")
        self.assertEqual(affiliates._clean_logo_url(""), "")
        for bad in ("http://a.test/l.png", "javascript:alert(1)", "/etc/passwd"):
            with self.assertRaises(https_fn.HttpsError):
                affiliates._clean_logo_url(bad)

    def test_save_tool_updates_logo_only_when_given(self):
        client = MagicMock()
        ref = client.collection.return_value.document.return_value
        ref.get.return_value = _Snap(data={"name": "Deel"})
        affiliates.save_tool(client, tool_id="deel", name="Deel", blurb="", affiliate_url="", archived=False, logo_url="/img/affiliates/deel.png")
        self.assertEqual(ref.update.call_args[0][0]["logoUrl"], "/img/affiliates/deel.png")
        affiliates.save_tool(client, tool_id="deel", name="Deel", blurb="", affiliate_url="", archived=False)
        self.assertNotIn("logoUrl", ref.update.call_args[0][0])

    def test_public_tool_carries_logo(self):
        out = affiliates._tool_public("deel", {"name": "Deel", "logoUrl": "/img/affiliates/deel.png"}, 1, False)
        self.assertEqual(out["logoUrl"], "/img/affiliates/deel.png")


if __name__ == "__main__":
    unittest.main()


class AffiliateAdminVotesTest(unittest.TestCase):
    def test_votes_are_real_recommendations_without_seed(self):
        def doc(doc_id, data):
            d = MagicMock()
            d.id = doc_id
            d.to_dict.return_value = data
            return d

        client = MagicMock()
        tools = [doc("deel", {"name": "Deel", "seedCount": 42})]
        client.collection.side_effect = lambda name: MagicMock(
            stream=MagicMock(return_value=tools if name == affiliates.TOOLS else [])
        )
        with patch.object(affiliates, "ensure_affiliate_seed"), patch.object(
            affiliates, "_active_rec_counts", return_value={"deel": 3}
        ):
            out = affiliates.list_admin_catalogue(client)
            tool = out["tools"][0]
        self.assertEqual(tool["votes"], 3)
        self.assertGreaterEqual(tool["count"], 3)

    def test_probe_url_rejects_private_targets_and_redirects(self):
        private_resolve = lambda host, port, proto=0: [
            (0, 0, 0, "", ("169.254.169.254", 443))
        ]
        public_resolve = lambda host, port, proto=0: [
            (0, 0, 0, "", ("93.184.216.34", 443))
        ]
        self.assertFalse(
            affiliates._probe_url(
                "https://169.254.169.254/latest/meta-data",
                resolve=private_resolve,
            )
        )
        self.assertFalse(
            affiliates._probe_url(
                "http://example.com/",
                resolve=public_resolve,
            )
        )

        class _FakeResp:
            status = 200

            def __init__(self, final_url):
                self._final = final_url

            def geturl(self):
                return self._final

            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

        self.assertTrue(
            affiliates._probe_url(
                "https://example.com/",
                resolve=public_resolve,
                urlopen=lambda req, timeout=8: _FakeResp("https://example.com/ok"),
            )
        )
        self.assertFalse(
            affiliates._probe_url(
                "https://example.com/",
                resolve=public_resolve,
                urlopen=lambda req, timeout=8: _FakeResp("http://127.0.0.1/admin"),
            )
        )

    def test_probe_url_does_not_open_private_redirect_targets(self):
        def resolve(host, port, proto=0):
            if host in ("127.0.0.1", "localhost"):
                return [(0, 0, 0, "", ("127.0.0.1", 443))]
            return [(0, 0, 0, "", ("93.184.216.34", 443))]

        opened = []

        def fake_open(req, timeout=8):
            url = getattr(req, "full_url", req)
            opened.append(url)
            headers = MagicMock()
            headers.get.return_value = "http://127.0.0.1/admin"
            raise urllib.error.HTTPError(url, 302, "Found", headers, None)

        self.assertFalse(
            affiliates._probe_url(
                "https://example.com/",
                resolve=resolve,
                urlopen=fake_open,
            )
        )
        self.assertEqual(opened, ["https://example.com/"])

    def test_moderate_approve_enforces_length_caps(self):
        client = MagicMock()
        snap = _Snap(
            exists=True,
            data={"status": "pending", "rawName": "Acme", "rawUrl": ""},
            doc_id="s1",
        )
        client.collection.return_value.document.return_value.get.return_value = snap
        with self.assertRaises(https_fn.HttpsError):
            affiliates.moderate_suggestion(
                client,
                suggestion_id="s1",
                action="approve",
                name="x" * 121,
            )
        with self.assertRaises(https_fn.HttpsError):
            affiliates.moderate_suggestion(
                client,
                suggestion_id="s1",
                action="approve",
                name="Acme",
                blurb="b" * 201,
            )
        with self.assertRaises(https_fn.HttpsError):
            affiliates.moderate_suggestion(
                client,
                suggestion_id="s1",
                action="approve",
                name="Acme",
                affiliate_url="https://example.com/" + ("a" * 2040),
            )




class AffiliateTestLinksTest(unittest.TestCase):
    def test_slow_host_is_left_unanswered_inside_budget(self):
        import threading

        release = threading.Event()
        fast = _Snap(data={"affiliateUrl": "https://fast.example"}, doc_id="fast")
        dead = _Snap(data={"affiliateUrl": "https://dead.example"}, doc_id="dead")
        slow = _Snap(data={"affiliateUrl": "https://slow.example"}, doc_id="slow")
        bare = _Snap(data={"affiliateUrl": ""}, doc_id="bare")
        client = MagicMock()
        client.collection.return_value.stream.return_value = [fast, dead, slow, bare]

        def probe(url):
            if "slow" in url:
                release.wait(5)
            return "fast" in url

        try:
            with patch.object(affiliates, "_probe_url", side_effect=probe), patch.object(
                affiliates, "LINK_CHECK_BUDGET_SEC", 0.2
            ):
                out = affiliates.test_affiliate_links(client)
        finally:
            release.set()
        self.assertEqual(out["checked"], 2)
        self.assertEqual(out["unanswered"], 1)
        self.assertEqual(
            {r["id"]: r["linkStatus"] for r in out["results"]},
            {"fast": "live", "dead": "broken"},
        )
        slow.reference.update.assert_not_called()
