// ─── Formatting ───────────────────────────────────────────────────────────────
// Money, changes and dates as the admin screens show them, and the CSV text of
// the Export buttons.

import 'package:intl/intl.dart';

final _whole = NumberFormat('#,##0', 'en_US');
final _compact = NumberFormat.compact(locale: 'en_US');
final _dayFormat = DateFormat('d MMM yyyy');
final _dayTimeFormat = DateFormat('d MMM yyyy, h:mm a');

// Rupees in full: Rs. 12,500.
String fullRs(num value) => 'Rs. ${_whole.format(value)}';

// Rupees in short, for stat cards: Rs. 850, Rs. 12.5K, Rs. 1.25M.
String compactRs(num value) => 'Rs. ${_compact.format(value)}';

// A whole number with separators: 12,500.
String countLabel(num value) => _whole.format(value);

// A number in short, for chart axes: 850, 12.5K, 1.25M.
String compactNumber(num value) => _compact.format(value);

// A percentage change for the small badge of a stat card: +12.5%, -3%, +0%.
String percentLabel(double change) {
  final size = change.abs();
  final digits = size >= 100 || size == size.roundToDouble() ? 0 : 1;
  return '${change < 0 ? '-' : '+'}${size.toStringAsFixed(digits)}%';
}

// The badge colour of a change: green up, red down, grey for no change.
bool? changeDirection(double change) => change == 0 ? null : change > 0;

// 19 Dec 2026, in the computer's time zone. Empty for no date.
String dayLabel(DateTime? moment) => moment == null ? '' : _dayFormat.format(moment.toLocal());

// 19 Dec 2026, 2:05 PM, in the computer's time zone. Empty for no date.
String dayTimeLabel(DateTime? moment) => moment == null ? '' : _dayTimeFormat.format(moment.toLocal());

// A CSV file: the header row, then one line per row. A value is quoted when it
// holds a comma, a quote or a line break. A value that starts like a formula
// (=, +, -, @) gets a ' in front, so Excel shows it as text and never runs it.
String toCsv(List<String> headers, List<List<Object?>> rows) {
  String cell(Object? value) {
    var text = value?.toString() ?? '';
    if (value is String && text.isNotEmpty && '=+-@'.contains(text[0])) text = "'$text";
    final quoted = text.contains(',') || text.contains('"') || text.contains('\n') || text.contains('\r');
    return quoted ? '"${text.replaceAll('"', '""')}"' : text;
  }

  return [headers, ...rows].map((row) => row.map(cell).join(',')).join('\r\n');
}

// A file name with today's date: customers-2026-12-20.csv
String datedFileName(String name, String extension) {
  final now = DateTime.now();
  final day = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  return '$name-$day.$extension';
}
