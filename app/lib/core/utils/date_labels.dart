import 'package:intl/intl.dart';

/// Human-friendly date labels for conversation lists and chat separators.
abstract final class DateLabels {
  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static bool isSameDay(DateTime a, DateTime b) => _day(a) == _day(b);

  static int _daysAgo(DateTime date, DateTime now) =>
      _day(now).difference(_day(date)).inDays;

  /// "14:05", "Ayer", "lun", "12 mar" o "12/3/2024".
  static String conversationTimestamp(DateTime date, {DateTime? now}) {
    final reference = now ?? DateTime.now();
    final days = _daysAgo(date, reference);
    if (days <= 0) return DateFormat.Hm().format(date);
    if (days == 1) return 'Ayer';
    if (days < 7) return DateFormat.E().format(date);
    if (date.year == reference.year) return DateFormat.MMMd().format(date);
    return DateFormat.yMd().format(date);
  }

  /// "Hoy", "Ayer", "lunes", "12 de marzo" o "12 de marzo de 2024".
  static String daySeparator(DateTime date, {DateTime? now}) {
    final reference = now ?? DateTime.now();
    final days = _daysAgo(date, reference);
    if (days <= 0) return 'Hoy';
    if (days == 1) return 'Ayer';
    if (days < 7) return DateFormat.EEEE().format(date);
    if (date.year == reference.year) return DateFormat.MMMMd().format(date);
    return DateFormat.yMMMMd().format(date);
  }
}
