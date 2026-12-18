/// True when an order's payment method means "on account" (Credit).
///
/// Mirrors the backend's `utils/credit_utils.is_credit_payment_method`: the
/// value is compared case-, space- and underscore-insensitively, and both
/// "Credit" and "on account" count.
bool isCreditPaymentMethod(String? method) {
  final token = (method ?? '')
      .trim()
      .toLowerCase()
      .replaceAll(' ', '')
      .replaceAll('_', '');
  return token == 'credit' || token == 'onaccount';
}

// `pay_invoice` refuses any payment on a Credit (on-account) order. These
// sentences live here, not in the ARB files or `core/`, on purpose: both of
// those classify the mobile release as a full APK (every device reinstalls),
// while a `lib/src/features/**` Dart change ships as a Shorebird patch.
const creditOrderPayRefusalAr =
    'الطلب ده آجل (على الحساب)، فمينفعش يتسجل عليه دفع من هنا. سجّل دفعة المحل من حسابه الآجل، أو غيّر طريقة الدفع لكاش الأول لو المحل هيدفع عند الاستلام.';
const creditOrderPayRefusalEn =
    "This order is on Credit (on account), so a payment can't be registered here. "
    "Record the shop's payment from its credit account, or change the payment method "
    'to Cash first if the shop is paying at the door.';

/// True when [serverText] is the backend's credit-order payment refusal.
bool isCreditOrderPayRefusal(String? serverText) {
  final text = (serverText ?? '').toLowerCase();
  return text.contains('is on credit (on account)') &&
      text.contains('payment cannot be registered');
}

/// The localized refusal for a given locale name ("ar", "en", ...).
String creditOrderPayRefusalFor(String localeName) =>
    localeName.toLowerCase().startsWith('ar')
        ? creditOrderPayRefusalAr
        : creditOrderPayRefusalEn;
