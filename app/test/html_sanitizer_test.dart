import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_connect/core/utils/html_sanitizer.dart';

void main() {
  group('HtmlSanitizer.toPlainText', () {
    test('strips HTML tags and preserves readable spacing', () {
      const html = '<p>Hello <b>@alice</b>,<br/>please review <a href="#">SO001</a>.</p>';
      expect(
        HtmlSanitizer.toPlainText(html),
        'Hello @alice, please review SO001.',
      );
    });

    test('decodes common HTML entities', () {
      const html = '<p>R&amp;D &lt;team&gt; &quot;Odoo&quot; &#39;18&#39;&nbsp;OK</p>';
      expect(
        HtmlSanitizer.toPlainText(html),
        'R&D <team> "Odoo" \'18\' OK',
      );
    });

    test('removes script and style blocks completely', () {
      const html =
          '<style>.x{color:red}</style><script>alert(1)</script><p>Safe text</p>';
      expect(HtmlSanitizer.toPlainText(html), 'Safe text');
    });

    test('truncates cleanly when maxLength is provided', () {
      const html = '<p>This is a very long corporate announcement message.</p>';
      final preview = HtmlSanitizer.toPlainText(html, maxLength: 15);
      expect(preview.length, lessThanOrEqualTo(15));
      expect(preview.endsWith('…'), isTrue);
    });

    test('returns empty string for empty or whitespace input', () {
      expect(HtmlSanitizer.toPlainText('   '), isEmpty);
      expect(HtmlSanitizer.toPlainText('<p>&nbsp;</p>'), isEmpty);
    });
  });
}
