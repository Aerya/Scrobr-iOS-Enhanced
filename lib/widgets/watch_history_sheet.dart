import 'package:material_ui/material_ui.dart' hide Text;

import '../core/actions.dart';
import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/app_time.dart';
import '../core/format.dart';
import '../l10n/strings.dart';

enum _Choice { now, dated, unwatch }

/// Detail pages follow Scrob's one-click preference. Older servers have no
/// such field and retain the original direct toggle, including unwatch.
Future<bool> watchFromDetail(
  BuildContext context,
  Map<String, dynamic> media,
) async {
  final app = ScrobScope.read(context);
  final preference = app.settings?['one_click_watched'];
  final watched = media.b('watched');
  if (preference is! bool || (preference && !watched)) {
    return toggleWatched(context, media);
  }
  final history = app.tryGet('/history/item-events', {
    'media_type': media.s('type') ?? 'movie',
    if (media.i('tmdb_id') != null)
      'tmdb_id': media.i('tmdb_id')
    else
      'media_id': media.i('id'),
    if (media.i('show_tmdb_id') != null)
      'series_tmdb_id': media.i('show_tmdb_id'),
  });
  final choice = await showModalBottomSheet<_Choice>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(tr("Watch history")),
            subtitle: FutureBuilder<dynamic>(
              future: history,
              builder: (_, snapshot) {
                if (snapshot.connectionState != ConnectionState.done)
                  return const LinearProgressIndicator();
                if (!snapshot.hasData) return Text(tr("Could not load plays"));
                final events = asMap(snapshot.data).maps('events');
                if (events.isEmpty) return Text(tr("No plays yet"));
                return Text(
                  events
                      .map((event) {
                        final time = fmtAccountDateTime(
                          event.s('watched_at'),
                          app.settings,
                        );
                        return time.isEmpty ? tr("Unknown date") : time;
                      })
                      .join('\n'),
                );
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.check_circle_outline),
            title: Text(watched ? tr("Add a rewatch now") : tr("Watched now")),
            onTap: () => Navigator.pop(sheet, _Choice.now),
          ),
          ListTile(
            leading: const Icon(Icons.calendar_today_outlined),
            title: Text(tr("Choose watch date and time")),
            onTap: () => Navigator.pop(sheet, _Choice.dated),
          ),
          if (watched)
            ListTile(
              leading: const Icon(Icons.remove_circle_outline),
              title: Text(tr("Mark unwatched")),
              onTap: () => Navigator.pop(sheet, _Choice.unwatch),
            ),
        ],
      ),
    ),
  );
  if (!context.mounted || choice == null) return false;
  if (choice == _Choice.unwatch) {
    final ok = await confirmAction(
      context,
      title: tr("Mark unwatched"),
      message: tr("Remove all plays for this title?"),
      confirmLabel: 'Mark unwatched',
    );
    if (!context.mounted || !ok) return false;
    return toggleWatched(context, media, target: false);
  }
  DateTime? timestamp;
  if (choice == _Choice.dated) {
    final now = AppTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (!context.mounted || date == null) return false;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now),
    );
    if (!context.mounted || time == null) return false;
    timestamp = AppTime.wallTime(date, time.hour, time.minute);
    if (timestamp.isAfter(AppTime.now())) {
      showSnack(context, tr("Choose a time in the past"));
      return false;
    }
  }
  return toggleWatched(context, media, target: true, watchedAt: timestamp);
}
