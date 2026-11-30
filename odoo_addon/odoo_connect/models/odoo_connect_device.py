from datetime import timedelta
import logging

from odoo import _, api, fields, models
from odoo.exceptions import AccessError, ValidationError

_logger = logging.getLogger(__name__)

VALID_PLATFORMS = ('android', 'ios')
# Firebase treats tokens unused for 270 days as expired. The app re-registers
# on every session start, so last_seen is a reliable activity signal.
STALE_DEVICE_DAYS = 270
# Archived devices are kept a while for auditing, then purged.
ARCHIVED_DEVICE_RETENTION_DAYS = 90


class OdooConnectDevice(models.Model):
    _name = 'odoo_connect.device'
    _description = 'Odoo Connect Mobile Device'
    _order = 'last_seen desc, id desc'

    user_id = fields.Many2one(
        comodel_name='res.users',
        string='User',
        required=True,
        ondelete='cascade',
        index=True,
    )
    fcm_token = fields.Char(
        string='FCM Token',
        required=True,
        index=True,
    )
    platform = fields.Selection(
        selection=[
            ('android', 'Android'),
            ('ios', 'iOS'),
        ],
        string='Platform',
        required=True,
        default='android',
    )
    device_name = fields.Char(string='Device Name')
    active = fields.Boolean(string='Active', default=True, index=True)
    last_seen = fields.Datetime(
        string='Last Seen',
        default=fields.Datetime.now,
    )

    _sql_constraints = [
        (
            'fcm_token_unique',
            'UNIQUE(fcm_token)',
            'The FCM token must be unique across all registered devices.',
        ),
    ]

    @api.depends('device_name', 'platform', 'user_id.name')
    def _compute_display_name(self):
        for device in self:
            if device.device_name:
                device.display_name = device.device_name
            else:
                platform_label = dict(self._fields['platform'].selection).get(
                    device.platform, 'Device'
                )
                user_name = device.user_id.name or ''
                device.display_name = (
                    f'{platform_label} ({user_name})' if user_name else platform_label
                )

    @api.model
    def register_device(self, user, fcm_token, platform='android', device_name=False):
        """Upsert a device FCM token for the given user.

        If the token already exists (even inactive or assigned to another user
        who previously logged in on the same device), it is reassigned to
        ``user`` and reactivated.
        """
        if not user or len(user) != 1:
            raise ValidationError(_('A single valid user is required to register a device.'))

        if not self.env.su:
            if not self.env.user._is_internal():
                raise AccessError(_('Only internal users can register mobile devices.'))
            if user != self.env.user:
                raise AccessError(_('You can only register devices for your own user.'))

        token = (fcm_token or '').strip()
        if not token:
            raise ValidationError(_('A non-empty FCM token is required.'))

        normalized_platform = (platform or 'android').strip().lower()
        if normalized_platform not in VALID_PLATFORMS:
            raise ValidationError(
                _("Invalid platform '%(platform)s'. Expected 'android' or 'ios'.", platform=platform)
            )

        clean_device_name = (device_name or '').strip() or False
        now = fields.Datetime.now()

        existing = self.sudo().with_context(active_test=False).search(
            [('fcm_token', '=', token)],
            limit=1,
        )
        if existing:
            reassigned_user = existing.user_id.id != user.id
            vals = {
                'user_id': user.id,
                'platform': normalized_platform,
                'active': True,
                'last_seen': now,
            }
            if reassigned_user:
                # Never leak the previous user's device name on account switch.
                vals['device_name'] = clean_device_name or ''
            elif clean_device_name:
                vals['device_name'] = clean_device_name
            existing.write(vals)
            device = existing
        else:
            device = self.sudo().create({
                'user_id': user.id,
                'fcm_token': token,
                'platform': normalized_platform,
                'device_name': clean_device_name,
                'active': True,
                'last_seen': now,
            })

        return device.with_env(self.env)

    @api.model
    def unregister_device(self, user, fcm_token):
        """Deactivate a device token belonging to the given user."""
        if not user or len(user) != 1:
            return False

        if not self.env.su:
            if not self.env.user._is_internal():
                raise AccessError(_('Only internal users can unregister mobile devices.'))
            if user != self.env.user:
                raise AccessError(_('You can only unregister devices for your own user.'))

        token = (fcm_token or '').strip()
        if not token:
            return False

        device = self.sudo().with_context(active_test=False).search(
            [
                ('fcm_token', '=', token),
                ('user_id', '=', user.id),
            ],
            limit=1,
        )
        if not device:
            return False

        device.write({
            'active': False,
            'last_seen': fields.Datetime.now(),
        })
        return True

    @api.model
    def _cron_cleanup_stale_devices(self):
        """Archive devices not seen in STALE_DEVICE_DAYS and purge old archived ones."""
        now = fields.Datetime.now()
        Device = self.sudo().with_context(active_test=False)

        # Purge first, measured from when the device was archived (write_date),
        # so devices archived below are kept for the full retention period.
        expired = Device.search([
            ('active', '=', False),
            ('write_date', '<', now - timedelta(days=ARCHIVED_DEVICE_RETENTION_DAYS)),
        ])
        expired_count = len(expired)
        expired.unlink()

        stale = Device.search([
            ('active', '=', True),
            ('last_seen', '<', now - timedelta(days=STALE_DEVICE_DAYS)),
        ])
        stale.write({'active': False})

        if stale or expired_count:
            _logger.info(
                'Odoo Connect device cleanup: %d archived as stale, %d purged.',
                len(stale), expired_count,
            )


class ResUsers(models.Model):
    _inherit = 'res.users'

    odoo_connect_device_ids = fields.One2many(
        comodel_name='odoo_connect.device',
        inverse_name='user_id',
        string='Odoo Connect Devices',
    )
