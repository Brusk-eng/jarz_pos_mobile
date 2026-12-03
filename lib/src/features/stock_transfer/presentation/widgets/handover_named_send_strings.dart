import 'package:flutter/widgets.dart';

/// The "I sent out, to a named branch" strings, in both languages.
///
/// Kept beside the feature rather than in the `.arb` files (the shortage-fix
/// strings do the same): this ships as a Dart-only Shorebird patch, while any
/// `.arb` change forces a full APK.
class HandoverNamedSendStrings {
  HandoverNamedSendStrings.of(BuildContext context)
    : _ar = Localizations.localeOf(context).languageCode == 'ar';

  /// For tests and callers without a [BuildContext].
  const HandoverNamedSendStrings.forLanguage(String languageCode)
    : _ar = languageCode == 'ar';

  final bool _ar;

  // ── "I sent out": the destination choice ────────────────────────────────

  String get destinationTitle => _ar ? 'راحت فين؟' : 'Where did it go?';

  String get unknownChip => _ar ? 'مش عارف' : "I don't know";

  String get unknownHint => _ar
      ? 'المدير هيطابقها مع الفرع اللي استلمها.'
      : 'A manager will match it with the branch that received it.';

  String namedHint(String destination) => _ar
      ? '$destination هو اللي هيأكد الاستلام، ومش محتاج مدير.'
      : '$destination confirms it. No manager needed.';

  String get chooseFirst =>
      _ar ? 'اختار راحت فين عشان تبعت.' : 'Choose where it went to send.';

  String reviewHeaderNamed(String destination) =>
      _ar ? 'بعتّ لـ $destination:' : 'You sent out to $destination:';

  String reviewHintNamed(String mySide, String destination) => _ar
      ? 'البضاعة دي بتخرج من $mySide دلوقتي وتبقى في الطريق لحد ما $destination يأكد الاستلام.'
      : 'This stock leaves $mySide now and goes to In Transit until '
            '$destination confirms it.';

  String sentNamedSnack(String destination) => _ar
      ? 'اتبعت لـ $destination — $destination هو اللي هيأكد'
      : 'Sent to $destination — $destination confirms it';

  // ── The destination branch's list ───────────────────────────────────────

  String sentYou(String sender) =>
      _ar ? '$sender بعتلك:' : '$sender sent you …';

  String get confirmReceived => _ar ? 'تأكيد الاستلام' : 'Confirm received';

  String get notOurs => _ar ? 'مش بتاعتنا' : 'Not ours';

  String receivedMoved(String branch) => _ar
      ? 'تم الاستلام — المخزون اتنقل لـ $branch'
      : 'Received — stock moved to $branch';

  String get declineTitle => _ar ? 'البضاعة دي مش بتاعتكم؟' : 'Not ours?';

  String get declineBody => _ar
      ? 'البضاعة هتفضل في الطريق والمدير هيطابقها.'
      : 'The stock stays in transit and a manager will match it.';

  String get declineReasonHint =>
      _ar ? 'السبب (اختياري)' : 'Reason (optional)';

  String get declinedSnack =>
      _ar ? 'تمام. المدير هيطابقها.' : 'Done. A manager will match it.';

  // ── Sender's list and the manager board ─────────────────────────────────

  String route(String from, String to) =>
      _ar ? 'من $from لـ $to' : '$from → $to';

  String waitingFor(String destination) =>
      _ar ? 'مستنية $destination' : 'Waiting for $destination';
}
