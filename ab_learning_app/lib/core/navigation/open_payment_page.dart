/// `openPaymentPage(url)` sends the buyer to a hosted payment page (Stripe
/// Checkout in test mode) and returns false where the app cannot do that
/// yet.
library;

export 'pay_page_io.dart' if (dart.library.js_interop) 'pay_page_web.dart';
