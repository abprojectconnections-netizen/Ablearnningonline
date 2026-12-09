import 'dart:js_interop';

@JS('window.location.assign')
external void _assign(JSString url);

/// Web: the payment page replaces the app in this tab.
const bool paymentPageLeavesApp = true;

/// Web: leave the app for the payment page in the same tab. Stripe returns
/// the buyer to the success or cancel URL configured on the server, and the
/// per-tab session survives because it lives in this tab's storage.
Future<bool> openPaymentPage(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  _assign(url.toJS);
  return true;
}
