// Finds order numbers in chat text ("اوردر 24129", "#24129", an invoice name
// such as ACC-SINV-2026-01234) so a tap can open that order. Pure: no
// Flutter, no network. Phone numbers, prices, times and quantities are left
// alone.

/// One detected order reference: `text.substring(start, end)` is [text] as
/// displayed; [ref] is what the backend resolves (ASCII digits, or the
/// invoice name).
class ChatOrderRefMatch {
  const ChatOrderRefMatch({
    required this.start,
    required this.end,
    required this.text,
    required this.ref,
  });

  final int start;
  final int end;
  final String text;
  final String ref;

  @override
  String toString() => 'ChatOrderRefMatch("$text" -> $ref, $start-$end)';
}

/// ASCII digits for Arabic-Indic / Persian digits, one character for one
/// character, so offsets stay valid.
String _ascii(String value) {
  final out = StringBuffer();
  for (final r in value.runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      out.writeCharCode(0x30 + r - 0x0660);
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      out.writeCharCode(0x30 + r - 0x06F0);
    } else {
      out.writeCharCode(r);
    }
  }
  return out.toString();
}

final _invoiceName = RegExp(
  r'(?<![A-Za-z0-9-])ACC-SINV-\d{4}-\d{3,6}(?![A-Za-z0-9-])',
  caseSensitive: false,
);

final _number = RegExp(r'\d{4,6}');

// Words that introduce an order number, right before it (after spaces, '#',
// ':' or "رقم").
final _keywordBefore = RegExp(
  r'(?:order|invoice|inv|ord|اوردر|أوردر|الاوردر|الأوردر|اورد[ر]|أورد[ر]|'
  r'طلب|الطلب|طلبية|الطلبية|فاتورة|الفاتورة|رقم)\s*[:#\-]?\s*(?:رقم\s*)?#?\s*$',
  caseSensitive: false,
);

final _currencyAfter = RegExp(
  r'^\s*(?:جنيه|جنية|جنيها|جنيهات|egp|l\.?e\b|le\b|pounds?|ج(?![\u0600-\u06FF])|\$|€)',
  caseSensitive: false,
);

final _unitAfter = RegExp(
  r'^\s*(?:جرام|جم|جرامات|g\b|gm\b|kg\b|كيلو|كجم|ml\b|مل|%|قطعة|قطع|حبة|حبات|'
  r'جار|برطمان|علبة|علب|شخص|فرد)',
  caseSensitive: false,
);

final _timeAfter = RegExp(
  r'^\s*(?:am\b|pm\b|a\.m|p\.m|ص(?![\u0600-\u06FF])|م(?![\u0600-\u06FF])|'
  r'صباح|مساء|ظهر|عصر)',
  caseSensitive: false,
);

final _timeBefore = RegExp(
  r'(?:الساعة|الساعه|الساعة|at|ساعة|before|after|قبل|بعد)\s*$',
  caseSensitive: false,
);

bool _isDigit(String s, int i) =>
    i >= 0 && i < s.length && s.codeUnitAt(i) >= 0x30 && s.codeUnitAt(i) <= 0x39;

/// Every order reference in [text], in order, never overlapping.
List<ChatOrderRefMatch> findChatOrderRefs(String text) {
  if (text.isEmpty) return const [];
  final s = _ascii(text);
  final found = <ChatOrderRefMatch>[];

  for (final m in _invoiceName.allMatches(s)) {
    found.add(ChatOrderRefMatch(
      start: m.start,
      end: m.end,
      text: text.substring(m.start, m.end),
      ref: s.substring(m.start, m.end).toUpperCase(),
    ));
  }

  for (final m in _number.allMatches(s)) {
    final start = m.start;
    final end = m.end;
    final digits = m.group(0)!;
    // Part of a longer run (phone, card number): not ours.
    if (_isDigit(s, start - 1) || _isDigit(s, end)) continue;
    // Skip numbers inside an invoice name already taken.
    if (found.any((f) => start >= f.start && end <= f.end)) continue;

    final before = start > 0 ? s[start - 1] : '';
    final after = end < s.length ? s[end] : '';
    // Decimals / thousands separators (1,500  12.5000), dates (12/2026),
    // times (10:30), ranges and phone groups (0100-123-4567), +20..., letters
    // glued to the number (SKU-1234, v2026).
    if (before == '.' || before == ',' || before == '،' || before == '/' ||
        before == ':' || before == '+' || before == '-' || before == '_' ||
        RegExp(r'[A-Za-z]').hasMatch(before)) {
      continue;
    }
    if ((after == '.' || after == ',' || after == '،') && _isDigit(s, end + 1)) {
      continue;
    }
    if (((after == '/' || after == ':' || after == '-') &&
            _isDigit(s, end + 1)) ||
        after == '_' ||
        RegExp(r'[A-Za-z]').hasMatch(after)) {
      continue;
    }
    // Digit groups next to it ("0100 123 4567", "1234 5678").
    final tail = s.substring(end);
    final head = s.substring(0, start);
    if (RegExp(r'^[ \-]\d{3,}').hasMatch(tail) ||
        RegExp(r'\d{3,}[ \-]$').hasMatch(head)) {
      continue;
    }

    if (_currencyAfter.hasMatch(tail) ||
        _unitAfter.hasMatch(tail) ||
        _timeAfter.hasMatch(tail) ||
        _timeBefore.hasMatch(head)) {
      continue;
    }

    final hashed = before == '#';
    final keyworded = _keywordBefore.hasMatch(head);
    if (!hashed && !keyworded) {
      // Bare number: 5-6 digits, or 4 digits that are not a year.
      if (digits.length == 4) {
        final n = int.parse(digits);
        if (n >= 1900 && n <= 2100) continue;
      }
    }
    final from = hashed ? start - 1 : start;
    found.add(ChatOrderRefMatch(
      start: from,
      end: end,
      text: text.substring(from, end),
      ref: digits,
    ));
  }

  found.sort((a, b) => a.start.compareTo(b.start));
  final result = <ChatOrderRefMatch>[];
  var cursor = 0;
  for (final m in found) {
    if (m.start < cursor) continue;
    result.add(m);
    cursor = m.end;
  }
  return result;
}
