from concurrent.futures import ThreadPoolExecutor
import logging
import threading

from odoo import SUPERUSER_ID, _, api, models
from odoo.modules.registry import Registry

from .fcm_service import send_fcm_http_batch

_logger = logging.getLogger(__name__)

_FCM_EXECUTOR = ThreadPoolExecutor(
    max_workers=4,
    thread_name_prefix='odoo_connect_fcm',
)


class DiscussChannel(models.Model):
    _inherit = 'discuss.channel'

    def _notify_thread_by_web_push(self, message, recipients_data, msg_vals=False, **kwargs):
        """Piggyback on Odoo's own web push step to also notify mobile devices.

        ``recipients_data`` is computed by ``discuss.channel._notify_get_recipients``,
        so the mobile push honours exactly the same rules as Odoo Discuss:
        author exclusion, per-channel and per-user mute, "mentions only"
        defaults on public channels, ``no_notif`` settings and message types.
        """
        try:
            self._odoo_connect_notify_mobile(message, recipients_data, msg_vals=msg_vals)
        except Exception:
            _logger.exception('Odoo Connect failed while preparing mobile push notifications.')
        return super()._notify_thread_by_web_push(message, recipients_data, msg_vals=msg_vals, **kwargs)

    def _odoo_connect_get_recipient_partner_ids(self, message, recipients_data, msg_vals=False):
        web_push_recipients = [r for r in recipients_data or [] if r.get('notif') == 'web_push']
        if not web_push_recipients:
            return []
        return self._extract_partner_ids_for_notifications(
            message, dict(msg_vals or {}), web_push_recipients
        )

    def _odoo_connect_build_job(self, message, tokens):
        self.ensure_one()
        message_sudo = message.sudo()
        author = message_sudo.author_id or message_sudo.author_guest_id
        author_name = author.name or message_sudo.email_from or _('Odoo')

        preview = self.env['mail.message']._odoo_connect_strip_html(message_sudo.body)
        if not preview:
            preview = _('Sent an attachment') if message_sudo.attachment_ids else _('New message')

        if self.channel_type == 'chat':
            title = author_name
            body = preview
        else:
            title = self.name or author_name
            body = f'{author_name}: {preview}'

        return {
            'tokens': tokens,
            'title': title,
            'body': body,
            'data': {
                'channel_id': str(self.id),
                'channel_type': str(self.channel_type or ''),
                'message_id': str(message_sudo.id),
                'author_name': str(author_name),
                'preview': str(preview),
            },
        }

    def _odoo_connect_notify_mobile(self, message, recipients_data, msg_vals=False):
        self.ensure_one()
        fcm_service = self.env['odoo_connect.fcm.service'].sudo()
        if not fcm_service._is_push_enabled():
            return

        partner_ids = self._odoo_connect_get_recipient_partner_ids(
            message, recipients_data, msg_vals=msg_vals
        )
        if not partner_ids:
            return

        devices = self.env['odoo_connect.device'].sudo().search([
            ('user_id.partner_id', 'in', partner_ids),
            ('user_id.active', '=', True),
            ('user_id.share', '=', False),
            ('active', '=', True),
        ])
        tokens = [token for token in devices.mapped('fcm_token') if token]
        if not tokens:
            return

        self._odoo_connect_dispatch(self._odoo_connect_build_job(message, tokens))

    def _odoo_connect_dispatch(self, job):
        """Send the push after commit, in a background thread, without holding a cursor."""
        fcm_service = self.env['odoo_connect.fcm.service'].sudo()
        if getattr(threading.current_thread(), 'testing', False):
            fcm_service.send_to_tokens(
                tokens=job['tokens'],
                title=job['title'],
                body=job['body'],
                data=job['data'],
            )
            return

        # Read credentials on the current transaction so the worker holds NO
        # PostgreSQL cursor during HTTP I/O.
        credentials_info = fcm_service._get_firebase_credentials_info()
        if not credentials_info:
            return

        dbname = self.env.cr.dbname

        def _dispatch_after_commit():
            _FCM_EXECUTOR.submit(_odoo_connect_dispatch_worker, dbname, credentials_info, job)

        self.env.cr.postcommit.add(_dispatch_after_commit)


def _odoo_connect_dispatch_worker(dbname, credentials_info, job):
    """Background worker: FCM HTTPS I/O first, then a short-lived cursor only if
    invalid tokens must be deactivated."""
    try:
        http_result = send_fcm_http_batch(
            credentials_info=credentials_info,
            tokens=job['tokens'],
            title=job['title'],
            body=job['body'],
            data=job['data'],
        )
    except Exception:
        _logger.exception('Odoo Connect background FCM dispatch failed for a message.')
        return

    invalid_tokens = http_result.get('invalid_tokens') or []
    if not invalid_tokens:
        return

    try:
        with Registry(dbname).cursor() as cr:
            env = api.Environment(cr, SUPERUSER_ID, {})
            env['odoo_connect.fcm.service']._deactivate_invalid_tokens(invalid_tokens)
    except Exception:
        _logger.exception('Odoo Connect failed to deactivate invalid FCM tokens in background worker.')
