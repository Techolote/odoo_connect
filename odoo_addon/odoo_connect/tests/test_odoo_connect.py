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

    def _post_and_capture_push(self, channel, author, **post_kwargs):
        """Post a message as ``author`` and return the mocked send_to_tokens call."""
        from markupsafe import Markup

        fcm_service_cls = type(self.env['odoo_connect.fcm.service'])
        post_kwargs.setdefault('body', Markup('<p>Deployment <b>succeeded</b>!</p>'))
        post_kwargs.setdefault('message_type', 'comment')
        with patch.object(
            fcm_service_cls,
            'send_to_tokens',
            return_value={'sent': 1, 'failed': 0, 'deactivated': 0},
        ) as mock_send:
            channel.with_user(author).message_post(**post_kwargs)
        return mock_send

    def _create_channel(self, channel_type, name='Engineering'):
        channel = self.env['discuss.channel'].sudo().create({
            'name': name,
            'channel_type': channel_type,
        })
        channel.add_members(partner_ids=[
            self.user_alice.partner_id.id,
            self.user_bob.partner_id.id,
        ])
        return channel

    def _register_alice_and_bob(self):
        Device = self.env['odoo_connect.device']
        Device.register_device(self.user_alice, 'token-alice-msg', 'android', 'Alice Phone')
        Device.register_device(self.user_bob, 'token-bob-msg', 'ios', 'Bob iPhone')

    def _bob_member(self, channel):
        return channel.channel_member_ids.filtered(
            lambda m: m.partner_id == self.user_bob.partner_id
        )

    def test_fcm_dispatch_on_group_message(self):
        self._register_alice_and_bob()
        channel = self._create_channel('group')

        mock_send = self._post_and_capture_push(channel, self.user_alice)

        self.assertEqual(mock_send.call_count, 1)
        call_kwargs = mock_send.call_args.kwargs
        # The author never receives their own message.
        self.assertEqual(call_kwargs['tokens'], ['token-bob-msg'])
        self.assertEqual(call_kwargs['title'], 'Engineering')
        self.assertEqual(call_kwargs['data']['channel_id'], str(channel.id))
        self.assertEqual(call_kwargs['data']['channel_type'], 'group')
        self.assertEqual(call_kwargs['data']['author_name'], 'Alice Connect')
        self.assertIn('Deployment', call_kwargs['data']['preview'])
        self.assertNotIn('<b>', call_kwargs['data']['preview'])

    def test_public_channel_defaults_to_mentions_only(self):
        """Like Odoo Discuss, public channels only notify mentions by default."""
        self._register_alice_and_bob()
        channel = self._create_channel('channel')

        mock_send = self._post_and_capture_push(channel, self.user_alice)
        self.assertFalse(mock_send.called)

        mock_send = self._post_and_capture_push(
            channel, self.user_alice, partner_ids=[self.user_bob.partner_id.id]
        )
        self.assertEqual(mock_send.call_count, 1)
        self.assertEqual(mock_send.call_args.kwargs['tokens'], ['token-bob-msg'])

        self._bob_member(channel).custom_notifications = 'all'
        mock_send = self._post_and_capture_push(channel, self.user_alice)
        self.assertEqual(mock_send.call_count, 1)

    def test_muted_member_not_notified(self):
        from datetime import timedelta
        from odoo import fields

        self._register_alice_and_bob()
        channel = self._create_channel('group')
        self._bob_member(channel).mute_until_dt = fields.Datetime.now() + timedelta(hours=1)

        mock_send = self._post_and_capture_push(channel, self.user_alice)
        self.assertFalse(mock_send.called)

    def test_system_notification_not_pushed(self):
        self._register_alice_and_bob()
        channel = self._create_channel('group')

        mock_send = self._post_and_capture_push(
            channel, self.user_alice, message_type='notification'
        )
        self.assertFalse(mock_send.called)

    def test_push_disabled_skips_dispatch(self):
        self._register_alice_and_bob()
        channel = self._create_channel('group')
        self.env['ir.config_parameter'].sudo().set_param('odoo_connect.push_enabled', 'False')

        mock_send = self._post_and_capture_push(channel, self.user_alice)
        self.assertFalse(mock_send.called)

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
                patch('odoo.addons.odoo_connect.models.fcm_service.requests.Session.post', return_value=fake_response):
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


    def test_invalid_argument_only_deactivates_on_token_errors(self):
        from odoo.addons.odoo_connect.models import fcm_service as fcm_mod

        def _response(message):
            response = MagicMock()
            response.status_code = 400
            response.json.return_value = {
                'error': {'code': 400, 'message': message, 'status': 'INVALID_ARGUMENT'},
            }
            return response

        creds_info = json.loads(FAKE_FIREBASE_CREDENTIALS)
        payload_error = _response('Invalid JSON payload received. Unknown name "foo".')
        with patch.object(fcm_mod.requests.Session, 'post', return_value=payload_error):
            result = fcm_mod.send_fcm_http_batch(
                creds_info, ['tok-1'], 'T', 'B', access_token_getter=lambda _info: 'x'
            )
        self.assertEqual(result['invalid_tokens'], [])

        token_error = _response('The registration token is not a valid FCM registration token')
        with patch.object(fcm_mod.requests.Session, 'post', return_value=token_error):
            result = fcm_mod.send_fcm_http_batch(
                creds_info, ['tok-1'], 'T', 'B', access_token_getter=lambda _info: 'x'
            )
        self.assertEqual(result['invalid_tokens'], ['tok-1'])

    def test_settings_reject_invalid_credentials(self):
        settings = self.env['res.config.settings'].create({
            'odoo_connect_push_enabled': True,
            'odoo_connect_firebase_credentials': '{"project_id": "only-this"}',
        })
        with self.assertRaises(ValidationError):
            settings.execute()

    def test_cron_cleanup_stale_devices(self):
        from datetime import timedelta
        from odoo import fields

        Device = self.env['odoo_connect.device'].sudo()
        now = fields.Datetime.now()
        fresh = Device.register_device(self.user_alice, 'token-fresh', 'android')
        stale = Device.register_device(self.user_alice, 'token-stale', 'android')
        stale.last_seen = now - timedelta(days=300)
        old_archived = Device.register_device(self.user_bob, 'token-old-archived', 'ios')
        old_archived.active = False
        Device.flush_model()
        self.env.cr.execute(
            'UPDATE odoo_connect_device SET write_date = %s WHERE id = %s',
            (now - timedelta(days=120), old_archived.id),
        )
        Device.invalidate_model()

        Device._cron_cleanup_stale_devices()

        self.assertTrue(fresh.active)
        self.assertFalse(stale.active)
        self.assertTrue(stale.exists(), 'Just-archived devices must be kept for retention')
        self.assertFalse(old_archived.exists())
