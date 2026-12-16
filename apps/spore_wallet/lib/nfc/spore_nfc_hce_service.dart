import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:spore_protocol/wire/state_block_codec.dart';

/// Parsed or staged offline POS payment request.
class SporePaymentRequest {
  final String recipientAddress;
  final BigInt amountRaw;
  final String? note;

  const SporePaymentRequest({
    required this.recipientAddress,
    required this.amountRaw,
    this.note,
  });

  /// Formats a compact URI with a note clamped to the inline wire limit.
  String toUriString() {
    final safeNote = clampUtf8Note(note);
    final query = <String, String>{
      'amount': amountRaw.toString(),
      if (safeNote != null && safeNote.isNotEmpty) 'note': safeNote,
    };
    return Uri(
      scheme: 'spore',
      path: recipientAddress,
      queryParameters: query,
    ).toString();
  }

  /// Parses an incoming `spore:<address>?amount=<raw>&note=<text>` URI.
  static SporePaymentRequest parseUri(String rawUri) {
    final uri = Uri.parse(rawUri.trim());
    if (uri.scheme != 'spore') {
      throw FormatException('Unsupported URI scheme: ${uri.scheme}');
    }

    final address = uri.path.isNotEmpty ? uri.path : uri.host;
    if (!address.startsWith('spore_') || address.length < 16) {
      throw FormatException('Invalid Spore recipient address: $address');
    }

    final amountStr = uri.queryParameters['amount'];
    final amount = amountStr != null ? BigInt.tryParse(amountStr) : null;
    if (amount == null || amount <= BigInt.zero) {
      throw const FormatException('Missing or non-positive payment amount.');
    }

    return SporePaymentRequest(
      recipientAddress: address,
      amountRaw: amount,
      note: clampUtf8Note(uri.queryParameters['note']),
    );
  }

  /// Truncates [input] on a valid UTF-8 character boundary to at most 13 bytes.
  static String? clampUtf8Note(String? input) {
    if (input == null) return null;
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    final bytes = utf8.encode(trimmed);
    if (bytes.length <= SporeStateBlock.maxNoteBytes) return trimmed;

    var end = SporeStateBlock.maxNoteBytes;
    while (end > 0 && (bytes[end] & 0xC0) == 0x80) {
      end--;
    }
    return utf8.decode(bytes.sublist(0, end), allowMalformed: true);
  }
}

/// Flutter bridge to wallet Android HCE and NFC reader channels.
class SporeNfcHceService {
  static const _hceChannel = MethodChannel('org.spore.wallet/nfc_hce');
  static const _readerChannel = MethodChannel('org.spore.wallet/nfc_reader');

  /// ISO 7816-4 SELECT AID command for `F053504F524501` ("SPORE\x01").
  static final Uint8List selectSporeAidApdu = Uint8List.fromList(const [
    0x00, 0xA4, 0x04, 0x00,
    0x07,
    0xF0, 0x53, 0x50, 0x4F, 0x52, 0x45, 0x01,
    0x00,
  ]);

  Future<bool> isNfcAvailable() async {
    final available = await _hceChannel.invokeMethod<bool>('isNfcAvailable');
    return available ?? false;
  }

  /// Stages [request] into HCE so a customer tap can read its payment URI.
  Future<void> stageMerchantPayment(SporePaymentRequest request) async {
    await _hceChannel.invokeMethod<bool>(
      'setPaymentUri',
      {'uri': request.toUriString()},
    );
  }

  /// Clears the active POS payment URI from HCE.
  Future<void> clearMerchantPayment() async {
    await _hceChannel.invokeMethod<bool>('clearPaymentUri');
  }

  /// Reads a merchant payment URI over NFC and parses it.
  Future<SporePaymentRequest> readMerchantTap() async {
    final response = await _readerChannel.invokeMethod<Uint8List>(
      'transceiveApdu',
      {'apdu': selectSporeAidApdu},
    );
    if (response == null || response.length < 2) {
      throw const FormatException('Empty APDU response from merchant POS.');
    }

    final sw1 = response[response.length - 2];
    final sw2 = response[response.length - 1];
    if (sw1 != 0x90 || sw2 != 0x00) {
      throw FormatException(
        'NFC HCE rejected SELECT AID '
        '(SW=${sw1.toRadixString(16)}${sw2.toRadixString(16)}).',
      );
    }

    final rawUri = utf8.decode(response.sublist(0, response.length - 2));
    return SporePaymentRequest.parseUri(rawUri);
  }
}
