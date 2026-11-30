import html
import re

from odoo import api, models
from odoo.tools import html2plaintext

_HTML_TAG_RE = re.compile(r'<[^>]+>')
_WHITESPACE_RE = re.compile(r'\s+')
_MAX_PREVIEW_LENGTH = 200


class MailMessage(models.Model):
    _inherit = 'mail.message'

    @api.model
    def _odoo_connect_strip_html(self, body, max_length=_MAX_PREVIEW_LENGTH):
        """Convert HTML message body into a clean single-line plain-text preview."""
        if not body:
            return ''
        raw = str(body)
        try:
            text = html2plaintext(raw)
        except Exception:
            text = html.unescape(_HTML_TAG_RE.sub(' ', raw))
        cleaned = _WHITESPACE_RE.sub(' ', text).strip()
        if max_length and len(cleaned) > max_length:
            return cleaned[: max_length - 1].rstrip() + '…'
        return cleaned
