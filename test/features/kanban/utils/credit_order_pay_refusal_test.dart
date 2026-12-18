import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/kanban/utils/credit_payment_method.dart';
import 'package:jarz_pos/src/features/kanban/widgets/transfer_proof_logic.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final ar = lookupAppLocalizations(const Locale('ar'));

  // Exactly what `jarz_pos.api.invoices.pay_invoice` throws.
  const refusal = 'Order ACC-SINV-2026-21096 is on Credit (on account), so a '
      "payment cannot be registered here. Record the shop's payment from its "
      'credit account, or change the payment method to Cash first if the shop '
      'is paying at the door.';

  DioException dio417() => DioException(
        requestOptions: RequestOptions(path: '/api/method/test'),
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: RequestOptions(path: '/api/method/test'),
          statusCode: 417,
          data: {'exception': 'frappe.exceptions.ValidationError: $refusal'},
        ),
      );

  group('paymentFailureMessage on a credit order', () {
    test('Arabic UI shows the Arabic sentence, not "payment failed"', () {
      for (final error in [Exception(refusal), dio417()]) {
        final message = paymentFailureMessage(ar, error);
        expect(message, creditOrderPayRefusalAr);
        expect(message, isNot(ar.invoicePaymentFailed));
      }
    });

    test('English UI names the credit account route', () {
      for (final error in [Exception(refusal), dio417()]) {
        expect(paymentFailureMessage(en, error), creditOrderPayRefusalEn);
      }
    });

    test('other refusals are untouched', () {
      final message = paymentFailureMessage(ar, Exception('lock wait timeout'));
      expect(message, isNot(creditOrderPayRefusalAr));
    });
  });

  group('isCreditPaymentMethod', () {
    test('matches the backend tokens', () {
      for (final v in ['Credit', 'credit', ' CREDIT ', 'on account', 'On_Account']) {
        expect(isCreditPaymentMethod(v), isTrue, reason: v);
      }
      for (final v in [null, '', 'Cash', 'Instapay', 'Mobile Wallet', 'Kashier Card']) {
        expect(isCreditPaymentMethod(v), isFalse, reason: '$v');
      }
    });
  });
}
