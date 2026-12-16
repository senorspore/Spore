import 'dart:async';
import 'dart:typed_data';

import 'package:spore_protocol/wire/state_block_codec.dart';

import 'local_ledger_database.dart';
import 'mesh/spore_mesh_client.dart';
import 'pow_precache_worker.dart';

typedef BlockHashFn = Uint8List Function({
  required Uint8List account,
  required Uint8List previous,
  required Uint8List representative,
  required Uint8List balanceBytes,
  required Uint8List link,
});

typedef SignHashFn = Future<Uint8List> Function(Uint8List messageHash32);

/// Automatically commits and broadcasts `open`/`receive` blocks for validated
/// incoming sends, processing them sequentially to preserve frontier order.
class AutoPocketWorker {
  final LocalLedgerDatabase ledgerDb;
  final PowPrecacheWorker powWorker;
  final SporeMeshClient meshClient;
  final Uint8List myPublicKey;
  final BlockHashFn computeBlockHash;
  final SignHashFn signBlockHash;

  final Set<String> _inFlightLinks = <String>{};
  Future<void> _serialQueue = Future<void>.value();

  AutoPocketWorker({
    required this.ledgerDb,
    required this.powWorker,
    required this.meshClient,
    required Uint8List myPublicKey,
    required this.computeBlockHash,
    required this.signBlockHash,
  }) : myPublicKey = Uint8List.fromList(myPublicKey) {
    _requireLength(this.myPublicKey, 32, 'myPublicKey');
  }

  /// Enqueues an incoming send to be pocketed sequentially.
  Future<void> onIncomingSendBlock({
    required Uint8List sourceBlockHash,
    required Uint8List senderPublicKey,
    required BigInt amountReceived,
    String? inlineNote,
  }) {
    _requireLength(sourceBlockHash, 32, 'sourceBlockHash');
    _requireLength(senderPublicKey, 32, 'senderPublicKey');
    if (amountReceived <= BigInt.zero) return Future<void>.value();

    final sourceHashCopy = Uint8List.fromList(sourceBlockHash);
    final senderKeyCopy = Uint8List.fromList(senderPublicKey);
    final linkHex = _toHex(sourceHashCopy);
    if (!_inFlightLinks.add(linkHex)) return Future<void>.value();

    final task = _serialQueue.then((_) async {
      try {
        await _pocketSingleSend(
          sourceBlockHash: sourceHashCopy,
          linkHex: linkHex,
          senderPublicKey: senderKeyCopy,
          amountReceived: amountReceived,
          inlineNote: inlineNote,
        );
      } finally {
        _inFlightLinks.remove(linkHex);
      }
    });

    _serialQueue = task.catchError((Object _) {});
    return task;
  }

  Future<void> _pocketSingleSend({
    required Uint8List sourceBlockHash,
    required String linkHex,
    required Uint8List senderPublicKey,
    required BigInt amountReceived,
    String? inlineNote,
  }) async {
    if (await ledgerDb.hasBlockWithLink(linkHex)) return;

    final myHex = _toHex(myPublicKey);
    final frontier = await ledgerDb.getOrCreateFrontier(
      myHex,
      defaultRepresentativeHex: myHex,
    );

    final isOpen = frontier.frontierHashHex == null;
    final previousBytes =
        isOpen ? Uint8List(32) : _fromHex(frontier.frontierHashHex!);
    _requireLength(previousBytes, 32, 'frontierHash');
    final powRoot = isOpen ? myPublicKey : previousBytes;
    final repBytes = _fromHex(frontier.representativeHex);
    _requireLength(repBytes, 32, 'representativeHex');
    final newBalance = frontier.balance + amountReceived;
    final balanceBytes = _bigIntToUint128BigEndian(newBalance);

    final workNonce = await powWorker.consumeOrGenerate(powRoot);
    final receiveHash = computeBlockHash(
      account: myPublicKey,
      previous: previousBytes,
      representative: repBytes,
      balanceBytes: balanceBytes,
      link: sourceBlockHash,
    );
    _requireLength(receiveHash, 32, 'receiveHash');
    final signature = await signBlockHash(receiveHash);
    _requireLength(signature, 64, 'signature');
    _requireLength(workNonce, 8, 'workNonce');

    final receiveBlock = SporeStateBlock(
      account: myPublicKey,
      previous: previousBytes,
      representative: repBytes,
      balance: balanceBytes,
      link: sourceBlockHash,
      signature: signature,
      work: workNonce,
      note: inlineNote,
    );

    await ledgerDb.commitBlock(
      hashHex: _toHex(receiveHash),
      accountHex: myHex,
      previousHex: _toHex(previousBytes),
      representativeHex: frontier.representativeHex,
      newBalance: newBalance,
      amountDelta: amountReceived,
      linkHex: linkHex,
      counterpartyHex: _toHex(senderPublicKey),
      signatureHex: _toHex(signature),
      workHex: _toHex(workNonce),
      blockType: isOpen ? 'open' : 'receive',
      note: inlineNote,
      finalityTier: 0,
    );

    powWorker.precomputeFor(receiveHash);
    await meshClient.sendSporePayload(receiveBlock.encode());
  }

  static Uint8List _bigIntToUint128BigEndian(BigInt value) {
    if (value < BigInt.zero || value >= (BigInt.one << 128)) {
      throw RangeError('Balance must fit in an unsigned 128-bit integer.');
    }

    final out = Uint8List(16);
    var remaining = value;
    for (var i = 15; i >= 0; i--) {
      out[i] = (remaining & BigInt.from(0xFF)).toInt();
      remaining >>= 8;
    }
    return out;
  }

  static String _toHex(Uint8List bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List _fromHex(String hex) {
    if (hex.length.isOdd || !RegExp(r'^[0-9a-fA-F]*$').hasMatch(hex)) {
      throw FormatException('Expected an even-length hexadecimal string.');
    }
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static void _requireLength(Uint8List bytes, int expected, String name) {
    if (bytes.length != expected) {
      throw ArgumentError.value(bytes.length, name, 'Expected $expected bytes');
    }
  }
}
