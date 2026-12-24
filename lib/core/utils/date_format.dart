// One date format for the whole app, always in the phone's own time zone. The
// API sends UTC times, so a time is turned to local time before it is shown.

import 'package:intl/intl.dart';

final _date = DateFormat('dd/MM/yyyy');
final _dateTime = DateFormat('dd/MM/yyyy, h:mm a');

// 25/12/2026
String formatDate(DateTime time) => _date.format(time.toLocal());

// 25/12/2026, 12:58 AM
String formatDateTime(DateTime time) => _dateTime.format(time.toLocal());
