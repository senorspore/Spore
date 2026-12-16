import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _SporePowVerifyNative = Bool Function(
  Pointer<Uint8> rootPtr,
  Pointer<Uint8> workPtr,
  Uint64 threshold,
);
typedef _SporePowVerifyDart = bool Function(
  Pointer<Uint8> rootPtr,
  Pointer<Uint8> workPtr,
  int threshold,
);

typedef _SporePowGenerateNative = Bool Function(
  Pointer<Uint8> rootPtr,
  Uint64 threshold,
  Pointer<Uint8> outWorkPtr,
);
typedef _SporePowGenerateDart = bool Function(
  Pointer<Uint8> rootPtr,
  int threshold,
  Pointer<Uint8> outWorkPtr,
);

/// Dart FFI bindings to `native/spore_pow` (`libspore_pow.so`).
///
/// Computes and verifies Nano-compatible Blake2b-64 proof of work:
/// `Blake2b-64(work_le[8] || root[32]) >= threshold`, where the default
/// threshold is `0xFFFF000000000000`.
class SporePowFfi {
  /// Default PoW difficulty (`0xFFFF000000000000` in 64-bit two's complement).
  static const int defaultThreshold = 0xFFFF000000000000;

  final DynamicLibrary _lib;
  late final _SporePowVerifyDart _verifyFn;
  late final _SporePowGenerateDart _generateFn;

  SporePowFfi._(this._lib) {
    _verifyFn = _lib
        .lookup<NativeFunction<_SporePowVerifyNative>>('spore_pow_verify')
        .asFunction<_SporePowVerifyDart>();
    _generateFn = _lib
        .lookup<NativeFunction<_SporePowGenerateNative>>('spore_pow_generate')
        .asFunction<_SporePowGenerateDart>();
  }

  /// Opens the native `spore_pow` shared library for the current platform.
  factory SporePowFfi.open({String? libraryPath}) {
    if (libraryPath != null) {
      return SporePowFfi._(DynamicLibrary.open(libraryPath));
    }
    if (Platform.isAndroid || Platform.isLinux) {
      return SporePowFfi._(DynamicLibrary.open('libspore_pow.so'));
    }
    if (Platform.isMacOS) {
      return SporePowFfi._(DynamicLibrary.open('libspore_pow.dylib'));
    }
    if (Platform.isWindows) {
      return SporePowFfi._(DynamicLibrary.open('spore_pow.dll'));
    }
    return SporePowFfi._(DynamicLibrary.process());
  }

  /// Verifies an 8-byte little-endian [work] nonce against a 32-byte [root].
  /// Passing `null` for [threshold] uses Rust's default threshold.
  bool verify(Uint8List root, Uint8List work, {int? threshold}) {
    if (root.length != 32) {
      throw ArgumentError.value(root.length, 'root', 'Expected 32 bytes');
    }
    if (work.length != 8) {
      throw ArgumentError.value(work.length, 'work', 'Expected 8 bytes');
    }

    final rootPtr = calloc<Uint8>(32);
    final workPtr = calloc<Uint8>(8);
    try {
      rootPtr.asTypedList(32).setAll(0, root);
      workPtr.asTypedList(8).setAll(0, work);
      return _verifyFn(rootPtr, workPtr, threshold ?? 0);
    } finally {
      calloc.free(rootPtr);
      calloc.free(workPtr);
    }
  }

  /// Mines and returns an 8-byte little-endian PoW nonce for a 32-byte [root].
  /// Intended to be called inside a background Dart isolate.
  Uint8List generate(Uint8List root, {int? threshold}) {
    if (root.length != 32) {
      throw ArgumentError.value(root.length, 'root', 'Expected 32 bytes');
    }

    final rootPtr = calloc<Uint8>(32);
    final outWorkPtr = calloc<Uint8>(8);
    try {
      rootPtr.asTypedList(32).setAll(0, root);
      final ok = _generateFn(rootPtr, threshold ?? 0, outWorkPtr);
      if (!ok) {
        throw StateError('spore_pow_generate failed to find a valid nonce.');
      }
      return Uint8List.fromList(outWorkPtr.asTypedList(8));
    } finally {
      calloc.free(rootPtr);
      calloc.free(outWorkPtr);
    }
  }
}
