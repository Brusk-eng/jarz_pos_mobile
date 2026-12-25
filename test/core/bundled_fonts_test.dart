import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Flutter reads `fonts:` only from the `flutter:` section and says nothing
/// about one placed elsewhere. It sat under `flutter_native_splash:` from
/// April to December 2026: phones hid it with their own fonts, and the web app
/// sent shops statements with boxes instead of Arabic.
void main() {
  test('every bundled font is registered under flutter:, and its files exist', () {
    final lines = File('pubspec.yaml').readAsLinesSync();
    final start = lines.indexOf('flutter:');
    expect(start, isNonNegative);
    final section = lines
        .skip(start + 1)
        .takeWhile((l) => l.isEmpty || l.startsWith(' ') || l.startsWith('#'))
        .toList();
    expect(section, contains('  fonts:'), reason: 'fonts: must be inside the flutter: section');
    for (final family in ['Inter', 'Tajawal', 'DMSerifDisplay']) {
      expect(section, contains('    - family: $family'));
    }
    final files = section.map((l) => RegExp(r'- asset: (\S+)').firstMatch(l)?.group(1)).whereType<String>().toList();
    expect(files, isNotEmpty);
    for (final f in files) {
      expect(File(f).existsSync(), isTrue, reason: f);
    }
  });
}
