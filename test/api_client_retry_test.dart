import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scrobr/core/api.dart';

/// A mock transport that can answer the same request more than once; the
/// plain MockClient finalizes a request on its first send.
MockClient _streaming(Future<http.Response> Function(http.BaseRequest) reply) {
  return MockClient.streaming((request, bodyStream) async {
    await bodyStream.drain<void>();
    final response = await reply(request);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  });
}

void main() {
  test('GET retries once on a transient 503', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://example.test/api/proxy',
      client: _streaming((request) async {
        calls++;
        if (calls == 1) {
          return http.Response.bytes(utf8.encode('busy'), 503);
        }
        return http.Response(jsonEncode({'ok': true}), 200);
      }),
    );

    final result = await client.get('/media');
    expect(result, {'ok': true});
    expect(calls, 2);
  });

  test('GET does not retry a 401', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://example.test/api/proxy',
      client: _streaming((request) async {
        calls++;
        return http.Response('unauthorized', 401);
      }),
    );

    await expectLater(client.get('/auth/me'), throwsA(isA<ApiException>()));
    expect(calls, 1);
  });

  test('a timed-out backup download is not retried', () async {
    // A retried backup download would start a second backup server-side.
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://example.test/api/proxy',
      transferTimeout: const Duration(milliseconds: 30),
      client: _streaming((request) async {
        calls++;
        await Future<void>.delayed(const Duration(seconds: 5));
        return http.Response.bytes([], 200);
      }),
    );

    await expectLater(
      client.getBytes('/admin/backup'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.status, 'status', 0)
            .having((e) => e.message, 'message', contains('timed out')),
      ),
    );
    expect(calls, 1);
  });

  test('a timed-out data export is not retried', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://example.test/api/proxy',
      timeout: const Duration(milliseconds: 30),
      transferTimeout: const Duration(milliseconds: 30),
      client: _streaming((request) async {
        calls++;
        return http.Response.bytes(utf8.encode('busy'), 503);
      }),
    );

    await expectLater(
      client.getBytes('/export/data'),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
    );
    expect(calls, 1);
  });

  test('normal GETs keep retrying while long transfers never do', () async {
    var normal = 0;
    var backup = 0;
    final client = ApiClient(
      baseUrl: 'https://example.test/api/proxy',
      client: _streaming((request) async {
        if (request.url.path.endsWith('/admin/backup')) {
          backup++;
          return http.Response.bytes(utf8.encode('busy'), 503);
        }
        normal++;
        return http.Response.bytes(utf8.encode('busy'), 503);
      }),
    );

    await expectLater(client.get('/media'), throwsA(isA<ApiException>()));
    expect(normal, 2);

    await expectLater(
      client.getBytes('/admin/backup'),
      throwsA(isA<ApiException>()),
    );
    expect(backup, 1);
  });

  test('long transfers wait for the transfer timeout, not 20 s', () async {
    // A backup that waits well past the normal header limit still gets
    // through when the transfer limit allows it.
    final client = ApiClient(
      baseUrl: 'https://example.test/api/proxy',
      timeout: const Duration(milliseconds: 40),
      transferTimeout: const Duration(milliseconds: 300),
      client: _streaming((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        return http.Response.bytes([80, 75, 3, 4], 200);
      }),
    );

    final bytes = await client.getBytes('/admin/backup');
    expect(bytes, [80, 75, 3, 4]);
  });

  test('an upload gets the long first-byte limit too', () async {
    final client = ApiClient(
      baseUrl: 'https://example.test/api/proxy',
      timeout: const Duration(milliseconds: 40),
      transferTimeout: const Duration(milliseconds: 300),
      client: _streaming((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        return http.Response('{"status":"restored"}', 200);
      }),
    );

    final result = await client.postMultipart(
      '/admin/restore',
      field: 'file',
      bytes: Uint8List.fromList([1, 2, 3]),
      filename: 'scrob-backup.bak',
    );
    expect(result, {'status': 'restored'});
  });

  test('a normal request still fails at the normal limit', () async {
    final client = ApiClient(
      baseUrl: 'https://example.test/api/proxy',
      timeout: const Duration(milliseconds: 40),
      transferTimeout: const Duration(seconds: 10),
      client: _streaming((request) async {
        await Future<void>.delayed(const Duration(seconds: 5));
        return http.Response.bytes([], 200);
      }),
    );

    await expectLater(
      client.post('/media/sync'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.status, 'status', 0)
            .having((e) => e.message, 'message', contains('timed out')),
      ),
    );
  });
}
