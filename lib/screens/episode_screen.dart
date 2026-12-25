import 'package:material_ui/material_ui.dart' hide Text;

import '../core/actions.dart';
import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/app_time.dart';
import '../core/episode_spoilers.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import '../core/watch_through.dart';
import '../l10n/strings.dart';
import '../widgets/comments.dart';
import '../widgets/common.dart';
import '../widgets/detail_header.dart';
import '../widgets/session.dart';
import '../widgets/trakt_comments.dart';
import '../widgets/watch_history_sheet.dart';

class EpisodeScreen extends StatefulWidget {
  const EpisodeScreen({
    super.key,
    required this.showTmdbId,
    required this.seasonNumber,
    required this.episodeNumber,
    this.showTitle,
    this.seasonTitle,
  });

  final int showTmdbId;
  final int seasonNumber;
  final int episodeNumber;
  final String? showTitle;
  final String? seasonTitle;

  @override
  State<EpisodeScreen> createState() => _EpisodeScreenState();
}

class _EpisodeScreenState extends State<EpisodeScreen> {
  Future<Map<String, dynamic>>? _future;
  bool _marking = false;

  Future<void> _markThrough() async {
    if (_marking) return;
    final app = ScrobScope.read(context);
    final account = app.currentAccountKey;
    final confirmed = await confirmAction(
      context,
      title: tr("Mark watched through this episode?"),
      message: tr(
        "Mark unwatched episodes in season {0} through episode {1}, including this one. Only episodes with confirmed air dates through today will be added.",
        [widget.seasonNumber, widget.episodeNumber],
      ),
      confirmLabel: 'Mark watched',
      destructive: false,
    );
    if (!mounted || !confirmed || app.currentAccountKey != account || _marking)
      return;
    setState(() => _marking = true);
    try {
      final result = await watchThrough(
        app,
        show: widget.showTmdbId,
        season: widget.seasonNumber,
        through: widget.episodeNumber,
        today: AppTime.now(),
      );
      if (!mounted || app.currentAccountKey != account) return;
      if (result.completed > 0 || result.error != null) _reload();
      showSnack(
        context,
        result.error != null
            ? tr("Marked {0} of {1} episodes. Try again to continue. {2}", [
                result.completed,
                result.total,
                friendlyError(result.error),
              ])
            : result.total == 0
            ? tr(
                "No unwatched episodes with a confirmed air date through today.",
              )
            : tr("Marked {0} episodes watched", [result.completed]),
      );
    } catch (error) {
      if (mounted)
        showSnack(
          context,
          tr("Could not update episodes: {0}", [friendlyError(error)]),
        );
    } finally {
      if (mounted) setState(() => _marking = false);
    }
  }

  bool _revealed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load();
  }

  Future<Map<String, dynamic>> _load() async => asMap(
    await ScrobScope.of(context).get(
      '/shows/${widget.showTmdbId}/season/${widget.seasonNumber}/${widget.episodeNumber}',
    ),
  );

  void _reload() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Scaffold(appBar: AppBar(), body: const DetailSkeleton());
          }
          if (snapshot.hasError) {
            return Scaffold(
              appBar: AppBar(),
              body: ErrorView(
                message: friendlyError(snapshot.error),
                onRetry: _reload,
              ),
            );
          }
          final app = ScrobScope.of(context);
          final raw = snapshot.data ?? const <String, dynamic>{};
          final protection = EpisodeSpoilers(
            app.settings,
            watched: raw.b('watched'),
          );
          final detail = _revealed ? raw : protection.visible(raw);
          final show = asMap(detail['show']);
          final episode = <String, dynamic>{
            ...raw,
            'type': 'episode',
            'show_tmdb_id': widget.showTmdbId,
            'show_title': show.s('title') ?? widget.showTitle,
          };
          final still = app.imageUrl(detail.s('still_path'), size: 'w780');
          final showPoster = app.imageUrl(show.s('poster_path'), size: 'w185');
          final episodes = detail.maps('episodes');
          final cast = detail.maps('cast');
          final guestStars = detail.maps('guest_stars');
          final watched = detail.b('watched');
          final prev = episodes.where(
            (e) => (e.i('episode_number') ?? 0) < widget.episodeNumber,
          );
          final next = episodes.where(
            (e) => (e.i('episode_number') ?? 0) > widget.episodeNumber,
          );

          final hasStill = still != null && still.isNotEmpty;
          final showName = show.s('title') ?? widget.showTitle ?? '';

          // Previous / Next stay pinned to the bottom so you can step through
          // a season without scrolling past cast and comments first. They
          // replace the current page so Back still returns to the season.
          void goTo(Map<String, dynamic> target) {
            final number = target.i('episode_number');
            if (number == null) return;
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (_) => EpisodeScreen(
                  showTmdbId: widget.showTmdbId,
                  seasonNumber: widget.seasonNumber,
                  episodeNumber: number,
                  showTitle: widget.showTitle,
                  seasonTitle: widget.seasonTitle,
                ),
              ),
            );
          }

          Widget? stepBar;
          if (prev.isNotEmpty || next.isNotEmpty) {
            stepBar = DecoratedBox(
              decoration: const BoxDecoration(
                color: kBg,
                border: Border(top: BorderSide(color: kBorder)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: prev.isEmpty
                            ? const SizedBox.shrink()
                            : OutlinedButton.icon(
                                onPressed: () => goTo(prev.last),
                                icon: const Icon(Icons.chevron_left_rounded),
                                label: Text(
                                  'E${prev.last.i('episode_number') ?? ''}',
                                ),
                              ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: next.isEmpty
                            ? const SizedBox.shrink()
                            : OutlinedButton(
                                onPressed: () => goTo(next.first),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        tr("Next · E{0}", [
                                          next.first.i('episode_number') ?? '',
                                        ]),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const Icon(Icons.chevron_right_rounded),
                                  ],
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return Scaffold(
            bottomNavigationBar: stepBar,
            body: CustomScrollView(
              slivers: [
                // With a still image: hero that collapses into a bar carrying the
                // episode title. Without one the hero would just be a black
                // block, so use a plain pinned bar naming the show.
                if (hasStill)
                  DetailSliverAppBar(
                    title: detail.s('title') ?? tr("Episode"),
                    imageUrl: still,
                    expandedHeight: 220,
                    showTitleOnHero: false,
                  )
                else
                  SliverAppBar(
                    pinned: true,
                    backgroundColor: kBg,
                    surfaceTintColor: Colors.transparent,
                    title: Text(
                      showName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.left,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        height: 1.15,
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => openShow(context, widget.showTmdbId),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    'S${widget.seasonNumber}E${widget.episodeNumber} · $showName',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: kAccentSoft,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: kAccentSoft,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (protection.active)
                          TextButton.icon(
                            icon: Icon(
                              _revealed
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                            label: Text(
                              _revealed
                                  ? tr("Hide spoilers")
                                  : tr("Reveal spoilers"),
                            ),
                            onPressed: () =>
                                setState(() => _revealed = !_revealed),
                          ),
                        Text(
                          detail.s('title') ?? tr("Episode"),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (detail.s('air_date') != null)
                              TagChip(label: fmtDate(detail.s('air_date'))),
                            if (detail.i('runtime') != null)
                              TagChip(label: fmtRuntime(detail.i('runtime'))),
                            if (detail.d('tmdb_rating') != null &&
                                detail.d('tmdb_rating')! > 0)
                              RatingChip(rating: detail.d('tmdb_rating')),
                            if (watched) TagChip(label: tr("Watched")),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Column(
                      children: [
                        _EpisodeAction(
                          primary: !watched,
                          icon: watched
                              ? Icons.check_circle
                              : Icons.check_circle_outline,
                          label: watched ? tr("Watched") : tr("Mark watched"),
                          active: watched,
                          onTap: () async {
                            if (_marking) return;
                            final changed = await watchFromDetail(
                              context,
                              episode,
                            );
                            if (mounted && changed) _reload();
                          },
                        ),
                        const SizedBox(height: 8),
                        if (widget.seasonNumber > 0 && widget.episodeNumber > 0)
                          if (_marking)
                            const LinearProgressIndicator()
                          else
                            TextButton.icon(
                              onPressed: _markThrough,
                              icon: const Icon(Icons.done_all_rounded),
                              label: Text(
                                tr("Mark watched through this episode"),
                              ),
                            ),
                        ActionGrid(
                          children: [
                            _EpisodeAction(
                              icon:
                                  detail.d('user_rating') != null &&
                                      detail.d('user_rating')! > 0
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              label:
                                  detail.d('user_rating') != null &&
                                      detail.d('user_rating')! > 0
                                  ? tr("Rated {0}", [
                                      fmtRating(detail.d('user_rating')),
                                    ])
                                  : tr("Rate"),
                              active:
                                  detail.d('user_rating') != null &&
                                  detail.d('user_rating')! > 0,
                              onTap: () async {
                                final changed = await openRatingDialog(
                                  context,
                                  episode,
                                );
                                if (changed) _reload();
                              },
                            ),
                            _EpisodeAction(
                              icon: Icons.playlist_add_rounded,
                              label: tr("Add show to list"),
                              onTap: () => addToListDialog(context, episode),
                            ),
                            _EpisodeAction(
                              icon: Icons.timer_outlined,
                              label: tr("Session"),
                              onTap: () async {
                                await startManualSession(context, episode);
                                _reload();
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (detail.s('overview') != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                      child: Text(
                        detail.s('overview')!,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: Color(0xFFD4D4D8),
                        ),
                      ),
                    ),
                  ),
                if (cast.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _PeopleRow(
                      title: tr("Cast"),
                      people: cast,
                      showPoster: showPoster,
                    ),
                  ),
                if (guestStars.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _PeopleRow(
                      title: tr("Guest stars"),
                      people: guestStars,
                      showPoster: showPoster,
                    ),
                  ),
                if (_revealed || !protection.hides('comments')) ...[
                  SliverToBoxAdapter(
                    child: CommentsSection(
                      mediaType: 'episode',
                      tmdbId: detail.i('tmdb_id'),
                      seasonNumber: widget.seasonNumber,
                      episodeNumber: widget.episodeNumber,
                      title: tr("Episode comments"),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: TraktCommentsSection(
                      mediaType: 'episode',
                      tmdbId: detail.i('tmdb_id'),
                      seasonNumber: widget.seasonNumber,
                      episodeNumber: widget.episodeNumber,
                    ),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 30)),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PeopleRow extends StatelessWidget {
  const _PeopleRow({
    required this.title,
    required this.people,
    this.showPoster,
  });

  final String title;
  final List<Map<String, dynamic>> people;
  final String? showPoster;

  @override
  Widget build(BuildContext context) => PeopleRow(title: title, people: people);
}

class _EpisodeAction extends StatelessWidget {
  const _EpisodeAction({
    required this.icon,
    required this.label,
    this.active = false,
    this.primary = false,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return ActionPill(
      icon: icon,
      label: label,
      active: active,
      primary: primary,
      onTap: onTap,
    );
  }
}
