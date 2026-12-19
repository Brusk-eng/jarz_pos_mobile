// Order numbers in chat text: what is detected and what is left alone.
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/chat_inbox/presentation/chat_linkify.dart';
import 'package:jarz_pos/src/features/chat_inbox/presentation/chat_order_refs.dart';

List<String> _refs(String t) => findChatOrderRefs(t).map((m) => m.ref).toList();

void main() {
  group('detected', () {
    test('keyword, hash and bare numbers', () {
      expect(_refs('order 24129'), ['24129']);
      expect(_refs('#24129 please'), ['24129']);
      expect(_refs('اوردر رقم 24129'), ['24129']);
      expect(_refs('أوردر ١٧٥٢٩'), ['17529']);
      expect(_refs('طلب #17529 بعد 3 ساعات'), ['17529']);
      expect(_refs('رقم الطلب 1234'), ['1234']);
      expect(_refs('الأوردر ده 24129 اتأخر'), ['24129']);
    });

    test('the match covers the # and keeps the shown text', () {
      final m = findChatOrderRefs('طلب #17529 بعد')[0];
      expect(m.text, '#17529');
      expect(m.ref, '17529');
      final a = findChatOrderRefs('رقم ١٧٥٢٩')[0];
      expect(a.text, '١٧٥٢٩');
      expect(a.ref, '17529');
    });

    test('invoice names', () {
      final m = findChatOrderRefs('see acc-sinv-2026-01234.');
      expect(m, hasLength(1));
      expect(m[0].ref, 'ACC-SINV-2026-01234');
    });

    test('several in one message', () {
      expect(_refs('اوردر 24129 و اوردر 24130'), ['24129', '24130']);
    });

    test('findChatLinks exposes them as order links', () {
      final l = findChatLinks('اوردر 24129').single;
      expect(l.kind, ChatLinkKind.order);
      expect(l.ref, '24129');
    });
  });

  group('left alone', () {
    test('phone numbers', () {
      expect(_refs('01012345678'), isEmpty);
      expect(_refs('+201012345678'), isEmpty);
      expect(_refs('٠١٠١٢٣٤٥٦٧٨'), isEmpty);
      expect(_refs('0101 234 5678'), isEmpty);
      expect(_refs('010-1234-5678'), isEmpty);
      expect(_refs('call 12345678'), isEmpty);
      expect(
        findChatLinks('كلمني 01012345678').map((l) => l.kind),
        [ChatLinkKind.phone],
      );
    });

    test('prices', () {
      expect(_refs('1500 جنيه'), isEmpty);
      expect(_refs('عايز بـ 2500 جنية'), isEmpty);
      expect(_refs('1500 EGP'), isEmpty);
      expect(_refs('15000 LE'), isEmpty);
      expect(_refs('٣٥٠٠ ج'), isEmpty);
      expect(_refs('1,500'), isEmpty);
      expect(_refs('12.5000'), isEmpty);
    });

    test('times, dates, quantities', () {
      expect(_refs('الساعة 1230'), isEmpty);
      expect(_refs('at 1230'), isEmpty);
      expect(_refs('1030 pm'), isEmpty);
      expect(_refs('10:30'), isEmpty);
      expect(_refs('2026-11-16'), isEmpty);
      expect(_refs('in 2026'), isEmpty);
      expect(_refs('1000 جرام'), isEmpty);
      expect(_refs('3000 g'), isEmpty);
    });

    test('too short, too long, glued to letters', () {
      expect(_refs('order 123'), isEmpty);
      expect(_refs('order 1234567'), isEmpty);
      expect(_refs('SKU1234'), isEmpty);
      expect(_refs('1234abc'), isEmpty);
    });
  });
}
