{
    'name': 'Odoo Connect',
    'version': '18.0.1.0.0',
    'category': 'Productivity/Discuss',
    'summary': 'Multi-device FCM HTTP v1 push notifications for Odoo Connect mobile app',
    'description': """
Odoo Connect
============
Provides multi-device mobile push notification support for Odoo 18 Discuss
using Firebase Cloud Messaging (FCM HTTP v1 API):

- Multi-device token management per user (`odoo_connect.device`)
- Authenticated JSON-RPC endpoints for device registration and health checks
- Automatic non-blocking FCM push dispatch on `discuss.channel` messages
- Automatic deactivation of expired or unregistered FCM tokens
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
        'views/odoo_connect_device_views.xml',
        'views/res_config_settings_views.xml',
    ],
    'installable': True,
    'application': False,
    'auto_install': False,
}
