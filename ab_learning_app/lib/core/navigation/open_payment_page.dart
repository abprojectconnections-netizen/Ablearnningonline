/// `openPaymentPage(url)` sends the buyer to a hosted payment page (Stripe
/// Checkout in test mode) and returns false where that is not possible.
/// [paymentPageLeavesApp] says whether the app is replaced (web, same tab)
/// or keeps running while the system browser shows the page (mobile,
/// desktop).
library;

export 'pay_page_io.dart' if (dart.library.js_interop) 'pay_page_web.dart';

/// Signature of [openPaymentPage]; tests swap in a fake.
typedef PaymentPageOpener = Future<bool> Function(String url);
