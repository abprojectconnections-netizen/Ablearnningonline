import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/network/rest_exception.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/auth_scaffold.dart';
import '../../../core/widgets/hifi_button.dart';
import '../../../core/widgets/hifi_text_field.dart';
import '../../../core/widgets/inline_banner.dart';

/// Set a new password from the reset e-mail's link
/// (`/reset-password?token=...`). Without a token in the link the code can
/// be pasted. A successful reset signs out older sessions on the server.
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key, this.token});

  final String? token;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  late final _token = TextEditingController(text: widget.token ?? '');
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _loading = false;
  bool _done = false;
  String? _error;

  bool get _tokenFromLink => (widget.token ?? '').isNotEmpty;

  @override
  void dispose() {
    _token.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String? _validate() {
    if (_token.text.trim().isEmpty) return 'กรุณากรอกรหัสจากอีเมล';
    if (_password.text.length < 8) {
      return 'รหัสผ่านใหม่ต้องมีอย่างน้อย 8 ตัวอักษร';
    }
    if (_password.text != _confirm.text) return 'รหัสผ่านทั้งสองช่องไม่ตรงกัน';
    return null;
  }

  Future<void> _submit() async {
    if (_loading) return;
    final problem = _validate();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await AppDependencies.authRepository.resetPassword(
        token: _token.text,
        password: _password.text,
      );
      if (mounted) setState(() => _done = true);
    } on RestException catch (e) {
      if (!mounted) return;
      final expired = e.statusCode == 422 && e.message.contains('reset link');
      setState(() {
        _error = expired
            ? 'ลิงก์รีเซ็ตไม่ถูกต้องหรือหมดอายุแล้ว กรุณาขอลิงก์ใหม่'
            : e.message;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'เกิดข้อผิดพลาดที่ไม่คาดคิด กรุณาลองใหม่');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      cardWidth: 400,
      mobilePadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      builder: (context, desktop) {
        final titleStyle = AppTypography.base(
          desktop ? 19 : 17,
          weight: FontWeight.w700,
        );
        final bodyStyle = AppTypography.base(
          desktop ? 13 : 12.5,
          color: AppColors.textSecondary,
        );
        if (_done) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'ตั้งรหัสผ่านใหม่แล้ว',
                textAlign: TextAlign.center,
                style: titleStyle,
              ),
              const SizedBox(height: 8),
              Text(
                'อุปกรณ์อื่นที่เคยเข้าสู่ระบบจะต้องเข้าสู่ระบบใหม่',
                textAlign: TextAlign.center,
                style: bodyStyle,
              ),
              const SizedBox(height: 20),
              AppButton.primary(
                label: 'เข้าสู่ระบบ',
                onPressed: () => context.go('/login'),
                expand: true,
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('ตั้งรหัสผ่านใหม่', style: titleStyle),
            const SizedBox(height: 6),
            Text('ลิงก์ใช้ได้ครั้งเดียวภายใน 1 ชั่วโมง', style: bodyStyle),
            const SizedBox(height: 20),
            if (_error != null) ...[
              InlineBanner(message: _error!),
              const SizedBox(height: 14),
            ],
            if (!_tokenFromLink) ...[
              HifiTextField(
                key: const ValueKey('reset-token'),
                controller: _token,
                hint: 'รหัสจากอีเมล',
              ),
              const SizedBox(height: 12),
            ],
            HifiTextField(
              key: const ValueKey('reset-password'),
              controller: _password,
              hint: 'รหัสผ่านใหม่',
              obscure: true,
            ),
            const SizedBox(height: 12),
            HifiTextField(
              key: const ValueKey('reset-confirm'),
              controller: _confirm,
              hint: 'ยืนยันรหัสผ่านใหม่',
              obscure: true,
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 18),
            AppButton.primary(
              label: 'บันทึกรหัสผ่านใหม่',
              onPressed: _submit,
              loading: _loading,
              expand: true,
            ),
          ],
        );
      },
    );
  }
}
