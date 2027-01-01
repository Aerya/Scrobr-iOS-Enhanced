import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../l10n/strings.dart';
import 'timing.dart';

dynamic _decodeJsonBytes(Uint8List bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  if (text.isEmpty) return null;
  try {
    return jsonDecode(text);
  } catch (_) {
    return text;
  }
}

int _defaultPort(String scheme) => scheme == 'https' ? 443 : 80;

bool _sameOrigin(Uri a, Uri b) {
  final schemeA = a.scheme.toLowerCase();
  final schemeB = b.scheme.toLowerCase();
  final portA = a.hasPort ? a.port : _defaultPort(schemeA);
  final portB = b.hasPort ? b.port : _defaultPort(schemeB);
  return schemeA == schemeB &&
      a.host.toLowerCase() == b.host.toLowerCase() &&
      portA == portB;
}

/// Maximum redirects followed for one GET request.
const maxApiRedirects = 5;

const _credentialHeaders = {'authorization', 'x-api-key'};

/// What a redirect from [current] to [target] means for the session
/// credentials. Same scheme, host and effective port keeps them; a same-host,
/// same-port http -> https upgrade carries them over TLS; a same-host https
/// -> http downgrade is refused; anything else (another host or port) is
/// followed without Authorization and X-Api-Key.
String classifyRedirect(Uri current, Uri target) {
  final from = current.scheme.toLowerCase();
  final to = target.scheme.toLowerCase();
  final sameHost = current.host.toLowerCase() == target.host.toLowerCase();
  final fromPort = current.hasPort ? current.port : _defaultPort(from);
  final toPort = target.hasPort ? target.port : _defaultPort(to);
  if (from == 'https' && to == 'http') return redirectRefuse;
  if (from == to && sameHost && fromPort == toPort) return redirectKeep;
  // The common plain-http deploy redirects to its https twin on port 443.
  if (from == 'http' &&
      to == 'https' &&
      sameHost &&
      fromPort == 80 &&
      toPort == 443) {
    return redirectUpgrade;
  }
  return redirectStrip;
}

const redirectKeep = 'keep';
const redirectUpgrade = 'upgrade-https';
const redirectStrip = 'strip-credentials';
const redirectRefuse = 'refuse-downgrade';

class ApiException implements Exception {
  ApiException(this.status, this.message, [this.path = '']);

  final int status;
  final String message;
  final String path;

  /// A refused redirect or an exhausted redirect budget is a policy outcome,
  /// not a transient transport failure, so it is never retried.
  bool retryable = true;

  bool get isUnauthorized => status == 401;

  @override
  String toString() => 'HTTP $status: $message';
}

/// Paths whose requests may legitimately take a long time to start answering
/// (a database backup, a restore, a ZIP export, an image or file upload).
/// They get [transferTimeout] instead of the normal 20 s first-byte limit and
/// are never retried automatically: a second backup or a repeated restore
/// would be a second server-side action, not a harmless retry.
bool isLongTransferPath(String path) {
  // Callers pass either the API path ('/admin/backup') or the full request
  // path, which is prefixed by the client's base URL ('/api/proxy/admin/...').
  final clean = path.toLowerCase();
  return clean.endsWith('/export/data') ||
      clean.endsWith('/export/import') ||
      clean.endsWith('/admin/backup') ||
      clean.endsWith('/admin/restore') ||
      clean.endsWith('/import/upload') ||
      clean.endsWith('/avatar/upload');
}

class ApiClient {
  ApiClient({
    required String baseUrl,
    this.token,
    this.apiKey,
    http.Client? client,
    this.timeout = apiTimeout,
    this.transferTimeout = transferApiTimeout,
    this.idleTimeout = apiIdleTimeout,
  }) : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
       _http = client ?? http.Client();

  /// The web app's `/api/proxy` middleware only skips its cookie gate when an
  /// `X-Api-Key` header is present; the backend still enforces the real JWT or
  /// API key. Sending a non-secret marker lets native JWT requests reach it.
  static const proxyGateKey = 'scrob-native-client';

  final String baseUrl;
  final String? token;
  final String? apiKey;

  /// Limit for waiting on response headers of a normal request (and on each
  /// redirect hop). Long transfers use [transferTimeout].
  final Duration timeout;

  /// First-byte limit for export, backup, restore and upload requests.
  final Duration transferTimeout;

  /// Pause before an automatic retry. Unit and widget tests may shrink it so
  /// their fake clocks do not have to wait 450 ms.
  static Duration retryDelay = getRetryDelay;

  /// Longest silence tolerated while a response body is being read, between
  /// two chunks. It is an idle limit, not a limit on the whole transfer: a
  /// server that sends headers and then stalls fails, while a slow download
  /// that keeps producing bytes does not.
  final Duration idleTimeout;
  final http.Client _http;

  Future<http.StreamedResponse> _sendRequest(
    http.BaseRequest request, {
    required Duration limit,
  }) => _http
      .send(request)
      .timeout(
        limit,
        onTimeout: () =>
            throw ApiException(0, tr("Request timed out"), request.url.path),
      );

  /// Completes a request and gives every transport failure the same
  /// [ApiException] shape, so `getBytes`/multipart callers see the same errors
  /// as JSON verbs instead of raw SocketException/TimeoutException.
  ///
  /// Redirects are never left to the transport: Dart strips Authorization on
  /// cross-origin redirects but not X-Api-Key, so the API key would follow a
  /// 302 to another host. GET requests follow up to [maxApiRedirects]
  /// redirects here. Credentials are sent only while every hop stays on the
  /// original origin, or is the same host upgraded from http to https at the
  /// same port; any other target is followed with no Authorization and no
  /// X-Api-Key, and https -> http is refused. Other methods keep the old
  /// behaviour: a 3xx is returned and surfaces as an error.
  ///
  /// [firstByte] overrides the wait for response headers on one request; the
  /// body idle limit always stays [idleTimeout].
  Future<http.Response> _response(
    http.BaseRequest request, {
    Duration? firstByte,
  }) async {
    final limit = firstByte ?? timeout;
    final origin = request.url;
    // The origin later same-origin hops are compared against. A same-host
    // http -> https upgrade makes the upgraded origin the trusted one, so
    // later https redirects on that host keep their credentials.
    var trustedOrigin = origin;
    final method = request.method;
    final canFollow = method == 'GET' || method == 'HEAD';
    // Whether the next hop may carry this client's credentials. It stays true
    // while every hop is the original origin or a same-host upgrade of it to
    // https; once a hop has gone anywhere else it is false for the rest of
    // the chain.
    var credentialed = true;
    var current = request;
    for (var hops = 0; ; hops++) {
      final streamed = await _transport(current, limit);
      if (!canFollow || !_isRedirect(streamed.statusCode)) {
        return _completeResponse(streamed, origin.path);
      }
      final location = streamed.headers['location'];
      Uri? target;
      if (location != null && location.isNotEmpty) {
        try {
          target = current.url.resolve(location);
        } on FormatException {
          target = null;
        }
      }
      if (target == null) {
        return _completeResponse(streamed, origin.path);
      }
      await _drainRedirect(streamed, origin.path);
      if (hops >= maxApiRedirects) {
        throw ApiException(streamed.statusCode, tr("Too many redirects"), '')
          ..retryable = false;
      }
      final decision = classifyRedirect(current.url, target);
      if (decision == redirectRefuse) {
        throw ApiException(
          0,
          tr("Refused an insecure redirect to {0}", [target.host]),
          '',
        )..retryable = false;
      }
      if (decision == redirectKeep) {
        credentialed = credentialed && _sameOrigin(trustedOrigin, target);
      } else if (decision == redirectUpgrade) {
        // The TLS upgrade becomes the trusted origin for later hops.
        trustedOrigin = target;
      } else if (decision == redirectStrip) {
        credentialed = false;
      }
      final next = http.Request(method, target)
        ..followRedirects = false
        ..headers.addAll(current.headers);
      next.headers.removeWhere(
        (name, _) => _credentialHeaders.contains(name.toLowerCase()),
      );
      if (credentialed) next.headers.addAll(_headers);
      current = next;
    }
  }

  /// Builds the final response inside the transport error boundary, so a
  /// connection dropped while the body is read surfaces as an ApiException
  /// with status 0 and GET's retry policy still applies.
  /// A body that stalls after its headers fails the same way.
  Future<http.Response> _completeResponse(
    http.StreamedResponse streamed,
    String path,
  ) async {
    try {
      return http.Response.bytes(
        await _readBody(streamed.stream, path),
        streamed.statusCode,
        request: streamed.request,
        headers: streamed.headers,
        isRedirect: streamed.isRedirect,
        persistentConnection: streamed.persistentConnection,
        reasonPhrase: streamed.reasonPhrase,
      );
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException(0, tr("Network error: {0}", [error]), path);
    }
  }

  /// Collects a response body, failing with the usual timeout error when the
  /// server stops sending for [idleTimeout]. Every chunk restarts the wait, so
  /// only a stalled body times out, never a large one that is progressing.
  Future<Uint8List> _readBody(Stream<List<int>> stream, String path) async {
    try {
      // The idle timer restarts on every chunk: it fails only when no chunk
      // arrives for the idle limit, never because a large body takes a while.
      return await http.ByteStream(_idleTimeout(stream)).toBytes();
    } on TimeoutException catch (_) {
      throw ApiException(0, tr("Request timed out"), path);
    }
  }

  /// Fails a body with a [TimeoutException] when no chunk arrives for
  /// [idleTimeout]. Unlike [Stream.timeout] this keeps delivering chunks
  /// immediately (no per-chunk timer has to run before an event passes), and
  /// cancels the source on a stall.
  Stream<List<int>> _idleTimeout(Stream<List<int>> source) {
    late StreamController<List<int>> out;
    StreamSubscription<List<int>>? sub;
    Timer? timer;
    void arm() {
      timer?.cancel();
      timer = Timer(idleTimeout, () {
        sub?.cancel();
        if (!out.isClosed) {
          out.addError(TimeoutException('Response body idle'));
          out.close();
        }
      });
    }

    out = StreamController<List<int>>(
      onListen: () {
        sub = source.listen(
          (chunk) {
            arm();
            out.add(chunk);
          },
          onError: out.addError,
          onDone: () {
            timer?.cancel();
            out.close();
          },
        );
        arm();
      },
      onCancel: () {
        timer?.cancel();
        sub?.cancel();
      },
    );
    return out.stream;
  }

  Future<void> _drainRedirect(
    http.StreamedResponse streamed,
    String path,
  ) async {
    try {
      await _readBody(streamed.stream, path);
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException(0, tr("Network error: {0}", [error]), path);
    }
  }

  bool _isRedirect(int status) =>
      status == 301 ||
      status == 302 ||
      status == 303 ||
      status == 307 ||
      status == 308;

  Future<http.StreamedResponse> _transport(
    http.BaseRequest request,
    Duration limit,
  ) async {
    try {
      return await _sendRequest(request, limit: limit);
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException(
        0,
        tr("Network error: {0}", [error]),
        request.url.path,
      );
    }
  }

  /// Decodes bytes explicitly as UTF-8; a proxy that omits the charset header
  /// must not turn non-ASCII titles into mojibake.
  dynamic _decode(http.Response response) =>
      _decodeJsonBytes(response.bodyBytes);

  /// Large calendar/history payloads are decoded off the UI isolate. Below the
  /// threshold the isolate hand-off costs more than the parse.
  Future<dynamic> _decodeResponse(http.Response response) async {
    if (response.bodyBytes.length < 200 * 1024) return _decode(response);
    return compute(_decodeJsonBytes, response.bodyBytes);
  }

  ApiException _errorFor(http.Response response, String path) {
    var detail = _decode(response);
    if (detail is Map && detail['detail'] != null) {
      detail = detail['detail'];
    }
    if (detail is List) {
      detail = detail
          .map(
            (entry) =>
                entry is Map ? (entry['msg'] ?? entry.toString()) : '$entry',
          )
          .join('\n');
    }
    return ApiException(
      response.statusCode,
      detail == null || '$detail'.isEmpty
          ? (response.reasonPhrase ?? tr("Request failed"))
          : '$detail',
      path,
    );
  }

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    if (token != null && token!.isNotEmpty) 'Authorization': 'Bearer $token',
    'X-Api-Key': (apiKey != null && apiKey!.isNotEmpty)
        ? apiKey!
        : proxyGateKey,
  };

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final clean = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$baseUrl$clean');
    if (query == null || query.isEmpty) return uri;
    final qp = <String, dynamic>{};
    query.forEach((key, value) {
      if (value == null) return;
      if (value is Iterable) {
        final values = value
            .where((e) => e != null && '$e'.isNotEmpty)
            .map((e) => '$e')
            .toList();
        if (values.isNotEmpty) qp[key] = values;
      } else if ('$value'.isNotEmpty) {
        qp[key] = value.toString();
      }
    });
    return uri.replace(queryParameters: qp.isEmpty ? null : qp);
  }

  Future<dynamic> get(String path, [Map<String, dynamic>? query]) =>
      _send('GET', _uri(path, query));

  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) => _send('POST', _uri(path, query), body: body);

  Future<dynamic> postForm(String path, Map<String, Object?> form) =>
      _send('POST', _uri(path), body: form, form: true);

  Future<dynamic> patch(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) => _send('PATCH', _uri(path, query), body: body);

  Future<dynamic> put(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) => _send('PUT', _uri(path, query), body: body);

  Future<dynamic> delete(String path, [Map<String, dynamic>? query]) =>
      _send('DELETE', _uri(path, query));

  Future<Uint8List> getBytes(String path, [Map<String, dynamic>? query]) async {
    final uri = _uri(path, query);
    // Export and backup downloads can legitimately take minutes to start;
    // they get the long first-byte limit and are never retried, because a
    // retried backup starts a second server-side backup job.
    final long = isLongTransferPath(uri.path);
    final firstByte = long ? transferTimeout : null;
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers.addAll(_headers);
    http.Response response;
    try {
      response = await _response(request, firstByte: firstByte);
    } on ApiException catch (error) {
      if (long || !_isRetryable(error)) rethrow;
      await Future<void>.delayed(retryDelay);
      response = await _response(request, firstByte: firstByte);
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }
    throw _errorFor(response, uri.path);
  }

  Future<dynamic> postMultipart(
    String path, {
    required String field,
    required Uint8List bytes,
    required String filename,
    Map<String, String> fields = const {},
    String? mimeType,
  }) async {
    final request = http.MultipartRequest('POST', _uri(path))
      ..followRedirects = false
      ..headers.addAll(_headers)
      ..fields.addAll(fields)
      ..files.add(
        http.MultipartFile.fromBytes(
          field,
          bytes,
          filename: filename,
          contentType: mimeType == null ? null : MediaType.parse(mimeType),
        ),
      );

    // Uploads (imports, avatars, restores) take the long first-byte limit;
    // the multipart POST is never retried.
    final response = await _response(
      request,
      firstByte: isLongTransferPath(request.url.path) ? transferTimeout : null,
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return await _decodeResponse(response);
    }
    throw _errorFor(response, request.url.path);
  }

  bool _isRetryable(ApiException error) =>
      error.retryable &&
      (error.status == 0 ||
          error.status == 502 ||
          error.status == 503 ||
          error.status == 504);

  Future<dynamic> _send(
    String method,
    Uri uri, {
    Object? body,
    bool form = false,
  }) async {
    try {
      return await _sendAttempt(method, uri, body: body, form: form);
    } on ApiException catch (error) {
      if (method != 'GET' ||
          isLongTransferPath(uri.path) ||
          !_isRetryable(error)) {
        rethrow;
      }
      await Future<void>.delayed(retryDelay);
      return _sendAttempt(method, uri, body: body, form: form);
    }
  }

  Future<dynamic> _sendAttempt(
    String method,
    Uri uri, {
    Object? body,
    bool form = false,
  }) async {
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers.addAll(_headers);
    if (body != null) {
      if (form) {
        request.headers['Content-Type'] = 'application/x-www-form-urlencoded';
        request.body = (body as Map).entries
            .map(
              (e) =>
                  '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent('${e.value}')}',
            )
            .join('&');
      } else {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
    }

    // Long transfers are addressed by REST path; they send a long first-byte
    // limit and are never retried automatically below.
    final response = await _response(
      request,
      firstByte: isLongTransferPath(uri.path) ? transferTimeout : null,
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return await _decodeResponse(response);
    }
    throw _errorFor(response, uri.path);
  }
}
