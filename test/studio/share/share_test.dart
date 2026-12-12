import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/data/fake/fake_studio_api.dart';
import 'package:jarz_pos/src/studio/data/models/studio_enums.dart';
import 'package:jarz_pos/src/studio/data/models/studio_models.dart';
import 'package:jarz_pos/src/studio/data/studio_file.dart';
import 'package:jarz_pos/src/studio/shared/save_files.dart';
import 'package:jarz_pos/src/studio/shared/share/studio_share.dart';
import 'package:jarz_pos/src/studio/shared/share/studio_share_platform.dart';

import '../more/more_test_utils.dart';

StudioMedia _media(String id, {MediaKind kind = MediaKind.image}) =>
    StudioMedia(
      id: id,
      kind: kind,
      thumbUrl: 'https://cdn.example.test/$id/thumb.jpg',
      feedUrl: 'https://cdn.example.test/$id/feed.jpg',
      url: 'https://cdn.example.test/$id/main.jpg',
    );

class _Platform implements StudioSharePlatform {
  _Platform({
    this.web = false,
    this.canShare = true,
    List<StudioShareResult>? results,
  }) : results = results ?? [StudioShareResult.shared];

  final bool web;
  final bool canShare;
  final List<StudioShareResult> results;
  final shares = <List<String>>[];
  final captions = <String?>[];
  final saved = <String>[];
  final copied = <String>[];

  @override
  bool get isWeb => web;

  @override
  bool supportsFileShare({required bool video}) => canShare;

  @override
  Future<StudioShareResult> share(
    List<StudioFile> files, {
    String? caption,
  }) async {
    shares.add([for (final f in files) f.name]);
    captions.add(caption);
    return results.length > 1 ? results.removeAt(0) : results.first;
  }

  @override
  Future<bool> saveFile(StudioFile file) async {
    saved.add(file.name);
    return web;
  }

  @override
  Future<void> copyText(String text) async => copied.add(text);
}

Future<void> _pump(
  WidgetTester tester,
  Widget child,
  _Platform platform, {
  List<Uri>? opened,
  FakeStudioApi? api,
}) => pumpMore(
  tester,
  Scaffold(body: SingleChildScrollView(child: child)),
  api: api,
  opened: opened,
  overrides: [studioSharePlatformProvider.overrideWithValue(platform)],
);

void main() {
  test('the file name comes from Content-Disposition', () {
    expect(
      fileNameFromDisposition('attachment; filename="Box_1.jpg"', 'x'),
      'Box_1.jpg',
    );
    expect(
      fileNameFromDisposition("attachment; filename*=UTF-8''a%20b.mp4", 'x'),
      'a b.mp4',
    );
    expect(fileNameFromDisposition(null, 'MED-1'), 'MED-1');
  });

  group('Share', () {
    testWidgets(
      'a carousel shares every slide in order and copies the caption',
      (tester) async {
        final p = _Platform();
        final api = FakeStudioApi(delay: Duration.zero);
        final files = [for (var i = 1; i <= 3; i++) _media('MED-$i')];
        await _pump(
          tester,
          SaveFilesBar(files: files, caption: 'Layer after layer'),
          p,
          api: api,
        );
        await tester.tap(find.byKey(const ValueKey('share-button')));
        await tester.pumpAndSettle();
        expect(p.shares.single, ['MED-1.png', 'MED-2.png', 'MED-3.png']);
        expect(p.captions.single, 'Layer after layer');
        expect(api.fileRequests, ['MED-1', 'MED-2', 'MED-3']);
        expect(find.textContaining('Caption copied'), findsOneWidget);
      },
    );

    testWidgets('an EN/AR pair asks which language and shares only that one', (
      tester,
    ) async {
      final p = _Platform();
      final items = [
        ShareItem(_media('EN-1'), lang: StudioLang.en),
        ShareItem(_media('EN-2'), lang: StudioLang.en),
        ShareItem(_media('AR-1'), lang: StudioLang.ar),
        ShareItem(_media('AR-2'), lang: StudioLang.ar),
      ];
      await _pump(
        tester,
        SaveFilesBar(
          files: [for (final i in items) i.media],
          caption: 'c',
          shareItems: items,
        ),
        p,
      );
      await tester.tap(find.byKey(const ValueKey('share-button')));
      await tester.pumpAndSettle();
      expect(p.shares, isEmpty);
      await tester.tap(find.byKey(const ValueKey('share-lang-ar')));
      await tester.pumpAndSettle();
      expect(p.shares.single, ['AR-1.png', 'AR-2.png']);
    });

    testWidgets('Both languages go in one share, Arabic slides first', (
      tester,
    ) async {
      final p = _Platform();
      final items = [
        ShareItem(_media('EN-1'), lang: StudioLang.en),
        ShareItem(_media('AR-1'), lang: StudioLang.ar),
      ];
      await _pump(
        tester,
        SaveFilesBar(
          files: [for (final i in items) i.media],
          caption: 'c',
          shareItems: items,
        ),
        p,
      );
      await tester.tap(find.byKey(const ValueKey('share-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('share-lang-both')));
      await tester.pumpAndSettle();
      expect(p.shares.single, ['AR-1.png', 'EN-1.png']);
      expect(p.captions.single, 'c');
    });

    test('shareMedia: one language, or both with Arabic first', () {
      final items = [
        ShareItem(_media('EN-1'), lang: StudioLang.en),
        ShareItem(_media('ANY'), lang: null),
        ShareItem(_media('AR-1'), lang: StudioLang.ar),
        ShareItem(_media('EN-2'), lang: StudioLang.en),
        ShareItem(_media('AR-2'), lang: StudioLang.ar),
      ];
      List<String> ids(List<StudioMedia> m) => [for (final x in m) x.id];
      expect(shareHasLanguages(items), isTrue);
      expect(
        shareHasLanguages([ShareItem(_media('a'), lang: StudioLang.en)]),
        isFalse,
      );
      expect(ids(shareMedia(items)), ['ANY', 'AR-1', 'AR-2', 'EN-1', 'EN-2']);
      expect(ids(shareMedia(items, only: StudioLang.en)), [
        'EN-1',
        'ANY',
        'EN-2',
      ]);
      expect(ids(shareMedia(items, only: StudioLang.ar)), [
        'ANY',
        'AR-1',
        'AR-2',
      ]);
    });

    testWidgets('a browser that refuses the late share gets a Share now tap', (
      tester,
    ) async {
      final p = _Platform(
        results: [StudioShareResult.needsTap, StudioShareResult.shared],
      );
      final api = FakeStudioApi(delay: Duration.zero);
      await _pump(
        tester,
        SaveFilesBar(files: [_media('MED-1')], caption: 'c'),
        p,
        api: api,
      );
      await tester.tap(find.byKey(const ValueKey('share-button')));
      await tester.pumpAndSettle();
      expect(find.text('Share now'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('share-button')));
      await tester.pumpAndSettle();
      expect(p.shares.length, 2);
      expect(api.fileRequests, ['MED-1']); // read once, shared twice
      expect(find.text('Share'), findsOneWidget);
    });

    testWidgets(
      'where files cannot be shared it saves them and copies the caption',
      (tester) async {
        final p = _Platform(web: true, canShare: false);
        await _pump(
          tester,
          SaveFilesBar(
            files: [_media('MED-1'), _media('MED-2')],
            caption: 'hello',
          ),
          p,
        );
        expect(find.text('Download and copy caption'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('share-button')));
        await tester.pumpAndSettle();
        expect(p.shares, isEmpty);
        expect(p.copied, ['hello']);
        expect(p.saved, ['MED-1.png', 'MED-2.png']);
        expect(find.textContaining('Files saved'), findsOneWidget);
      },
    );

    testWidgets('no caption: nothing is copied and no caption toast shows', (
      tester,
    ) async {
      final p = _Platform();
      await _pump(tester, SaveFilesBar(files: [_media('MED-1')]), p);
      await tester.tap(find.byKey(const ValueKey('share-button')));
      await tester.pumpAndSettle();
      expect(p.shares.single, ['MED-1.png']);
      expect(find.textContaining('Caption copied'), findsNothing);
    });
  });

  group('Save', () {
    testWidgets('on the web it is a real file download with the server name', (
      tester,
    ) async {
      final p = _Platform(web: true);
      final opened = <Uri>[];
      await _pump(
        tester,
        SaveFilesBar(files: [_media('MED-1'), _media('MED-2')]),
        p,
        opened: opened,
      );
      await tester.tap(find.byKey(const ValueKey('save-media-all')));
      await tester.pumpAndSettle();
      expect(p.saved, ['MED-1.png', 'MED-2.png']);
      expect(opened, isEmpty); // nothing opened in a tab
    });

    testWidgets('in the app it opens the signed link, as before', (
      tester,
    ) async {
      final p = _Platform();
      final opened = <Uri>[];
      await _pump(
        tester,
        SaveFilesBar(files: [_media('MED-1')]),
        p,
        opened: opened,
      );
      await tester.tap(find.byKey(const ValueKey('save-media-0')));
      await tester.pumpAndSettle();
      expect(p.saved, isEmpty);
      expect(opened, hasLength(1));
    });
  });
}
