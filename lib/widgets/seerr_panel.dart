import 'package:material_ui/material_ui.dart' hide Text;

import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/nav.dart';
import '../core/seerrng.dart';
import '../l10n/strings.dart';
import '../screens/seerr_settings.dart';

class SeerrPanel extends StatefulWidget {
  const SeerrPanel({
    super.key,
    required this.session,
    required this.tmdb,
    required this.series,
  });
  final SeerrSession session;
  final int tmdb;
  final bool series;
  @override
  State<SeerrPanel> createState() => _SeerrPanelState();
}

class _SeerrPanelState extends State<SeerrPanel> {
  SeerrTitle? _title;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  bool get _active =>
      mounted && ScrobScope.read(context).seerr == widget.session;

  Future<void> _refresh([Future<void> Function()? change]) async {
    if (_busy || !_active) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (change != null) {
        await change();
        if (!_active) return;
      }
      final updated = await widget.session.details(widget.tmdb, widget.series);
      if (_active) setState(() => _title = updated);
    } catch (e) {
      if (_active) {
        setState(() {
          _error = seerrMessage(e);
          _title = null;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _request(SeerrTitle title) async {
    final choices = title.availableChoices;
    final selected = <int>{};
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(title.name),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Request as {0} on SeerrNG', [widget.session.name])),
                if (title.series) ...[
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('All missing seasons')),
                    value: selected.length == choices.length,
                    onChanged: (all) => update(() {
                      selected.clear();
                      if (all == true) selected.addAll(choices);
                    }),
                  ),
                  for (final number in choices)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('Season {0}', [number])),
                      value: selected.contains(number),
                      onChanged: (on) => update(() {
                        if (on == true) {
                          selected.add(number);
                        } else {
                          selected.remove(number);
                        }
                      }),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: title.series && selected.isEmpty
                  ? null
                  : () => Navigator.pop(context, true),
              child: Text(tr('Send request')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !_active || _title != title) return;
    await _refresh(() async {
      await widget.session.request(title, selected.toList()..sort());
      if (mounted && _active) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('Request sent'))));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = _title;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 8, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'SeerrNG · ${widget.session.name}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Refresh'),
                    onPressed: _busy ? null : () => _refresh(),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              if (_busy) const LinearProgressIndicator(),
              if (_error != null) ...[
                Text(_error!),
                TextButton(
                  onPressed: () => pushScreen(
                    context,
                    SeerrSettings(
                      account: ScrobScope.read(context).currentAccountKey,
                    ),
                  ),
                  child: Text(tr('SeerrNG settings')),
                ),
              ],
              if (title != null) ...[
                Text(
                  title.listed
                      ? tr('{0} · On your watchlist', [title.label])
                      : title.label,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (title.listed || title.status != 6)
                      OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () =>
                                  _refresh(() => widget.session.toggle(title)),
                        icon: Icon(
                          title.listed
                              ? Icons.bookmark_remove_outlined
                              : Icons.bookmark_add_outlined,
                        ),
                        label: Text(
                          tr(
                            title.listed
                                ? 'Remove from watchlist'
                                : 'Add to watchlist',
                          ),
                        ),
                      ),
                    if (title.canRequest)
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _request(title),
                        icon: const Icon(Icons.download_rounded),
                        label: Text(tr('Request')),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
