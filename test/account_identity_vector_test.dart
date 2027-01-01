import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/accounts.dart';
import 'package:scrobr/core/app_state.dart';

/// The same inputs and results as `WatchMarkPlanTest.accountKeyMatchesTheDartAccountIdentity`
/// in the Android JVM tests: both sides must build one account key.
void main() {
  const server = 'https://scrob.example';
  const token = 'secret-token-value';

  test('accountIdentity uses the user id only for a token session', () {
    expect(
      accountIdentity(server: server, userId: 42, token: token),
      '$server|42',
    );
    // An API-key session never answers /auth/me, so it is always the digest.
    expect(
      accountIdentity(server: server, userId: 42, apiKey: token),
      '$server|key-e578add6b8420b29',
    );
    expect(
      accountIdentity(server: server, userId: 42, token: token, apiKey: 'k'),
      '$server|42',
    );
    expect(
      accountIdentity(server: server, token: token),
      '$server|key-e578add6b8420b29',
    );
    expect(
      accountIdentity(server: server, apiKey: token),
      '$server|key-e578add6b8420b29',
    );
    expect(
      accountIdentity(server: server, token: 'other'),
      '$server|key-d9298a10d1b07358',
    );
  });

  test('accountIdentity uses the normalised server address', () {
    expect(
      accountIdentity(server: AppState.normalizeOrigin('SCROB.example/')),
      '$server|',
    );
    expect(
      accountIdentity(
        server: AppState.normalizeOrigin('https://scrob.example:8443/'),
        apiKey: token,
      ),
      'https://scrob.example:8443|key-e578add6b8420b29',
    );
  });
}
