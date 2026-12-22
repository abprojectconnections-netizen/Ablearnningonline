import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../data/mock/current_user.dart';
import '../di/app_dependencies.dart';

/// Signs out for real (server session and stored tokens) and opens Login.
/// Every logout button in every role goes through here.
Future<void> logoutAndOpenLogin(BuildContext context) async {
  await AppDependencies.authRepository.logout();
  CurrentUser.logout();
  if (context.mounted) context.go('/login');
}
