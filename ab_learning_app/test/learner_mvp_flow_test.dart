import 'package:ab_learning_app/data/mock/mock_repository.dart';
import 'package:ab_learning_app/features/course/presentation/curriculum_screen.dart';
import 'package:ab_learning_app/features/course/presentation/payment_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('course purchase enrolls learner and opens its curriculum',
      (tester) async {
    expect(MockRepository.isEnrolled('c3'), isFalse);
    final router = GoRouter(
      initialLocation: '/checkout/c3',
      routes: [
        GoRoute(
          path: '/course/:id',
          builder: (context, state) => const SizedBox.shrink(),
          routes: [
            GoRoute(
              path: 'curriculum',
              builder: (context, state) =>
                  CurriculumScreen(courseId: state.pathParameters['id']!),
            ),
          ],
        ),
        GoRoute(
          path: '/checkout/:id',
          builder: (context, state) => PaymentScreen(
            courseId: state.pathParameters['id']!,
            courseTitle: state.extra as String?,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('เลือกวิธีชำระเงิน'), findsOneWidget);
    expect(find.text('พร้อมเพย์'), findsOneWidget);
    expect(find.text('บัตรเครดิต / เดบิต'), findsOneWidget);
    expect(find.text('โมบายแบงก์กิ้ง'), findsOneWidget);
    expect(find.text('AB Wallet'), findsOneWidget);
    expect(MockRepository.isEnrolled('c3'), isFalse);

    await tester.tap(find.text('โมบายแบงก์กิ้ง'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ชำระเงิน ฿1,590'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(find.text('ชำระเงินสำเร็จ'), findsOneWidget);
    expect(find.text('ช่องทาง: โมบายแบงก์กิ้ง'), findsOneWidget);
    expect(MockRepository.isEnrolled('c3'), isTrue);
    await tester.tap(find.text('เริ่มเรียนเลย'));
    await tester.pumpAndSettle();
    expect(find.text('Go Backend Essentials'), findsOneWidget);
  });
}
