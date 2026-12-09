import 'dart:typed_data';

import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/di/providers.dart';
import 'package:ab_learning_app/core/network/dio_api_client.dart';
import 'package:ab_learning_app/core/network/rest_client.dart';
import 'package:ab_learning_app/core/network/rest_exception.dart';
import 'package:ab_learning_app/core/network/token_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  int status = 200;
  String body = '{"total_revenue":0}';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(AppDependencies.reset);

  test('the Riverpod ApiClient and the repositories share one RestClient', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(restClientProvider), same(AppDependencies.apiClient));
  });

  test(
    'DioApiClient sends through the shared Dio with the shared token store',
    () async {
      final adapter = _RecordingAdapter();
      final tokens = MemoryTokenStore();
      await tokens.save(accessToken: 'shared-token');
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter;
      final rest = RestClient(tokenStore: tokens, dio: dio);

      final api = DioApiClient(client: rest);
      final data = await api.getInstructorRevenue();

      expect(data['total_revenue'], 0);
      expect(adapter.requests, hasLength(1));
      expect(
        adapter.requests.single.uri.toString(),
        'http://test/api/v1/instructor/revenue',
      );
      expect(
        adapter.requests.single.headers['Authorization'],
        'Bearer shared-token',
      );

      // After sign-out, the same client stops sending a token.
      await tokens.clear();
      await api.getInstructorRevenue();
      expect(
        adapter.requests.last.headers.containsKey('Authorization'),
        isFalse,
      );
    },
  );

  test('DioApiClient raises the same RestException as the repositories',
      () async {
    final adapter = _RecordingAdapter()
      ..status = 403
      ..body = '{"code":"FORBIDDEN","message":"no"}';
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final api = DioApiClient(
      client: RestClient(tokenStore: MemoryTokenStore(), dio: dio),
    );

    await expectLater(
      api.getAdminDashboard(),
      throwsA(
        isA<RestException>()
            .having((e) => e.code, 'code', 'FORBIDDEN')
            .having((e) => e.message, 'message', 'no')
            .having((e) => e.statusCode, 'status', 403),
      ),
    );
  });
}
