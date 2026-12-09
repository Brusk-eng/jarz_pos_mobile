import 'package:flutter/material.dart';

/// Arabic + English strings for the "courier says the customer is elsewhere"
/// part of the Courier Alerts screen.
///
/// Kept in Dart on purpose instead of the `.arb` files: an `.arb` edit
/// regenerates the localisation classes, which forces a full APK release to
/// every staff phone, while this file ships as a Shorebird patch.
class CourierAlertLocationLabels {
  const CourierAlertLocationLabels._(this.isArabic);

  /// Chooses the language from the surrounding [Localizations].
  factory CourierAlertLocationLabels.of(BuildContext context) =>
      CourierAlertLocationLabels._(
        (Localizations.maybeLocaleOf(context)?.languageCode ?? 'en') == 'ar',
      );

  /// For tests and callers that only have a language code.
  factory CourierAlertLocationLabels.forLanguage(String languageCode) =>
      CourierAlertLocationLabels._(languageCode.startsWith('ar'));

  final bool isArabic;

  String _t(String en, String ar) => isArabic ? ar : en;

  String get typeName => _t('Customer location differs', 'موقع العميل مختلف');

  String get savedPin => _t('Saved location', 'الموقع المحفوظ');

  String get deliverySpot => _t('Delivery spot', 'مكان التسليم');

  String get useAsNewLocation =>
      _t("Use as customer's new location", 'استخدمه كموقع جديد للعميل');

  String get confirmTitle =>
      _t("Update customer's location?", 'تحديث موقع العميل؟');

  String get confirmAction => _t('Update location', 'تحديث الموقع');

  String get cancel => _t('Cancel', 'إلغاء');

  String get applied =>
      _t("Customer's location updated", 'تم تحديث موقع العميل');

  String get noSavedPin => _t('No saved location yet', 'لا يوجد موقع محفوظ');

  String confirmBody(String target) => _t(
    'The delivery spot will replace the saved location of $target.',
    'سيحل مكان التسليم محل الموقع المحفوظ لـ $target.',
  );

  String distance(double meters) {
    if (meters >= 1000) {
      final km = (meters / 1000).toStringAsFixed(1);
      return _t('$km km apart', 'يبعدان $km كم');
    }
    final m = meters.round();
    return _t('$m m apart', 'يبعدان $m م');
  }

  String accuracy(double meters) {
    final m = meters.round();
    return _t('GPS accuracy $m m', 'دقة GPS $m م');
  }

  String pinSource(String? source) {
    final raw = (source ?? '').trim();
    if (raw.isEmpty) return _t('Source unknown', 'المصدر غير معروف');
    final label = switch (raw) {
      'customer_pin' => _t('Customer shared pin', 'موقع شاركه العميل'),
      'pos_link' => _t('Pasted map link', 'رابط خريطة'),
      'manual_override' => _t('Set by a manager', 'حدده مدير'),
      _ => raw,
    };
    return _t('Saved location source: $label', 'مصدر الموقع المحفوظ: $label');
  }
}
