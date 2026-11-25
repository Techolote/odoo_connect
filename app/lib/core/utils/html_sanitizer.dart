/// Utilities for sanitizing Odoo `mail.message` HTML bodies into clean previews.
abstract final class HtmlSanitizer {
  static final RegExp _scriptStyleRegex = RegExp(
    r'<(script|style)[^>]*>.*?</\1>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _breakTagRegex = RegExp(
    r'<br\s*/?>|</p>|</div>|</li>',
    caseSensitive: false,
  );
  static final RegExp _htmlTagRegex = RegExp(r'<[^>]*>');
  static final RegExp _whitespaceRegex = RegExp(r'\s+');

  /// Strips HTML tags, decodes common HTML entities, and collapses whitespace
  /// into a clean single-line preview string.
  static String toPlainText(String html, {int? maxLength}) {
    if (html.trim().isEmpty) {
      return '';
    }

    var text = html
        .replaceAll(_scriptStyleRegex, ' ')
        .replaceAll(_breakTagRegex, ' ')
        .replaceAll(_htmlTagRegex, '');

    text = _decodeEntities(text).replaceAll(_whitespaceRegex, ' ').trim();

    if (maxLength != null && maxLength > 0 && text.length > maxLength) {
      return '${text.substring(0, maxLength - 1).trimRight()}…';
    }
    return text;
  }

  static String _decodeEntities(String input) {
    return input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'");
  }
}
