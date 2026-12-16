import 'dart:typed_data';

/// Minimal send interface used by wallet workers to publish Spore packets.
abstract interface class SporeMeshClient {
  Future<void> sendSporePayload(Uint8List payload);
}
