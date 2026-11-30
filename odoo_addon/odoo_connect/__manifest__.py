{
    'name': 'Odoo Connect',
    'version': '18.0.1.1.0',
    'category': 'Productivity/Discuss',
    'summary': 'Multi-device FCM HTTP v1 push notifications for Odoo Connect mobile app',
    'description': """
Odoo Connect
============
Provides multi-device mobile push notification support for Odoo 18 Discuss
using Firebase Cloud Messaging (FCM HTTP v1 API):

- Multi-device token management per user (`odoo_connect.device`)
- Authenticated JSON-RPC endpoints for device registration and health checks
- Non-blocking FCM push on `discuss.channel` messages, with the same recipient rules as Odoo Discuss (mentions, mute, notification settings)
- Automatic deactivation of unregistered and stale (270+ days) FCM tokens
- Configuration UI in Settings -> Odoo Connect with test push action
    """,
    'author': 'Odoo Connect Contributors',
    'license': 'LGPL-3',
    'depends': ['base', 'mail'],
    'external_dependencies': {
        'python': ['requests'],
    },
    'data': [
        'security/odoo_connect_security.xml',
        'security/ir.model.access.csv',
        'data/ir_cron.xml',
        'views/odoo_connect_device_views.xml',
        'views/res_config_settings_views.xml',
    ],
    'installable': True,
    'application': False,
    'auto_install': False,
}
