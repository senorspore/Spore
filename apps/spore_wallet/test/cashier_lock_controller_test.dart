import 'dart:convert';

import 'package:spore_wallet/pos/cashier_lock_controller.dart';
import 'package:spore_protocol/wire/state_block_codec.dart';
import 'package:test/test.dart';

void main() {
  group('CashierLockController', () {
    test('formats sequential notes within the inline UTF-8 byte limit', () {
      final controller = CashierLockController(initialStorePrefix: 'CaféShop');
      addTearDown(controller.dispose);

      final note = controller.formatCurrentOrderNote();
      expect(note.endsWith(':#001'), isTrue);
      expect(utf8.encode(note).length, lessThanOrEqualTo(SporeStateBlock.maxNoteBytes));

      controller.advanceOrderCounter();
      expect(controller.formatCurrentOrderNote().endsWith(':#002'), isTrue);
    });

    test('clamps prefix and cycles order numbers from 999 to 001', () {
      final controller = CashierLockController(
        initialStorePrefix: 'VeryLongStoreName',
        initialOrderCounter: 999,
      );
      addTearDown(controller.dispose);

      expect(
        utf8.encode(controller.formatCurrentOrderNote()).length,
        lessThanOrEqualTo(SporeStateBlock.maxNoteBytes),
      );
      expect(controller.formatCurrentOrderNote().endsWith(':#999'), isTrue);

      controller.advanceOrderCounter();
      expect(controller.formatCurrentOrderNote().endsWith(':#001'), isTrue);
    });

    test('engages lock and notifies listeners', () {
      final controller = CashierLockController();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.engageLock();
      controller.engageLock();

      expect(controller.isLocked, isTrue);
      expect(notifications, 1);
    });
  });
}
