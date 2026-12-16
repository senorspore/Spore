import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:spore_protocol/wire/state_block_codec.dart';

/// Controls POS cashier lock state, store prefix, and order numbering.
class CashierLockController extends ChangeNotifier {
  final LocalAuthentication _localAuth;

  bool _isLocked = false;
  String _storePrefix;
  int _orderCounter;

  CashierLockController({
    LocalAuthentication? localAuth,
    String initialStorePrefix = 'Shop',
    int initialOrderCounter = 1,
  })  : _localAuth = localAuth ?? LocalAuthentication(),
        _storePrefix = _clampPrefix(initialStorePrefix),
        _orderCounter = initialOrderCounter < 1 ? 1 : initialOrderCounter;

  bool get isLocked => _isLocked;
  String get storePrefix => _storePrefix;
  int get orderCounter => _orderCounter;

  /// Updates the prefix while reserving five bytes for the order suffix.
  void setStorePrefix(String prefix) {
    final cleaned = _clampPrefix(prefix);
    if (cleaned == _storePrefix) return;
    _storePrefix = cleaned;
    notifyListeners();
  }

  /// Formats the next at-most 13-byte order note.
  String formatCurrentOrderNote() {
    final suffix = ':#${(_orderCounter % 1000).toString().padLeft(3, '0')}';
    return '$_storePrefix$suffix';
  }

  /// Advances the order counter after a sale settles.
  void advanceOrderCounter() {
    _orderCounter = (_orderCounter % 999) + 1;
    notifyListeners();
  }

  /// Engages cashier lock immediately.
  void engageLock() {
    if (_isLocked) return;
    _isLocked = true;
    notifyListeners();
  }

  /// Authenticates the owner before releasing cashier lock.
  Future<bool> requestOwnerUnlock({
    String reason = 'Authenticate to unlock Spore POS Cashier Mode',
  }) async {
    if (!_isLocked) return true;

    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      if (!supported && !canCheck) return false;

      final authenticated = await _localAuth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );

      if (authenticated) {
        _isLocked = false;
        notifyListeners();
      }
      return authenticated;
    } on PlatformException {
      return false;
    }
  }

  static String _clampPrefix(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'\s+'), '');
    final fallback = trimmed.isEmpty ? 'POS' : trimmed;
    const maxPrefixBytes = SporeStateBlock.maxNoteBytes - 5;

    final bytes = utf8.encode(fallback);
    if (bytes.length <= maxPrefixBytes) return fallback;

    var end = maxPrefixBytes;
    while (end > 0 && (bytes[end] & 0xC0) == 0x80) {
      end--;
    }
    return utf8.decode(bytes.sublist(0, end), allowMalformed: true);
  }
}
