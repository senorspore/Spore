import 'package:spore_protocol/spore_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('SporeWireConstants', () {
    test('defines the LoRa payload limit and protocol magic bytes', () {
      expect(SporeWireConstants.maxLoraPayloadBytes, 233);
      expect(SporeWireConstants.magicByte0, 0x53);
      expect(SporeWireConstants.magicByte1, 0x50);
    });

    test('defines the protocol message types', () {
      expect(SporeWireConstants.typeStateBlock, 0x01);
      expect(SporeWireConstants.typeFrontierSync, 0x02);
      expect(SporeWireConstants.typeGeoClaim, 0x03);
    });
  });
}
