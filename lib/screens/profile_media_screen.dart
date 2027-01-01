import 'package:material_ui/material_ui.dart' hide Text;

import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';

class ProfileMediaScreen extends StatefulWidget {
  const ProfileMediaScreen({
    super.key,
    required this.userId,
    required this.kind,
    required this.title,
  });

  final int userId;
  final String kind;
  final String title;

  @override
  State<ProfileMediaScreen> createState() => _ProfileMediaScreenState();
}

class _ProfileMediaScreenState extends State<ProfileMediaScreen> {
  final _scroll = ScrollController();
  final List<Map<String, dynamic>> _items = [];
  int _page = 1;
  int _totalPages = 1;
  bool _loading = false;
  bool _started = false;
  String? _error;

  /// A later page failed: the rows stay and one Retry row sits at the end.
  /// Scrolling never retries until the user asks.
  bool _loadMoreFailed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load(reset: true);
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 500) {
        if (_loadMoreFailed) return;
        _load();
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    if (!reset && _page > _totalPages) return;
    setState(() {
      _loading = true;
      _loadMoreFailed = false;
      if (reset) {
        _page = 1;
        _totalPages = 1;
        _items.clear();
        _error = null;
      }
    });
    try {
      final data = asMap(
        await ScrobScope.of(context)
            .get('/profile/${widget.userId}/${widget.kind}', {'page': _page}),
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(data.maps('results'));
        _totalPages = data.i('total_pages') ?? 1;
        _page += 1;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          if (_items.isEmpty) {
            _error = friendlyError(e);
          } else {
            _loadMoreFailed = true;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic> _asMedia(Map<String, dynamic> item) {
    final type = item.s('media_type') ?? item.s('type') ?? 'movie';
    return {
      ...item,
      'type': type == 'show' ? 'series' : type,
      'title': item.s('title') ?? '',
    };
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_items.isEmpty && _loading) {
      return const LoadingView();
    }
    if (_items.isEmpty && _error != null) {
      return ListView(
        children: [
          ErrorView(message: _error!, onRetry: () => _load(reset: true)),
        ],
      );
    }
    if (_items.isEmpty) {
      return ListView(children: [EmptyState(title: tr("Nothing here yet"))]);
    }
    return CustomScrollView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 150,
              mainAxisSpacing: 16,
              crossAxisSpacing: 10,
              childAspectRatio: 0.50,
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              final item = _asMedia(_items[index]);
              return LayoutBuilder(
                builder: (context, constraints) =>
                    MediaCard(item: item, width: constraints.maxWidth),
              );
            }, childCount: _items.length),
          ),
        ),
        if (_loadMoreFailed)
          SliverToBoxAdapter(child: LoadMoreErrorRow(onRetry: _load)),
        if (_loading && !_loadMoreFailed)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}
