import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../l10n/strings.dart';
import 'format.dart';
import 'secure_store.dart';

class SeerrError implements Exception {
  const SeerrError(this.message);
  final String message;
}

String seerrMessage(Object e) => e is SeerrError
    ? tr(e.message)
    : tr('Cannot reach SeerrNG. Check the URL and connection.');

Uri seerrBase(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.pathSegments.any((s) => s.contains('/') || s.contains('\\'))) {
    throw const SeerrError('Enter an HTTPS server URL without credentials.');
  }
  return uri.replace(path: uri.path.replaceFirst(RegExp(r'(/api/v1)?/*$'), ''));
}

/// Only session and CSRF cookies from this one origin. Never reuse Scrob's
/// authorization headers, request log, retries, or persistent response cache.
class SeerrSession {
  SeerrSession._(this.base, this._cookies, this._transport);
  final Uri base;
  final Map<String, String> _cookies;
  final http.Client? _transport;
  late final String name;
  late final int userId;

  static String key(String account) => 'seerrng:$account';

  static Future<SeerrSession?> load(String account) async {
    final raw = await SecureStore.read(key(account), strict: true);
    if (raw == null) return null;
    final data = asMap(jsonDecode(raw));
    return SeerrSession._(
        seerrBase(data['url'] as String),
        Map<String, String>.from(data['cookies'] as Map),
        null,
      )
      ..name = data['name'] as String
      ..userId = data['id'] as int;
  }

  Future<bool> save(String account) => SecureStore.write(
    key(account),
    jsonEncode({
      'url': base.toString(),
      'name': name,
      'id': userId,
      'cookies': _cookies,
    }),
  );

  static Future<SeerrSession> login(
    String url,
    String identifier,
    String password, {
    required bool local,
    http.Client? transport,
  }) async {
    final session = SeerrSession._(seerrBase(url), {}, transport);
    if (identifier.trim().isEmpty || password.isEmpty) {
      throw const SeerrError('Enter your username and password.');
    }
    await session._send('GET', 'settings/public');
    await session._send('POST', local ? 'auth/local' : 'auth/jellyfin', {
      (local ? 'email' : 'username'): identifier.trim(),
      'password': password,
    });
    final me = await session._send('GET', 'auth/me');
    final id = me.i('id');
    if ((id ?? 0) <= 0 || !session._cookies.containsKey('connect.sid')) {
      throw const SeerrError('No valid SeerrNG session. Sign in again.');
    }
    session.userId = id!;
    session.name = me.s('displayName') ?? me.s('username') ?? identifier.trim();
    return session;
  }

  Future<void> logout() async {
    try {
      await _send('POST', 'auth/logout', {});
    } catch (_) {
      // The local credential has already been removed, also when offline.
    }
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final request = http.Request(method, Uri.parse('$base/api/v1/$path'))
      ..followRedirects = false
      ..headers['Accept'] = 'application/json';
    if (_cookies.isNotEmpty) {
      request.headers['Cookie'] = _cookies.entries
          .map((c) => '${c.key}=${c.value}')
          .join('; ');
    }
    if (method != 'GET' && _cookies.containsKey('XSRF-TOKEN')) {
      request.headers['X-XSRF-TOKEN'] = Uri.decodeComponent(
        _cookies['XSRF-TOKEN']!,
      );
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }
    final client = _transport ?? http.Client();
    try {
      const timeout = Duration(seconds: 20);
      final stream = await client.send(request).timeout(timeout);
      final response = await http.Response.fromStream(stream).timeout(timeout);
      // package:http joins repeated headers. An Expires date also contains a comma.
      for (final part
          in response.headers['set-cookie']?.split(
                RegExp(r',(?=\s*[^,;=\s]+=)'),
              ) ??
              <String>[]) {
        final pair = part.trim().split(';').first;
        final name = pair.split('=').first;
        if (!const {'connect.sid', '_csrf', 'XSRF-TOKEN'}.contains(name)) {
          continue;
        }
        final cookie = Cookie.fromSetCookieValue(pair);
        if (cookie.value.isEmpty) {
          _cookies.remove(name);
        } else {
          _cookies[name] = cookie.value;
        }
      }
      final code = response.statusCode;
      if (code == 403 && method == 'GET') {
        throw const SeerrError('No valid SeerrNG session. Sign in again.');
      }
      if (code < 200 || code >= 300) {
        throw SeerrError(switch (code) {
          401 || 403 when path.startsWith('auth/') =>
            'Sign-in refused. Check your account and sign-in method.',
          401 => 'No valid SeerrNG session. Sign in again.',
          403 => 'Access denied. Check permissions, quota or sign in again.',
          404 => 'SeerrNG could not find this title or API endpoint.',
          409 => 'Already processed by SeerrNG. Refresh the status.',
          429 => 'Too many requests. Try again later.',
          >= 300 && < 400 => 'Redirect blocked. Enter the final HTTPS URL.',
          _ => 'SeerrNG refused the operation. Check the server.',
        });
      }
      if (response.bodyBytes.isEmpty && method != 'GET') return {};
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map<String, dynamic>) {
        throw const SeerrError('Invalid SeerrNG response.');
      }
      return data;
    } finally {
      if (_transport == null) client.close();
    }
  }

  Future<SeerrTitle> details(int tmdb, bool series) async {
    final data = await _send('GET', "${series ? 'tv' : 'movie'}/$tmdb");
    if (data.i('id') != tmdb || data['onUserWatchlist'] is! bool) {
      throw const SeerrError('Invalid SeerrNG response.');
    }
    return SeerrTitle(tmdb, series, data);
  }

  Future<void> toggle(SeerrTitle title) async {
    if (title.listed) {
      await _send('DELETE', 'watchlist/${title.id}?mediaType=${title.type}');
    } else {
      await _send('POST', 'watchlist', {
        'tmdbId': title.id,
        'mediaType': title.type,
        'title': title.name,
      });
    }
  }

  Future<void> request(SeerrTitle title, List<int> seasons) async {
    if (!title.canRequest ||
        (title.series &&
            (seasons.isEmpty ||
                !seasons.every(title.availableChoices.contains)))) {
      throw const SeerrError('No seasons to request.');
    }
    final result = await _send('POST', 'request', {
      'mediaId': title.id,
      'mediaType': title.type,
      if (title.series) 'seasons': seasons,
      if (title.series && title.tvdbId != null) 'tvdbId': title.tvdbId,
    });
    if (result.i('id') == null) {
      throw const SeerrError('Request not confirmed. Refresh the status.');
    }
  }
}

class SeerrTitle {
  SeerrTitle(this.id, this.series, this._data);
  final int id;
  final bool series;
  final Map<String, dynamic> _data;
  String get type => series ? 'tv' : 'movie';
  String get name => _data.s(series ? 'name' : 'title') ?? '';
  bool get listed => _data.b('onUserWatchlist');
  int? get tvdbId => asMap(_data['externalIds']).i('tvdbId');
  Map<String, dynamic> get _info => asMap(_data['mediaInfo']);
  int get status => _info.i('status') ?? 1;

  String get _unavailableLabel {
    for (final request in _info.maps('requests')) {
      if (request.b('is4k')) continue;
      return switch (request.i('status')) {
        1 => tr('Pending approval'),
        2 => tr('Processing'),
        3 => tr('Request declined'),
        4 => tr('Request failed'),
        _ => tr('Not available'),
      };
    }
    return tr('Not available');
  }

  List<int> get availableChoices {
    final reserved = <int?>{
      for (final season in _info.maps('seasons'))
        if (const {2, 3, 5, 6}.contains(season.i('status')))
          season.i('seasonNumber'),
      for (final request in _info.maps('requests'))
        if (!request.b('is4k') && const {1, 2}.contains(request.i('status')))
          for (final season in request.maps('seasons'))
            season.i('seasonNumber'),
    };
    return [
      for (final season in _data.maps('seasons'))
        if ((season.i('seasonNumber') ?? 0) > 0 &&
            (season.i('episodeCount') ?? 1) > 0 &&
            !reserved.contains(season.i('seasonNumber')))
          season.i('seasonNumber')!,
    ];
  }

  bool get canRequest =>
      status != 5 &&
      status != 6 &&
      (series ? availableChoices.isNotEmpty : status != 2 && status != 3);

  String get label => switch (status) {
    2 => tr('Pending approval'),
    3 => tr('Processing'),
    4 => tr('Partially available'),
    5 => tr('Available'),
    6 => tr('Blocked'),
    _ => _unavailableLabel,
  };
}
