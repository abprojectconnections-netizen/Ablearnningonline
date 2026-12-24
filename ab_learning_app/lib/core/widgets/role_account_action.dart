import 'package:flutter/material.dart';

import '../navigation/logout.dart';
import '../network/api_config.dart';
import 'role_switcher_sheet.dart';

/// App-bar action on the role dashboards.
///
/// The offline demo (`USE_MOCK_API`) can switch roles locally. A real API
/// build only offers logout: a role comes from the signed-in account, and
/// switching it locally would open screens the server then refuses.
class RoleAccountAction extends StatelessWidget {
  const RoleAccountAction({super.key, this.demoMode, this.onLogout});

  /// Overrides for tests; default to [ApiConfig.useMockApi] and
  /// [logoutAndOpenLogin].
  final bool? demoMode;
  final Future<void> Function(BuildContext context)? onLogout;

  @override
  Widget build(BuildContext context) {
    final isDemo = demoMode ?? ApiConfig.useMockApi;
    return IconButton(
      icon: Icon(isDemo ? Icons.swap_horiz : Icons.logout),
      tooltip: isDemo ? 'สลับบทบาท' : 'ออกจากระบบ',
      onPressed: () =>
          isDemo ? showRoleSwitcherSheet(context) : _logout(context),
    );
  }

  Future<void> _logout(BuildContext context) async {
    try {
      await (onLogout ?? logoutAndOpenLogin)(context);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('ออกจากระบบไม่สำเร็จ กรุณาลองอีกครั้ง')),
        );
    }
  }
}
