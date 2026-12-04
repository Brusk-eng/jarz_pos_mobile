import 'package:flutter/widgets.dart';

import '../../../data/studio_error.dart';
import '../../../shared/studio_error_text.dart';
import '../../../shared/studio_tr.dart';
import '../data/assistant_models.dart';
import '../state/assistant_notifier.dart';

/// Every text of the Assistant, English and Arabic side by side (`context.tr`,
/// the Studio's way for a screen's own copy). Each getter is one l10n key; all
/// carry the `studioAssistant` prefix.
class StudioAssistantStrings {
  const StudioAssistantStrings(this._c);
  final BuildContext _c;

  static StudioAssistantStrings of(BuildContext c) => StudioAssistantStrings(c);

  String _t(String en, String ar) => _c.tr(en, ar);

  // Screen chrome.
  String get studioAssistantTitle => _t('Assistant', 'المساعد');
  String get studioAssistantMore => _t('Assistant', 'المساعد');
  String get studioAssistantTodayTooltip =>
      _t('Assistant (talk or type)', 'المساعد (اتكلم أو اكتب)');
  String get studioAssistantHistoryTitle =>
      _t('Past conversations', 'المحادثات اللي فاتت');
  String get studioAssistantHistoryTooltip => _t('History', 'السجل');
  String get studioAssistantNewConversation =>
      _t('New conversation', 'محادثة جديدة');
  String get studioAssistantLoadFailed =>
      _t('The assistant did not load.', 'المساعد ما اتحمّلش.');
  String get studioAssistantRetry => _t('Try again', 'جرّب تاني');
  String get studioAssistantNotConfigured => _t(
    'The assistant is not set up on the server yet.',
    'المساعد لسه متظبطش على السيرفر.',
  );
  String get studioAssistantShadow => _t(
    'The Studio is not switched on yet: you can try the assistant, but Confirm will not save anything.',
    'الـ Studio لسه مش شغّال: ممكن تجرّب المساعد، بس التأكيد مش هيحفظ حاجة.',
  );

  // Empty state.
  String get studioAssistantGreeting => _t(
    'Tell me what to add. I make a draft, you check it and confirm.',
    'قولّي أضيف إيه. أنا بجهّز مسودة وانت تراجعها وتأكّد.',
  );
  String get studioAssistantTryAsking => _t('Try', 'جرّب');
  String get studioAssistantExampleIdea => _t(
    'Make a reel idea like this one with mango',
    'اعمل فكرة ريلز زي دي بالمانجو',
  );
  String get studioAssistantExampleTask => _t(
    'Task: edit the mango reel by Thursday, for the editor',
    'مهمة: مونتاج ريلز المانجو لحد الخميس',
  );
  String get studioAssistantExampleShoot => _t(
    'Shoot on Saturday at the studio, 5 shots',
    'تصوير السبت في الاستوديو، 5 لقطات',
  );
  String get studioAssistantExampleComment => _t(
    'The opening of the mango reel is slow at second 3',
    'افتتاحية ريلز المانجو بطيئة عند ثانية 3',
  );
  String get studioAssistantExampleAsk =>
      _t('What is waiting for me today?', 'إيه اللي مستنيني النهارده؟');

  // Composer.
  String get studioAssistantComposerHint =>
      _t('Type or tap the mic', 'اكتب أو دوس على المايك');
  String get studioAssistantSend => _t('Send', 'ابعت');
  String get studioAssistantMic =>
      _t('Record a voice note', 'سجّل رسالة صوتية');
  String get studioAssistantCamera => _t('Camera', 'الكاميرا');
  String get studioAssistantGallery => _t('Photos', 'الصور');
  String get studioAssistantRemovePhoto => _t('Remove photo', 'شيل الصورة');
  String get studioAssistantRecordingLabel => _t('Recording', 'بسجّل');
  String get studioAssistantRecordingSend => _t('Stop and send', 'وقّف وابعت');
  String get studioAssistantRecordingCancel =>
      _t('Cancel recording', 'امسح التسجيل');
  String get studioAssistantRecordingStop => _t('Stop', 'وقّف');
  String get studioAssistantModeTooltip => _t('What to do', 'عايز تعمل إيه');
  String get studioAssistantVoiceNote => _t('Voice note', 'رسالة صوتية');
  String studioAssistantPhotoCount(int n) =>
      _t(n == 1 ? '1 photo' : '$n photos', n == 1 ? 'صورة' : '$n صور');
  String get studioAssistantPhotosMax => _t(
    'That is the most photos for one message.',
    'ده أقصى عدد صور في الرسالة.',
  );

  // Mode sheet.
  String get studioAssistantModeSheetTitle =>
      _t('What do you want to do?', 'عايز تعمل إيه؟');
  String get studioAssistantKindAuto => _t('Auto', 'تلقائي');
  String get studioAssistantKindBriefing => _t('Briefing', 'الملخص');
  String kindLabel(String kind) => switch (kind) {
    StudioAssistantKind.idea => _t('Idea', 'فكرة'),
    StudioAssistantKind.task => _t('Task', 'مهمة'),
    StudioAssistantKind.taskDone => _t('Task done', 'مهمة خلصت'),
    StudioAssistantKind.shoot => _t('Shoot', 'تصوير'),
    StudioAssistantKind.shotNote => _t('Shot note', 'ملاحظة على شوت'),
    StudioAssistantKind.comment => _t('Comment on a cut', 'تعليق على نسخة'),
    StudioAssistantKind.reference => _t('Reference', 'مرجع'),
    StudioAssistantKind.ask => _t('Ask', 'اسأل'),
    StudioAssistantKind.briefing => _t('Briefing', 'الملخص'),
    StudioAssistantKind.study => _t('Study', 'تحليل'),
    StudioAssistantKind.pieceNew => _t('New piece', 'قطعة جديدة'),
    StudioAssistantKind.pieceEdit => _t('Edit a piece', 'تعديل قطعة'),
    StudioAssistantKind.pieceMove => _t('Move a piece', 'نقل قطعة'),
    StudioAssistantKind.postPlan => _t('Plan a post', 'تخطيط بوست'),
    StudioAssistantKind.postMove => _t('Move a post', 'نقل بوست'),
    StudioAssistantKind.postWont => _t("Post won't go out", 'بوست مش هينزل'),
    StudioAssistantKind.postPosted => _t('Mark posted', 'علّم إنه اتنشر'),
    StudioAssistantKind.resultsRead => _t('Enter results', 'سجّل النتايج'),
    StudioAssistantKind.shootEdit => _t('Edit a shoot', 'تعديل تصوير'),
    StudioAssistantKind.approve => _t('Approve a cut', 'وافق على نسخة'),
    StudioAssistantKind.sendBack => _t('Send a cut back', 'رجّع نسخة'),
    StudioAssistantKind.decide => _t('Answer a decision', 'جاوب على قرار'),
    StudioAssistantKind.ideaKeep => _t('Keep an idea', 'احتفظ بفكرة'),
    StudioAssistantKind.ideaDrop => _t('Drop an idea', 'سيب فكرة'),
    StudioAssistantKind.paid => _t('Paid', 'Paid'),
    StudioAssistantKind.caption => _t('Caption', 'كابشن'),
    StudioAssistantKind.script => _t('Script', 'سكريبت'),
    StudioAssistantKind.shotListFromRef => _t(
      'Shot list from a reference',
      'شوت ليست من مرجع',
    ),
    _ => kind,
  };

  // Mode sheet groups and phase 5.
  String groupTitle(String group) => switch (group) {
    'capture' => _t('Capture', 'سجّل'),
    'plan' => _t('Plan & move', 'خطّط وانقل'),
    'decide' => _t('Decide (Founder)', 'قرّر (المؤسس)'),
    'create' => _t('Create', 'اكتب'),
    _ => _t('Ask', 'اسأل'),
  };
  String get studioAssistantKindWeek => _t('Week review', 'مراجعة الأسبوع');
  String get studioAssistantNudgesTitle =>
      _t('Needs your attention', 'محتاج انتباهك');
  String get studioAssistantMorningBrief =>
      _t("Today's briefing", 'ملخص النهارده');
  String get studioAssistantMorningBriefHint => _t(
    'What is posting, waiting, shooting and overdue.',
    'إيه اللي نازل ومستني ومتصوّر ومتأخر.',
  );
  String get studioAssistantWeekBriefHint => _t(
    'The week in numbers and next week\'s plan.',
    'الأسبوع بالأرقام وخطة الأسبوع الجاي.',
  );
  String get studioAssistantSpeakerOn =>
      _t('Voice replies on', 'الرد بالصوت شغّال');
  String get studioAssistantSpeakerOff =>
      _t('Voice replies off', 'الرد بالصوت مقفول');

  // Second confirm (Founder kinds).
  String get studioAssistantSecondTitle => _t('Are you sure?', 'متأكد؟');
  String get studioAssistantSecondBody => _t(
    'This changes the Studio for the whole team. Confirm once more to go ahead.',
    'ده بيغيّر الـ Studio للفريق كله. أكّد مرة كمان عشان يتنفّذ.',
  );
  String get studioAssistantSecondYes => _t('Yes, do it', 'أيوه، نفّذ');
  String get studioAssistantCancel => _t('Cancel', 'إلغاء');
  String get studioAssistantReviewWaiting =>
      _t('Waiting for your review', 'مستني ريفيو منك');
  String studioAssistantReviewState(String? state) => switch (state) {
    'waiting' => studioAssistantReviewWaiting,
    'Approved' => _t('Already approved', 'اتوافق عليها'),
    'Fix' => _t('Already sent back', 'اترجّعت'),
    'not_in_review' => _t('Not in review', 'مش في الريفيو'),
    _ => '',
  };
  String get studioAssistantOpenVideo => _t('Open the video', 'افتح الفيديو');
  String get studioAssistantRecommended => _t('Recommended', 'المقترح');
  String get studioAssistantStaleHint => _t(
    'It changed after the card was made. Send the request again for a fresh card.',
    'اتغيّر بعد ما الكارت اتعمل. ابعت الطلب تاني عشان كارت جديد.',
  );
  String get studioAssistantPosting => _t(
    'Being posted right now. Check again in a moment.',
    'بيتنفّذ دلوقتي. بص تاني بعد شوية.',
  );
  String get studioAssistantNudgeGone => _t(
    'That reminder is no longer open. Ask me what you need.',
    'التنبيه ده مبقاش مفتوح. قولّي عايز إيه.',
  );
  String get studioAssistantCaptionLangHint =>
      _t('This caption is in English.', 'الكابشن ده بالإنجليزي.');
  String get studioAssistantCheckNumbers => _t(
    'Read from a screenshot: check EVERY number against the picture before you confirm.',
    'اتقرا من سكرين شوت: راجع كل رقم على الصورة قبل ما تأكّد.',
  );
  String get studioAssistantPickOption =>
      _t('Pick one caption, then edit it', 'اختار كابشن وبعدين عدّله');
  String get studioAssistantClaims => _t('Claims', 'Claims');
  String get studioAssistantCaptionEdit => _t('Caption', 'الكابشن');
  String get studioAssistantApproveAction => _t('Approve', 'وافق');
  String get studioAssistantSendBackAction => _t('Send back', 'رجّع');
  String get studioAssistantOpsLabel => _t('What to do', 'عايز تعمل إيه');
  String op(String op) => switch (op) {
    'update' => _t('Edit', 'تعديل'),
    'assign' => _t('Assign', 'تعيين'),
    'park' => _t('Park', 'أجّل'),
    'unpark' => _t('Unpark', 'رجّع من التأجيل'),
    'queue_add' => _t('Add to queue', 'ضيف للطابور'),
    'queue_remove' => _t('Remove from queue', 'شيل من الطابور'),
    'set_state' => _t('Set state', 'غيّر الحالة'),
    _ => op,
  };

  /// Field labels of the phase 2 to 5 cards, by draft key.
  String f(String key) {
    final e = _fields[key];
    return e == null ? key : _t(e.$1, e.$2);
  }

  static const _fields = <String, (String, String)>{
    'use': ('Use', 'الاستخدام'),
    'persona': ('Persona', 'الـ persona'),
    'situation': ('Situation', 'الموقف'),
    'layer': ('Layer', 'الطبقة'),
    'route': ('Route', 'المسار'),
    'note': ('Note', 'ملاحظة'),
    'why': ('Why', 'ليه'),
    'reason': ('Reason', 'السبب'),
    'to': ('Move to', 'انقل إلى'),
    'from_stage': ('Now in', 'دلوقتي في'),
    'channel': ('Channel', 'القناة'),
    'slot_time': ('Slot (date and time)', 'الميعاد (تاريخ وساعة)'),
    'from_slot': ('Now', 'دلوقتي'),
    'caption': ('Caption', 'الكابشن'),
    'posting_mode': ('Posting mode', 'طريقة النشر'),
    'link': ('Link to the post', 'لينك البوست'),
    'status': ('Status', 'الحالة'),
    'views': ('Views', 'المشاهدات'),
    'reach': ('Reach', 'الوصول'),
    'sends': ('Sends', 'الإرسال'),
    'shares': ('Shares', 'المشاركات'),
    'likes': ('Likes', 'اللايكات'),
    'comments_count': ('Comments', 'التعليقات'),
    'saves': ('Saves', 'الحفظ'),
    'hold3_pct': ('Hold at 3 s (%)', 'ثبات 3 ثواني (%)'),
    'avg_watch_s': ('Average watch (s)', 'متوسط المشاهدة (ث)'),
    'reel_len_s': ('Reel length (s)', 'طول الريل (ث)'),
    'question': ('Question', 'السؤال'),
    'answer': ('Answer', 'الإجابة'),
    'option': ('Option', 'الاختيار'),
    'text': ('Your answer', 'إجابتك'),
    'state': ('State', 'الحالة'),
    'round_code': ('Round', 'الجولة'),
    'ad_title': ('Ad', 'الإعلان'),
    'style': ('Style', 'الأسلوب'),
    'brief': ('Brief', 'البريف'),
    'opening': ('Opening', 'الافتتاحية'),
    'block': ('Beats', 'الفقرات'),
    'screen_ar': ('On screen (Arabic)', 'على الشاشة (عربي)'),
    'screen_en': ('On screen (English)', 'على الشاشة (إنجليزي)'),
    'length': ('Length', 'الطول'),
    'existing': ('What is there now', 'الموجود دلوقتي'),
    'reference': ('Reference', 'المرجع'),
    'edit_shot': ('Shot being edited', 'الشوت اللي بيتعدّل'),
    'new_shots': ('New shots', 'شوتس جديدة'),
    'post': ('Post', 'البوست'),
    'idea': ('Idea', 'الفكرة'),
    'version': ('Cut', 'النسخة'),
    'caption_lang': ('Caption language', 'لغة الكابشن'),
  };

  // Turns.
  String get studioAssistantYou => _t('You', 'انت');
  String get studioAssistantThinking =>
      _t('Working on it...', 'بشتغل عليها...');
  String get studioAssistantAnswerSources => _t('Read from', 'اتقرا من');
  String get studioAssistantNothingToday =>
      _t('Nothing waiting.', 'مفيش حاجة مستنية.');
  String get studioAssistantUnsupported =>
      _t('The assistant does not do that yet.', 'المساعد لسه مبيعملش ده.');
  String get studioAssistantDiscarded => _t('Discarded', 'اتمسحت');
  String get studioAssistantRequestFailedGeneric =>
      _t('That did not work.', 'ماحصلش.');
  String get studioAssistantOpen => _t('Open', 'افتح');
  String get studioAssistantNewRequest => _t('New request', 'طلب جديد');
  String get studioAssistantDone => _t('Saved', 'اتحفظ');
  String get studioAssistantAskBackReply => _t('Your answer', 'ردّك');

  // Cards.
  String get studioAssistantConfirm => _t('Confirm', 'أكّد');
  String get studioAssistantDiscard => _t('Discard', 'امسح');
  String get studioAssistantTryAgain => _t('Try again', 'جرّب تاني');
  String get studioAssistantCheckDraft => _t(
    'Check it, fix what is wrong, then confirm.',
    'راجعها وصلّح اللي غلط وبعدين أكّد.',
  );
  String get studioAssistantUploading =>
      _t('Uploading the screenshot...', 'برفع الصورة...');
  String get studioAssistantUploadFailed => _t(
    'The screenshot did not upload. Nothing was saved.',
    'الصورة ما اترفعتش. مفيش حاجة اتحفظت.',
  );
  String get studioAssistantScreenshotKept =>
      _t('Screenshot (uploaded on Confirm)', 'الصورة (بتترفع لما تأكّد)');
  String get studioAssistantScreenshotMissing => _t(
    'The screenshot is not here any more. Add a link or a note instead.',
    'الصورة مبقتش موجودة. حط لينك أو ملاحظة بداله.',
  );

  // Fields.
  String get studioAssistantFieldTitle => _t('Title', 'العنوان');
  String get studioAssistantFieldTitleAr =>
      _t('Arabic title', 'العنوان بالعربي');
  String get studioAssistantFieldHook =>
      _t('Hook (first seconds)', 'الهوك (أول ثواني)');
  String get studioAssistantFieldAngle => _t('Angle', 'الزاوية');
  String get studioAssistantFieldFormat => _t('Format', 'النوع');
  String get studioAssistantFieldFlavours => _t('Flavors', 'الـ flavors');
  String get studioAssistantFieldTask => _t('Task', 'المهمة');
  String get studioAssistantFieldAssignee => _t('Assigned to', 'على مين');
  String get studioAssistantFieldDue => _t('Due', 'الميعاد');
  String get studioAssistantFieldDueTime => _t('Time', 'الساعة');
  String get studioAssistantFieldPiece => _t('Piece', 'القطعة');
  String get studioAssistantFieldShoot => _t('Shoot', 'التصوير');
  String get studioAssistantFieldSkipped =>
      _t('Skipped, not done', 'اتخطّت، مش اتعملت');
  String get studioAssistantFieldDate => _t('Date', 'التاريخ');
  String get studioAssistantFieldPlace => _t('Place', 'المكان');
  String get studioAssistantFieldPeople =>
      _t('People on set', 'مين في التصوير');
  String get studioAssistantFieldKit => _t('Kit', 'المعدات');
  String get studioAssistantFieldNotes => _t('Notes', 'ملاحظات');
  String get studioAssistantFieldLead => _t('Leads the shoot', 'مسؤول التصوير');
  String get studioAssistantFieldShots => _t('Shots', 'اللقطات');
  String get studioAssistantFieldShotWhat => _t('What', 'إيه');
  String get studioAssistantFieldShotSetup => _t('Setup', 'السيتاب');
  String get studioAssistantFieldShotSeconds => _t('Seconds', 'ثواني');
  String get studioAssistantFieldShot => _t('Shot', 'الشوت');
  String get studioAssistantFieldNote => _t('Note', 'الملاحظة');
  String get studioAssistantFieldComment => _t('Comment', 'التعليق');
  String get studioAssistantFieldFrame =>
      _t('Slide number (stories, carousels)', 'رقم السلايد (ستوري، كاروسيل)');
  String get studioAssistantFieldUrl => _t('Link', 'اللينك');
  String get studioAssistantFieldBrand => _t('Brand', 'البراند');
  String get studioAssistantFieldText => _t('What it is', 'هي إيه');
  String get studioAssistantFieldWhy => _t('Why it is good', 'ليه حلوة');
  String get studioAssistantFieldTake => _t('What Jarz would do', 'هنعمل إيه');
  String get studioAssistantFieldMediaType => _t('Media', 'الميديا');
  String get studioAssistantAddTask => _t('Add a task', 'ضيف مهمة');
  String get studioAssistantAddShot => _t('Add a shot', 'ضيف لقطة');
  String get studioAssistantRemove => _t('Remove', 'شيل');
  String get studioAssistantNone => _t('None', 'مفيش');
  String get studioAssistantPick => _t('Pick', 'اختار');
  String get studioAssistantSearch => _t('Search', 'دوّر');
  String get studioAssistantNoResults => _t('Nothing found.', 'ملقيناش حاجة.');
  String get studioAssistantMe => _t('Me', 'أنا');

  // History.
  String get studioAssistantHistorySearchHint =>
      _t('Search conversations', 'دوّر في المحادثات');
  String get studioAssistantHistoryEmpty =>
      _t('No conversations yet.', 'لسه مفيش محادثات.');
  String get studioAssistantHistoryLoadMore => _t('Show more', 'اعرض أكتر');
  String get studioAssistantHistoryLoadFailed =>
      _t('The history did not load.', 'السجل ما اتحمّلش.');
  String get studioAssistantYesterday => _t('Yesterday', 'امبارح');
  String studioAssistantTurnCount(int n) =>
      _t(n == 1 ? '1 message' : '$n messages', n == 1 ? 'رسالة' : '$n رسايل');

  // Errors.
  String localError(AssistantLocalError e) => switch (e) {
    AssistantLocalError.micPermissionDenied => _t(
      'Allow the microphone to record.',
      'اسمح للمايك عشان تسجّل.',
    ),
    AssistantLocalError.recordingFailed => _t(
      'The recording did not work.',
      'التسجيل ماشتغلش.',
    ),
    AssistantLocalError.recordingTooShort => _t(
      'That was too short. Hold the note a bit longer.',
      'التسجيل قصير أوي. كمّل شوية.',
    ),
    AssistantLocalError.recordingEmpty => _t(
      'Nothing was recorded.',
      'مفيش صوت اتسجّل.',
    ),
    AssistantLocalError.audioTooLarge => _t(
      'The voice note is too big.',
      'الرسالة الصوتية كبيرة أوي.',
    ),
    AssistantLocalError.imageTooLarge => _t(
      'A photo is too big (5 MB at most).',
      'صورة كبيرة أوي (5 ميجا بالكتير).',
    ),
    AssistantLocalError.nothingToSend => _t(
      'Type something, record, or add a photo.',
      'اكتب حاجة أو سجّل أو ضيف صورة.',
    ),
    AssistantLocalError.uploadFailed => studioAssistantUploadFailed,
    AssistantLocalError.uploadTimeout => _t(
      'The screenshot upload took too long (are you offline?). Nothing was saved.',
      'رفع الصورة أخد وقت طويل (النت قاطع؟). مفيش حاجة اتحفظت.',
    ),
  };

  /// The text for any failure: ours, the server's own reason for a refusal
  /// (VALIDATION says what to fix), or the Studio's plain-words mapping.
  String errorText(Object? e) {
    if (e is AssistantLocalError) return localError(e);
    if (e is String) return e.isEmpty ? studioAssistantRequestFailedGeneric : e;
    if (e is StudioValidation && e.message.isNotEmpty) return e.message;
    return e == null
        ? studioAssistantRequestFailedGeneric
        : studioErrorMessage(e, ar: _c.isAr);
  }
}
