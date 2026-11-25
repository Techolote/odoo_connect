import json
from unittest.mock import MagicMock, patch

from odoo.exceptions import AccessError, ValidationError
from odoo.tests.common import TransactionCase, tagged


FAKE_FIREBASE_CREDENTIALS = json.dumps({
    'type': 'service_account',
    'project_id': 'test-odoo-connect',
    'private_key_id': 'fake-key-id',
    'private_key': '-----BEGIN PRIVATE KEY-----\nFAKE\n-----END PRIVATE KEY-----\n',
    'client_email': 'fcm@test-odoo-connect.iam.gserviceaccount.com',
})


@tagged('post_install', '-at_install')
class TestOdooConnect(TransactionCase):

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        group_user = cls.env.ref('base.group_user')
        group_portal = cls.env.ref('base.group_portal')
        cls.user_alice = cls.env['res.users'].create({
            'name': 'Alice Connect',
            'login': 'alice_odoo_connect',
            'email': 'alice@example.com',
            'groups_id': [(6, 0, [group_user.id])],
        })
        cls.user_bob = cls.env['res.users'].create({
            'name': 'Bob Connect',
            'login': 'bob_odoo_connect',
            'email': 'bob@example.com',
            'groups_id': [(6, 0, [group_user.id])],
        })
        cls.user_portal = cls.env['res.users'].create({
            'name': 'Portal Connect',
            'login': 'portal_odoo_connect',
            'email': 'portal@example.com',
            'groups_id': [(6, 0, [group_portal.id])],
        })

        icp = cls.env['ir.config_parameter'].sudo()
        icp.set_param('odoo_connect.push_enabled', 'True')
        icp.set_param('odoo_connect.firebase_credentials', FAKE_FIREBASE_CREDENTIALS)

    def test_register_and_unregister_device(self):
        Device = self.env['odoo_connect.device'].with_user(self.user_alice)

        device = Device.register_device(
            user=self.user_alice,
            fcm_token='token-alice-001',
            platform='android',
            device_name='Pixel 8',
        )
        self.assertTrue(device.exists())
        self.assertEqual(device.user_id, self.user_alice)
        self.assertEqual(device.platform, 'android')
        self.assertEqual(device.device_name, 'Pixel 8')
        self.assertTrue(device.active)
        self.assertIn(device, self.user_alice.sudo().odoo_connect_device_ids)

        unregistered = Device.unregister_device(self.user_alice, 'token-alice-001')
        self.assertTrue(unregistered)
        self.assertFalse(device.sudo().active)

        # Re-registering the same token should reactivate the existing record
        reactivated = Device.register_device(
            user=self.user_alice,
            fcm_token='token-alice-001',
            platform='android',
            device_name='Pixel 8 Pro',
        )
        self.assertEqual(reactivated.id, device.id)
        self.assertTrue(reactivated.active)
        self.assertEqual(reactivated.device_name, 'Pixel 8 Pro')

    def test_register_validation_errors(self):
        Device = self.env['odoo_connect.device'].with_user(self.user_alice)
        with self.assertRaises(ValidationError):
            Device.register_device(self.user_alice, '   ', platform='android')
        with self.assertRaises(ValidationError):
            Device.register_device(self.user_alice, 'token-invalid-platform', platform='windows')

    def test_duplicate_token_reassignment_and_isolation(self):
        Device = self.env['odoo_connect.device']

        dev_a = Device.with_user(self.user_alice).register_device(
            user=self.user_alice,
            fcm_token='shared-physical-device-token',
            platform='ios',
            device_name='iPhone 15',
        )
        self.assertEqual(dev_a.user_id, self.user_alice)

        # Bob cannot unregister Alice's token
        self.assertFalse(
            Device.with_user(self.user_bob).unregister_device(
                self.user_bob, 'shared-physical-device-token'
            )
        )
        self.assertTrue(dev_a.sudo().active)

        # Bob cannot read Alice's device record directly due to record rule
        with self.assertRaises(AccessError):
            dev_a.with_user(self.user_bob).read(['fcm_token'])

        # When Bob logs in on the same physical device without a device_name,
        # the token is reassigned to Bob and Alice's device_name is cleared (no leak).
        dev_b = Device.with_user(self.user_bob).register_device(
            user=self.user_bob,
            fcm_token='shared-physical-device-token',
            platform='ios',
            device_name=False,
        )
        self.assertEqual(dev_b.id, dev_a.id)
        self.assertEqual(dev_b.user_id, self.user_bob)
        self.assertTrue(dev_b.active)
        self.assertFalse(dev_b.device_name)

        all_matching = Device.sudo().with_context(active_test=False).search([
            ('fcm_token', '=', 'shared-physical-device-token')
        ])
        self.assertEqual(len(all_matching), 1)

    def test_cross_user_and_portal_access_denied(self):
        Device = self.env['odoo_connect.device']

        # Alice cannot register or unregister a device on behalf of Bob
        with self.assertRaises(AccessError):
            Device.with_user(self.user_alice).register_device(
                user=self.user_bob,
                fcm_token='forged-token-bob',
                platform='android',
            )
        with self.assertRaises(AccessError):
            Device.with_user(self.user_alice).unregister_device(
                user=self.user_bob,
                fcm_token='forged-token-bob',
            )

        # Portal users cannot register or unregister devices
        with self.assertRaises(AccessError):
            Device.with_user(self.user_portal).register_device(
                user=self.user_portal,
                fcm_token='portal-token-001',
                platform='android',
            )
        with self.assertRaises(AccessError):
            Device.with_user(self.user_portal).unregister_device(
                user=self.user_portal,
                fcm_token='portal-token-001',
            )

    def test_html_stripping(self):
        MailMessage = self.env['mail.message']
        html_body = '<p>Hello <b>Bob</b> &amp; <a href="#">@team</a>!<br/>Line 2</p>'
        plain = MailMessage._odoo_connect_strip_html(html_body)
        self.assertNotIn('<p>', plain)
        self.assertNotIn('<b>', plain)
        self.assertIn('Hello', plain)
        self.assertIn('Bob', plain)
        self.assertIn('Line 2', plain)

        long_html = '<p>' + ('A' * 300) + '</p>'
        truncated = MailMessage._odoo_connect_strip_html(long_html, max_length=50)
        self.assertLessEqual(len(truncated), 50)
        self.assertTrue(truncated.endswith('…'))

    def test_fcm_dispatch_on_channel_message(self):
        Device = self.env['odoo_connect.device']
        Device.register_device(self.user_alice, 'token-alice-msg', 'android', 'Alice Phone')
        Device.register_device(self.user_bob, 'token-bob-msg', 'ios', 'Bob iPhone')

        channel = self.env['discuss.channel'].sudo().create({
            'name': 'Engineering',
            'channel_type': 'channel',
        })
        channel.add_members(partner_ids=[
            self.user_alice.partner_id.id,
            self.user_bob.partner_id.id,
        ])

        from markupsafe import Markup

        fcm_service_cls = type(self.env['odoo_connect.fcm.service'])
        with patch.object(
            fcm_service_cls,
            'send_to_tokens',
            return_value={'sent': 1, 'failed': 0, 'deactivated': 0},
        ) as mock_send:
            channel.with_user(self.user_alice).message_post(
                body=Markup('<p>Deployment <b>succeeded</b>!</p>'),
                message_type='comment',
            )

        self.assertTrue(mock_send.called)
        call_kwargs = mock_send.call_args.kwargs
        self.assertEqual(call_kwargs['tokens'], ['token-bob-msg'])
        self.assertEqual(call_kwargs['data']['channel_id'], str(channel.id))
        self.assertEqual(call_kwargs['data']['author_name'], 'Alice Connect')
        self.assertIn('Deployment', call_kwargs['data']['preview'])
        self.assertNotIn('<b>', call_kwargs['data']['preview'])

    def test_fcm_auto_deactivate_unregistered_token(self):
        Device = self.env['odoo_connect.device']
        device = Device.register_device(
            self.user_bob, 'token-expired-fcm', 'android', 'Old Phone'
        )
        self.assertTrue(device.active)

        fake_response = MagicMock()
        fake_response.status_code = 404
        fake_response.json.return_value = {
            'error': {
                'code': 404,
                'message': 'Requested entity was not found.',
                'status': 'NOT_FOUND',
                'details': [
                    {
                        '@type': 'type.googleapis.com/google.firebase.fcm.v1.FcmError',
                        'errorCode': 'UNREGISTERED',
                    }
                ],
            }
        }

        fcm_service = self.env['odoo_connect.fcm.service'].sudo()
        fcm_service_cls = type(fcm_service)
        with patch.object(fcm_service_cls, '_get_access_token', return_value='fake-oauth-token'), \
                patch('odoo.addons.odoo_connect.models.fcm_service.requests.post', return_value=fake_response):
            result = fcm_service.send_to_tokens(
                tokens=['token-expired-fcm'],
                title='Test',
                body='Hello',
                data={'channel_id': '1'},
            )

        self.assertEqual(result['sent'], 0)
        self.assertEqual(result['failed'], 1)
        self.assertEqual(result['deactivated'], 1)
        self.assertFalse(device.sudo().active)

    def test_oauth_token_cache_reused(self):
        from datetime import datetime, timedelta, timezone
        from odoo.addons.odoo_connect.models import fcm_service as fcm_mod

        fake_creds = MagicMock()
        fake_creds.token = 'cached-oauth-token'
        fake_creds.valid = True
        fake_creds.expiry = datetime.now(timezone.utc).replace(tzinfo=None) + timedelta(minutes=30)

        fake_sa = MagicMock()
        fake_sa.Credentials.from_service_account_info.return_value = fake_creds

        creds_info = json.loads(FAKE_FIREBASE_CREDENTIALS)
        fcm_mod._CREDENTIALS_CACHE.clear()
        with patch.object(fcm_mod, 'service_account', fake_sa), \
                patch.object(fcm_mod, 'GoogleAuthRequest', MagicMock()):
            token_1 = fcm_mod._get_cached_access_token(creds_info)
            token_2 = fcm_mod._get_cached_access_token(creds_info)

        self.assertEqual(token_1, 'cached-oauth-token')
        self.assertEqual(token_2, 'cached-oauth-token')
        self.assertEqual(fake_creds.refresh.call_count, 1)
        fcm_mod._CREDENTIALS_CACHE.clear()

