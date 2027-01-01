import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'core/app_state.dart';
import 'core/deep_links.dart';
import 'core/routes.dart';
import 'core/shared_exports.dart';
import 'core/theme.dart';
import 'l10n/strings.dart';
import 'screens/login_screen.dart';
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  final state = AppState();
  await state.init();
  await initializeDateFormatting();
  unawaited(_cleanSharedExportsOnStart());
  runApp(ScrobApp(state: state));
}

/// Removes export and backup copies left in the temp folder by earlier
/// runs of the app. The newest copy is kept: a share target chosen just
/// before the app was closed may still be opening it. Called from [main];
/// exported for the tests.
@visibleForTesting
Future<void> cleanSharedExports(Directory dir) async {
  final newest = await SharedExports.newestShareableCopy(dir);
  await SharedExports.cleanStale(dir, protect: <String>{?newest});
}

Future<void> _cleanSharedExportsOnStart() async {
  try {
    await cleanSharedExports(await getTemporaryDirectory());
  } catch (_) {
    // Housekeeping only; never block or fail the app start.
  }
}

class ScrobApp extends StatefulWidget {
  const ScrobApp({super.key, required this.state});

  final AppState state;

  @override
  State<ScrobApp> createState() => _ScrobAppState();
}

class _ScrobAppState extends State<ScrobApp> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late ThemeData _theme;
  late String _themeKey;
  late String _authKey;
  late String _languageKey;
  DeepLinkTarget? _pendingLink;

  @override
  void initState() {
    super.initState();
    _theme = _buildTheme();
    _themeKey = _currentThemeKey;
    _authKey = _currentAuthKey;
    _languageKey = widget.state.languageCode;
    WidgetsBinding.instance.addObserver(this);
    widget.state.addListener(_onStateChanged);
    DeepLinks.listen(
      isLoggedIn: () => widget.state.isLoggedIn,
      onLink: _handleLink,
      onNotification: _handleNotification,
      onNotificationHandled: DeepLinks.consumeLaunch,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final initial = await DeepLinks.initialTarget();
      // The native side answers with a map for a release-notification tap and
      // with the launching URL for a VIEW intent.
      final notification = parseReleaseNotification(initial);
      if (notification != null) {
        // The launch intent has been read; consume it so reopening the app
        // from Recents or a rotation does not open the page again.
        await DeepLinks.consumeLaunch();
        if (mounted && widget.state.isLoggedIn) {
          _handleNotification(notification);
        }
      } else if (initial is String) {
        if (mounted) _handleLink(initial);
      }
    });
  }

  void _handleLink(String url) {
    if (!mounted) return;
    final target = parseDeepLink(url);
    if (target == null) return;
    if (!widget.state.isLoggedIn) {
      _pendingLink = target;
      return;
    }
    _pendingLink = null;
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    navigator.push(
      target.isShow ? showRoute(target.tmdbId) : movieRoute(target.tmdbId),
    );
  }

  void _handleNotification(ReleaseNotification target) {
    if (!mounted) return;
    _pendingLink = null;
    final route = _notificationRoute(target);
    if (route == null) return;
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    navigator.push(route);
  }

  Route<void>? _notificationRoute(ReleaseNotification target) {
    if (target.isMovie) return movieRoute(target.tmdbId);
    final show = target.showTmdbId;
    final season = target.seasonNumber;
    final episode = target.episodeNumber;
    if (show == null || season == null || episode == null) return null;
    return episodeRoute(show, seasonNumber: season, episodeNumber: episode);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.state.removeListener(_onStateChanged);
    super.dispose();
  }

  ThemeData _buildTheme() => buildTheme(fontFamily: widget.state.fontFamily);

  String get _currentThemeKey => [
    widget.state.fontId,
    widget.state.accentId,
    widget.state.accentSolidId ?? '',
    // The Allo sliders rebuild the theme, so their values are part of the key.
    widget.state.alloFont.signature,
  ].join('|');

  String get _currentAuthKey =>
      '${widget.state.isLoggedIn}|${widget.state.hasServer}';

  void _onStateChanged() {
    final themeKey = _currentThemeKey;
    final authKey = _currentAuthKey;
    final languageKey = widget.state.languageCode;
    if (themeKey == _themeKey &&
        authKey == _authKey &&
        languageKey == _languageKey)
      return;
    final becameLoggedIn = _authKey != authKey && widget.state.isLoggedIn;
    setState(() {
      if (themeKey != _themeKey) {
        _themeKey = themeKey;
        _theme = _buildTheme();
      }
      _authKey = authKey;
      _languageKey = languageKey;
    });
    if (becameLoggedIn && _pendingLink != null) {
      final pending = _pendingLink!;
      _pendingLink = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final navigator = _navigatorKey.currentState;
        navigator?.push(
          pending.isShow
              ? showRoute(pending.tmdbId)
              : movieRoute(pending.tmdbId),
        );
      });
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (widget.state.languageCode == 'system') setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final language = AppStrings.resolve(
      widget.state.languageCode,
      WidgetsBinding.instance.platformDispatcher.locale.languageCode,
    );
    AppStrings.languageCode = language;
    Intl.defaultLocale = language;
    return ScrobScope(
      notifier: widget.state,
      child: MaterialApp(
        title: 'Scrobr',
        locale: Locale(language),
        supportedLocales: const [Locale('en'), Locale('fr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        debugShowCheckedModeBanner: false,
        navigatorKey: _navigatorKey,
        theme: _theme,
        home: widget.state.isLoggedIn && widget.state.hasServer
            ? const AppShell()
            : const LoginScreen(),
      ),
    );
  }
}
