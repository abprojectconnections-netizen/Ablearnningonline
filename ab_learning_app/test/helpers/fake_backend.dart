import 'dart:convert';
import 'dart:typed_data';

import 'package:ab_learning_app/core/network/dio_api_client.dart';
import 'package:ab_learning_app/core/network/rest_client.dart';
import 'package:ab_learning_app/core/network/token_store.dart';
import 'package:dio/dio.dart';

/// What a route handler returns: an HTTP status and a JSON-encodable body
/// (`null` sends an empty body).
class FakeReply {
  const FakeReply(this.body, [this.status = 200]);
  final Object? body;
  final int status;
}

typedef FakeHandler = FakeReply Function(RequestOptions request);

/// A Dio adapter that answers like the Go API, from per-route handlers keyed
/// by `"METHOD /path"`. Every request is recorded so tests can assert the
/// exact method, path, query and body the app sent. An unknown route answers
/// 404 with the backend's `{code, message}` error shape.
class FakeBackend implements HttpClientAdapter {
  final Map<String, FakeHandler> routes = {};
  final List<RequestOptions> requests = [];

  /// When set, every request fails at the transport level (no response).
  bool offline = false;

  void on(String method, String path, FakeHandler handler) =>
      routes['$method $path'] = handler;

  void reply(String method, String path, Object? body, [int status = 200]) =>
      on(method, path, (_) => FakeReply(body, status));

  /// Requests that hit [method] [path], oldest first.
  List<RequestOptions> sent(String method, String path) => requests
      .where((r) => r.method == method && r.path == path)
      .toList(growable: false);

  RequestOptions get last => requests.last;

  /// The JSON body of a request, decoded back into Dart values.
  static Object? bodyOf(RequestOptions r) {
    final data = r.data;
    if (data is String) return jsonDecode(data);
    return data;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    final handler = routes['${options.method} ${options.path}'];
    final reply = handler == null
        ? const FakeReply({'code': 'NOT_FOUND', 'message': 'ไม่พบข้อมูล'}, 404)
        : handler(options);
    return ResponseBody.fromString(
      reply.body == null ? '' : jsonEncode(reply.body),
      reply.status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}

  /// The real [DioApiClient] wired to this fake through the app's
  /// [RestClient], so the Bearer interceptor runs as in production.
  DioApiClient client({TokenStore? tokens}) {
    final dio = Dio(
      BaseOptions(
        baseUrl: 'http://test/api/v1',
        contentType: Headers.jsonContentType,
      ),
    )..httpClientAdapter = this;
    return DioApiClient(
      client: RestClient(tokenStore: tokens ?? MemoryTokenStore(), dio: dio),
    );
  }
}
