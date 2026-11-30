from datetime import datetime, timedelta, timezone
import hashlib
import json
import logging
import threading

from odoo import api, models

try:
    import requests
except ImportError:  # pragma: no cover
    requests = None

try:
    from google.auth.transport.requests import Request as GoogleAuthRequest
    from google.oauth2 import service_account
except ImportError:  # pragma: no cover
    GoogleAuthRequest = None
    service_account = None

_logger = logging.getLogger(__name__)

FCM_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging'
FCM_ENDPOINT_TEMPLATE = 'https://fcm.googleapis.com/v1/projects/{project_id}/messages:send'
FCM_TIMEOUT_SECONDS = 5
# UNREGISTERED always means the token is dead. INVALID_ARGUMENT is also returned
# for malformed payloads, so it only counts when the error is about the token.
UNREGISTERED_ERROR_CODE = 'UNREGISTERED'
INVALID_ARGUMENT_ERROR_CODE = 'INVALID_ARGUMENT'
REQUIRED_CREDENTIAL_KEYS = ('project_id', 'private_key', 'client_email')
TOKEN_REFRESH_MARGIN_SECONDS = 60

_TOKEN_CACHE_LOCK = threading.Lock()
_CREDENTIALS_CACHE = {}


def _credentials_cache_key(credentials_info):
    """Build a safe cache key without storing raw private key material."""
    key_material = str(
        credentials_info.get('private_key_id') or credentials_info.get('private_key') or ''
    ).encode('utf-8')
    key_digest = hashlib.sha256(key_material).hexdigest()[:16]
    return (
        credentials_info.get('project_id', ''),
        credentials_info.get('client_email', ''),
        key_digest,
    )


def _is_credentials_near_expiry(credentials):
    """Return True if google-auth credentials are missing, invalid, or expiring soon."""
    if not credentials or not credentials.token or not credentials.valid:
        return True
    expiry = getattr(credentials, 'expiry', None)
    if expiry is None:
        return False
    now_utc = datetime.now(timezone.utc)
    if expiry.tzinfo is None:
        now_cmp = now_utc.replace(tzinfo=None)
    else:
        now_cmp = now_utc
    return expiry <= now_cmp + timedelta(seconds=TOKEN_REFRESH_MARGIN_SECONDS)


def _get_cached_access_token(credentials_info):
    """Obtain a cached OAuth2 bearer token for FCM HTTP v1, refreshing only near expiry."""
    if service_account is None or GoogleAuthRequest is None:
        _logger.warning(
            'Odoo Connect FCM push skipped: python package "google-auth" is not installed.'
        )
        return None

    cache_key = _credentials_cache_key(credentials_info)
    with _TOKEN_CACHE_LOCK:
        credentials = _CREDENTIALS_CACHE.get(cache_key)
        if not _is_credentials_near_expiry(credentials):
            return credentials.token

        try:
            if credentials is None:
                credentials = service_account.Credentials.from_service_account_info(
                    credentials_info,
                    scopes=[FCM_SCOPE],
                )
            credentials.refresh(GoogleAuthRequest())
            _CREDENTIALS_CACHE[cache_key] = credentials
            return credentials.token
        except Exception as exc:
            _CREDENTIALS_CACHE.pop(cache_key, None)
            _logger.error(
                'Odoo Connect FCM OAuth2 token refresh failed (%s).',
                type(exc).__name__,
            )
            return None


def _extract_fcm_error(response):
    """Return ``(error_code, message)`` from an FCM HTTP v1 error response."""
    try:
        body = response.json()
    except (ValueError, AttributeError):
        return None, ''

    error = body.get('error') if isinstance(body, dict) else None
    if not isinstance(error, dict):
        return None, ''

    message = str(error.get('message') or '')
    for detail in error.get('details') or []:
        if isinstance(detail, dict) and detail.get('errorCode'):
            return str(detail['errorCode']), message

    if error.get('status'):
        return str(error['status']), message
    return None, message


def _extract_fcm_error_code(response):
    """Extract the FCM errorCode or status from an HTTP v1 error response."""
    return _extract_fcm_error(response)[0]


def _is_invalid_token_error(error_code, message):
    if error_code == UNREGISTERED_ERROR_CODE:
        return True
    return (
        error_code == INVALID_ARGUMENT_ERROR_CODE
        and 'registration token' in (message or '').lower()
    )


def parse_firebase_credentials(raw_credentials):
    """Parse and validate a Firebase Service Account JSON string.

    Raises ``ValueError`` with a human readable (never secret-bearing) message.
    """
    try:
        info = json.loads(raw_credentials)
    except (TypeError, ValueError):
        raise ValueError('the Firebase service account credentials contain invalid JSON') from None

    if not isinstance(info, dict):
        raise ValueError('the Firebase service account credentials must be a JSON object')

    missing_keys = [key for key in REQUIRED_CREDENTIAL_KEYS if not info.get(key)]
    if missing_keys:
        raise ValueError(
            'the Firebase service account JSON is missing required keys: %s' % ', '.join(missing_keys)
        )
    return info


def _build_fcm_payload(token, title, body, data=None):
    """Build an FCM HTTP v1 message payload."""
    string_data = {
        str(key): '' if value is None else str(value)
        for key, value in (data or {}).items()
    }
    return {
        'message': {
            'token': token,
            'notification': {
                'title': str(title or ''),
                'body': str(body or ''),
            },
            'data': string_data,
            'android': {
                'priority': 'high',
                'notification': {
                    'channel_id': 'odoo_connect_messages',
                    'sound': 'default',
                },
            },
            'apns': {
                'headers': {
                    'apns-priority': '10',
                },
                'payload': {
                    'aps': {
                        'sound': 'default',
                        'mutable-content': 1,
                    },
                },
            },
        }
    }


def send_fcm_http_batch(credentials_info, tokens, title, body, data=None, access_token_getter=None):
    """Send FCM HTTP v1 notifications without holding any database cursor open.

    Returns ``{'sent': int, 'failed': int, 'invalid_tokens': list[str]}``.
    """
    result = {'sent': 0, 'failed': 0, 'invalid_tokens': []}

    if requests is None:
        _logger.warning(
            'Odoo Connect FCM push skipped: python package "requests" is not installed.'
        )
        return result

    unique_tokens = list(dict.fromkeys(t.strip() for t in (tokens or []) if t and t.strip()))
    if not unique_tokens:
        return result

    if not credentials_info:
        result['failed'] = len(unique_tokens)
        return result

    token_getter = access_token_getter or _get_cached_access_token
    access_token = token_getter(credentials_info)
    if not access_token:
        result['failed'] = len(unique_tokens)
        return result

    project_id = credentials_info['project_id']
    url = FCM_ENDPOINT_TEMPLATE.format(project_id=project_id)
    headers = {
        'Authorization': f'Bearer {access_token}',
        'Content-Type': 'application/json; charset=UTF-8',
    }

    # One session per batch: keeps the TLS connection to FCM alive across tokens.
    with requests.Session() as session:
        session.headers.update(headers)
        for token in unique_tokens:
            payload = _build_fcm_payload(token, title, body, data=data)
            try:
                response = session.post(url, json=payload, timeout=FCM_TIMEOUT_SECONDS)
            except requests.RequestException as exc:
                result['failed'] += 1
                _logger.warning(
                    'Odoo Connect FCM request failed due to network error (%s).',
                    type(exc).__name__,
                )
                continue

            if response.status_code == 200:
                result['sent'] += 1
                continue

            result['failed'] += 1
            error_code, error_message = _extract_fcm_error(response)
            _logger.warning(
                'Odoo Connect FCM delivery failed with HTTP %s (error_code=%s).',
                response.status_code,
                error_code or 'UNKNOWN',
            )
            if _is_invalid_token_error(error_code, error_message):
                result['invalid_tokens'].append(token)

    return result


class OdooConnectFcmService(models.AbstractModel):
    _name = 'odoo_connect.fcm.service'
    _description = 'Odoo Connect Firebase Cloud Messaging HTTP v1 Service'

    @api.model
    def _is_push_enabled(self):
        param = self.env['ir.config_parameter'].sudo().get_param(
            'odoo_connect.push_enabled', default='False'
        )
        return str(param).strip().lower() in ('1', 'true', 'yes')

    @api.model
    def _get_firebase_credentials_info(self):
        """Load and validate the Firebase Service Account JSON from system parameters.

        Never logs credentials or private key contents.
        """
        raw_credentials = self.env['ir.config_parameter'].sudo().get_param(
            'odoo_connect.firebase_credentials', default=''
        )
        if not raw_credentials or not raw_credentials.strip():
            _logger.warning(
                'Odoo Connect FCM push skipped: Firebase service account credentials are not configured.'
            )
            return None

        try:
            return parse_firebase_credentials(raw_credentials)
        except ValueError as exc:
            _logger.error('Odoo Connect FCM push failed: %s.', exc)
            return None

    @api.model
    def _get_access_token(self, credentials_info):
        """Obtain a short-lived cached OAuth2 bearer token for FCM HTTP v1."""
        return _get_cached_access_token(credentials_info)

    @api.model
    def _extract_fcm_error_code(self, response):
        return _extract_fcm_error_code(response)

    @api.model
    def _deactivate_invalid_tokens(self, tokens):
        """Deactivate devices whose FCM tokens were rejected as invalid/unregistered."""
        if not tokens:
            return 0
        devices = self.env['odoo_connect.device'].sudo().search([
            ('fcm_token', 'in', list(tokens)),
            ('active', '=', True),
        ])
        if devices:
            devices.write({'active': False})
            _logger.info(
                'Odoo Connect deactivated %d invalid/unregistered FCM device token(s).',
                len(devices),
            )
        return len(devices)

    @api.model
    def _build_fcm_payload(self, token, title, body, data=None):
        return _build_fcm_payload(token, title, body, data=data)

    @api.model
    def send_to_tokens(self, tokens, title, body, data=None, force=False, credentials_info=None):
        """Send an FCM HTTP v1 push notification to a list of device tokens.

        ``credentials_info`` overrides the stored service account (used by the
        settings test button to try credentials before saving them).

        Returns a summary dictionary with ``sent``, ``failed``, and ``deactivated`` counts.
        """
        result = {'sent': 0, 'failed': 0, 'deactivated': 0}

        if not force and not self._is_push_enabled():
            return result

        unique_tokens = list(dict.fromkeys(t.strip() for t in (tokens or []) if t and t.strip()))
        if not unique_tokens:
            return result

        credentials_info = credentials_info or self._get_firebase_credentials_info()
        if not credentials_info:
            result['failed'] = len(unique_tokens)
            return result

        http_result = send_fcm_http_batch(
            credentials_info=credentials_info,
            tokens=unique_tokens,
            title=title,
            body=body,
            data=data,
            access_token_getter=self._get_access_token,
        )
        result['sent'] = http_result['sent']
        result['failed'] = http_result['failed']

        invalid_tokens = http_result['invalid_tokens']
        if invalid_tokens:
            result['deactivated'] = self._deactivate_invalid_tokens(invalid_tokens)

        return result
