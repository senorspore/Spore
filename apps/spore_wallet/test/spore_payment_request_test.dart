import 'dart:convert';

import 'package:spore_wallet/nfc/spore_nfc_hce_service.dart';
import 'package:test/test.dart';

void main() {
  group('SporePaymentRequest', () {
    const recipient = 'spore_12345678901234567890';

    test('round-trips an offline payment URI and note', () {
      final request = SporePaymentRequest(
        recipientAddress: recipient,
        amountRaw: BigInt.from(123456),
        note: ' lunch ',
      );

      final parsed = SporePaymentRequest.parseUri(request.toUriString());

      expect(parsed.recipientAddress, recipient);
      expect(parsed.amountRaw, BigInt.from(123456));
      expect(parsed.note, 'lunch');
    });

    test('clamps note by UTF-8 bytes without splitting a character', () {
      final note = SporePaymentRequest.clampUtf8Note('123456789012é');

      expect(note, '123456789012');
      expect(utf8.encode(note!).length, lessThanOrEqualTo(13));
      expect(SporePaymentRequest.clampUtf8Note(''), isNull);
    });

    test('rejects unsupported schemes, invalid recipients, and amounts', () {
      expect(
        () => SporePaymentRequest.parseUri(
          'http://$recipient?amount=1',
        ),
        throwsFormatException,
      );
      expect(
        () => SporePaymentRequest.parseUri('spore:invalid?amount=1'),
        throwsFormatException,
      );
      expect(
        () => SporePaymentRequest.parseUri('spore:$recipient?amount=0'),
        throwsFormatException,
      );
    });
  });
}
