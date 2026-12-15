"""Tests for server-side affiliate logo import."""

from __future__ import annotations

import io
import socket
import unittest
import urllib.error
from email.message import Message
from unittest.mock import MagicMock

from firebase_functions import https_fn
from PIL import Image

import affiliates
import logo_import


def _resolve(ip):
    return lambda host, port, proto=0: [(socket.AF_INET, 1, 6, "", (ip, port))]


PUBLIC = _resolve("93.184.216.34")


class _Resp(io.BytesIO):
    def __init__(self, body, ctype, length=None):
        super().__init__(body)
        self.headers = Message()
        self.headers["Content-Type"] = ctype
        if length is not None:
            self.headers["Content-Length"] = str(length)


def _png(w, h, colour=(255, 0, 0, 255)):
    out = io.BytesIO()
    Image.new("RGBA", (w, h), colour).save(out, format="PNG")
    return out.getvalue()


class CheckUrlTest(unittest.TestCase):
    def test_rejects_http_and_private(self):
        for url, resolve in [
            ("http://a.test/x.png", PUBLIC),
            ("https://a.test/x.png", _resolve("127.0.0.1")),
            ("https://a.test/x.png", _resolve("10.0.0.5")),
            ("https://a.test/x.png", _resolve("169.254.169.254")),
            ("https://a.test/x.png", _resolve("192.168.1.1")),
            ("https://a.test:8443/x.png", PUBLIC),
            ("https://u:p@a.test/x.png", PUBLIC),
        ]:
            with self.assertRaises(https_fn.HttpsError, msg=url):
                logo_import.check_url(url, resolve)

    def test_ipv6_loopback_and_mapped(self):
        self.assertFalse(logo_import.is_public_ip("::1"))
        self.assertFalse(logo_import.is_public_ip("::ffff:127.0.0.1"))
        self.assertTrue(logo_import.is_public_ip("93.184.216.34"))

    def test_accepts_public_https(self):
        logo_import.check_url("https://a.test/x.png", PUBLIC)


class DownloadTest(unittest.TestCase):
    def test_rejects_non_image(self):
        with self.assertRaises(https_fn.HttpsError) as ctx:
            logo_import.download(
                "https://a.test/x", opener=lambda u: _Resp(b"<html>", "text/html"), resolve=PUBLIC
            )
        self.assertIn("SVG, PNG, JPG, WebP or ICO", ctx.exception.message)

    def test_rejects_oversize(self):
        big = b"0" * (logo_import.MAX_BYTES + 1)
        with self.assertRaises(https_fn.HttpsError):
            logo_import.download(
                "https://a.test/x", opener=lambda u: _Resp(big, "image/png"), resolve=PUBLIC
            )
        with self.assertRaises(https_fn.HttpsError):
            logo_import.download(
                "https://a.test/x",
                opener=lambda u: _Resp(b"x", "image/png", length=10**8),
                resolve=PUBLIC,
            )

    def test_redirect_to_private_blocked(self):
        def opener(url):
            if "a.test" in url:
                hdrs = Message()
                hdrs["Location"] = "https://internal.test/x.png"
                raise urllib.error.HTTPError(url, 302, "Found", hdrs, None)
            return _Resp(_png(4, 4), "image/png")

        def resolve(host, port, proto=0):
            ip = "10.0.0.1" if host == "internal.test" else "93.184.216.34"
            return [(socket.AF_INET, 1, 6, "", (ip, port))]

        with self.assertRaises(https_fn.HttpsError):
            logo_import.download("https://a.test/x", opener=opener, resolve=resolve)

    def test_returns_bytes_and_kind(self):
        data, kind = logo_import.download(
            "https://a.test/x",
            opener=lambda u: _Resp(b"abc", "image/svg+xml; charset=utf-8"),
            resolve=PUBLIC,
        )
        self.assertEqual((data, kind), (b"abc", "svg"))


class ResizeTest(unittest.TestCase):
    def test_wide_png_padded_to_square(self):
        out = Image.open(io.BytesIO(logo_import.to_square_png(_png(200, 100), "png")))
        self.assertEqual(out.size, (64, 64))
        self.assertEqual(out.mode, "RGBA")
        self.assertEqual(out.getpixel((32, 2))[3], 0)  # transparent pad
        self.assertEqual(out.getpixel((32, 32))[:3], (255, 0, 0))

    def test_garbage_rejected(self):
        with self.assertRaises(https_fn.HttpsError):
            logo_import.to_square_png(b"not an image", "png")

    def test_svg_rasterised_or_clearly_rejected(self):
        svg = b'<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="10" height="10" fill="#00f"/></svg>'
        try:
            png = logo_import.to_square_png(svg, "svg")
        except https_fn.HttpsError as e:
            self.assertIn("SVG", e.message)
            return
        self.assertEqual(Image.open(io.BytesIO(png)).size, (64, 64))

    def test_public_url_and_hosted_detection(self):
        url = logo_import.public_url("b.firebasestorage.app", "affiliate-logos/deel.png", 7)
        self.assertEqual(
            url,
            "https://storage.googleapis.com/b.firebasestorage.app/affiliate-logos/deel.png?v=7",
        )
        self.assertTrue(logo_import.is_hosted_url(url))
        self.assertFalse(logo_import.is_hosted_url("https://deel.com/x.png"))


class SaveToolImportTest(unittest.TestCase):
    def _client(self, existing):
        client = MagicMock()
        ref = client.collection.return_value.document.return_value
        snap = MagicMock(exists=True)
        snap.to_dict.return_value = existing
        ref.get.return_value = snap
        return client, ref

    def test_external_logo_imported(self):
        client, ref = self._client({"logoUrl": "/img/affiliates/deel.png"})
        importer = MagicMock(return_value="https://storage.googleapis.com/b/affiliate-logos/deel.png?v=1")
        affiliates.save_tool(client, tool_id="deel", name="Deel", blurb="", affiliate_url="", archived=False,
                             logo_url="https://deel.com/logo.png", logo_importer=importer)
        importer.assert_called_once_with("https://deel.com/logo.png", "deel")
        payload = ref.update.call_args[0][0]
        self.assertTrue(payload["logoUrl"].startswith("https://storage.googleapis.com/"))
        self.assertEqual(payload["logoSourceUrl"], "https://deel.com/logo.png")

    def test_img_path_and_unchanged_not_imported(self):
        client, ref = self._client({"logoUrl": "https://storage.googleapis.com/b/affiliate-logos/deel.png?v=1"})
        importer = MagicMock()
        affiliates.save_tool(client, tool_id="deel", name="Deel", blurb="", affiliate_url="", archived=False,
                             logo_url="/img/affiliates/deel.png", logo_importer=importer)
        self.assertEqual(ref.update.call_args[0][0]["logoUrl"], "/img/affiliates/deel.png")
        affiliates.save_tool(client, tool_id="deel", name="Deel", blurb="", affiliate_url="", archived=False,
                             logo_url="https://storage.googleapis.com/b/affiliate-logos/deel.png?v=1",
                             logo_importer=importer)
        importer.assert_not_called()
        self.assertNotIn("logoSourceUrl", ref.update.call_args[0][0])

    def test_import_error_propagates_without_write(self):
        client, ref = self._client({})
        def boom(url, tid):
            raise logo_import.invalid("Logo is larger than 2 MB.")
        with self.assertRaises(https_fn.HttpsError):
            affiliates.save_tool(client, tool_id="deel", name="Deel", blurb="", affiliate_url="", archived=False,
                                 logo_url="https://deel.com/big.png", logo_importer=boom)
        ref.update.assert_not_called()


if __name__ == "__main__":
    unittest.main()
