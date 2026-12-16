import 'dart:typed_data';

import 'package:spore_protocol/spore_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('GeoClaimBlock', () {
    test('encodes and decodes fixed fields and big-endian integers', () {
      final block = GeoClaimBlock(
        account: _bytes(32),
        previous: _bytes(32, offset: 32),
        representative: _bytes(32, offset: 64),
        balance: _bytes(16),
        link: _bytes(32, offset: 96),
        signature: _bytes(64),
        work: _bytes(8),
        h3CellIndex: 0x0001020304050607,
        epochId: 0x01020304,
      );

      final encoded = block.encode();
      final decoded = GeoClaimBlock.decode(encoded);

      expect(encoded.length, GeoClaimBlock.fixedSize);
      expect(encoded.sublist(0, 3), [0x53, 0x50, 0x03]);
      expect(encoded.sublist(219, 227), [0, 1, 2, 3, 4, 5, 6, 7]);
      expect(encoded.sublist(227, 231), [1, 2, 3, 4]);
      expect(decoded.account, block.account);
      expect(decoded.previous, block.previous);
      expect(decoded.representative, block.representative);
      expect(decoded.balance, block.balance);
      expect(decoded.link, block.link);
      expect(decoded.signature, block.signature);
      expect(decoded.work, block.work);
      expect(decoded.h3CellIndex, block.h3CellIndex);
      expect(decoded.epochId, block.epochId);
    });

    test('rejects invalid size or header', () {
      expect(
        () => GeoClaimBlock.decode(Uint8List(GeoClaimBlock.fixedSize - 1)),
        throwsFormatException,
      );

      final invalidHeader = Uint8List(GeoClaimBlock.fixedSize)
        ..[0] = SporeWireConstants.magicByte0
        ..[1] = SporeWireConstants.magicByte1
        ..[2] = 0xff;
      expect(() => GeoClaimBlock.decode(invalidHeader), throwsFormatException);
    });
  });
}

Uint8List _bytes(int length, {int offset = 0}) => Uint8List.fromList(
      List<int>.generate(length, (index) => (index + offset) & 0xff),
    );
