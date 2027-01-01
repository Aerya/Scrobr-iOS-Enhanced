import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scrobr/core/api.dart';

const _apiKey = 'scrob-key-1234567890-secret';
const _token = 'jwt-secret-token';

http.StreamedResponse _redirect(String location, {int status = 302}) {
  return http.StreamedResponse(
    Stream.value(utf8.encode('')),
    status,
    headers: {'location': location},
  );
}

http.StreamedResponse _ok(Object body) {
  return http.StreamedResponse(
    Stream.value(utf8.encode(jsonEncode(body))),
    200,
  );
}

/// Records every request the transport sees. The fake client never follows
/// redirects itself: the ApiClient has to.
class _Recorder {
  final requests = <http.BaseRequest>[];

  MockClient client(http.StreamedResponse Function(http.BaseRequest) respond) {
    return MockClient.streaming((request, bodyStream) async {
      await bodyStream.drain<void>();
      requests.add(request);
      return respond(request);
    });
  }
}

void main() {
  test('same-origin redirect keeps credentials', () async {
    final recorder = _Recorder();
    final client = ApiClient(
      baseUrl: 'https://scrob.example/api/proxy',
      apiKey: _apiKey,
      client: recorder.client((request) {
        if (request.url.path == '/api/proxy/a') {
          return _redirect('/api/proxy/b');
        }
        return _ok({'ok': true});
      }),
    );

    expect(await client.get('/a'), {'ok': true});
    expect(recorder.requests, hasLength(2));
    final second = recorder.requests[1];
    expect(second.url.toString(), 'https://scrob.example/api/proxy/b');
    expect(second.followRedirects, isFalse);
    expect(second.headers['X-Api-Key'], _apiKey);
  });

  test(
    'cross-origin redirect is followed without Authorization or X-Api-Key',
    () async {
      final recorder = _Recorder();
      final client = ApiClient(
        baseUrl: 'https://scrob.example/api/proxy',
        token: _token,
        apiKey: _apiKey,
        client: recorder.client((request) {
          if (request.url.host == 'scrob.example') {
            return _redirect('https://cdn.example/asset.jpg');
          }
          return _ok({'ok': true});
        }),
      );

      expect(await client.get('/a'), {'ok': true});
      expect(recorder.requests, hasLength(2));
      final first = recorder.requests[0];
      final second = recorder.requests[1];
      expect(first.headers['X-Api-Key'], _apiKey);
      expect(first.headers['Authorization'], 'Bearer $_token');
      expect(second.url.host, 'cdn.example');
      expect(second.headers.containsKey('X-Api-Key'), isFalse);
      expect(second.headers.containsKey('Authorization'), isFalse);
      expect(second.followRedirects, isFalse);
    },
  );

  test(
    'a redirect chain that leaves the origin does not get credentials back',
    () async {
      final recorder = _Recorder();
      final client = ApiClient(
        baseUrl: 'https://scrob.example/api/proxy',
        token: _token,
        apiKey: _apiKey,
        client: recorder.client((request) {
          if (request.url.host == 'cdn.example') {
            return _redirect('https://scrob.example/back');
          }
          if (request.url.path == '/api/proxy/a') {
            return _redirect('https://cdn.example/one');
          }
          return _ok({'ok': true});
        }),
      );

      expect(await client.get('/a'), {'ok': true});
      expect(recorder.requests, hasLength(3));
      expect(recorder.requests[1].headers.containsKey('X-Api-Key'), isFalse);
      expect(recorder.requests[2].headers.containsKey('X-Api-Key'), isFalse);
      expect(
        recorder.requests[2].headers.containsKey('Authorization'),
        isFalse,
      );
    },
  );

  test('same-host http to https upgrade keeps credentials', () async {
    final recorder = _Recorder();
    final client = ApiClient(
      baseUrl: 'http://scrob.local/api/proxy',
      apiKey: _apiKey,
      client: recorder.client((request) {
        if (request.url.scheme == 'http') {
          return _redirect('https://scrob.local/api/proxy/b');
        }
        return _ok({'ok': true});
      }),
    );

    expect(await client.get('/a'), {'ok': true});
    expect(recorder.requests, hasLength(2));
    expect(recorder.requests[1].url.scheme, 'https');
    expect(recorder.requests[1].headers['X-Api-Key'], _apiKey);
  });

  test('http to https on a custom port drops credentials', () async {
    final recorder = _Recorder();
    final client = ApiClient(
      baseUrl: 'http://scrob.local:8000/api/proxy',
      apiKey: _apiKey,
      client: recorder.client((request) {
        if (request.url.scheme == 'http') {
          return _redirect('https://scrob.local:8000/api/proxy/b');
        }
        return _ok({'ok': true});
      }),
    );

    expect(await client.get('/a'), {'ok': true});
    expect(recorder.requests, hasLength(2));
    expect(recorder.requests[1].headers.containsKey('X-Api-Key'), isFalse);
  });

  test('https to http redirect is refused with an ApiException', () async {
    final recorder = _Recorder();
    final client = ApiClient(
      baseUrl: 'https://scrob.example/api/proxy',
      apiKey: _apiKey,
      client: recorder.client(
        (request) => _redirect('http://scrob.example/api/proxy/b'),
      ),
    );

    await expectLater(client.get('/a'), throwsA(isA<ApiException>()));
    // Never contacted the insecure target.
    expect(recorder.requests, hasLength(1));
  });

  test('more than five redirects gives up', () async {
    final recorder = _Recorder();
    final client = ApiClient(
      baseUrl: 'https://scrob.example/api/proxy',
      apiKey: _apiKey,
      client: recorder.client((request) {
        final n = int.parse(request.url.queryParameters['n'] ?? '0');
        return _redirect('/api/proxy/a?n=${n + 1}');
      }),
    );

    await expectLater(client.get('/a'), throwsA(isA<ApiException>()));
    // Initial request plus five followed hops.
    expect(recorder.requests, hasLength(6));
  });

  test(
    'non-GET redirects keep erroring without following or leaking',
    () async {
      final recorder = _Recorder();
      final client = ApiClient(
        baseUrl: 'https://scrob.example/api/proxy',
        apiKey: _apiKey,
        client: recorder.client(
          (request) => _redirect('https://cdn.example/x'),
        ),
      );

      await expectLater(
        client.post('/history', {'ok': true}),
        throwsA(isA<ApiException>()),
      );
      expect(recorder.requests, hasLength(1));
      expect(recorder.requests.single.followRedirects, isFalse);
    },
  );

  test('binary downloads follow the same redirect policy', () async {
    final recorder = _Recorder();
    final client = ApiClient(
      baseUrl: 'https://scrob.example/api/proxy',
      apiKey: _apiKey,
      client: recorder.client((request) {
        if (request.url.host == 'scrob.example') {
          return _redirect('https://cdn.example/export.bin');
        }
        return http.StreamedResponse(Stream.value(<int>[1, 2, 3]), 200);
      }),
    );

    expect(await client.getBytes('/export/data'), [1, 2, 3]);
    expect(recorder.requests, hasLength(2));
    expect(recorder.requests[1].headers.containsKey('X-Api-Key'), isFalse);
  });

  test('classifyRedirect names each hop', () {
    expect(
      classifyRedirect(
        Uri.parse('https://a.test/x'),
        Uri.parse('https://a.test/y'),
      ),
      redirectKeep,
    );
    expect(
      classifyRedirect(
        Uri.parse('http://a.test/x'),
        Uri.parse('https://a.test/y'),
      ),
      redirectUpgrade,
    );
    expect(
      classifyRedirect(
        Uri.parse('https://a.test/x'),
        Uri.parse('http://a.test/y'),
      ),
      redirectRefuse,
    );
    expect(
      classifyRedirect(
        Uri.parse('https://a.test/x'),
        Uri.parse('https://b.test/y'),
      ),
      redirectStrip,
    );
    expect(
      classifyRedirect(
        Uri.parse('https://a.test/x'),
        Uri.parse('https://a.test:8443/y'),
      ),
      redirectStrip,
    );
  });

  test('an https redirect after the upgrade keeps credentials', () async {
    final recorder = _Recorder();
    final client = ApiClient(
      baseUrl: 'http://scrob.example/api/proxy',
      token: _token,
      apiKey: _apiKey,
      client: recorder.client((request) {
        if (request.url.scheme == 'http') {
          return _redirect('https://scrob.example/api/proxy/a');
        }
        if (request.url.path == '/api/proxy/a') {
          return _redirect('https://scrob.example/api/proxy/b');
        }
        return _ok({'ok': true});
      }),
    );

    expect(await client.get('/start'), {'ok': true});
    expect(recorder.requests, hasLength(3));
    for (final request in recorder.requests) {
      expect(request.headers['X-Api-Key'], _apiKey);
      expect(request.headers['Authorization'], 'Bearer $_token');
    }
  });

  test('a body stream error becomes ApiException 0 and GET retries', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://scrob.example/api/proxy',
      apiKey: _apiKey,
      client: MockClient.streaming((request, bodyStream) async {
        await bodyStream.drain<void>();
        calls++;
        return http.StreamedResponse(
          Stream<List<int>>.error(http.ClientException('connection closed')),
          200,
        );
      }),
    );

    await expectLater(
      client.get('/lists'),
      throwsA(isA<ApiException>().having((error) => error.status, 'status', 0)),
    );
    expect(calls, 2);
  });

  test('policy redirect errors carry an empty path', () async {
    final refused = ApiClient(
      baseUrl: 'https://scrob.example/api/proxy',
      apiKey: _apiKey,
      client: MockClient.streaming((request, bodyStream) async {
        await bodyStream.drain<void>();
        return _redirect('http://scrob.example/api/proxy/b');
      }),
    );
    await expectLater(
      refused.get('/a'),
      throwsA(
        isA<ApiException>()
            .having((error) => error.status, 'status', 0)
            .having((error) => error.path, 'path', isEmpty),
      ),
    );

    final tooMany = ApiClient(
      baseUrl: 'https://scrob.example/api/proxy',
      apiKey: _apiKey,
      client: MockClient.streaming((request, bodyStream) async {
        await bodyStream.drain<void>();
        final n = int.parse(request.url.queryParameters['n'] ?? '0');
        return _redirect('/api/proxy/a?n=${n + 1}', status: 301);
      }),
    );
    await expectLater(
      tooMany.get('/a'),
      throwsA(
        isA<ApiException>()
            .having((error) => error.status, 'status', 301)
            .having((error) => error.path, 'path', isEmpty),
      ),
    );
  });

  test('a body that stops sending after its headers times out', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://scrob.example/api/proxy',
      apiKey: _apiKey,
      idleTimeout: const Duration(milliseconds: 30),
      client: MockClient.streaming((request, bodyStream) async {
        await bodyStream.drain<void>();
        calls++;
        // Headers are in; the server sends three bytes and then stalls.
        final silent = StreamController<List<int>>();
        silent.add([123]);
        silent.add([34]);
        silent.add([58]);
        return http.StreamedResponse(
          Stream<List<int>>.multi((controller) {
            controller.addStream(silent.stream);
          }),
          200,
        );
      }),
    );

    // A POST never retries, so the error observed here is the body timeout.
    Object? error;
    try {
      await client.post('/events');
    } catch (e) {
      error = e;
    }
    expect(
      error,
      isA<ApiException>()
          .having((e) => e.status, 'status', 0)
          .having((e) => e.message, 'message', contains('timed out')),
    );
    expect(calls, 1);
  });

  test('a body that stalls between redirects times out too', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://scrob.example/api/proxy',
      apiKey: _apiKey,
      idleTimeout: const Duration(milliseconds: 30),
      client: MockClient.streaming((request, bodyStream) async {
        await bodyStream.drain<void>();
        calls++;
        final silent = StreamController<List<int>>();
        silent.add([60]);
        return http.StreamedResponse(
          Stream<List<int>>.multi((controller) {
            controller.addStream(silent.stream);
          }),
          302,
          headers: {'location': '/api/proxy/b'},
        );
      }),
    );

    // The drain of a stalled redirect body must end at the idle limit.
    Object? error;
    try {
      await client.get('/a');
    } catch (e) {
      error = e;
    }
    expect(
      error,
      isA<ApiException>()
          .having((e) => e.status, 'status', 0)
          .having((e) => e.message, 'message', contains('timed out')),
    );
    // GET tried twice (the timeout is retryable), and neither attempt moved
    // past the stalled redirect body.
    expect(calls, 2);
  });

  test('a large body that keeps arriving is not cut off', () async {
    final client = ApiClient(
      baseUrl: 'https://scrob.example/api/proxy',
      apiKey: _apiKey,
      idleTimeout: const Duration(milliseconds: 40),
      client: MockClient.streaming((request, bodyStream) async {
        await bodyStream.drain<void>();
        // One chunk every 10 ms: no gap comes near the 40 ms idle limit, even
        // though the transfer as a whole lasts longer than that limit.
        Stream<List<int>> spaced() async* {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          yield utf8.encode('[{"chunk":1}');
          for (var i = 2; i <= 5; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            yield utf8.encode(',{"chunk":$i}');
          }
          yield utf8.encode(']');
        }

        return http.StreamedResponse(spaced(), 200);
      }),
    );

    // Five chunks 10 ms apart: the whole transfer outlives the idle limit
    // three times over, yet no single gap is idle.
    final response = await client.post('/events') as List<dynamic>;
    expect(response, hasLength(5));
    expect(response.last, {'chunk': 5});
  });
}
