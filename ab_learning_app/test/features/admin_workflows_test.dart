import 'package:ab_learning_app/core/di/providers.dart';
import 'package:ab_learning_app/features/admin/presentation/admin_workflows.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_backend.dart';
import '../helpers/test_helpers.dart';

/// Admin users, course moderation and payments screens driven end to end
/// through the real DioApiClient against a fake Go API.
Future<void> _pump(WidgetTester t, FakeBackend backend, Widget screen) async {
  useViewport(t, mobileSize);
  await t.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(backend.client())],
      child: MaterialApp(home: screen),
    ),
  );
  await t.pumpAndSettle();
}

Map<String, Object?> _user(int id, String first, String role, String status) =>
    {
      'id': id,
      'first_name': first,
      'last_name': 'Test',
      'email': '${first.toLowerCase()}@ablearning.co',
      'role': role,
      'status': status,
    };

void main() {
  group('AdminUsersScreen', () {
    late FakeBackend backend;
    late List<Map<String, Object?>> users;

    setUp(() {
      backend = FakeBackend();
      users = [
        _user(1, 'Ann', 'LEARNER', 'active'),
        _user(2, 'Ben', 'INSTRUCTOR', 'suspended'),
      ];
      backend.on('GET', '/admin/users', (r) {
        final q = (r.queryParameters['q'] as String? ?? '').toLowerCase();
        return FakeReply(
          users
              .where((u) => '${u['first_name']}'.toLowerCase().contains(q))
              .toList(),
        );
      });
    });

    testWidgets('lists accounts and filters by the search text', (t) async {
      await _pump(t, backend, const AdminUsersScreen());

      expect(find.text('2 บัญชี'), findsOneWidget);
      expect(find.text('Ann Test'), findsOneWidget);
      expect(find.text('ann@ablearning.co · LEARNER'), findsOneWidget);

      await t.enterText(find.byType(TextField), 'ben');
      await t.pumpAndSettle();

      expect(backend.last.queryParameters['q'], 'ben');
      expect(find.text('1 บัญชี'), findsOneWidget);
      expect(find.text('Ann Test'), findsNothing);

      await t.enterText(find.byType(TextField), 'nobody');
      await t.pumpAndSettle();
      expect(find.text('ไม่พบผู้ใช้'), findsOneWidget);
    });

    testWidgets('switch off suspends, switch on reactivates', (t) async {
      backend
        ..on('POST', '/admin/users/1/suspend', (_) {
          users[0] = {...users[0], 'status': 'suspended'};
          return FakeReply(users[0]);
        })
        // The server may answer an empty body; the screen then applies the
        // requested status itself.
        ..reply('PUT', '/admin/users/2', <String, Object?>{});
      await _pump(t, backend, const AdminUsersScreen());

      final switches = find.byType(Switch);
      expect(t.widget<Switch>(switches.at(0)).value, isTrue);
      expect(t.widget<Switch>(switches.at(1)).value, isFalse);

      await t.tap(switches.at(0));
      await t.pumpAndSettle();
      expect(
        FakeBackend.bodyOf(
            backend.sent('POST', '/admin/users/1/suspend').single),
        {'reason': 'Suspended by administrator'},
      );
      expect(t.widget<Switch>(switches.at(0)).value, isFalse);

      await t.tap(switches.at(1));
      await t.pumpAndSettle();
      expect(
        FakeBackend.bodyOf(backend.sent('PUT', '/admin/users/2').single),
        {'status': 'active'},
      );
      expect(t.widget<Switch>(switches.at(1)).value, isTrue);
    });

    testWidgets('a refused status change shows the server message', (t) async {
      backend.reply(
        'POST',
        '/admin/users/1/suspend',
        {'code': 'FORBIDDEN', 'message': 'cannot suspend yourself'},
        403,
      );
      await _pump(t, backend, const AdminUsersScreen());

      await t.tap(find.byType(Switch).first);
      await t.pumpAndSettle();

      expect(
        find.text('ดำเนินการไม่สำเร็จ: cannot suspend yourself'),
        findsOneWidget,
      );
      expect(t.widget<Switch>(find.byType(Switch).first).value, isTrue);
    });

    testWidgets('tapping an account changes its role', (t) async {
      backend.on('PUT', '/admin/users/1', (r) {
        users[0] = {...users[0], ...FakeBackend.bodyOf(r) as Map};
        return FakeReply(users[0]);
      });
      await _pump(t, backend, const AdminUsersScreen());

      await t.tap(find.text('Ann Test'));
      await t.pumpAndSettle();
      expect(find.text('กำหนดบทบาท'), findsOneWidget);

      await t.tap(find.text('Instructor'));
      await t.pumpAndSettle();

      expect(
        FakeBackend.bodyOf(backend.sent('PUT', '/admin/users/1').single),
        {'role': 'INSTRUCTOR'},
      );
      expect(find.text('ann@ablearning.co · INSTRUCTOR'), findsOneWidget);
    });

    testWidgets('dismissing the role picker changes nothing', (t) async {
      await _pump(t, backend, const AdminUsersScreen());

      await t.tap(find.text('Ann Test'));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();

      expect(backend.sent('PUT', '/admin/users/1'), isEmpty);
    });

    testWidgets('a role change error is reported', (t) async {
      backend.reply('PUT', '/admin/users/1', {'message': 'invalid role'}, 422);
      await _pump(t, backend, const AdminUsersScreen());

      await t.tap(find.text('Ann Test'));
      await t.pumpAndSettle();
      await t.tap(find.text('Admin'));
      await t.pumpAndSettle();

      expect(find.text('ดำเนินการไม่สำเร็จ: invalid role'), findsOneWidget);
    });

    testWidgets('load failure shows retry, which reloads', (t) async {
      backend.offline = true;
      await _pump(t, backend, const AdminUsersScreen());

      expect(find.textContaining('โหลดข้อมูลไม่สำเร็จ'), findsOneWidget);

      backend.offline = false;
      await t.tap(find.text('ลองอีกครั้ง'));
      await t.pumpAndSettle();

      expect(find.text('Ann Test'), findsOneWidget);
      expect(find.textContaining('โหลดข้อมูลไม่สำเร็จ'), findsNothing);
    });
  });

  group('AdminModerationScreen', () {
    late FakeBackend backend;
    late List<Map<String, Object?>> pending;

    setUp(() {
      backend = FakeBackend();
      pending = [
        {'id': 8, 'title': 'Go for Teams', 'instructor_name': 'Kru A'},
        {'id': 9, 'title': 'Design 101', 'instructor': 'Kru B'},
      ];
      backend
        ..on('GET', '/admin/courses/pending', (_) => FakeReply(pending))
        ..on('POST', '/admin/courses/8/approve', (_) {
          pending.removeWhere((c) => c['id'] == 8);
          return const FakeReply(null, 204);
        })
        ..on('POST', '/admin/courses/9/reject', (_) {
          pending.removeWhere((c) => c['id'] == 9);
          return const FakeReply(null, 204);
        });
    });

    testWidgets('approve removes the course from the queue', (t) async {
      await _pump(t, backend, const AdminModerationScreen());

      expect(find.text('2 คอร์สรอตรวจสอบ'), findsOneWidget);
      expect(find.text('ผู้สอน: Kru A'), findsOneWidget);
      expect(find.text('ผู้สอน: Kru B'), findsOneWidget);

      await t.tap(find.text('อนุมัติ').first);
      await t.pumpAndSettle();

      expect(backend.sent('POST', '/admin/courses/8/approve'), hasLength(1));
      expect(find.text('Go for Teams'), findsNothing);
      expect(find.text('1 คอร์สรอตรวจสอบ'), findsOneWidget);
    });

    testWidgets('send back needs a reason and posts it', (t) async {
      await _pump(t, backend, const AdminModerationScreen());

      // Cancel: nothing is sent.
      await t.tap(find.text('ส่งกลับแก้ไข').last);
      await t.pumpAndSettle();
      await t.tap(find.text('ยกเลิก'));
      await t.pumpAndSettle();
      // Confirm with an empty reason: nothing is sent either.
      await t.tap(find.text('ส่งกลับแก้ไข').last);
      await t.pumpAndSettle();
      await t.tap(find.text('ยืนยัน'));
      await t.pumpAndSettle();
      expect(backend.sent('POST', '/admin/courses/9/reject'), isEmpty);

      await t.tap(find.text('ส่งกลับแก้ไข').last);
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'เหตุผล'),
        '  ต้องมีคำบรรยาย  ',
      );
      await t.tap(find.text('ยืนยัน'));
      await t.pumpAndSettle();

      expect(
        FakeBackend.bodyOf(
            backend.sent('POST', '/admin/courses/9/reject').single),
        {'reason': 'ต้องมีคำบรรยาย'},
      );
      expect(find.text('Design 101'), findsNothing);
    });

    testWidgets('a failed approval is reported', (t) async {
      backend.reply(
        'POST',
        '/admin/courses/8/approve',
        {'message': 'course changed'},
        409,
      );
      await _pump(t, backend, const AdminModerationScreen());

      await t.tap(find.text('อนุมัติ').first);
      await t.pumpAndSettle();

      expect(find.text('ดำเนินการไม่สำเร็จ: course changed'), findsOneWidget);
      expect(find.text('Go for Teams'), findsOneWidget);
    });

    testWidgets('empty queue, and load error with retry', (t) async {
      pending.clear();
      backend.offline = true;
      await _pump(t, backend, const AdminModerationScreen());
      expect(find.textContaining('โหลดข้อมูลไม่สำเร็จ'), findsOneWidget);

      backend.offline = false;
      await t.tap(find.text('ลองอีกครั้ง'));
      await t.pumpAndSettle();
      expect(find.text('ไม่มีคอร์สรอตรวจสอบ'), findsOneWidget);
    });
  });

  group('AdminPaymentsScreen', () {
    late FakeBackend backend;
    late List<Map<String, Object?>> payments;

    // The shape `GET /admin/payments` returns (internal/admin/model.go).
    Map<String, Object?> payment(
            int id, String code, String email, num amount, String status,
            {num refunded = 0}) =>
        {
          'id': id,
          'order_code': code,
          'user_email': email,
          'amount': amount,
          'refunded_amount': refunded,
          'method': 'card',
          'status': status,
          'order_status': refunded >= amount && refunded > 0
              ? 'refunded'
              : (status == 'success' ? 'paid' : 'pending'),
        };

    setUp(() {
      backend = FakeBackend();
      payments = [
        payment(2, 'ORD-0002', 'ann@ablearning.co', 1290, 'success'),
        payment(3, 'ORD-0003', 'ben@ablearning.co', 590, 'success',
            refunded: 590),
        payment(4, 'ORD-0004', 'malee@example.com', 990, 'pending'),
      ];
      backend
        ..on('GET', '/admin/payments', (_) => FakeReply(payments))
        ..on('POST', '/admin/payments/2/refund', (_) {
          payments[0] = payment(
              2, 'ORD-0002', 'ann@ablearning.co', 1290, 'success',
              refunded: 1290);
          return const FakeReply({'status': 'processed'});
        });
    });

    testWidgets('shows order code and buyer; refund asks first', (t) async {
      await _pump(t, backend, const AdminPaymentsScreen());

      expect(find.text('รายการชำระเงิน 3 รายการ'), findsOneWidget);
      expect(find.text('ORD-0002'), findsOneWidget);
      expect(
          find.text('ann@ablearning.co · ฿1,290 · ชำระแล้ว'), findsOneWidget);
      expect(
          find.text('ben@ablearning.co · ฿590 · คืนเงินแล้ว'), findsOneWidget);
      expect(find.text('malee@example.com · ฿990 · รอชำระ'), findsOneWidget);
      // Only the paid, not yet refunded payment offers a refund.
      expect(find.widgetWithText(TextButton, 'คืนเงิน'), findsOneWidget);

      await t.tap(find.widgetWithText(TextButton, 'คืนเงิน'));
      await t.pumpAndSettle();
      expect(
        find.text(
            'คืนเงิน ฿1,290 ของคำสั่งซื้อ ORD-0002 ให้ ann@ablearning.co?'),
        findsOneWidget,
      );
      await t.tap(find.text('ยกเลิก'));
      await t.pumpAndSettle();
      expect(backend.sent('POST', '/admin/payments/2/refund'), isEmpty);

      await t.tap(find.widgetWithText(TextButton, 'คืนเงิน'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'คืนเงิน'));
      await t.pumpAndSettle();

      expect(
        FakeBackend.bodyOf(
          backend.sent('POST', '/admin/payments/2/refund').single,
        ),
        {'reason': 'Refunded by administrator'},
      );
      expect(find.widgetWithText(TextButton, 'คืนเงิน'), findsNothing);
      expect(find.text('คืนเงินแล้ว'), findsNWidgets(2));
    });

    testWidgets('a partial refund offers only what is left', (t) async {
      payments
        ..clear()
        ..add(payment(5, 'ORD-0005', 'c@ablearning.co', 1000, 'success',
            refunded: 400));
      await _pump(t, backend, const AdminPaymentsScreen());

      expect(find.text('c@ablearning.co · ฿1,000 · ชำระแล้ว (คืนแล้ว ฿400)'),
          findsOneWidget);
      await t.tap(find.widgetWithText(TextButton, 'คืนเงิน'));
      await t.pumpAndSettle();
      expect(
        find.text('คืนเงิน ฿600 ของคำสั่งซื้อ ORD-0005 ให้ c@ablearning.co?'),
        findsOneWidget,
      );
    });

    testWidgets('a failed refund is reported and nothing changes', (t) async {
      backend.reply(
        'POST',
        '/admin/payments/2/refund',
        {'code': 'GATEWAY', 'message': 'gateway timeout'},
        502,
      );
      await _pump(t, backend, const AdminPaymentsScreen());

      await t.tap(find.widgetWithText(TextButton, 'คืนเงิน'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'คืนเงิน'));
      await t.pumpAndSettle();

      expect(find.text('คืนเงินไม่สำเร็จ: gateway timeout'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'คืนเงิน'), findsOneWidget);
    });

    testWidgets('load error with retry, then an empty list', (t) async {
      payments.clear();
      backend.offline = true;
      await _pump(t, backend, const AdminPaymentsScreen());
      expect(find.textContaining('โหลดข้อมูลไม่สำเร็จ'), findsOneWidget);

      backend.offline = false;
      await t.tap(find.text('ลองอีกครั้ง'));
      await t.pumpAndSettle();
      expect(backend.sent('GET', '/admin/payments'), hasLength(2));
      expect(find.text('ไม่มีรายการชำระเงิน'), findsOneWidget);
    });
  });
}
