import 'package:material_ui/material_ui.dart' hide Text;
import 'package:url_launcher/url_launcher.dart';

import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';

bool canIgnoreUnmatched(Map<String, dynamic> connection) =>
    connection['ignore_unmatched'] is bool &&
    const {'jellyfin', 'emby', 'plex', 'silo'}.contains(connection['type']);

/// Readable provider name for a connection type.
String connectionTypeLabel(Map<String, dynamic> connection) {
  switch (connection.s('type')) {
    case 'plex':
      return 'Plex';
    case 'jellyfin':
      return 'Jellyfin';
    case 'emby':
      return 'Emby';
    case 'silo':
      return 'Silo';
    case 'nuvio':
      return 'Nuvio';
    case 'stremio':
      return 'Stremio';
    case 'arvio':
      return 'Arvio';
  }
  final raw = connection.s('type') ?? '';
  return raw.isEmpty ? raw : raw[0].toUpperCase() + raw.substring(1);
}

/// Server-side key that identifies a library row returned by
/// `/sync/connection/{id}/libraries`.
String libraryRowKey(Map<String, dynamic> library) =>
    library.s('key') ?? library.s('id') ?? '';

/// Body for saving a connection's library selection. The server reads
/// `library_keys` for Plex and `library_ids` for every other server, and
/// treats an empty selection as "sync all libraries".
Map<String, dynamic> librarySelectionBody(
  Map<String, dynamic> connection,
  Set<String> keys,
) {
  final plex = connection.s('type') == 'plex';
  final field = plex ? 'library_keys' : 'library_ids';
  return {field: keys.toList()};
}

/// Whether the server offers libraries to choose from for [connection].
/// Nuvio, Stremio and Arvio return no libraries.
bool hasLibraryPicker(Map<String, dynamic> connection) =>
    !const {'nuvio', 'stremio', 'arvio'}.contains(connection.s('type'));

class ConnectionsScreen extends StatefulWidget {
  const ConnectionsScreen({super.key});

  @override
  State<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

class _ConnectionsScreenState extends State<ConnectionsScreen> {
  Future<List<Map<String, dynamic>>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!ScrobScope.of(context).isApiKeyMode) {
      _future ??= _load();
    }
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final data = await ScrobScope.of(context).get('/auth/connections');
    if (data is List) return asMaps(data);
    return asMaps(asMap(data)['connections']);
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _openWeb() async {
    final app = ScrobScope.of(context);
    final uri = Uri.parse('${app.server}/connections');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not open the web connections page")),
          ),
        );
      }
    }
  }

  Future<void> _patch(int id, Map<String, dynamic> patch) async {
    try {
      await ScrobScope.of(context).patch('/auth/connections/$id', patch);
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not update connection: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    }
  }

  Future<void> _sync(int id, {bool full = false}) async {
    try {
      await ScrobScope.of(context)
          .post('/sync/connection/$id', null, full ? {'full': true} : null);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr("Sync started"))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not start sync: {0}", [friendlyError(e)])),
          ),
        );
      }
    }
  }

  Future<void> _push(int id) async {
    try {
      await ScrobScope.of(context).post('/sync/connection/$id/push');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr("Push started"))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not start push: {0}", [friendlyError(e)])),
          ),
        );
      }
    }
  }

  Future<void> _schedule(Map<String, dynamic> connection) async {
    final id = connection.i('id');
    if (id == null) return;
    final sync = TextEditingController(
      text: connection.d('auto_sync_interval')?.toString() ?? '',
    );
    final push = TextEditingController(
      text: connection.d('auto_push_interval')?.toString() ?? '',
    );
    final scrobble = TextEditingController(
      text: connection.i('scrobble_percent')?.toString() ?? '',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Sync schedule")),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: sync,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr("Auto sync interval"),
                  hintText: tr("minutes, empty = off"),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: push,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr("Auto push interval"),
                  hintText: tr("minutes, empty = off"),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: scrobble,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr("Scrobble at % watched"),
                  hintText: '1–100',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Save")),
          ),
        ],
      ),
    );
    if (ok == true) {
      if (!mounted) return;
      await _patch(id, {
        'auto_sync_interval': double.tryParse(sync.text.trim()),
        'auto_push_interval': double.tryParse(push.text.trim()),
        'scrobble_percent': int.tryParse(scrobble.text.trim()),
      });
      _reload();
    }
    sync.dispose();
    push.dispose();
    scrobble.dispose();
  }

  Future<void> _libraries(Map<String, dynamic> connection) async {
    final id = connection.i('id');
    if (id == null) return;
    final app = ScrobScope.of(context);
    try {
      final data = asMap(await app.get('/sync/connection/$id/libraries'));
      final libraries = data.maps('libraries');
      final selected = <String>{
        for (final lib in libraries)
          if (lib.b('selected')) libraryRowKey(lib),
      };
      final result = await showDialog<Set<String>>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text(tr("Libraries")),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (libraries.isNotEmpty && selected.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        tr("No libraries selected: all libraries are synced"),
                        style: const TextStyle(fontSize: 12, color: kMuted),
                      ),
                    ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: libraries.map((lib) {
                        final key = libraryRowKey(lib);
                        return CheckboxListTile(
                          value: selected.contains(key),
                          title: Text(lib.s('name') ?? key),
                          subtitle: Text(lib.s('type') ?? ''),
                          onChanged: (on) => setState(() {
                            on == true
                                ? selected.add(key)
                                : selected.remove(key);
                          }),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr("Cancel")),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, selected),
                child: Text(tr("Save")),
              ),
            ],
          ),
        ),
      );
      if (result != null) {
        await app.put(
          '/sync/connection/$id/libraries',
          librarySelectionBody(connection, result),
        );
        _reload();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not load libraries: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    }
  }

  Future<void> _delete(Map<String, dynamic> connection) async {
    final id = connection.i('id');
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Delete connection?")),
        content: Text(
          tr("Remove the {0} connection \"{1}\"? Your watch history stays.", [
            connectionTypeLabel(connection),
            connection.s('name') ?? connection.s('url') ?? '',
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Cancel")),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Delete"), style: const TextStyle(color: kDanger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ScrobScope.of(context).delete('/auth/connections/$id');
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not delete: {0}", [friendlyError(e)])),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    if (app.isApiKeyMode) {
      return Scaffold(
        appBar: AppBar(title: Text(tr("Connections"))),
        body: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            EmptyState(
              title: tr("Password login required"),
              body: tr(
                "Connections use account-level credentials. Sign in with your password, or manage them on the Scrob web UI.",
              ),
              icon: Icons.lock_outline_rounded,
            ),
            FilledButton.tonalIcon(
              onPressed: _openWeb,
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: Text(tr("Open web connections")),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(tr("Connections")),
        actions: [
          IconButton(
            tooltip: tr("Open web connections"),
            onPressed: _openWeb,
            icon: const Icon(Icons.open_in_new_rounded),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const LoadingView();
          }
          if (snapshot.hasError) {
            return ErrorView(
              message: friendlyError(snapshot.error),
              onRetry: _reload,
            );
          }
          final connections = snapshot.data ?? const [];
          if (connections.isEmpty) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                EmptyState(
                  title: tr("No media servers connected"),
                  body: tr(
                    "Link Jellyfin, Emby, Plex, Nuvio, Stremio, Arvio or Silo on the Scrob web UI.",
                  ),
                  icon: Icons.dns_outlined,
                ),
                FilledButton.tonalIcon(
                  onPressed: _openWeb,
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: Text(tr("Open web connections")),
                ),
              ],
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            itemCount: connections.length,
            itemBuilder: (context, index) {
              final connection = connections[index];
              final id = connection.i('id');
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: kSurface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.dns_rounded, color: kAccent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                connection.s('name') ?? '',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                '${connectionTypeLabel(connection)}'
                                ' · ${connection.s('url')}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: kMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        PopupMenuButton<String>(
                          onSelected: (value) {
                            if (id == null) return;
                            if (value == 'sync') _sync(id);
                            if (value == 'full') _sync(id, full: true);
                            if (value == 'push') _push(id);
                            if (value == 'libraries') _libraries(connection);
                            if (value == 'delete') _delete(connection);
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'sync',
                              child: Text(tr("Sync now")),
                            ),
                            PopupMenuItem(
                              value: 'full',
                              child: Text(tr("Full resync")),
                            ),
                            PopupMenuItem(
                              value: 'push',
                              child: Text(tr("Push now")),
                            ),
                            if (hasLibraryPicker(connection))
                              PopupMenuItem(
                                value: 'libraries',
                                child: Text(tr("Choose libraries")),
                              ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(tr("Delete")),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        _Toggle(
                          label: tr("Collection"),
                          value: connection.b('sync_collection'),
                          onChanged: id == null
                              ? null
                              : (v) => _patch(id, {'sync_collection': v}),
                        ),
                        _Toggle(
                          label: tr("Watched"),
                          value: connection.b('sync_watched'),
                          onChanged: id == null
                              ? null
                              : (v) => _patch(id, {'sync_watched': v}),
                        ),
                        _Toggle(
                          label: tr("Ratings"),
                          value: connection.b('sync_ratings'),
                          onChanged: id == null
                              ? null
                              : (v) => _patch(id, {'sync_ratings': v}),
                        ),
                        _Toggle(
                          label: tr("Playback"),
                          value: connection.b('sync_playback'),
                          onChanged: id == null
                              ? null
                              : (v) => _patch(id, {'sync_playback': v}),
                        ),
                        _Toggle(
                          label: tr("Push watched"),
                          value: connection.b('push_watched'),
                          onChanged: id == null
                              ? null
                              : (v) => _patch(id, {'push_watched': v}),
                        ),
                        _Toggle(
                          label: tr("Push collection"),
                          value: connection.b('push_collection'),
                          onChanged: id == null
                              ? null
                              : (v) => _patch(id, {'push_collection': v}),
                        ),
                        _Toggle(
                          label: tr("Push playback"),
                          value: connection.b('push_playback'),
                          onChanged: id == null
                              ? null
                              : (v) => _patch(id, {'push_playback': v}),
                        ),
                        _Toggle(
                          label: tr("Push ratings"),
                          value: connection.b('push_ratings'),
                          onChanged: id == null
                              ? null
                              : (v) => _patch(id, {'push_ratings': v}),
                        ),
                        _Toggle(
                          label: tr("Watchlist → Radarr"),
                          value: connection.b('watchlist_to_radarr'),
                          onChanged: id == null
                              ? null
                              : (v) => _patch(id, {'watchlist_to_radarr': v}),
                        ),
                        _Toggle(
                          label: tr("Watchlist → Sonarr"),
                          value: connection.b('watchlist_to_sonarr'),
                          onChanged: id == null
                              ? null
                              : (v) => _patch(id, {'watchlist_to_sonarr': v}),
                        ),
                        if (canIgnoreUnmatched(connection))
                          _Toggle(
                            label: tr("Skip unmatched titles"),
                            value: connection.b('ignore_unmatched'),
                            onChanged: id == null
                                ? null
                                : (value) =>
                                      _patch(id, {'ignore_unmatched': value}),
                          ),
                        if (connection.s('type') == 'plex') ...[
                          _Toggle(
                            label: tr("Plex sync watchlist"),
                            value: connection.b('plex_sync_watchlist'),
                            onChanged: id == null
                                ? null
                                : (v) => _patch(id, {'plex_sync_watchlist': v}),
                          ),
                          _Toggle(
                            label: tr("Plex push watchlist"),
                            value: connection.b('plex_push_watchlist'),
                            onChanged: id == null
                                ? null
                                : (v) => _patch(id, {'plex_push_watchlist': v}),
                          ),
                        ],
                        if (id != null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => _schedule(connection),
                              icon: const Icon(
                                Icons.schedule_rounded,
                                size: 16,
                              ),
                              label: Text(tr("Sync schedule")),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 10)),
      selected: value,
      onSelected: onChanged == null ? null : (v) => onChanged!(v),
    );
  }
}
