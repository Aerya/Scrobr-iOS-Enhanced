import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:url_launcher/url_launcher.dart';

import '../core/allo_typography.dart';
import '../core/api.dart';
import '../core/app_state.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import '../core/timing.dart';
import '../core/tvmaze_discovery.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';
import '../widgets/swipe_pages.dart';
import 'browse_screen.dart';

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  String _type = 'movie';
  final _feeds = <String, _DiscoverData>{};
  String? _account;
  Future<List<Map<String, dynamic>>>? _tvmazeFuture;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = ScrobScope.of(context);
    if (_account != app.currentAccountKey) {
      _account = app.currentAccountKey;
      for (final feed in _feeds.values) {
        feed.dispose();
      }
      _feeds.clear();
      _tvmazeFuture = null;
    }
    if (!app.tvmazeDiscovery) _tvmazeFuture = null;
  }

  @override
  void dispose() {
    for (final feed in _feeds.values) {
      feed.dispose();
    }
    super.dispose();
  }

  void _setType(String value) {
    if (value != _type) setState(() => _type = value);
  }

  Future<void> _pick() async {
    final app = ScrobScope.read(context);
    try {
      final result = asMap(await app.get('/media/pick', {'type': _type}));
      if (!mounted) return;
      if (result.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr("Nothing to pick from yet"))));
        return;
      }
      openMedia(context, result);
    } on ApiException catch (e) {
      if (!e.message.contains('no_sources')) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(tr("Could not pick: {0}", [friendlyError(e)])),
            ),
          );
        }
        return;
      }
      // The server only personalises picks when the user has a streaming
      // service or media-server source. Fall back to public trending titles
      // so the button still does something useful.
      try {
        final data = asMap(
          await app.get(
            _type == 'movie'
                ? '/media/trending/movies'
                : '/media/trending/shows',
          ),
        );
        final items = data.maps('results');
        if (items.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(tr("Add a source in Connections to get picks")),
              ),
            );
          }
          return;
        }
        if (!mounted) return;
        openMedia(context, items[Random().nextInt(items.length)]);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                "Picked from trending — add a source in Connections for personalised picks",
              ),
            ),
          ),
        );
      } catch (fallbackError) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr("Could not pick: {0}", [fallbackError]))),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not pick: {0}", [friendlyError(e)])),
          ),
        );
      }
    }
  }

  Widget _buildPage(String type) {
    final app = ScrobScope.of(context);
    if (type != _type && !_feeds.containsKey(type))
      return const DashboardSkeleton();
    final asianFuture = app.tvmazeDiscovery && type != 'movie'
        ? (_tvmazeFuture ??= TvmazeDiscovery(app).load())
        : null;
    final data = _feeds.putIfAbsent(type, () {
      final feed = _DiscoverData();
      unawaited(feed.load(app, type));
      return feed;
    });
    Future<void> reload() async {
      if (type == 'series') setState(() => _tvmazeFuture = null);
      await data.load(app, type, refresh: true);
    }

    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        if (data.failed)
          return ErrorView(
            message: tr("Could not load discovery"),
            onRetry: reload,
          );
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            key: PageStorageKey<String>('discover-$type'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 28),
            children: [
              MediaRow(
                title: tr("Trending {0}", [
                  type == 'movie' ? tr('Movies') : tr('Shows'),
                ]),
                items: data.trending,
                onSeeAll: () =>
                    pushScreen(context, BrowseScreen.trending(type: type)),
              ),
              MediaRow(
                title: tr("Top Rated"),
                items: data.topRated,
                onSeeAll: () =>
                    pushScreen(context, BrowseScreen.topRated(type: type)),
              ),
              MediaRow(
                title: type == 'movie'
                    ? tr("Now Playing")
                    : tr("On Air This Week"),
                items: data.nowPlaying,
              ),
              MediaRow(
                title: type == 'movie' ? tr("Upcoming") : tr("New Episodes"),
                items: data.upcoming,
              ),
              MediaRow(title: tr("For You"), items: data.forYou),
              if (type != 'movie' && asianFuture != null)
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: asianFuture,
                  builder: (context, snapshot) => MediaRow(
                    title: tr("Trending Asian Dramas"),
                    items: snapshot.data ?? const [],
                    onItemTap: (item) =>
                        TvmazeDiscovery(app).open(context, item),
                  ),
                ),
              if (type != 'movie')
                MediaRow(title: tr("Popular K-Dramas"), items: data.kdramas),
              MediaRow(title: tr("Hidden Gems"), items: data.hiddenGems),
              MediaRow(title: tr("On Your Services"), items: data.streaming),
              if (type == 'movie') _TrailerRow(items: data.trailers),
              if (data.loading) const MediaRowSkeleton(),
              if (!data.loading && data.empty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr("Metadata is not available"),
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        SizedBox(height: 4),
                        Text(
                          tr(
                            "An admin needs a TMDB key in the Scrob admin settings to power Discover.",
                          ),
                          style: TextStyle(color: kMuted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr("Discover")),
        actions: [
          TextButton.icon(
            onPressed: () => openExplore(context, type: _type),
            icon: const Icon(Icons.grid_view_rounded, size: 18),
            label: Text(tr("Explore")),
          ),
          TextButton.icon(
            onPressed: _pick,
            icon: const Icon(Icons.casino_outlined, size: 18),
            label: Text(tr("Pick")),
          ),
          IconButton(
            tooltip: tr("Search"),
            onPressed: () => openSearch(context),
            icon: const Icon(Icons.search_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SegmentedTabs<String>(
              segments: [
                ButtonSegment(value: 'movie', label: Text(tr("Movies"))),
                ButtonSegment(value: 'series', label: Text(tr("Shows"))),
              ],
              selected: {_type},
              onSelectionChanged: (value) => _setType(value.first),
            ),
          ),
          Expanded(
            child: SwipePages(
              index: _type == 'movie' ? 0 : 1,
              onIndexChanged: (i) => _setType(i == 0 ? 'movie' : 'series'),
              itemCount: 2,
              itemBuilder: (context, i) =>
                  _buildPage(i == 0 ? 'movie' : 'series'),
            ),
          ),
        ],
      ),
    );
  }
}

// Each row publishes independently. A refresh supersedes any unfinished load.
class _DiscoverData extends ChangeNotifier {
  final _rows = <String, List<Map<String, dynamic>>>{};
  int _generation = 0;
  bool loading = false;
  bool failed = false;
  bool get empty => _rows.values.every((row) => row.isEmpty);
  List<Map<String, dynamic>> get trending => _rows['trending'] ?? const [];
  List<Map<String, dynamic>> get nowPlaying => _rows['nowPlaying'] ?? const [];
  List<Map<String, dynamic>> get upcoming => _rows['upcoming'] ?? const [];
  List<Map<String, dynamic>> get topRated => _rows['topRated'] ?? const [];
  List<Map<String, dynamic>> get hiddenGems => _rows['hiddenGems'] ?? const [];
  List<Map<String, dynamic>> get forYou => _rows['forYou'] ?? const [];
  List<Map<String, dynamic>> get streaming => _rows['streaming'] ?? const [];
  List<Map<String, dynamic>> get trailers => _rows['trailers'] ?? const [];
  List<Map<String, dynamic>> get kdramas => _rows['kdramas'] ?? const [];

  Future<void> load(AppState app, String type, {bool refresh = false}) async {
    final generation = ++_generation;
    final movie = type == 'movie';
    loading = true;
    failed = false;
    if (refresh) notifyListeners();
    Future<void> row(
      String key,
      String path, [
      Map<String, dynamic>? query,
    ]) async {
      final result = await app.tryGet(
        path,
        query,
        refresh ? Duration.zero : discoverCacheTtl,
      );
      if (generation != _generation || result == null) return;
      _rows[key] = asMap(result).maps('results');
      notifyListeners();
    }

    await Future.wait([
      row(
        'trending',
        movie ? '/media/trending/movies' : '/media/trending/shows',
      ),
      row(
        'topRated',
        movie ? '/media/top-rated-movies' : '/media/top-rated-shows',
      ),
      row(
        'nowPlaying',
        movie ? '/media/now-playing' : '/media/on-air-this-week',
      ),
      row('upcoming', movie ? '/media/upcoming' : '/media/new-episodes'),
      row('forYou', '/media/for-you'),
      row('hiddenGems', '/media/hidden-gems', {'type': type}),
      row('streaming', '/media/streaming', {'type': type}),
      if (movie)
        row('trailers', '/media/trending/trailers')
      else
        row('kdramas', '/media/tmdb/list', {
          'type': 'series',
          'category': 'popular',
          'genre': ['Drama'],
          'original_language': 'ko',
          'status': 'Returning Series',
          'page': 1,
        }),
    ]);
    if (generation != _generation) return;
    loading = false;
    failed = _rows.isEmpty;
    notifyListeners();
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }
}

class _TrailerRow extends StatelessWidget {
  const _TrailerRow({required this.items});

  final List<Map<String, dynamic>> items;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 18, 16, 10),
          child: SectionHeader(title: tr("Trending trailers")),
        ),
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final item = items[index];
              final url = ScrobScope.of(context)
                  .imageUrl(item.s('backdrop_path'), size: 'w300');
              return SizedBox(
                width: 210,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final key = item.s('trailer_key');
                    if (key == null) return;
                    await launchUrl(
                      Uri.parse('https://www.youtube.com/watch?v=$key'),
                      mode: LaunchMode.externalApplication,
                    );
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Poster(url: url, radius: 8),
                            const Center(
                              child: Icon(
                                Icons.play_circle_fill_rounded,
                                size: 38,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.s('title') ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
