import 'dart:convert';
import 'dart:typed_data';

import 'packet_types.dart';

/// `0x01` State Block + optional 13-byte UTF-8 inline note (220–233 bytes).
class SporeStateBlock {
  static const int headerSize = 3;
  static const int minSize = 220;
  static const int maxNoteBytes = 13;

  final Uint8List account;
  final Uint8List previous;
  final Uint8List representative;
  final Uint8List balance;
  final Uint8List link;
  final Uint8List signature;
  final Uint8List work;
  final String? note;

  SporeStateBlock({
    required this.account,
    required this.previous,
    required this.representative,
    required this.balance,
    required this.link,
    required this.signature,
    required this.work,
    this.note,
  });

  Uint8List encode() {
    final noteBytes = note == null || note!.isEmpty
        ? Uint8List(0)
        : _truncateUtf8(note!, maxNoteBytes);

    final totalLen = minSize + noteBytes.length;
    if (totalLen > SporeWireConstants.maxLoraPayloadBytes) {
      throw StateError('Encoded StateBlock exceeds 233-byte LoRa ceiling.');
    }

    final out = Uint8List(totalLen);
    var offset = 0;
    out[offset++] = SporeWireConstants.magicByte0;
    out[offset++] = SporeWireConstants.magicByte1;
    out[offset++] = SporeWireConstants.typeStateBlock;

    out.setRange(offset, offset + 32, account);
    offset += 32;
    out.setRange(offset, offset + 32, previous);
    offset += 32;
    out.setRange(offset, offset + 32, representative);
    offset += 32;
    out.setRange(offset, offset + 16, balance);
    offset += 16;
    out.setRange(offset, offset + 32, link);
    offset += 32;
    out.setRange(offset, offset + 64, signature);
    offset += 64;
    out.setRange(offset, offset + 8, work);
    offset += 8;

    out[offset++] = noteBytes.length;
    if (noteBytes.isNotEmpty) {
      out.setRange(offset, offset + noteBytes.length, noteBytes);
    }
    return out;
  }

  static SporeStateBlock decode(Uint8List bytes) {
    if (bytes.length < minSize ||
        bytes.length > SporeWireConstants.maxLoraPayloadBytes) {
      throw const FormatException('Invalid StateBlock length.');
    }
    if (bytes[0] != SporeWireConstants.magicByte0 ||
        bytes[1] != SporeWireConstants.magicByte1 ||
        bytes[2] != SporeWireConstants.typeStateBlock) {
      throw const FormatException('Invalid StateBlock header.');
    }

    final noteLen = bytes[219];
    if (noteLen > maxNoteBytes || bytes.length != minSize + noteLen) {
      throw const FormatException('Invalid StateBlock note length.');
    }

    return SporeStateBlock(
      account: Uint8List.sublistView(bytes, 3, 35),
      previous: Uint8List.sublistView(bytes, 35, 67),
      representative: Uint8List.sublistView(bytes, 67, 99),
      balance: Uint8List.sublistView(bytes, 99, 115),
      link: Uint8List.sublistView(bytes, 115, 147),
      signature: Uint8List.sublistView(bytes, 147, 211),
      work: Uint8List.sublistView(bytes, 211, 219),
      note: noteLen == 0
          ? null
          : utf8.decode(
              Uint8List.sublistView(bytes, 220, 220 + noteLen),
              allowMalformed: true,
            ),
    );
  }

  static Uint8List _truncateUtf8(String text, int maxBytes) {
    final encoded = utf8.encode(text);
    if (encoded.length <= maxBytes) return Uint8List.fromList(encoded);
    var end = maxBytes;
    while (end > 0 && (encoded[end] & 0xC0) == 0x80) {
      end--;
    }
    return Uint8List.fromList(encoded.sublist(0, end));
  }
}
