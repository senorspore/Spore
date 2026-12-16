import 'dart:typed_data';

import 'packet_types.dart';

/// `0x03` Self-Signed Geo-Drop Claim Block (fixed 231 bytes).
class GeoClaimBlock {
  static const int fixedSize = 231;

  final Uint8List account;
  final Uint8List previous;
  final Uint8List representative;
  final Uint8List balance;
  final Uint8List link;
  final Uint8List signature;
  final Uint8List work;
  final int h3CellIndex;
  final int epochId;

  GeoClaimBlock({
    required this.account,
    required this.previous,
    required this.representative,
    required this.balance,
    required this.link,
    required this.signature,
    required this.work,
    required this.h3CellIndex,
    required this.epochId,
  });

  Uint8List encode() {
    final out = Uint8List(fixedSize);
    final data = ByteData.sublistView(out);
    out[0] = SporeWireConstants.magicByte0;
    out[1] = SporeWireConstants.magicByte1;
    out[2] = SporeWireConstants.typeGeoClaim;
    out.setRange(3, 35, account);
    out.setRange(35, 67, previous);
    out.setRange(67, 99, representative);
    out.setRange(99, 115, balance);
    out.setRange(115, 147, link);
    out.setRange(147, 211, signature);
    out.setRange(211, 219, work);
    data.setUint64(219, h3CellIndex, Endian.big);
    data.setUint32(227, epochId, Endian.big);
    return out;
  }

  static GeoClaimBlock decode(Uint8List bytes) {
    if (bytes.length != fixedSize ||
        bytes[0] != SporeWireConstants.magicByte0 ||
        bytes[1] != SporeWireConstants.magicByte1 ||
        bytes[2] != SporeWireConstants.typeGeoClaim) {
      throw const FormatException('Invalid GeoClaimBlock packet.');
    }
    final data = ByteData.sublistView(bytes);
    return GeoClaimBlock(
      account: Uint8List.sublistView(bytes, 3, 35),
      previous: Uint8List.sublistView(bytes, 35, 67),
      representative: Uint8List.sublistView(bytes, 67, 99),
      balance: Uint8List.sublistView(bytes, 99, 115),
      link: Uint8List.sublistView(bytes, 115, 147),
      signature: Uint8List.sublistView(bytes, 147, 211),
      work: Uint8List.sublistView(bytes, 211, 219),
      h3CellIndex: data.getUint64(219, Endian.big),
      epochId: data.getUint32(227, Endian.big),
    );
  }
}
