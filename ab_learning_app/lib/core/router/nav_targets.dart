import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../navigation/role_menus.dart';

/// Opens the learner tab at [index] of the bottom bar.
class NavTargets {
  static void onTab(BuildContext context, int index) =>
      context.go(learnerBottomTabs[index].route);
}
