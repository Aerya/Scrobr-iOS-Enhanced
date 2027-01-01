import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import 'theme.dart';

/// The outcome of the "Collected on" sheet: dismissed, Today, or a chosen day.
sealed class CollectedPick {
  const CollectedPick();
}

/// The sheet was dismissed, or the date picker it opened was cancelled.
/// Nothing is sent.
final class CollectedCancelled extends CollectedPick {
  const CollectedCancelled();
}

/// "Today": collect now without an explicit date, so the server uses its own
/// current time. Picking today's date in the calendar behaves the same.
final class CollectedToday extends CollectedPick {
  const CollectedToday();
}

/// A specific local calendar day was chosen. Sent as local noon expressed in
/// UTC, so the day the user picked survives in every ordinary time zone.
final class CollectedOnDate extends CollectedPick {
  const CollectedOnDate(this.local);
  final DateTime local;
}

/// The `collected_at` the server expects for [pick], or null for "no explicit
/// date" (cancelled or today). Noon keeps the date the user picked.
String? collectedAtValue(CollectedPick pick) => switch (pick) {
  CollectedOnDate(:final local) => DateTime(
    local.year,
    local.month,
    local.day,
    12,
  ).toUtc().toIso8601String(),
  _ => null,
};

/// Whether [picked] is the same local calendar day as [now].
bool isSameLocalDay(DateTime picked, DateTime now) =>
    picked.year == now.year &&
    picked.month == now.month &&
    picked.day == now.day;

/// A private marker meaning "Pick a date" was chosen; never returned.
class _PickADate extends CollectedPick {
  const _PickADate();
}

/// Asks how the item was collected. A sheet with "Today" and "Pick a date":
/// dismissing the sheet returns [CollectedCancelled]; "Today" returns
/// [CollectedToday]; "Pick a date" opens the existing date picker (default
/// Cancel; cancelling returns [CollectedCancelled]); a picked today is
/// [CollectedToday], anything else [CollectedOnDate].
Future<CollectedPick> pickCollectedOn(
  BuildContext context, {
  DateTime? now,
  Future<DateTime?> Function(BuildContext context, DateTime initial)? pickDate,
}) async {
  final today = now ?? DateTime.now();
  final choice = await showModalBottomSheet<CollectedPick>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
            child: Text(
              tr("Collected on"),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: kText,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.today_rounded),
            title: Text(tr("Today")),
            onTap: () => Navigator.pop(sheetContext, const CollectedToday()),
          ),
          ListTile(
            leading: const Icon(Icons.calendar_month_rounded),
            title: Text(tr("Pick a date")),
            onTap: () => Navigator.pop(sheetContext, const _PickADate()),
          ),
        ],
      ),
    ),
  );
  // Dismissed the sheet: nothing chosen, nothing sent.
  if (choice == null) return const CollectedCancelled();
  if (choice is! _PickADate) return choice;

  final picker =
      pickDate ??
      (BuildContext context, DateTime initial) => showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(1900),
        lastDate: initial,
        helpText: tr("Collected on"),
      );
  final picked = await picker(
    context,
    DateTime(today.year, today.month, today.day, 12),
  );
  if (picked == null) return const CollectedCancelled();
  if (isSameLocalDay(picked, today)) return const CollectedToday();
  return CollectedOnDate(picked);
}
