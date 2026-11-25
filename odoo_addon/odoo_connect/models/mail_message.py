from concurrent.futures import ThreadPoolExecutor
import html
import logging
import re
import threading

from odoo import SUPERUSER_ID, _, api, fields, models
from odoo.modules.registry import Registry
from odoo.tools import html2plaintext

from .fcm_service import send_fcm_http_batch

_logger = logging.getLogger(__name__)

_HTML_TAG_RE = re.compile(r'<[^>]+>')
_WHITESPACE_RE = re.compile(r'\s+')
_MAX_PREVIEW_LENGTH = 200

_FCM_EXECUTOR = ThreadPoolExecutor(
    max_workers=4,
    thread_name_prefix='odoo_connect_fcm',
)


class MailMessage(models.Model):
    _inherit = 'mail.message'

    @api.model_create_multi
    def create(self, vals_list):
        messages = super().create(vals_list)
        try:
            self._odoo_connect_schedule_push_notifications(messages)
        except Exception:
            _logger.exception(
                'Odoo Connect failed while preparing push notifications for new messages.'
            )
        return messages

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

    @api.model
    def _odoo_connect_is_member_muted(self, member, now):
        """Return True if the discuss.channel.member has muted notifications."""
        if 'mute_until_dt' in member._fields and member.mute_until_dt:
            if member.mute_until_dt > now:
                return True
        if 'custom_notifications' in member._fields:
            if member.custom_notifications == 'no_notif':
                return True
        return False

    @api.model
    def _odoo_connect_collect_notifications(self, messages):
        """Build a list of push notification job dicts for eligible Discuss messages."""
        channel_messages = messages.filtered(
            lambda m: (
                m.model == 'discuss.channel'
                and m.res_id
                and m.message_type in ('comment', 'notification')
            )
        )
        if not channel_messages:
            return []

        fcm_service = self.env['odoo_connect.fcm.service'].sudo()
        if not fcm_service._is_push_enabled():
            return []

        channel_ids = list(set(channel_messages.mapped('res_id')))
        channels_by_id = {
            ch.id: ch
            for ch in self.env['discuss.channel'].sudo().browse(channel_ids).exists()
        }
        if not channels_by_id:
            return []

        now = fields.Datetime.now()
        Device = self.env['odoo_connect.device'].sudo()
        jobs = []

        for message in channel_messages:
            channel = channels_by_id.get(message.res_id)
            if not channel:
                continue

            author_partner_id = message.author_id.id if message.author_id else False
            recipient_partner_ids = []
            for member in channel.channel_member_ids:
                partner = member.partner_id
                if not partner:
                    continue
                if author_partner_id and partner.id == author_partner_id:
                    continue
                if self._odoo_connect_is_member_muted(member, now):
                    continue
                recipient_partner_ids.append(partner.id)

            if not recipient_partner_ids:
                continue

            devices = Device.search([
                ('user_id.partner_id', 'in', recipient_partner_ids),
                ('user_id.active', '=', True),
                ('active', '=', True),
            ])
            tokens = [d.fcm_token for d in devices if d.fcm_token]
            if not tokens:
                continue

            author_name = (
                message.author_id.name
                or message.email_from
                or _('Odoo')
            )
            preview = self._odoo_connect_strip_html(message.body)
            if not preview:
                preview = _('Sent an attachment') if message.attachment_ids else _('New message')

            channel_type = getattr(channel, 'channel_type', False)
            if channel_type == 'chat':
                title = author_name
                notif_body = preview
            else:
                title = channel.name or author_name
                notif_body = f'{author_name}: {preview}'

            jobs.append({
                'tokens': tokens,
                'title': title,
                'body': notif_body,
                'data': {
                    'channel_id': str(channel.id),
                    'message_id': str(message.id),
                    'author_name': str(author_name),
                    'preview': str(preview),
                },
            })

        return jobs

    @api.model
    def _odoo_connect_schedule_push_notifications(self, messages):
        """Collect eligible notifications and dispatch them without blocking Odoo UI."""
        jobs = self._odoo_connect_collect_notifications(messages)
        if not jobs:
            return

        fcm_service = self.env['odoo_connect.fcm.service'].sudo()
        if getattr(threading.current_thread(), 'testing', False):
            for job in jobs:
                fcm_service.send_to_tokens(
                    tokens=job['tokens'],
                    title=job['title'],
                    body=job['body'],
                    data=job['data'],
                )
            return

        # Read credentials on the current transaction before submitting to the
        # bounded pool so the worker holds NO PostgreSQL cursor during HTTP I/O.
        credentials_info = fcm_service._get_firebase_credentials_info()
        if not credentials_info:
            return

        dbname = self.env.cr.dbname

        def _dispatch_after_commit():
            _FCM_EXECUTOR.submit(
                self._odoo_connect_dispatch_worker,
                dbname,
                credentials_info,
                jobs,
            )

        self.env.cr.postcommit.add(_dispatch_after_commit)

    @staticmethod
    def _odoo_connect_dispatch_worker(dbname, credentials_info, jobs):
        """Background worker that performs FCM HTTPS I/O without holding a DB cursor.

        A short-lived DB cursor is opened afterwards only if invalid tokens need
        to be deactivated.
        """
        invalid_tokens = []
        for job in jobs:
            try:
                http_result = send_fcm_http_batch(
                    credentials_info=credentials_info,
                    tokens=job['tokens'],
                    title=job['title'],
                    body=job['body'],
                    data=job['data'],
                )
                invalid_tokens.extend(http_result.get('invalid_tokens') or [])
            except Exception:
                _logger.exception(
                    'Odoo Connect background FCM dispatch failed for a message.'
                )

        if not invalid_tokens:
            return

        try:
            with Registry(dbname).cursor() as cr:
                env = api.Environment(cr, SUPERUSER_ID, {})
                env['odoo_connect.fcm.service']._deactivate_invalid_tokens(invalid_tokens)
        except Exception:
            _logger.exception(
                'Odoo Connect failed to deactivate invalid FCM tokens in background worker.'
            )
