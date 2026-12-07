import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/network/rest_exception.dart';
import 'package:ab_learning_app/features/auth/data/account_repository.dart';
import 'package:ab_learning_app/features/auth/presentation/reset_password_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_helpers.dart';

class _Accounts extends MockAccountRepository {
  _Accounts({this.refuse = false});

  final bool refuse;
  final List<String> resets = [];

  @override
  Future<void> resetPassword({
    required String token,
    required String password,
  }) async {
    resets.add('$token:$password');
    if (refuse) {
      throw const RestException(
        'invalid or expired reset link',
        statusCode: 422,
      );
    }
  }
}

Future<void> _pump(WidgetTester t, _Accounts repo, {String? token}) async {
  useViewport(t, mobileSize);
  AppDependencies.authRepository = repo;
  await t.pumpWidget(MaterialApp(home: ResetPasswordScreen(token: token)));
  await t.pumpAndSettle();
}

Future<void> _fill(WidgetTester t, String password, String confirm) async {
  await t.enterText(find.byKey(const ValueKey('reset-password')), password);
  await t.enterText(find.byKey(const ValueKey('reset-confirm')), confirm);
  await t.tap(find.text('บันทึกรหัสผ่านใหม่'));
  await t.pumpAndSettle();
}

void main() {
  tearDown(AppDependencies.reset);

  testWidgets('a token from the link sets the new password', (t) async {
    final repo = _Accounts();
    await _pump(t, repo, token: 'tok123');
    expect(find.byKey(const ValueKey('reset-token')), findsNothing);
    await _fill(t, 'new-password-1', 'new-password-1');
    expect(repo.resets.single, 'tok123:new-password-1');
    expect(find.text('ตั้งรหัสผ่านใหม่แล้ว'), findsOneWidget);
  });

  testWidgets('without a link the code is pasted; mismatches are caught',
      (t) async {
    final repo = _Accounts();
    await _pump(t, repo);
    await t.enterText(find.byKey(const ValueKey('reset-token')), 'pasted');
    await _fill(t, 'new-password-1', 'different-2');
    expect(find.text('รหัสผ่านทั้งสองช่องไม่ตรงกัน'), findsOneWidget);
    expect(repo.resets, isEmpty);

    await _fill(t, 'short', 'short');
    expect(find.text('รหัสผ่านใหม่ต้องมีอย่างน้อย 8 ตัวอักษร'), findsOneWidget);

    await _fill(t, 'new-password-1', 'new-password-1');
    expect(repo.resets.single, 'pasted:new-password-1');
  });

  testWidgets('an expired link asks for a new one', (t) async {
    await _pump(t, _Accounts(refuse: true), token: 'old');
    await _fill(t, 'new-password-1', 'new-password-1');
    expect(
      find.text('ลิงก์รีเซ็ตไม่ถูกต้องหรือหมดอายุแล้ว กรุณาขอลิงก์ใหม่'),
      findsOneWidget,
    );
  });
}
