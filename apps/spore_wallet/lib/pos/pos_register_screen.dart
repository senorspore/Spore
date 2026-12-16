import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../local_ledger_database.dart';
import '../nfc/spore_nfc_hce_service.dart';
import 'cashier_lock_controller.dart';

/// Offline POS register with cashier lock, NFC/QR checkout, and CSV export.
class PosRegisterScreen extends StatefulWidget {
  final String merchantAddress;
  final String merchantAccountHex;
  final LocalLedgerDatabase ledgerDb;
  final SporeNfcHceService nfcHceService;
  final CashierLockController lockController;

  const PosRegisterScreen({
    super.key,
    required this.merchantAddress,
    required this.merchantAccountHex,
    required this.ledgerDb,
    required this.nfcHceService,
    required this.lockController,
  });

  @override
  State<PosRegisterScreen> createState() => _PosRegisterScreenState();
}

class _PosRegisterScreenState extends State<PosRegisterScreen> {
  final TextEditingController _prefixController = TextEditingController();
  String _amountDigits = '';
  bool _nfcReady = false;
  int _shiftStartMs = DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    _prefixController.text = widget.lockController.storePrefix;
    widget.lockController.addListener(_onLockStateChanged);
    _checkNfcSupport();
  }

  @override
  void dispose() {
    widget.lockController.removeListener(_onLockStateChanged);
    _prefixController.dispose();
    super.dispose();
  }

  void _onLockStateChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _checkNfcSupport() async {
    try {
      final available = await widget.nfcHceService.isNfcAvailable();
      if (mounted) setState(() => _nfcReady = available);
    } catch (error) {
      if (!mounted) return;
      setState(() => _nfcReady = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('NFC unavailable; using QR checkout: $error')),
      );
    }
  }

  void _onKeypadTap(String key) {
    if (widget.lockController.isLocked) return;
    setState(() {
      if (key == 'C') {
        _amountDigits = '';
      } else if (key == '⌫') {
        if (_amountDigits.isNotEmpty) {
          _amountDigits = _amountDigits.substring(0, _amountDigits.length - 1);
        }
      } else if (_amountDigits == '0') {
        _amountDigits = key;
      } else if (_amountDigits.length < 18) {
        _amountDigits += key;
      }
    });
  }

  Future<void> _handleLockToggle() async {
    if (widget.lockController.isLocked) {
      final unlocked = await widget.lockController.requestOwnerUnlock();
      if (!unlocked && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Owner authentication required to unlock POS.'),
          ),
        );
      }
    } else {
      widget.lockController.engageLock();
      _shiftStartMs = DateTime.now().millisecondsSinceEpoch;
    }
  }

  Future<void> _exportSalesCsv() async {
    if (widget.lockController.isLocked) return;

    final csv = await widget.ledgerDb.exportPosSalesCsv(
      widget.merchantAccountHex,
      sinceMs: _shiftStartMs,
    );
    final dir = await getTemporaryDirectory();
    final file = File(
      p.join(dir.path, 'spore_pos_${DateTime.now().millisecondsSinceEpoch}.csv'),
    );
    await file.writeAsString(csv, flush: true);
    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'Spore Offline POS Sales CSV',
    );
  }

  Future<void> _startCheckout() async {
    if (widget.lockController.isLocked) return;
    final amount = BigInt.tryParse(_amountDigits);
    if (amount == null || amount <= BigInt.zero) return;

    final request = SporePaymentRequest(
      recipientAddress: widget.merchantAddress,
      amountRaw: amount,
      note: widget.lockController.formatCurrentOrderNote(),
    );

    if (_nfcReady) {
      await widget.nfcHceService.stageMerchantPayment(request);
    }

    if (!mounted) {
      if (_nfcReady) await widget.nfcHceService.clearMerchantPayment();
      return;
    }

    bool? paid;
    try {
      paid = await showModalBottomSheet<bool>(
        context: context,
        isDismissible: false,
        enableDrag: false,
        isScrollControlled: true,
        builder: (_) => _PosCheckoutSheet(
          request: request,
          merchantAccountHex: widget.merchantAccountHex,
          ledgerDb: widget.ledgerDb,
          nfcReady: _nfcReady,
        ),
      );
    } finally {
      if (_nfcReady) {
        await widget.nfcHceService.clearMerchantPayment();
      }
    }

    if (paid == true && mounted) {
      widget.lockController.advanceOrderCounter();
      setState(() => _amountDigits = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = widget.lockController.isLocked;
    final currentNote = widget.lockController.formatCurrentOrderNote();
    final parsedAmount = BigInt.tryParse(_amountDigits) ?? BigInt.zero;

    return PopScope(
      canPop: !locked,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !locked,
          title: Text(locked ? 'POS Locked • Cashier Mode' : 'Spore POS Register'),
          actions: [
            if (!locked)
              IconButton(
                tooltip: 'Export Shift CSV',
                icon: const Icon(Icons.download_outlined),
                onPressed: _exportSalesCsv,
              ),
            IconButton(
              tooltip: locked ? 'Owner Unlock' : 'Engage Cashier Lock',
              icon: Icon(locked ? Icons.lock : Icons.lock_open),
              onPressed: _handleLockToggle,
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _prefixController,
                        enabled: !locked,
                        decoration: const InputDecoration(
                          labelText: 'Store Prefix (max 8 chars)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: widget.lockController.setStorePrefix,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Chip(
                      avatar: const Icon(Icons.receipt_long, size: 16),
                      label: Text(currentNote),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 20,
                    horizontal: 16,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _nfcReady ? 'NFC HCE + QR Ready' : 'QR Checkout Ready',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        parsedAmount > BigInt.zero ? '$parsedAmount SPORE' : '0 SPORE',
                        style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: GridView.count(
                    crossAxisCount: 3,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1.9,
                    physics: const NeverScrollableScrollPhysics(),
                    children: const [
                      '1', '2', '3',
                      '4', '5', '6',
                      '7', '8', '9',
                      'C', '0', '⌫',
                    ].map((label) {
                      return FilledButton.tonal(
                        onPressed: locked ? null : () => _onKeypadTap(label),
                        child: Text(
                          label,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    }).toList(growable: false),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: !locked && parsedAmount > BigInt.zero
                      ? _startCheckout
                      : null,
                  icon: Icon(_nfcReady ? Icons.contactless : Icons.qr_code_2),
                  label: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      'Charge • $currentNote',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PosCheckoutSheet extends StatefulWidget {
  final SporePaymentRequest request;
  final String merchantAccountHex;
  final LocalLedgerDatabase ledgerDb;
  final bool nfcReady;

  const _PosCheckoutSheet({
    required this.request,
    required this.merchantAccountHex,
    required this.ledgerDb,
    required this.nfcReady,
  });

  @override
  State<_PosCheckoutSheet> createState() => _PosCheckoutSheetState();
}

class _PosCheckoutSheetState extends State<_PosCheckoutSheet> {
  Timer? _pollTimer;
  late final int _openedAtMs;
  bool _confirmed = false;
  bool _checking = false;
  bool _pollErrorShown = false;
  String? _confirmedTxHash;

  @override
  void initState() {
    super.initState();
    _openedAtMs = DateTime.now().millisecondsSinceEpoch;
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _checkForMatchingPocketedBlock(),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkForMatchingPocketedBlock() async {
    if (_confirmed || _checking) return;
    _checking = true;
    try {
      final recent = await widget.ledgerDb.getTransactionHistory(
        widget.merchantAccountHex,
        limit: 10,
      );

      for (final tx in recent) {
        final isIncoming = tx.blockType == 'open' || tx.blockType == 'receive';
        final amountMatches = tx.amountDelta == widget.request.amountRaw;
        final noteMatches = tx.note == widget.request.note;
        final isFresh = tx.createdAtMs >= _openedAtMs;

        if (isIncoming && amountMatches && noteMatches && isFresh) {
          _pollTimer?.cancel();
          if (!mounted) return;
          setState(() {
            _confirmed = true;
            _confirmedTxHash = tx.hashHex;
          });
          await Future<void>.delayed(const Duration(milliseconds: 1400));
          if (mounted) Navigator.of(context).pop(true);
          return;
        }
      }
    } catch (error) {
      if (mounted && !_pollErrorShown) {
        _pollErrorShown = true;
        _pollTimer?.cancel();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to check payment status: $error')),
        );
      }
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final uriString = widget.request.toUriString();

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_confirmed) ...[
            const Icon(Icons.check_circle, color: Colors.green, size: 84),
            const SizedBox(height: 12),
            Text(
              'Payment Confirmed',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: Colors.green,
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 6),
            Text(
              '${widget.request.amountRaw} SPORE • ${widget.request.note ?? ''}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (_confirmedTxHash != null) ...[
              const SizedBox(height: 4),
              Text(
                'Block ${_confirmedTxHash!.substring(0, _confirmedTxHash!.length.clamp(0, 12).toInt())}…',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ] else ...[
            Text(
              'Charge ${widget.request.amountRaw} SPORE',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.nfcReady
                  ? 'Tap customer phone via NFC or scan QR (${widget.request.note})'
                  : 'Scan QR with customer wallet (${widget.request.note})',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: QrImageView(
                data: uriString,
                version: QrVersions.auto,
                size: 220,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            const Text('Listening on LoRa PortNum 256 for 0x01 confirmation…'),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel Charge'),
            ),
          ],
        ],
      ),
    );
  }
}
