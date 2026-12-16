# Spore

Spore is an offline-first LoRa mesh wallet built around the protocol package
and Flutter application:

- `packages/spore_protocol`: wire codecs, bounded priority queue, and sunset
  enforcement.
- `apps/spore_wallet`: Flutter wallet application.
- `native/spore_pow`: Rust Blake2b-64 proof-of-work library.

The protocol targets Meshtastic `PRIVATE_APP` (PortNum 256) and LoRa payloads
up to 233 bytes.

```dart
import 'package:spore_protocol/spore_protocol.dart';

final payloadLimit = SporeWireConstants.maxLoraPayloadBytes;
```