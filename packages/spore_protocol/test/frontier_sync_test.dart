import 'dart:typed_data';

import 'package:spore_protocol/spore_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('FrontierSyncRequest', () {
    test('encodes and decodes the fixed-size packet', () {
      final request = FrontierSyncRequest(
        account: Uint8List.fromList(List<int>.generate(32, (index) => index)),
        frontierPrefix:
            Uint8List.fromList(List<int>.generate(8, (index) => index + 32)),
      );

      final encoded = request.encode();
      final decoded = FrontierSyncRequest.decode(encoded);

      expect(encoded.length, FrontierSyncRequest.fixedSize);
      expect(encoded.sublist(0, 3), [0x53, 0x50, 0x02]);
      expect(decoded.account, request.account);
      expect(decoded.frontierPrefix, request.frontierPrefix);
    });

    test('rejects invalid size or header', () {
      expect(
        () => FrontierSyncRequest.decode(Uint8List(FrontierSyncRequest.fixedSize - 1)),
        throwsFormatException,
      );

      final invalidHeader = Uint8List(FrontierSyncRequest.fixedSize)
        ..[0] = SporeWireConstants.magicByte0
        ..[1] = SporeWireConstants.magicByte1
        ..[2] = 0xff;
      expect(
        () => FrontierSyncRequest.decode(invalidHeader),
        throwsFormatException,
      );
    });
  });
}
