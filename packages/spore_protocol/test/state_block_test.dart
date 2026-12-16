import 'dart:typed_data';

import 'package:spore_protocol/spore_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('SporeStateBlock', () {
    test('encodes and decodes fixed fields with no note', () {
      final block = _block();

      final encoded = block.encode();
      final decoded = SporeStateBlock.decode(encoded);

      expect(encoded.length, SporeStateBlock.minSize);
      expect(encoded.sublist(0, 3), [0x53, 0x50, 0x01]);
      expect(decoded.account, block.account);
      expect(decoded.previous, block.previous);
      expect(decoded.representative, block.representative);
      expect(decoded.balance, block.balance);
      expect(decoded.link, block.link);
      expect(decoded.signature, block.signature);
      expect(decoded.work, block.work);
      expect(decoded.note, isNull);
    });

    test('truncates notes at a UTF-8 character boundary', () {
      final encoded = _block(note: '123456789012é').encode();
      final decoded = SporeStateBlock.decode(encoded);

      expect(encoded.length, SporeStateBlock.minSize + 12);
      expect(decoded.note, '123456789012');
      expect(encoded.length, lessThanOrEqualTo(SporeWireConstants.maxLoraPayloadBytes));
    });

    test('accepts a maximum-size inline note', () {
      final encoded = _block(note: '1234567890123').encode();

      expect(encoded.length, SporeWireConstants.maxLoraPayloadBytes);
      expect(SporeStateBlock.decode(encoded).note, '1234567890123');
    });

    test('rejects invalid lengths, headers, and note lengths', () {
      expect(
        () => SporeStateBlock.decode(Uint8List(SporeStateBlock.minSize - 1)),
        throwsFormatException,
      );

      final invalidHeader = _block().encode()..[0] = 0;
      expect(() => SporeStateBlock.decode(invalidHeader), throwsFormatException);

      final invalidNoteLength = _block().encode()..[219] = 1;
      expect(
        () => SporeStateBlock.decode(invalidNoteLength),
        throwsFormatException,
      );
    });
  });
}

SporeStateBlock _block({String? note}) => SporeStateBlock(
      account: _bytes(32),
      previous: _bytes(32),
      representative: _bytes(32),
      balance: _bytes(16),
      link: _bytes(32),
      signature: _bytes(64),
      work: _bytes(8),
      note: note,
    );

Uint8List _bytes(int length) => Uint8List.fromList(
      List<int>.generate(length, (index) => index),
    );
