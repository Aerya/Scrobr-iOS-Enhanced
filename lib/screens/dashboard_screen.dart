import 'package:material_ui/material_ui.dart' hide Text;

import '../core/actions.dart';
import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/dashboard.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../core/nav.dart';
import '../core/next_up_label.dart';
import '../core/watch_sync.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';
import 'browse_screen.dart';
import 'discover_screen.dart';
import 'shelf_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _rows = <String, Future<List<Map<String, dynamic>>>>{};

  Future<List<Map<String, dynamic>>> _load(String key) async {
    final app = ScrobScope.read(context);
    if (key == 'next_up') {
      return asMap(await app.get('/history/next-up', {'limit': 10}))
          .maps('next_up');
    }
    if (key == 'continue_watching') {
      return asMap(await app.get('/history/continue-watching', {'limit': 12}))
          .maps('continue_watching')
          .map((e) => asMap(e['media']))
          .toList();
    }
    final page = _page(key) as BrowseScreen;
    return asMap(await app.get(page.path!, page.query)).maps('results');
  }

  Widget _page(String key) => switch (key) {
    'next_up' => const NextUpScreen(),
    'continue_watching' => const ContinueWatchingScreen(),
    'recently_added_movies' => BrowseScreen.recentlyAdded(type: 'movie'),
    'recently_added_episodes' => BrowseScreen.recentlyAdded(type: 'episode'),
    'discover' => const DiscoverScreen(),
    'trending_movies' => BrowseScreen.trending(type: 'movie'),
    'trending_shows' => BrowseScreen.trending(type: 'series'),
    'airing_today' => BrowseScreen.airingToday(),
    _ => throw ArgumentError.value(key),
  };

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    final layout = dashboardLayout(app.settings?['home_sections']);
    final visible = layout.keys.where((key) => layout[key]!).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(tr("Dashboard")),
        actions: [
          IconButton(
            tooltip: tr("Refresh"),
            onPressed: () => setState(_rows.clear),
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: tr("Home sections"),
            onPressed: () => pushScreen(context, _LayoutEditor(layout)),
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
      body: visible.isEmpty
          ? Center(child: Text(tr("All sections are hidden")))
          : ListView.builder(
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final key = visible[index];
                final title = tr(dashboardSections[key]!);
                void open() => pushScreen(context, _page(key));
                if (key == 'discover')
                  return ListTile(
                    leading: const Icon(Icons.explore_outlined),
                    title: Text(title),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: open,
                  );
                return FutureBuilder<List<Map<String, dynamic>>>(
                  key: ValueKey(key),
                  future: _rows.putIfAbsent(key, () => _load(key)),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done)
                      return SizedBox(
                        height: 240,
                        child: Center(child: Text(title)),
                      );
                    if (snapshot.hasError)
                      return ListTile(
                        title: Text(title),
                        subtitle: Text(friendlyError(snapshot.error)),
                        trailing: TextButton(
                          onPressed: () => setState(() => _rows.remove(key)),
                          child: Text(tr("Try again")),
                        ),
                      );
                    final items = snapshot.data!;
                    if (items.isEmpty)
                      return ListTile(
                        title: Text(title),
                        subtitle: Text(tr("No results")),
                        onTap: open,
                      );
                    if (key == 'next_up') {
                      return Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                            child: SectionHeader(title: title, onSeeAll: open),
                          ),
                          _EpisodeHero(
                            item: {...items.first, 'type': 'episode'},
                            reload: () => setState(() => _rows.remove(key)),
                          ),
                          if (items.length > 1)
                            SizedBox(
                              height: 252,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                itemCount: items.length - 1,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(width: 10),
                                itemBuilder: (context, i) =>
                                    MediaCard(item: items[i + 1]),
                              ),
                            ),
                        ],
                      );
                    }
                    return MediaRow(
                      title: title,
                      items: items.take(12).toList(),
                      onSeeAll: open,
                    );
                  },
                );
              },
            ),
    );
  }
}

class _LayoutEditor extends StatefulWidget {
  const _LayoutEditor(this.layout);
  final Map<String, bool> layout;
  @override
  State<_LayoutEditor> createState() => _LayoutEditorState();
}

class _LayoutEditorState extends State<_LayoutEditor> {
  late final _order = widget.layout.keys.toList();
  late final _visible = Map.of(widget.layout);
  bool _saving = false;
  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ScrobScope.read(context).updateSettings({
        'home_sections': dashboardPayload({
          for (final key in _order) key: _visible[key]!,
        }),
      });
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(
        context,
        tr("Could not save settings: {0}", [friendlyError(error)]),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr("Home sections")),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(tr("Save")),
          ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _saving,
        child: ReorderableListView.builder(
          buildDefaultDragHandles: false,
          itemCount: _order.length,
          onReorder: (from, to) => setState(() {
            final key = _order.removeAt(from);
            _order.insert(to > from ? to - 1 : to, key);
          }),
          itemBuilder: (context, index) {
            final key = _order[index];
            return SwitchListTile(
              key: ValueKey(key),
              title: Text(tr(dashboardSections[key]!)),
              secondary: ReorderableDragStartListener(
                index: index,
                child: const Icon(Icons.drag_handle),
              ),
              value: _visible[key]!,
              onChanged: (value) => setState(() => _visible[key] = value),
            );
          },
        ),
      ),
    );
  }
}

class _EpisodeHero extends StatefulWidget {
  const _EpisodeHero({required this.item, required this.reload});
  final Map<String, dynamic> item;
  final VoidCallback reload;
  @override
  State<_EpisodeHero> createState() => _EpisodeHeroState();
}

class _EpisodeHeroState extends State<_EpisodeHero> {
  bool _busy = false;
  Future<void> _run(Future<bool> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final changed = await action();
      if (changed && mounted) widget.reload();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final app = ScrobScope.of(context);
    final collection = episodeCollectionRequest(item);
    final collected = item.b('in_library');
    final upNextLabel = nextUpLabelOf(item);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Row(
        children: [
          MediaCard(item: item, width: 100),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (upNextLabel != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: NextUpStatusLine(label: upNextLabel),
                  ),
                TextButton.icon(
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text(tr("Mark watched")),
                  onPressed: _busy || watchBodyFor(item) == null
                      ? null
                      : () => _run(
                          () => toggleWatched(
                            context,
                            item,
                            target: true,
                            promptRating: false,
                          ),
                        ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.playlist_add),
                  label: Text(tr("Add to list")),
                  onPressed: _busy || item.i('show_tmdb_id') == null
                      ? null
                      : () => _run(() => addToListDialog(context, item)),
                ),
                TextButton.icon(
                  icon: Icon(
                    collected
                        ? Icons.remove_circle_outline
                        : Icons.add_circle_outline,
                  ),
                  label: Text(
                    collected ? tr("Uncollect episode") : tr("Collect"),
                  ),
                  onPressed: _busy || collection == null
                      ? null
                      : () => _run(() async {
                          if (collected) {
                            await app.delete('/media/collect', collection);
                          } else {
                            await app.post('/media/collect', collection);
                          }
                          if (context.mounted)
                            showSnack(
                              context,
                              collected
                                  ? tr("Removed from library")
                                  : tr("Added to library"),
                            );
                          return true;
                        }),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
