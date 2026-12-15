"""Fetch an external affiliate logo, shrink it to a 64px PNG, self-host it.

Server-side so the catalogue never hot-links a brand's site. Guards: https
only, public IPs only (checked per redirect hop), ~10s timeout, 2 MB cap,
image content types only.
"""

from __future__ import annotations

import io
import ipaddress
import socket
import time
import urllib.error
import urllib.parse
import urllib.request

from helpers import invalid

LOGO_SIZE = 64
MAX_BYTES = 2 * 1024 * 1024
TIMEOUT_S = 10
MAX_REDIRECTS = 3
STORAGE_PREFIX = "affiliate-logos"
CACHE_CONTROL = "public, max-age=31536000, immutable"
ALLOWED_TYPES = {
    "image/png": "png",
    "image/jpeg": "jpg",
    "image/jpg": "jpg",
    "image/webp": "webp",
    "image/svg+xml": "svg",
    "image/x-icon": "ico",
    "image/vnd.microsoft.icon": "ico",
    "image/ico": "ico",
}


def is_public_ip(addr: str) -> bool:
    ip = ipaddress.ip_address(addr)
    if isinstance(ip, ipaddress.IPv6Address) and ip.ipv4_mapped:
        ip = ip.ipv4_mapped
    return ip.is_global and not ip.is_multicast


def check_url(url: str, resolve=socket.getaddrinfo) -> None:
    parts = urllib.parse.urlsplit(url)
    if parts.scheme != "https" or not parts.hostname:
        raise invalid("Logo URL must be https.")
    if parts.username or parts.password:
        raise invalid("Logo URL must not contain credentials.")
    if parts.port not in (None, 443):
        raise invalid("Logo URL must use the standard https port.")
    try:
        infos = resolve(parts.hostname, 443, proto=socket.IPPROTO_TCP)
    except OSError:
        raise invalid("Logo host could not be found.")
    addrs = {info[4][0] for info in infos}
    if not addrs or not all(is_public_ip(a) for a in addrs):
        raise invalid("Logo URL must point to a public internet address.")


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):  # noqa: D401
        return None


def _open(url: str):
    opener = urllib.request.build_opener(_NoRedirect)
    req = urllib.request.Request(
        url,
        headers={"User-Agent": "BearableTimesheet-LogoFetcher/1.0", "Accept": "image/*"},
    )
    return opener.open(req, timeout=TIMEOUT_S)


def download(url: str, *, opener=_open, resolve=socket.getaddrinfo) -> tuple[bytes, str]:
    """Return (bytes, kind) where kind is png/jpg/webp/svg/ico."""
    deadline = time.monotonic() + TIMEOUT_S
    for _ in range(MAX_REDIRECTS + 1):
        check_url(url, resolve)
        try:
            resp = opener(url)
        except urllib.error.HTTPError as e:
            if e.code in (301, 302, 303, 307, 308) and e.headers.get("Location"):
                url = urllib.parse.urljoin(url, e.headers["Location"])
                continue
            raise invalid(f"Logo download failed (HTTP {e.code}).")
        except (urllib.error.URLError, OSError, ValueError):
            raise invalid("Logo download failed or timed out.")
        with resp:
            ctype = (resp.headers.get("Content-Type") or "").split(";")[0].strip().lower()
            kind = ALLOWED_TYPES.get(ctype)
            if kind is None:
                raise invalid(
                    "Logo must be an SVG, PNG, JPG, WebP or ICO image"
                    f" (got {ctype or 'unknown type'})."
                )
            length = resp.headers.get("Content-Length")
            if length and length.isdigit() and int(length) > MAX_BYTES:
                raise invalid("Logo is larger than 2 MB.")
            chunks, total = [], 0
            while True:
                if time.monotonic() > deadline:
                    raise invalid("Logo download timed out.")
                chunk = resp.read(64 * 1024)
                if not chunk:
                    break
                total += len(chunk)
                if total > MAX_BYTES:
                    raise invalid("Logo is larger than 2 MB.")
                chunks.append(chunk)
            return b"".join(chunks), kind
    raise invalid("Logo URL redirects too many times.")


def _rasterise_svg(data: bytes) -> bytes:
    try:
        import cairosvg  # needs the system cairo library
    except (ImportError, OSError):
        raise invalid("SVG logos are not supported here; use a PNG, JPG, WebP or ICO URL.")
    try:
        return cairosvg.svg2png(
            bytestring=data, output_width=LOGO_SIZE * 4, unsafe=False
        )
    except Exception:
        raise invalid("Could not read that SVG logo.")


def to_square_png(data: bytes, kind: str) -> bytes:
    from PIL import Image

    if kind == "svg":
        data = _rasterise_svg(data)
    Image.MAX_IMAGE_PIXELS = 40_000_000
    try:
        img = Image.open(io.BytesIO(data))
        if kind == "ico" and getattr(img, "ico", None) is not None:
            sizes = sorted(img.ico.sizes(), key=lambda s: s[0] * s[1])
            img.size = sizes[-1]
        img.load()
    except Exception:
        raise invalid("Could not read that logo image.")
    img = img.convert("RGBA")
    img.thumbnail((LOGO_SIZE, LOGO_SIZE), Image.LANCZOS)
    canvas = Image.new("RGBA", (LOGO_SIZE, LOGO_SIZE), (0, 0, 0, 0))
    canvas.paste(
        img, ((LOGO_SIZE - img.width) // 2, (LOGO_SIZE - img.height) // 2), img
    )
    out = io.BytesIO()
    canvas.save(out, format="PNG", optimize=True)
    return out.getvalue()


def public_url(bucket_name: str, path: str, version: int) -> str:
    # Plain GCS public URL: the Firebase download endpoint enforces App Check,
    # which an <img>/image fetch cannot carry.
    return f"https://storage.googleapis.com/{bucket_name}/{path}?v={version}"


def is_hosted_url(url: str) -> bool:
    return url.startswith("https://storage.googleapis.com/") and (
        f"/{STORAGE_PREFIX}/" in url
    )


def store_png(tool_id: str, png: bytes) -> str:
    from firebase_admin import storage

    bucket = storage.bucket()
    path = f"{STORAGE_PREFIX}/{tool_id}.png"
    blob = bucket.blob(path)
    blob.cache_control = CACHE_CONTROL
    blob.upload_from_string(png, content_type="image/png")
    blob.make_public()
    return public_url(bucket.name, path, int(time.time()))


def import_logo(url: str, tool_id: str, *, fetch=download, store=store_png) -> str:
    data, kind = fetch(url)
    return store(tool_id, to_square_png(data, kind))
