import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/accounts.dart';

void main() {
  test('saved accounts round-trip without persisting secrets', () {
    final accounts = [
      const SavedAccount(
        server: 'https://one.test',
        name: 'One',
        userId: 1,
        token: 'token-1',
        avatarUrl: '/profile/avatar/1',
      ),
      const SavedAccount(
        server: 'https://two.test',
        name: 'Two',
        apiKey: 'api-key-2',
      ),
    ];

    final encoded = SavedAccount.encode(accounts);
    expect(encoded.contains('token-1'), isFalse);
    expect(encoded.contains('api-key-2'), isFalse);
    expect(jsonDecode(encoded).toString().contains('api_key'), isFalse);

    final decoded = SavedAccount.decode(encoded);
    expect(decoded, hasLength(2));
    expect(decoded[0].server, 'https://one.test');
    expect(decoded[0].userId, 1);
    expect(decoded[0].token, isNull);
    expect(decoded[1].apiKey, isNull);
  });

  test('legacy account JSON still decodes for one-time migration', () {
    final legacy = jsonEncode([
      {
        'server': 'https://one.test',
        'name': 'Legacy',
        'user_id': 3,
        'token': 'old-token',
        'api_key': 'old-key',
      },
    ]);
    final decoded = SavedAccount.decode(legacy);
    expect(decoded.single.token, 'old-token');
    expect(decoded.single.apiKey, 'old-key');
  });

  test('account identity prefers the user id and digests API keys', () {
    const user = SavedAccount(
      server: 'https://one.test',
      name: 'One',
      userId: 7,
      token: 'token',
    );
    const apiKey = SavedAccount(
      server: 'https://one.test',
      name: 'API key',
      apiKey: 'key',
    );

    expect(user.key, 'https://one.test|7');
    // An API-key account is named by a digest of the key, never the raw key.
    expect(
      apiKey.key,
      accountIdentity(server: 'https://one.test', apiKey: 'key'),
    );
    expect(apiKey.key, matches(r'^https://one\.test\|key-[0-9a-f]{16}$'));
    // A stored digest id wins over the name fallback.
    expect(
      const SavedAccount(
        server: 'https://one.test',
        name: 'API key',
        accountId: 'https://one.test|key-0123456789abcdef',
      ).key,
      'https://one.test|key-0123456789abcdef',
    );
    // Rows saved before digests keep their legacy name-based id for migration.
    expect(
      const SavedAccount(server: 'https://one.test', name: 'Legacy').key,
      'https://one.test|Legacy',
    );
  });

  test('malformed account data is ignored', () {
    expect(SavedAccount.decode('not json'), isEmpty);
    expect(SavedAccount.decode('[{"server": "", "name": "Bad"}]'), isEmpty);
  });
}
