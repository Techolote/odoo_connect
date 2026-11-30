from odoo import _, http
from odoo.exceptions import AccessError, ValidationError
from odoo.http import request
from odoo.modules.module import get_manifest

from ..models.odoo_connect_device import VALID_PLATFORMS

ADDON_VERSION = get_manifest('odoo_connect').get('version', '')


class OdooConnectController(http.Controller):

    @staticmethod
    def _ensure_internal_user():
        """Restrict Odoo Connect endpoints strictly to internal users."""
        if not request.env.user._is_internal():
            raise AccessError(_('Only internal users can access Odoo Connect.'))

    @http.route('/odoo_connect/health', type='json', auth='user', methods=['POST'], csrf=False)
    def health(self):
        """Return addon health status and version for the authenticated user."""
        self._ensure_internal_user()
        push_enabled = request.env['odoo_connect.fcm.service'].sudo()._is_push_enabled()
        return {
            'status': 'ok',
            'addon_version': ADDON_VERSION,
            'push_enabled': bool(push_enabled),
        }

    @http.route(
        '/odoo_connect/device/register',
        type='json',
        auth='user',
        methods=['POST'],
        csrf=False,
    )
    def register_device(self, fcm_token=None, platform='android', device_name=None, **kwargs):
        """Register or update an FCM device token for the authenticated user."""
        self._ensure_internal_user()
        token = (fcm_token or '').strip() if isinstance(fcm_token, str) else ''
        if not token:
            return {
                'status': 'error',
                'message': 'A non-empty fcm_token is required.',
            }

        normalized_platform = (
            platform.strip().lower() if isinstance(platform, str) and platform.strip() else ''
        )
        if normalized_platform not in VALID_PLATFORMS:
            return {
                'status': 'error',
                'message': "Invalid platform. Expected 'android' or 'ios'.",
            }

        clean_name = device_name.strip() if isinstance(device_name, str) and device_name.strip() else False

        try:
            device = request.env['odoo_connect.device'].register_device(
                user=request.env.user,
                fcm_token=token,
                platform=normalized_platform,
                device_name=clean_name,
            )
        except ValidationError as exc:
            return {
                'status': 'error',
                'message': str(exc),
            }

        return {
            'status': 'ok',
            'device_id': device.id,
        }

    @http.route(
        '/odoo_connect/device/unregister',
        type='json',
        auth='user',
        methods=['POST'],
        csrf=False,
    )
    def unregister_device(self, fcm_token=None, **kwargs):
        """Deactivate an FCM device token belonging to the authenticated user."""
        self._ensure_internal_user()
        token = (fcm_token or '').strip() if isinstance(fcm_token, str) else ''
        if not token:
            return {
                'status': 'error',
                'message': 'A non-empty fcm_token is required.',
            }

        unregistered = request.env['odoo_connect.device'].unregister_device(
            user=request.env.user,
            fcm_token=token,
        )
        return {
            'status': 'ok',
            'unregistered': bool(unregistered),
        }
