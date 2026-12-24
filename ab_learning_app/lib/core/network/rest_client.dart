import 'package:dio/dio.dart';

import 'api_config.dart';
import 'token_store.dart';

/// Thin wrapper around [Dio]: base URL, timeouts, JSON headers and a `Bearer`
/// interceptor fed by [tokenStore]. Pass [dio] to inject a configured instance
/// (tests use this to plug in a fake adapter).
class RestClient {
  RestClient({required this.tokenStore, Dio? dio})
      : dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: ApiConfig.baseUrl,
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 15),
                contentType: Headers.jsonContentType,
                headers: const {'Accept': 'application/json'},
              ),
            ) {
    this.dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) async {
              final token = await tokenStore.readAccessToken();
              if (token != null && token.isNotEmpty) {
                options.headers['Authorization'] = 'Bearer $token';
              }
              handler.next(options);
            },
            onError: (error, handler) async {
              final request = error.requestOptions;
              if (!_shouldRefresh(error)) {
                handler.next(error);
                return;
              }
              try {
                final token = await _refreshAccessToken();
                if (token == null) {
                  handler.next(error);
                  return;
                }
                request
                  ..extra[_retryKey] = true
                  ..headers['Authorization'] = 'Bearer $token';
                handler.resolve(await this.dio.fetch<dynamic>(request));
              } on Object {
                handler.next(error);
              }
            },
          ),
        );
  }

  static const _retryKey = 'rest_client.auth_retry';

  /// Auth calls whose 401 means "wrong credentials or code", never "session
  /// expired", so they are not retried with a refreshed token.
  static const _noRefreshPaths = [
    '/auth/login',
    '/auth/register',
    '/auth/refresh',
    '/auth/logout',
    '/auth/verify-otp',
    '/auth/resend-otp',
    '/auth/forgot-password',
    '/auth/reset-password',
  ];

  /// A 401 on a request that carried a token: the access token (1 hour) ran
  /// out. The Go middleware answers `{"error": "invalid or expired token"}`
  /// without a code, so the status and the sent token decide.
  bool _shouldRefresh(DioException error) {
    final request = error.requestOptions;
    if (error.response?.statusCode != 401) return false;
    if (request.extra[_retryKey] == true) return false;
    if (request.headers['Authorization'] == null) return false;
    return !_noRefreshPaths.any(request.path.endsWith);
  }

  Future<String?>? _refreshing;

  /// One refresh at a time: concurrent expired requests share it.
  Future<String?> _refreshAccessToken() {
    final current = _refreshing;
    if (current != null) return current;
    final refresh = _performRefresh();
    _refreshing = refresh;
    return refresh.whenComplete(() {
      if (identical(_refreshing, refresh)) _refreshing = null;
    });
  }

  Future<String?> _performRefresh() async {
    final refreshToken = await tokenStore.readRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      await tokenStore.clear();
      return null;
    }
    // A separate Dio, so the refresh call itself skips these interceptors.
    final refreshDio = Dio(dio.options)
      ..httpClientAdapter = dio.httpClientAdapter;
    try {
      final response = await refreshDio.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: <String, dynamic>{'refresh_token': refreshToken},
      );
      final accessToken = response.data?['access_token'];
      final nextRefresh = response.data?['refresh_token'];
      if (accessToken is! String || accessToken.isEmpty) {
        await tokenStore.clear();
        return null;
      }
      await tokenStore.save(
        accessToken: accessToken,
        refreshToken: nextRefresh is String && nextRefresh.isNotEmpty
            ? nextRefresh
            : refreshToken,
        // Keep the user's "Remember me" choice from login.
        persist: await tokenStore.persists(),
      );
      return accessToken;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) await tokenStore.clear();
      rethrow;
    }
  }

  final TokenStore tokenStore;
  final Dio dio;
}
