import 'dart:isolate';
import 'dart:typed_data';

import 'package:spore_protocol/crypto/pow_ffi.dart';

/// Background-isolate Blake2b-64 proof-of-work pre-caching worker.
///
/// Precomputes the next nonce for a frontier root or open-block public key.
class PowPrecacheWorker {
  final String? libraryPath;
  final int? defaultThreshold;

  String? _cachedRootHex;
  int? _cachedThreshold;
  Uint8List? _cachedNonce;

  String? _inFlightRootHex;
  int? _inFlightThreshold;
  Future<Uint8List>? _inFlightFuture;

  PowPrecacheWorker({
    this.libraryPath,
    this.defaultThreshold,
  });

  bool hasCachedWorkFor(Uint8List root, {int? threshold}) =>
      _cachedRootHex == _toHex(root) &&
      _cachedThreshold == (threshold ?? defaultThreshold) &&
      _cachedNonce != null;

  /// Starts mining PoW for [root] in a background isolate if not already cached.
  void precomputeFor(Uint8List root, {int? threshold}) {
    _validateRoot(root);
    final rootHex = _toHex(root);
    final targetThreshold = threshold ?? defaultThreshold;
    if (hasCachedWorkFor(root, threshold: targetThreshold)) return;
    if (_inFlightRootHex == rootHex &&
        _inFlightThreshold == targetThreshold &&
        _inFlightFuture != null) {
      return;
    }

    final rootCopy = Uint8List.fromList(root);
    final libPath = libraryPath;
    final future = Isolate.run<Uint8List>(() {
      final ffi = SporePowFfi.open(libraryPath: libPath);
      return ffi.generate(rootCopy, threshold: targetThreshold);
    });

    _inFlightRootHex = rootHex;
    _inFlightThreshold = targetThreshold;
    _inFlightFuture = future;

    future.then<void>(
      (nonce) {
        if (!identical(_inFlightFuture, future)) return;
        _cachedRootHex = rootHex;
        _cachedThreshold = targetThreshold;
        _cachedNonce = Uint8List.fromList(nonce);
        _clearInFlight();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (identical(_inFlightFuture, future)) {
          _clearInFlight();
        }
      },
    );
  }

  /// Consumes pre-cached PoW for [root], or mines it on demand in an isolate.
  Future<Uint8List> consumeOrGenerate(
    Uint8List root, {
    int? threshold,
  }) async {
    _validateRoot(root);
    final rootHex = _toHex(root);
    final targetThreshold = threshold ?? defaultThreshold;

    if (_cachedRootHex == rootHex &&
        _cachedThreshold == targetThreshold &&
        _cachedNonce != null) {
      final nonce = Uint8List.fromList(_cachedNonce!);
      _clearCache();
      return nonce;
    }

    if (_inFlightRootHex == rootHex &&
        _inFlightThreshold == targetThreshold &&
        _inFlightFuture != null) {
      final future = _inFlightFuture!;
      _clearInFlight();
      return Uint8List.fromList(await future);
    }

    final rootCopy = Uint8List.fromList(root);
    final libPath = libraryPath;
    return Isolate.run<Uint8List>(() {
      final ffi = SporePowFfi.open(libraryPath: libPath);
      return ffi.generate(rootCopy, threshold: targetThreshold);
    });
  }

  /// Drops cached work and detaches any active computation.
  void clear() {
    _clearCache();
    _clearInFlight();
  }

  void _clearCache() {
    _cachedRootHex = null;
    _cachedThreshold = null;
    _cachedNonce = null;
  }

  void _clearInFlight() {
    _inFlightRootHex = null;
    _inFlightThreshold = null;
    _inFlightFuture = null;
  }

  static void _validateRoot(Uint8List root) {
    if (root.length != 32) {
      throw ArgumentError.value(root.length, 'root', 'Expected 32 bytes');
    }
  }

  static String _toHex(Uint8List bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
}
