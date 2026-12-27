import 'package:flutter/widgets.dart';

import '../../data/models/studio_enums.dart';

/// Texts of Campaigns (Library > Campaigns). English and Arabic side by side;
/// the Arabic is short Egyptian wording. Product words people say in English
/// stay English.
class CampaignsStrings {
  const CampaignsStrings._(this.ar);
  final bool ar;

  static const en = CampaignsStrings._(false);
  static const arabic = CampaignsStrings._(true);

  static CampaignsStrings of(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar' ? arabic : en;

  String tr(String en, String ar) => this.ar ? ar : en;

  // The switch in the Library header.
  String get sectionPieces => tr('Pieces', 'القطع');
  String get sectionCampaigns => tr('Campaigns', 'الحملات');
  String get campaign => tr('Campaign', 'حملة');
  String get round => tr('Round', 'جولة');
  String roundN(int n) => tr('Round $n', 'جولة $n');
  String get allRounds => tr('All', 'الكل');

  // The list.
  String get active => tr('Active', 'شغّالة');
  String get done => tr('Done', 'خلصت');
  String get allKinds => tr('All kinds', 'كل الأنواع');
  String get kindLabel => tr('Kind', 'النوع');
  String get searchHint => tr('Search campaigns', 'دوّر في الحملات');
  String get searchClear => tr('Clear search', 'امسح البحث');
  String get emptyActive =>
      tr('No active campaigns.', 'مفيش حملات شغّالة دلوقتي.');
  String get emptyDone => tr('No finished campaigns.', 'مفيش حملات خلصت.');
  String get emptyFiltered =>
      tr('No campaign matches.', 'مفيش حملة بالشكل ده.');
  String piecesCount(int n) => tr(n == 1 ? '1 piece' : '$n pieces', 'قطع: $n');
  String get onHoldNoDate => tr('On hold: no date', 'مستني ميعاد');
  String waitingForYou(int n) =>
      tr('$n waiting for you', n == 1 ? 'واحدة مستنياك' : '$n مستنيينك');
  String approvedOf(int a, int n) => tr('$a of $n approved', '$a من $n اتوافق');

  String kind(String wire) => switch (wire) {
    'Launch' => tr('Launch', 'إطلاق'),
    'Tease' => tr('Tease', 'تشويق'),
    'Shoot batch' => tr('Shoot batch', 'دفعة تصوير'),
    'Series season' => tr('Series season', 'موسم سلسلة'),
    'Seasonal' => tr('Seasonal', 'موسمية'),
    'One-offs' => tr('One-offs', 'قطع منفردة'),
    _ => wire,
  };

  String status(String? wire) => switch (wire) {
    'Making' => tr('Making', 'بتتعمل'),
    'In review' => tr('In review', 'في المراجعة'),
    'Ready' => tr('Ready', 'جاهزة'),
    'Live' => tr('Live', 'شغّالة على الأرض'),
    'Done' => tr('Done', 'خلصت'),
    _ => wire ?? '',
  };

  // Detail.
  String get newCampaign => tr('New campaign', 'حملة جديدة');
  String get facts => tr('Facts', 'تفاصيل');
  String get flavour => tr('Flavour', 'الـ flavor');
  String get owner => tr('Owner', 'المسؤول');
  String get approvedLabel => tr('Approved', 'اتوافق عليها');
  String get postedLabel => tr('Posted', 'اتنشرت');
  String get inAdsLabel => tr('In ads', 'في الإعلانات');
  String get driveFolder => tr('Drive folder', 'فولدر الـ Drive');
  String get driveFolderCopied => tr('Folder copied', 'اتنسخ');
  String get copyFolder => tr('Copy folder', 'انسخ الفولدر');
  String get note => tr('Note', 'ملاحظة');
  String get launchLabel => tr('Launch', 'الإطلاق');
  String get noPieces =>
      tr('No pieces in this campaign yet.', 'لسه مفيش قطع في الحملة دي.');
  String get noPiecesInRound =>
      tr('No pieces in this round.', 'مفيش قطع في الجولة دي.');
  String get noIdea => tr('Other pieces', 'قطع تانية');
  String reviewThis(int n) =>
      tr('Review this campaign ($n)', 'راجع الحملة ($n)');
  String get edit => tr('Edit', 'تعديل');
  String get back => tr('Back', 'ارجع');
  String get closeCampaign => tr('Close campaign', 'اقفل الحملة');
  String get reopen => tr('Reopen', 'افتحها تاني');
  String get gone =>
      tr('This campaign is no longer there.', 'الحملة دي مش موجودة تاني.');

  // The step strip.
  String step(StudioCampaignStatus s) => status(s.wire);

  // Piece status lines.
  String get pieceWaiting => tr('Waiting for you', 'مستنياك');
  String get pieceApproved => tr('Approved', 'اتوافق عليها');
  String get pieceSentBack => tr('Sent back', 'اترجعت للتعديل');
  String get piecePosted => tr('Posted', 'اتنشرت');
  String get pieceInAds => tr('In ads', 'في الإعلانات');
  String get pieceParked => tr('Not used', 'متستخدمش');
  String get pieceInProgress => tr('In progress', 'بتتعمل');

  // Quick look.
  String get details => tr('Details', 'التفاصيل');
  String playPiece(String title) => tr('Open $title', 'افتح $title');
  String slideOf(int i, int n) => tr('slide $i of $n', 'صورة $i من $n');

  // Close dialog.
  String get closeTitle => tr('Close this campaign?', 'تقفل الحملة دي؟');
  String get closeBody => tr(
    'It moves to Done. You can open it again later.',
    'هتروح لـ خلصت، وتقدر تفتحها تاني بعدين.',
  );
  String get markRestNotUsed =>
      tr('Mark the rest Not used', 'علّم الباقي مش مستخدم');
  String get markRestHint => tr(
    'Pieces that are not posted and not in ads are parked as Not used.',
    'القطع اللي ما اتنشرتش وما فيش لها إعلان هتتعلّم مش مستخدمة.',
  );
  String get cancel => tr('Cancel', 'إلغاء');
  String get confirmClose => tr('Close campaign', 'اقفل الحملة');
  String get closedDone => tr('Campaign closed.', 'الحملة اتقفلت.');
  String get reopenedDone =>
      tr('Campaign opened again.', 'الحملة اتفتحت تاني.');

  // New / edit form.
  String get topic => tr('Topic', 'الموضوع');
  String get pickTopic => tr('Pick a topic', 'اختار موضوع');
  String get pickKind => tr('Pick a kind', 'اختار نوع');
  String get optional => tr('optional', 'اختياري');
  String get launchMoment => tr('Launch moment', 'ميعاد الإطلاق');
  String get none => tr('None', 'من غير');
  String get noteHint => tr('One line on the goal', 'سطر عن الهدف');
  String get create => tr('Create campaign', 'اعمل الحملة');
  String get save => tr('Save', 'احفظ');
  String get createdDone => tr('Campaign created.', 'الحملة اتعملت.');
  String get savedDone => tr('Saved.', 'اتحفظ.');
  String get similarTitle =>
      tr('Add to this one instead?', 'تضيف عليها بدل كده؟');
  String get similarBody => tr(
    'A campaign with this topic and kind is already open.',
    'فيه حملة مفتوحة بنفس الموضوع والنوع.',
  );
  String get openThis => tr('Open this one', 'افتحها');
  String get createNewOne => tr('Create a new one', 'اعمل واحدة جديدة');
  String get editTitle => tr('Edit campaign', 'تعديل الحملة');

  // Campaign on pieces.
  String get movePiece => tr('Move to another campaign', 'انقلها لحملة تانية');
  String get noCampaign => tr('No campaign', 'من غير حملة');
  String get moved => tr('Moved.', 'اتنقلت.');
  String campaignChip(String title) => tr('Campaign: $title', 'حملة: $title');
  String get removeFilter => tr('Show every piece', 'اعرض كل القطع');
  String get pickCampaign => tr('Pick a campaign', 'اختار حملة');
}
