import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'default_backend_io.dart'
    if (dart.library.js_interop) 'default_backend_web.dart';
import 'key_value_backend.dart';
import 'secure_backend.dart';

/// Thin wrapper around the token storage so the rest of the app never touches
/// a storage package directly.
///
/// Mobile/desktop use the platform keystore. On the web each browser tab has
/// its own session (see `default_backend_web.dart`), which is what lets one
/// person use several tabs and roles at once.
///
/// "Remember me" off (`persist: false`) on mobile/desktop keeps the tokens in
/// this process only: nothing is written to the keystore and any tokens a
/// previous login left there are removed, so closing the app signs out (for
/// example on a shared PC). The web already keeps tokens per tab only.
class TokenStorage {
  TokenStorage({FlutterSecureStorage? storage, KeyValueBackend? backend})
      : _backend = backend ??
            (storage != null ? SecureBackend(storage) : createDefaultBackend());

  final KeyValueBackend _backend;

  static const String _accessTokenKey = 'ab_learning.access_token';
  static const String _refreshTokenKey = 'ab_learning.refresh_token';

  /// Session-only tokens, shared by every [TokenStorage] in this process
  /// (the app creates several) and gone when the process ends.
  static String? _sessionAccess;
  static String? _sessionRefresh;

  /// Whether `persist: false` keeps tokens in memory instead of [_backend].
  /// Overridable in tests; false on the web, whose backend is per tab.
  @visibleForTesting
  static bool sessionOnlySupported = !kIsWeb;

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
    bool persist = true,
  }) async {
    if (!persist && sessionOnlySupported) {
      _sessionAccess = accessToken;
      _sessionRefresh = refreshToken;
      await _deleteStored();
      return;
    }
    _sessionAccess = null;
    _sessionRefresh = null;
    await _backend.write(_accessTokenKey, accessToken);
    await _backend.write(_refreshTokenKey, refreshToken);
  }

  /// False while this run holds session-only tokens ("Remember me" off).
  bool get persists => _sessionAccess == null;

  Future<String?> readAccessToken() async =>
      _sessionAccess ?? await _backend.read(_accessTokenKey);

  Future<String?> readRefreshToken() async =>
      _sessionRefresh ?? await _backend.read(_refreshTokenKey);

  Future<void> clear() async {
    _sessionAccess = null;
    _sessionRefresh = null;
    await _deleteStored();
  }

  Future<void> _deleteStored() async {
    await _backend.delete(_accessTokenKey);
    await _backend.delete(_refreshTokenKey);
  }
}
