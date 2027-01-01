import 'package:material_ui/material_ui.dart' hide Text;

import '../core/actions.dart';
import '../core/app_time.dart';
import '../l10n/strings.dart';

/// Asks for a date and a time in the app's configured time zone (the same
/// pickers used when logging a watch with a date) and returns the moment as
/// a UTC instant suitable for watched_at. Returns null when the user cancels
/// or picks a time in the future (which is refused with a short notice).
Future<DateTime?> pickPastDateTime(BuildContext context) async {
  final now = AppTime.now();
  final date = await showDatePicker(
    context: context,
    initialDate: now,
    firstDate: DateTime(1900),
    lastDate: now,
  );
  if (!context.mounted || date == null) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(now),
  );
  if (!context.mounted || time == null) return null;
  final timestamp = AppTime.wallTime(date, time.hour, time.minute);
  if (timestamp.isAfter(AppTime.now())) {
    showSnack(context, tr("Choose a time in the past"));
    return null;
  }
  return timestamp.toUtc();
}
