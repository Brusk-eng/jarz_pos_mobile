/// Arabic + English text for every `check` refusal code.
class CheckinMsg {
  const CheckinMsg(this.en, this.ar);
  final String en;
  final String ar;
  String of(bool arabic) => arabic ? ar : en;
}

String _m(double? d) => d == null ? '' : ' (${d.round()} m)';

/// [serverMessage] is shown for codes the app cannot explain better itself
/// (OTHER / unknown): the server text is never swallowed.
CheckinMsg checkinErrorMessage(
  String? code, {
  String? serverMessage,
  double? distanceM,
  String? branch,
}) {
  final server = (serverMessage ?? '').trim();
  switch (code) {
    case 'NO_EMPLOYEE':
      return const CheckinMsg(
        'Your account is not linked to an employee.',
        'حسابك مش مربوط بموظف.',
      );
    case 'CHECKIN_DISABLED':
      return const CheckinMsg(
        'Check-in from the phone is turned off.',
        'التسجيل من الموبايل مقفول حاليًا.',
      );
    case 'NO_LOCATION':
      return const CheckinMsg(
        'Your location was not received. Turn on location and try again.',
        'مستلمناش موقعك. افتح الموقع (GPS) وجرّب تاني.',
      );
    case 'NOT_ROSTERED':
      return CheckinMsg(
        'You are not on the roster today, so you cannot check in.',
        'مفيش لك شيفت النهارده في الجدول، فمينفعش تسجّل حضور.',
      );
    case 'DAY_OFF':
      return const CheckinMsg(
        'Today is your day off, so you cannot check in.',
        'النهارده يوم إجازتك، فمينفعش تسجّل حضور.',
      );
    case 'OUT_OF_RANGE':
      return CheckinMsg(
        'You are too far from ${branch ?? 'the branch'}${_m(distanceM)}. Get closer and try again.',
        'إنت بعيد عن ${branch ?? 'الفرع'}${_m(distanceM)}. قرّب وجرّب تاني.',
      );
    case 'TOO_SOON':
      return CheckinMsg(
        'You just checked in. Press Check out when your shift ends.',
        'لسه مسجّل حضور حالًا. اضغط انصراف لما شيفتك يخلص.',
      );
    case 'CLOCK_SKEW':
      return const CheckinMsg(
        'Your phone clock is off. Fix the date and time, then try again.',
        'ساعة موبايلك مش مظبوطة. اظبط التاريخ والوقت وجرّب تاني.',
      );
    default:
      if (server.isNotEmpty) return CheckinMsg(server, server);
      return const CheckinMsg(
        'Could not record this. Try again.',
        'معرفناش نسجّل. جرّب تاني.',
      );
  }
}

/// A server message is appended under the mapped one when it adds information.
bool shouldShowServerText(String? code, String? serverMessage) =>
    (serverMessage ?? '').trim().isNotEmpty &&
    (code == null || code == 'OTHER' || code == 'NOT_ROSTERED' || code == 'DAY_OFF');
