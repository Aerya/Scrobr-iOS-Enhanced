import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/server_security.dart';

void main() {
  test('plain HTTP is allowed only on loopback and LAN hosts', () {
    expect(isPrivateHttpHost('http://localhost:8000'), isTrue);
    expect(isPrivateHttpHost('http://127.0.0.1:8000'), isTrue);
    expect(isPrivateHttpHost('http://10.0.2.2:8000'), isTrue);
    expect(isPrivateHttpHost('http://192.168.1.25:8000'), isTrue);
    expect(isPrivateHttpHost('http://172.20.0.4'), isTrue);
    expect(isPrivateHttpHost('http://scrob.local'), isTrue);
    expect(isPrivateHttpHost('http://scrob'), isTrue);
    expect(isPrivateHttpHost('http://example.com'), isFalse);
    expect(isPrivateHttpHost('http://8.8.8.8'), isFalse);
    expect(isPrivateHttpHost('http://[::1]:8000'), isTrue);
    expect(isPrivateHttpHost('http://[fd00::1]'), isTrue);
    expect(isPrivateHttpHost('http://[fe80::1]'), isTrue);
    expect(isPrivateHttpHost('http://[fc00::1]'), isTrue);
  });

  test('HTTPS and malformed URLs are not rejected as cleartext', () {
    expect(isPrivateHttpHost('https://example.com'), isTrue);
    expect(isPrivateHttpHost('not a url'), isFalse);
    expect(insecureServerHint('https://example.com'), isNull);
    expect(insecureServerHint('http://example.com'), isNotNull);
  });

  test('public domains that merely start with an IPv6 prefix are rejected', () {
    for (final url in [
      'http://fd-media.example.com',
      'http://fc.example.com',
      'http://feb.example.org',
      'http://fe80.example.org',
      'http://fd-media.example.com:8000/path',
    ]) {
      expect(isPrivateHttpHost(url), isFalse, reason: url);
      expect(isCleartextBlocked(url), isTrue, reason: url);
    }
  });

  test('the scheme is parsed, not compared as a prefix', () {
    expect(isPrivateHttpHost('HTTP://example.com'), isFalse);
    expect(isCleartextBlocked('HTTP://example.com'), isTrue);
    expect(isCleartextBlocked(' Http://example.com'), isTrue);
    expect(insecureServerHint('HTTP://example.com'), isNotNull);
    expect(insecureServerHint('http://192.168.1.2:8000'), isNotNull);
    expect(insecureServerHint('HTTP://192.168.1.2:8000'), isNotNull);
    expect(isCleartextBlocked('HTTP://192.168.1.2:8000'), isFalse);
    expect(isCleartextBlocked('http://localhost:8000'), isFalse);
    expect(isCleartextBlocked('https://example.com'), isFalse);
    expect(isCleartextBlocked('HTTPS://example.com'), isFalse);
    expect(serverScheme('HTTP://Example.com'), 'http');
    expect(serverScheme('not a url'), isNull);
  });
}
