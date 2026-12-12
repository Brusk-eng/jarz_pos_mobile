import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/shared/caption_copy.dart';

import '../more/more_test_utils.dart';

const _caption = 'طبقة ورا طبقة\n\nLayer after layer\n#Jarz #JarzEgypt';

void main() {
  test('captionForCopy keeps the text as stored and drops bidi marks', () {
    expect(captionForCopy(_caption), _caption);
    expect(captionForCopy('a \u2068b\u2069 c'), 'a b c');
    expect(captionForCopy('  \n '), isNull);
    expect(captionForCopy(null), isNull);
  });

  testWidgets('Copy puts the whole caption on the clipboard and says so', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpMore(
      tester,
      const Scaffold(
        body: SingleChildScrollView(child: CaptionBlock(caption: _caption)),
      ),
    );
    expect(find.byKey(const ValueKey('caption-block')), findsOneWidget);
    // Every line is on screen, blank line kept.
    expect(find.text('Layer after layer'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('caption-copy')));
    await tester.pumpAndSettle();
    expect(copied, _caption);
    expect(find.textContaining('Caption copied'), findsOneWidget);
  });

  testWidgets('a blank caption shows no block and no button', (tester) async {
    await pumpMore(tester, const Scaffold(body: CaptionBlock(caption: '  ')));
    expect(find.byKey(const ValueKey('caption-copy')), findsNothing);
    expect(find.byKey(const ValueKey('caption-block')), findsNothing);
  });
}
