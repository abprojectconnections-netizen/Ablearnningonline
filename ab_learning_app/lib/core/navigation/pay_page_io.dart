import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Mobile and desktop: the payment page opens in the system browser and the
/// app stays where it is, so the payment screen asks the buyer to come back
/// and checks the order.
const bool paymentPageLeavesApp = false;

Future<bool> openPaymentPage(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on Object catch (e) {
    // No browser, or no platform plugin (unit tests on the VM).
    debugPrint('could not open the payment page: $e');
    return false;
  }
}
