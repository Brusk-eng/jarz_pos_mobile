import 'package:flutter/widgets.dart';

/// Inline bilingual text for this feature (the shared .arb files are not
/// touched). Arabic when the app locale is Arabic, English otherwise.
bool isArabic(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ar';

String tr(BuildContext context, String en, String ar) =>
    isArabic(context) ? ar : en;
