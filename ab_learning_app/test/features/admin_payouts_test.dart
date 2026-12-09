import 'dart:typed_data';

import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/network/rest_client.dart';
import 'package:ab_learning_app/core/network/token_store.dart';
import 'package:ab_learning_app/features/admin/payouts/admin_payouts_screen.dart';
import 'package:ab_learning_app/features/admin/payouts/payouts_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_helpers.dart';

class _FakeAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  int status = 200;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    var body = '{"items":[{"id":3,"instructor_name":"Krit","period_start":'
        '"2026-11-01","period_end":"2026-11-30","gross_amount":1000,'
        '"platform_fee":200,"net_amount":800,"status":"pending"}]}';
    if (status != 200) {
      body = '{"code":"VALIDATION","message":"period too long"}';
    } else if (options.path == '/admin/payouts/run') {
      body = '{"created":[{"id":1},{"id":2}],"skipped":1,"fee_percent":20}';
    }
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

class _FakePayouts implements PayoutsRepository {
  final List<String> calls = [];
  bool paid = false;
  double adjustment = 0;

  @override
  bool get bundledOnly => false;

  @override
  Future<List<InstructorPayout>> list({String status = ''}) async {
    calls.add('list:$status');
    final p = InstructorPayout(
      id: 7,
      instructorName: 'Krit',
      periodStart: '2026-11-01',
      periodEnd: '2026-11-30',
      gross: 1000,
      platformFee: 200,
      net: 800 - adjustment,
      adjustment: adjustment,
      status: paid ? 'paid' : 'pending',
      reference: paid ? 'KBANK-1' : '',
    );
    if (status == 'pending' && paid) return const [];
    return [p];
  }

  @override
  Future<PayoutRunResult> run(String periodStart, String periodEnd) async {
    calls.add('run:$periodStart..$periodEnd');
    return const PayoutRunResult(created: 2, skipped: 1, fee: 20);
  }

  @override
  Future<InstructorPayout> markPaid(int id, String reference) async {
    calls.add('paid:$id:$reference');
    paid = true;
    return const InstructorPayout(
      id: 7,
      instructorName: 'Krit',
      periodStart: '2026-11-01',
      periodEnd: '2026-11-30',
      status: 'paid',
    );
  }
}

Future<void> _pump(WidgetTester t, PayoutsRepository repo) async {
  useViewport(t, const Size(1280, 900));
  AppDependencies.payoutsRepository = repo;
  await t.pumpWidget(
    MaterialApp(home: AdminPayoutsScreen(today: DateTime(2026, 12, 7))),
  );
  await t.pumpAndSettle();
}

void main() {
  tearDown(AppDependencies.reset);

  test('ApiPayoutsRepository maps list, run and errors', () async {
    final adapter = _FakeAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = ApiPayoutsRepository(
      RestClient(tokenStore: MemoryTokenStore(), dio: dio),
    );

    final items = await repo.list(status: 'pending');
    expect(items.single.net, 800);
    expect(items.single.isPaid, isFalse);
    expect(adapter.requests.last.queryParameters, {'status': 'pending'});

    final run = await repo.run('2026-11-01', '2026-11-30');
    expect(run.created, 2);
    expect(run.skipped, 1);
    expect(run.fee, 20);

    adapter.status = 400;
    Object? error;
    try {
      await repo.run('2026-01-01', '2026-11-30');
    } on PayoutsException catch (e) {
      error = e;
    }
    expect((error as PayoutsException?)?.message, 'period too long');
  });

  testWidgets('runs last month by default and reports the result', (t) async {
    final repo = _FakePayouts();
    await _pump(t, repo);
    expect(find.text('Krit · ฿800'), findsOneWidget);

    await t.tap(find.text('คำนวณรอบใหม่'));
    await t.pumpAndSettle();
    expect(find.text('2026-11-01'), findsOneWidget);
    expect(find.text('2026-11-30'), findsOneWidget);
    await t.tap(find.text('ยืนยัน'));
    await t.pumpAndSettle();
    expect(repo.calls, contains('run:2026-11-01..2026-11-30'));
    expect(
      find.text('สร้าง 2 รายการ ข้าม 1 (ส่วนแบ่งแพลตฟอร์ม 20%)'),
      findsOneWidget,
    );
  });

  testWidgets('records a transfer reference', (t) async {
    final repo = _FakePayouts();
    await _pump(t, repo);
    await t.tap(find.byKey(const ValueKey('pay-7')));
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const ValueKey('transfer-reference')),
      ' KBANK-1 ',
    );
    await t.tap(find.text('ยืนยัน'));
    await t.pumpAndSettle();
    expect(repo.calls, contains('paid:7:KBANK-1'));
    expect(find.text('บันทึกการโอนแล้ว'), findsOneWidget);
    expect(find.text('ไม่มีรายการ'), findsOneWidget);

    await t.tap(find.text('โอนแล้ว'));
    await t.pumpAndSettle();
    expect(repo.calls.last, 'list:paid');
    expect(find.byKey(const ValueKey('pay-7')), findsNothing);
  });

  test('reads the clawback deducted from a payout', () {
    final p = InstructorPayout.fromJson({
      'id': 1,
      'gross_amount': 1000,
      'platform_fee': 200,
      'adjustment_amount': 160,
      'net_amount': 640,
    });
    expect(p.adjustment, 160);
    expect(p.net, 640);
    expect(InstructorPayout.fromJson({'id': 2}).adjustment, 0);
  });

  testWidgets('shows a clawback when one was deducted', (t) async {
    final repo = _FakePayouts()..adjustment = 160;
    await _pump(t, repo);
    expect(find.text('Krit · ฿640'), findsOneWidget);
    expect(find.textContaining('หักคืน (คืนเงินหลังรอบก่อน) ฿160'),
        findsOneWidget);
  });
}
