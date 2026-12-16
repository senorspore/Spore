import 'dart:typed_data';

import 'packet_types.dart';

/// `0x02` Frontier Sync Request (fixed 43 bytes).
class FrontierSyncRequest {
  static const int fixedSize = 43;

  final Uint8List account;
  final Uint8List frontierPrefix;

  FrontierSyncRequest({
    required this.account,
    required this.frontierPrefix,
  });

  Uint8List encode() {
    final out = Uint8List(fixedSize);
    out[0] = SporeWireConstants.magicByte0;
    out[1] = SporeWireConstants.magicByte1;
    out[2] = SporeWireConstants.typeFrontierSync;
    out.setRange(3, 35, account);
    out.setRange(35, 43, frontierPrefix);
    return out;
  }

  static FrontierSyncRequest decode(Uint8List bytes) {
    if (bytes.length != fixedSize ||
        bytes[0] != SporeWireConstants.magicByte0 ||
        bytes[1] != SporeWireConstants.magicByte1 ||
        bytes[2] != SporeWireConstants.typeFrontierSync) {
      throw const FormatException('Invalid FrontierSyncRequest packet.');
    }
    return FrontierSyncRequest(
      account: Uint8List.sublistView(bytes, 3, 35),
      frontierPrefix: Uint8List.sublistView(bytes, 35, 43),
    );
  }
}
