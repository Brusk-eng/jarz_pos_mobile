import 'package:flutter/widgets.dart';

import '../../core/api/staff_api.dart';
import '../../core/l10n/staff_strings.dart';

/// Arabic + English text for the backend refusal codes the staff screens meet.
/// Returns null when [code] is unknown so the caller can fall back to the
/// English backend message.
String? staffCodeText(BuildContext context, String? code) {
  switch (code) {
    case 'PAYING_ACCOUNT_REQUIRED':
      return tr(context, 'Pick the account the money is paid from.',
          'اختار الحساب اللي هيتدفع منه.');
    case 'ROSTER_REFUSED':
      return tr(
          context,
          'The roster does not allow this day off (the branch is short of staff).',
          'الجدول مش مسمح بالإجازة دي (الفرع محتاج ناس في اليوم ده).');
    case 'OVERLAP':
      return tr(context, 'You already have a request that overlaps these dates.',
          'عندك طلب تاني متداخل مع التواريخ دي.');
    case 'NOT_PENDING':
    case 'ALREADY_DECIDED':
      return tr(context, 'This request was already decided.',
          'الطلب ده اتقرر فيه قبل كده.');
    case 'NOT_ALLOWED':
    case 'FORBIDDEN':
      return tr(context, 'You are not allowed to do this.',
          'مش مسموح لك تعمل ده.');
    case 'BAD_AMOUNT':
    case 'INVALID_AMOUNT':
      return tr(context, 'Enter a valid amount.', 'اكتب مبلغ صحيح.');
    case 'REASON_REQUIRED':
      return tr(context, 'Write the reason.', 'اكتب السبب.');
    case 'ALREADY_PENDING':
      return tr(context, 'You already have a pending request of this kind.',
          'عندك طلب لسه مستني الرد.');
    case 'PAST_DATE':
      return tr(context, 'You cannot ask for a day in the past.',
          'مينفعش تطلب يوم عدّى.');
    case 'RANGE_TOO_LARGE':
      return tr(context, 'That range is too long.', 'الفترة دي طويلة قوي.');
    case 'SELF_APPROVAL':
      return tr(context, 'You cannot approve your own request.',
          'مينفعش توافق على طلبك انت.');
    case 'NOT_APPROVER':
      return tr(context, 'Only approvers can do this.',
          'الموافقة دي للمسؤولين بس.');
    case 'NOT_OWN_REQUEST':
      return tr(context, 'This is not your request.', 'الطلب ده مش بتاعك.');
    case 'TRANSITION_NOT_ALLOWED':
      return tr(context, 'You cannot move the task there.',
          'مينفعش تنقل المهمة للحالة دي.');
    case 'OPEN_SUBTASKS':
      return tr(context, 'Finish the subtasks first.',
          'خلّص المهام الفرعية الأول.');
    case 'TASK_LOCKED':
      return tr(context, 'This task is locked.', 'المهمة دي مقفولة.');
    case 'EXPIRED':
      return tr(context, 'All days of this request are already in the past.',
          'كل أيام الطلب عدّت.');
    case 'INVALID_SALARY_MONTH':
      return tr(context, 'Pick the current month or one of the last 3.',
          'اختار الشهر الحالي أو واحد من آخر ٣ شهور.');
    case 'NOT_FOUND':
      return tr(context, 'Not found. It may have been removed.',
          'مش موجود. ممكن يكون اتمسح.');
    case 'TEXT_REQUIRED':
      return tr(context, 'Write the note first.', 'اكتب الملاحظة الأول.');
    case 'NO_EMPLOYEE':
      return tr(context, 'Your account is not linked to an employee.',
          'حسابك مش مربوط بموظف.');
    case 'BAD_DATE':
    case 'BAD_RANGE':
    case 'INVALID_DATES':
      return tr(context, 'Check the dates.', 'راجع التواريخ.');
  }
  return null;
}

/// A user-facing message for a `{ok:false}` result map or a thrown error.
String staffErrorText(BuildContext context, Object error) {
  String? code;
  String? message;
  if (error is StaffApiException) {
    code = error.code;
    message = error.message;
  } else if (error is Map) {
    code = error['code']?.toString();
    message = error['message']?.toString();
  }
  final mapped = staffCodeText(context, code);
  if (mapped != null) return mapped;
  if (message != null && message.isNotEmpty) return message;
  return tr(context, 'Something went wrong. Try again.',
      'حصلت مشكلة. جرّب تاني.');
}
