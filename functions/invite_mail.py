"""Invite email via Resend. The API key stays in the environment.

Production binds RESEND_API_KEY on invite_member and resend_invite (Firebase Secret Manager).
Never hardcode it.
"""

from __future__ import annotations

import logging
import os
import re

LOGGER = logging.getLogger("invite_mail")

INVITE_FROM = "contact@bearabletimesheet.com"
_FALLBACK_URL = "https://bearabletimesheet.com"
_FALLBACK_WORKSPACE = "Workspace"
_KEY_RE = re.compile(r"re_[A-Za-z0-9_\-]+")



def invite_subject(workspace_name: str) -> str:
    """Plain subject. Empty names become Workspace.

    Whitespace, including newlines, is collapsed so a name cannot break the line.
    """
    name = " ".join(str(workspace_name or "").split()) or _FALLBACK_WORKSPACE
    return f"{name} invitation to Bearable Timesheet."


def resend_api_key() -> str:
    """Secret injected as RESEND_API_KEY. Empty when it is not configured."""
    return os.environ.get("RESEND_API_KEY", "").strip()


def invite_html(*, workspace_name: str, invite_url: str) -> str:
    """Plain English, a little dry. The link is the sign-in URL we were given."""
    name = _html_text(str(workspace_name or "").strip() or "the workspace")
    url = str(invite_url or "").strip() or _FALLBACK_URL
    href = _html_attr(url)
    visible = _html_text(url)
    return (
        "<p>Hello,</p>"
        f"<p>You are invited to <strong>{name}</strong> on Bearable Timesheet.</p>"
        "<p>Sign in with the Google account this message was sent to. "
        "That is the whole task.</p>"
        f'<p><a href="{href}">Open Bearable Timesheet</a></p>'
        f"<p>{visible}</p>"
        "<p>You are expected. No fuss. Sign in when you like, within 30 days.</p>"
    )


def send_invite_email(
    *,
    to_email: str,
    workspace_name: str,
    invite_url: str,
    sender=None,
) -> bool:
    """Send one invite. False on any failure. Never raises and never rolls back."""
    key = resend_api_key()
    if not key:
        LOGGER.warning("invite email skipped: RESEND_API_KEY is not set")
        return False
    to = str(to_email or "").strip()
    if not to or "@" not in to:
        LOGGER.warning("invite email skipped: missing address")
        return False
    payload = {
        "from": INVITE_FROM,
        "to": to,
        "subject": invite_subject(workspace_name),
        "html": invite_html(workspace_name=workspace_name, invite_url=invite_url),
    }
    try:
        if sender is None:
            import resend

            resend.api_key = key
            sender = resend.Emails.send
        sender(payload)
        return True
    except Exception as exc:
        LOGGER.warning("invite email failed: %s", _safe_error(exc))
        return False


def _html_text(value: str) -> str:
    return (
        value.replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
    )


def _html_attr(value: str) -> str:
    return _html_text(value).replace('"', "&quot;")


def _safe_error(exc: BaseException) -> str:
    text = f"{type(exc).__name__}: {exc}"
    return _KEY_RE.sub("re_[redacted]", text)[:300]
