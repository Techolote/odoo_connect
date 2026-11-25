from odoo import _, api, fields, models


class ResConfigSettings(models.TransientModel):
    _inherit = 'res.config.settings'

    odoo_connect_push_enabled = fields.Boolean(
        string='Enable Push Notifications',
        config_parameter='odoo_connect.push_enabled',
        default=False,
    )
    odoo_connect_firebase_credentials = fields.Text(
        string='Firebase Service Account JSON',
    )

    @api.model
    def get_values(self):
        res = super().get_values()
        icp = self.env['ir.config_parameter'].sudo()
        res.update(
            odoo_connect_firebase_credentials=icp.get_param(
                'odoo_connect.firebase_credentials', default=''
            ),
        )
        return res

    def set_values(self):
        super().set_values()
        icp = self.env['ir.config_parameter'].sudo()
        icp.set_param(
            'odoo_connect.firebase_credentials',
            (self.odoo_connect_firebase_credentials or '').strip(),
        )

    def action_odoo_connect_send_test_push(self):
        """Send a test FCM push notification to the current user's active devices."""
        self.ensure_one()
        devices = self.env['odoo_connect.device'].search([
            ('user_id', '=', self.env.user.id),
            ('active', '=', True),
        ])
        if not devices:
            return {
                'type': 'ir.actions.client',
                'tag': 'display_notification',
                'params': {
                    'title': _('Odoo Connect'),
                    'message': _(
                        'No active mobile devices are registered for your user. '
                        'Sign in from the Odoo Connect mobile app first.'
                    ),
                    'type': 'warning',
                    'sticky': False,
                },
            }

        fcm_service = self.env['odoo_connect.fcm.service'].sudo()
        result = fcm_service.send_to_tokens(
            tokens=devices.mapped('fcm_token'),
            title=_('Odoo Connect Test'),
            body=_('Push notifications are configured correctly.'),
            data={'type': 'test'},
            force=True,
        )

        if result['sent'] > 0:
            notif_type = 'success'
            message = _(
                'Test notification sent to %(sent)d device(s). Failed: %(failed)d.',
                sent=result['sent'],
                failed=result['failed'],
            )
        else:
            notif_type = 'danger'
            message = _(
                'Failed to send test notification (%(failed)d failed). '
                'Please verify your Firebase Service Account JSON and server logs.',
                failed=result['failed'],
            )

        return {
            'type': 'ir.actions.client',
            'tag': 'display_notification',
            'params': {
                'title': _('Odoo Connect'),
                'message': message,
                'type': notif_type,
                'sticky': False,
            },
        }
