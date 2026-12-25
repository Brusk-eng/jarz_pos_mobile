// Visual harness for the Send to Branches matrix. Skipped unless SHOTS_DIR is
// set, because it writes PNGs outside the repo:
//
//   SHOTS_DIR=C:/ERPNext/.scratch/send-to-branch-matrix-shots \
//     flutter test test/features/replenishment/presentation/replenishment_matrix_shots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'replenishment_matrix_fixture.dart';

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final present = paths.where((p) => File(p).existsSync()).toList();
    if (present.isEmpty) return;
    final loader = FontLoader(family);
    for (final p in present) {
      loader.addFont(Future.value(File(p).readAsBytesSync().buffer.asByteData()));
    }
    await loader.load();
  }

  final root = Platform.environment['FLUTTER_ROOT'] ?? 'C:/dev/flutter';
  final mf = '$root/bin/cache/artifacts/material_fonts';
  await load('Roboto', [
    '$mf/roboto-regular.ttf',
    '$mf/roboto-medium.ttf',
    '$mf/roboto-bold.ttf',
  ]);
  await load('MaterialIcons', ['$mf/materialicons-regular.otf']);
  await load('Inter', [
    'assets/fonts/Inter-Regular.ttf',
    'assets/fonts/Inter-Bold.ttf',
  ]);
  await load('Tajawal', [
    'assets/fonts/Tajawal-Regular.ttf',
    'assets/fonts/Tajawal-Bold.ttf',
  ]);
}

void main() {
  final dir = Platform.environment['SHOTS_DIR'];
  setUpAll(_loadFonts);

  Future<void> shot(
    WidgetTester tester,
    String name,
    Size size,
    Locale locale,
  ) async {
    final key = GlobalKey();
    await pumpMatrix(
      tester,
      size: size,
      branchNames: const ['Nasr city', 'Dokki', '6th of October'],
      locale: locale,
      boundaryKey: key,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: locale.languageCode == 'ar' ? 'Tajawal' : 'Inter',
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      ),
    );
    // Edit a few cells (linked +/-), then tick Dokki.
    final plus = find.byIcon(Icons.add_circle_outline);
    await tester.tap(plus.at(0));
    await tester.pumpAndSettle();
    await tester.tap(plus.at(1));
    await tester.pumpAndSettle();
    await tester.tap(plus.at(4));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).at(2));
    await tester.pumpAndSettle();
    Future<void> save(String file) => tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$file.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    await save(name);
    // The carton pop-up of the second branch, opened from its column.
    await tester.tap(find.byKey(const ValueKey('branch-cartons-WH1 - J')));
    await tester.pumpAndSettle();
    await save('${name}_cartons');
  }

  testWidgets('phone en', (t) => shot(t, '360x800_en', const Size(360, 800), const Locale('en')),
      skip: dir == null);
  testWidgets('phone ar', (t) => shot(t, '360x800_ar_rtl', const Size(360, 800), const Locale('ar')),
      skip: dir == null);
  testWidgets('tablet en', (t) => shot(t, '1024x768_en', const Size(1024, 768), const Locale('en')),
      skip: dir == null);
}
