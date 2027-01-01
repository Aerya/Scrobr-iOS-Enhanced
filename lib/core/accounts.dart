import 'dart:convert';

import 'package:crypto/crypto.dart';

const accountsKey = 'scrobr_accounts';
const _apiKeyIdPrefix = 'key-';

/// Stable, non-secret identifier for one account on one server.
///
/// A token session with a known user id is identified by that id. Anything
/// else — an API-key session (the server never answers `/auth/me` for a key)
/// or a session whose profile has not loaded yet — is identified by a digest
/// of its credential, so the raw key or token never becomes part of a prefs
/// key, a persisted account row or a cache name. The same rule is used by
/// [SavedAccount.key] and by the running session, so both sides agree. An
/// empty `server|` means there is no identity yet.
String accountIdentity({
  required String server,
  int? userId,
  String? token,
  String? apiKey,
}) {
  if (userId != null && token != null && token.isNotEmpty) {
    return '$server|$userId';
  }
  final secret = (token != null && token.isNotEmpty) ? token : apiKey;
  if (secret == null || secret.isEmpty) return '$server|';
  final digest = sha256.convert(utf8.encode(secret)).toString();
  return '$server|$_apiKeyIdPrefix${digest.substring(0, 16)}';
}

class SavedAccount {
  const SavedAccount({
    required this.server,
    required this.name,
    this.userId,
    this.token,
    this.apiKey,
    this.avatarUrl,
    this.accountId,
  });

  final String server;
  final String name;
  final int? userId;
  final String? token;
  final String? apiKey;
  final String? avatarUrl;

  /// The persisted identity for an account without a user id (the
  /// `server|key-<digest>` form). Secrets are never written to disk, so this
  /// is what lets such an account be found, switched to and removed.
  final String? accountId;

  /// Saved rows never hold a credential, so a row written before account
  /// digests has neither a user id nor an [accountId]: its id is the legacy
  /// `server|name`, which is how its SecureStore entries were addressed.
  String get key {
    final id = accountId;
    if (id != null) return id;
    if (userId != null) return '$server|$userId';
    final hasToken = token != null && token!.isNotEmpty;
    final hasApiKey = apiKey != null && apiKey!.isNotEmpty;
    if (!hasToken && !hasApiKey) return '$server|$name';
    return accountIdentity(
      server: server,
      userId: userId,
      token: token,
      apiKey: apiKey,
    );
  }

  SavedAccount withoutSecrets() => SavedAccount(
    server: server,
    name: name,
    userId: userId,
    avatarUrl: avatarUrl,
    accountId: accountId,
  );

  SavedAccount withAccountId(String? value) => SavedAccount(
    server: server,
    name: name,
    userId: userId,
    token: token,
    apiKey: apiKey,
    avatarUrl: avatarUrl,
    accountId: value,
  );

  /// The persisted list never contains secrets; tokens live in the native
  /// encrypted store and are fetched when an account is activated.
  Map<String, dynamic> toJson() => {
    'server': server,
    'name': name,
    if (userId != null) 'user_id': userId,
    if (avatarUrl != null) 'avatar_url': avatarUrl,
    if (accountId != null) 'account_id': accountId,
  };

  static SavedAccount? fromJson(Object? value) {
    if (value is! Map) return null;
    final server = value['server'];
    final name = value['name'];
    if (server is! String || server.isEmpty || name is! String) return null;
    final storedId = value['account_id'];
    final accountToken = value['token'] is String
        ? value['token'] as String
        : null;
    final accountApiKey = value['api_key'] is String
        ? value['api_key'] as String
        : null;
    final userId = value['user_id'] is int ? value['user_id'] as int : null;
    String? accountId;
    if (storedId is String && storedId.startsWith('$server|key-')) {
      accountId = storedId;
    } else if (storedId is String &&
        storedId.isNotEmpty &&
        userId == null &&
        (accountToken != null || accountApiKey != null)) {
      // Older JSON that carried secrets next to a name-based id: derive the
      // digest identity now so the secret can be dropped.
      accountId = accountIdentity(
        server: server,
        token: accountToken,
        apiKey: accountApiKey,
      );
    }
    return SavedAccount(
      server: server,
      name: name,
      userId: userId,
      token: accountToken,
      apiKey: accountApiKey,
      avatarUrl: value['avatar_url'] is String
          ? value['avatar_url'] as String
          : null,
      accountId: accountId,
    );
  }

  static List<SavedAccount> decode(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final value = jsonDecode(raw);
      if (value is! List) return const [];
      return value
          .map(SavedAccount.fromJson)
          .whereType<SavedAccount>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static String encode(List<SavedAccount> accounts) =>
      jsonEncode([for (final account in accounts) account.toJson()]);
}
