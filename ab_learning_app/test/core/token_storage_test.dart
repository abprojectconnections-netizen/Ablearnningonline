import 'package:ab_learning_app/core/network/token_store.dart';
import 'package:ab_learning_app/core/storage/key_value_backend.dart';
import 'package:ab_learning_app/core/storage/token_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _MapBackend implements KeyValueBackend {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

void main() {
  test('round trip and clear', () async {
    final storage = TokenStorage(backend: _MapBackend());
    await storage.saveTokens(accessToken: 'a1', refreshToken: 'r1');
    expect(await storage.readAccessToken(), 'a1');
    expect(await storage.readRefreshToken(), 'r1');

    await storage.clear();
    expect(await storage.readAccessToken(), isNull);
    expect(await storage.readRefreshToken(), isNull);
  });

  test('two sessions with separate backends do not overwrite each other',
      () async {
    // Models two browser tabs: each has its own per-tab backend.
    final tabA = TokenStorage(backend: _MapBackend());
    final tabB = TokenStorage(backend: _MapBackend());

    await tabA.saveTokens(accessToken: 'learner', refreshToken: 'rl');
    await tabB.saveTokens(accessToken: 'admin', refreshToken: 'ra');

    expect(await tabA.readAccessToken(), 'learner');
    expect(await tabB.readAccessToken(), 'admin');

    await tabB.clear();
    expect(await tabA.readAccessToken(), 'learner');
  });

  group('remember me off (mobile/desktop)', () {
    setUp(() => TokenStorage.sessionOnlySupported = true);
    tearDown(() async {
      await TokenStorage(backend: _MapBackend()).clear();
    });

    test('keeps tokens in memory only and removes stored ones', () async {
      final keystore = _MapBackend();
      final storage = TokenStorage(backend: keystore);
      await storage.saveTokens(accessToken: 'old', refreshToken: 'r-old');
      expect(keystore.values, isNotEmpty);

      await storage.saveTokens(
          accessToken: 'a2', refreshToken: 'r2', persist: false);
      expect(keystore.values, isEmpty);
      expect(await storage.readAccessToken(), 'a2');
      expect(await storage.readRefreshToken(), 'r2');

      // Another instance in the same run (the app creates several) sees it.
      final other = TokenStorage(backend: _MapBackend());
      expect(await other.readAccessToken(), 'a2');

      // A new run of the app reads only the keystore: signed out.
      await storage.clear();
      expect(await TokenStorage(backend: keystore).readAccessToken(), isNull);
    });

    test('a later remembered login is persisted again', () async {
      final keystore = _MapBackend();
      final storage = TokenStorage(backend: keystore);
      await storage.saveTokens(
          accessToken: 's', refreshToken: 'rs', persist: false);
      await storage.saveTokens(accessToken: 'p', refreshToken: 'rp');
      expect(keystore.values.values, containsAll(['p', 'rp']));
      expect(await storage.readAccessToken(), 'p');
    });

    test('SecureTokenStore passes "remember me" through', () async {
      final keystore = _MapBackend();
      final store = SecureTokenStore(storage: TokenStorage(backend: keystore));
      await store.save(accessToken: 'a', refreshToken: 'r', persist: false);
      expect(keystore.values, isEmpty);
      expect(await store.readAccessToken(), 'a');
      await store.save(accessToken: 'b', refreshToken: 'r');
      expect(keystore.values.values, contains('b'));
    });

    test('clear signs out of a session-only login', () async {
      final storage = TokenStorage(backend: _MapBackend());
      await storage.saveTokens(
          accessToken: 's', refreshToken: 'rs', persist: false);
      await storage.clear();
      expect(await storage.readAccessToken(), isNull);
      expect(await storage.readRefreshToken(), isNull);
    });
  });

  test('web keeps using its per-tab backend when remember me is off', () async {
    TokenStorage.sessionOnlySupported = false;
    addTearDown(() => TokenStorage.sessionOnlySupported = true);
    final tab = _MapBackend();
    final storage = TokenStorage(backend: tab);
    await storage.saveTokens(
        accessToken: 'w', refreshToken: 'rw', persist: false);
    expect(tab.values.values, containsAll(['w', 'rw']));
  });
}
