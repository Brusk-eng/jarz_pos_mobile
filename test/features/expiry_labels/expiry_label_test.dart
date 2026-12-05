import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/expiry_labels/expiry_label_renderer.dart';
import 'package:jarz_pos/src/features/expiry_labels/expiry_label_rules.dart';
import 'package:jarz_pos/src/features/expiry_labels/expiry_label_settings.dart';

void main() {
  group('expiry date', () {
    test('December production expires the next year (the 2026/2027 bug)', () {
      final c = ExpiryLabelContent.forProduct(
        ExpiryProduct.standard,
        DateTime(2026, 12, 6, 21, 46),
      );
      expect(c.prodLine, 'Prod: 6/12/2026');
      expect(c.expLine, 'Exp: 5/3/2027');
      expect(c.fridgeLine, 'Valid 7 days in fridge');
      expect(c.freezerLine, 'Valid 3 months in freezer');
    });

    test('mango keeps 3 days in the fridge, same freezer expiry', () {
      final c = ExpiryLabelContent.forProduct(
        ExpiryProduct.mango,
        DateTime(2026, 12, 6),
      );
      expect(c.fridgeLine, 'Valid 3 days in fridge');
      expect(c.expLine, 'Exp: 5/3/2027');
    });

    test('day that does not exist in the target month is clamped', () {
      expect(
        expiryFor(DateTime(2026, 11, 30), ExpiryProduct.standard),
        DateTime(2027, 2, 27),
      );
      expect(
        expiryFor(DateTime(2027, 11, 30), ExpiryProduct.standard),
        DateTime(2028, 2, 28), // 2028 is a leap year: 29 Feb - 1 day
      );
    });

    test('first of month rolls back into the previous month', () {
      expect(
        expiryFor(DateTime(2026, 10, 1), ExpiryProduct.standard),
        DateTime(2026, 12, 31),
      );
      expect(
        expiryFor(DateTime(2026, 11, 1), ExpiryProduct.standard),
        DateTime(2027, 1, 31),
      );
    });

    test('every day of two years yields an expiry ~3 months later', () {
      var d = DateTime(2026, 1, 1);
      for (var i = 0; i < 731; i++) {
        final e = expiryFor(d, ExpiryProduct.standard);
        final days = e.difference(d).inDays;
        expect(days, inInclusiveRange(86, 92), reason: '$d -> $e');
        d = DateTime(d.year, d.month, d.day + 1);
      }
    });
  });

  group('settings', () {
    test('round-trip and clamping', () {
      final s = const ExpiryLabelSettings().copyWith(
        language: LabelPrinterLanguage.escpos,
        offsetXmm: 99,
        offsetYmm: -1.5,
        flip: true,
        lastCount: 0,
      );
      expect(s.offsetXmm, ExpiryLabelSettings.maxOffsetXmm);
      expect(s.lastCount, 1);
      final back = ExpiryLabelSettings.fromJson(s.toJson());
      expect(back.language, LabelPrinterLanguage.escpos);
      expect(back.offsetYmm, -1.5);
      expect(back.offsetYDots, -12);
      expect(back.flip, isTrue);
    });
  });

  group('printer bytes', () {
    test('TSPL job declares 40x12 mm, gap, bitmap and the count', () {
      const w = 320, h = 96;
      final mono = Uint8List((w ~/ 8) * h);
      mono[0] = 0x80; // one black dot top-left
      final bytes = ExpiryLabelRenderer.tsplBytes(
        mono: mono,
        widthDots: w,
        heightDots: h,
        x: 16,
        y: 0,
        count: 25,
        gapMm: 2,
      );
      final text = latin1.decode(bytes);
      expect(text, startsWith('SIZE 40 mm,12 mm\r\nGAP 2 mm,0 mm\r\n'));
      expect(text, contains('CLS\r\nBITMAP 16,0,40,96,0,'));
      expect(text, endsWith('\r\nPRINT 1,25\r\n'));
      // TSPL prints a 0 bit as black: the black dot is inverted.
      final start = text.indexOf('BITMAP 16,0,40,96,0,') + 'BITMAP 16,0,40,96,0,'.length;
      expect(bytes[start], 0x7F);
      expect(bytes[start + 1], 0xFF);
      expect(bytes.length, start + mono.length + 2 + 'PRINT 1,25\r\n'.length);
    });

    test('ESC/POS job repeats one raster + gap feed per label', () {
      const w = 384, h = 96;
      final mono = Uint8List((w ~/ 8) * h);
      final bytes = ExpiryLabelRenderer.escPosBytes(
        mono: mono,
        widthDots: w,
        heightDots: h,
        count: 3,
        gapDots: 16,
      );
      var rasters = 0;
      for (var i = 0; i + 3 < bytes.length; i++) {
        if (bytes[i] == 0x1D && bytes[i + 1] == 0x76 && bytes[i + 2] == 0x30) {
          rasters++;
          expect(bytes[i + 4], 48); // 384 / 8 bytes per row
          expect(bytes[i + 6], 96);
        }
      }
      expect(rasters, 3);
    });

    test('packMono thresholds RGBA to 1 = black, MSB first', () {
      // 9 x 1: black, white x7, black -> two bytes per row.
      final rgba = Uint8List(9 * 4);
      for (var x = 0; x < 9; x++) {
        final black = x == 0 || x == 8;
        rgba[x * 4] = rgba[x * 4 + 1] = rgba[x * 4 + 2] = black ? 0 : 255;
        rgba[x * 4 + 3] = 255;
      }
      final out = ExpiryLabelRenderer.packMono(rgba, 9, 1);
      expect(out, [0x80, 0x80]);
    });
  });
}
