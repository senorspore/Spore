/// Hard wire constants for Spore over Meshtastic PortNum 256 (PRIVATE_APP).
class SporeWireConstants {
  static const int maxLoraPayloadBytes = 233;
  static const int magicByte0 = 0x53; // 'S'
  static const int magicByte1 = 0x50; // 'P'

  static const int typeStateBlock = 0x01; // 220–233 bytes
  static const int typeFrontierSync = 0x02; // 43 bytes
  static const int typeGeoClaim = 0x03; // 231 bytes (deprecated at sunset)
}
