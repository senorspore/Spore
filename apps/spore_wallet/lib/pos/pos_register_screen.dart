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

/// Offline quick-tap catalog item for fast counter checkout.
class PosCatalogItem {
  final String id;
  final String name;
  final BigInt priceRaw;

  const PosCatalogItem({
    required this.id,
    required this.name,
    required this.priceRaw,
  });
}

enum _PosInputMode { items, keypad }

/// Offline POS register with cashier lock, quick-item catalog & cart,
/// NFC/QR checkout, and CSV export.
class PosRegisterScreen extends StatefulWidget {
  final String merchantAddress;
  final String merchantAccountHex;
  final LocalLedgerDatabase ledgerDb;
  final SporeNfcHceService nfcHceService;
  final CashierLockController lockController;
  final List<PosCatalogItem>? initialCatalog;

  const PosRegisterScreen({
    super.key,
    required this.merchantAddress,
    required this.merchantAccountHex,
    required this.ledgerDb,
    required this.nfcHceService,
    required this.lockController,
    this.initialCatalog,
  });

  @override
  State<PosRegisterScreen> createState() => _PosRegisterScreenState();
}

class _PosRegisterScreenState extends State<PosRegisterScreen> {
  final TextEditingController _prefixController = TextEditingController();
  late final List<PosCatalogItem> _catalog;
  final Map<String, int> _cart = <String, int>{};

  _PosInputMode _mode = _PosInputMode.items;
  String _amountDigits = '';
  bool _nfcReady = false;
  int _shiftStartMs = DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    _catalog = List<PosCatalogItem>.from(
      widget.initialCatalog ??
          [
            PosCatalogItem(id: 'coffee', name: 'Coffee', priceRaw: BigInt.from(5)),
            PosCatalogItem(id: 'tea', name: 'Herbal Tea', priceRaw: BigInt.from(4)),
            PosCatalogItem(id: 'pastry', name: 'Pastry', priceRaw: BigInt.from(6)),
            PosCatalogItem(id: 'water', name: 'Water', priceRaw: BigInt.from(2)),
            PosCatalogItem(id: 'snack', name: 'Trail Pack', priceRaw: BigInt.from(8)),
            PosCatalogItem(id: 'combo', name: 'Combo', priceRaw: BigInt.from(12)),
          ],
    );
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

  BigInt get _cartTotal {
    var sum = BigInt.zero;
    for (final item in _catalog) {
      final qty = _cart[item.id] ?? 0;
      if (qty > 0) {
        sum += item.priceRaw * BigInt.from(qty);
      }
    }
    return sum;
  }

  int get _cartItemCount =>
      _cart.values.fold<int>(0, (acc, qty) => acc + qty);

  BigInt get _keypadTotal => BigInt.tryParse(_amountDigits) ?? BigInt.zero;

  BigInt get _effectiveTotal =>
      _mode == _PosInputMode.items ? _cartTotal : _keypadTotal;

  void _addCatalogItem(PosCatalogItem item) {
    setState(() {
      _cart[item.id] = (_cart[item.id] ?? 0) + 1;
    });
  }

  void _decrementCatalogItem(String itemId) {
    setState(() {
      final current = _cart[itemId] ?? 0;
      if (current <= 1) {
        _cart.remove(itemId);
      } else {
        _cart[itemId] = current - 1;
      }
    });
  }

  void _clearActiveOrder() {
    setState(() {
      _cart.clear();
      _amountDigits = '';
    });
  }

  // Cashiers CAN ring up sales while Cashier Lock is active.
  void _onKeypadTap(String key) {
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

  Future<void> _showAddCatalogItemDialog() async {
    if (widget.lockController.isLocked) return;
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();

    final created = await showDialog<PosCatalogItem>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Quick Item'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Item Name',
                border: OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: priceCtrl,
              decoration: const InputDecoration(
                labelText: 'Price (SPORE)',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.number,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              final price = BigInt.tryParse(priceCtrl.text.trim());
              if (name.isEmpty || price == null || price <= BigInt.zero) return;
              Navigator.of(ctx).pop(
                PosCatalogItem(
                  id: 'item_${DateTime.now().microsecondsSinceEpoch}',
                  name: name,
                  priceRaw: price,
                ),
              );
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );

    nameCtrl.dispose();
    priceCtrl.dispose();

    if (created != null && mounted) {
      setState(() => _catalog.add(created));
    }
  }

  void _removeCatalogItem(PosCatalogItem item) {
    if (widget.lockController.isLocked) return;
    setState(() {
      _catalog.removeWhere((e) => e.id == item.id);
      _cart.remove(item.id);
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

  // Cashiers CAN run NFC/QR checkout while Cashier Lock is active.
  Future<void> _startCheckout() async {
    final amount = _effectiveTotal;
    if (amount <= BigInt.zero) return;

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
      _clearActiveOrder();
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = widget.lockController.isLocked;
    final currentNote = widget.lockController.formatCurrentOrderNote();
    final total = _effectiveTotal;

    return PopScope(
      canPop: !locked,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !locked,
          title: Text(locked ? 'POS Locked • Cashier Mode' : 'Spore POS Register'),
          actions: [
            if (!locked && _mode == _PosInputMode.items)
              IconButton(
                tooltip: 'Add Catalog Item',
                icon: const Icon(Icons.add_box_outlined),
                onPressed: _showAddCatalogItemDialog,
              ),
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
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 16,
                    horizontal: 16,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _nfcReady ? 'NFC HCE + QR Ready' : 'QR Checkout Ready',
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                          if (_mode == _PosInputMode.items && _cartItemCount > 0)
                            Text(
                              '$_cartItemCount item${_cartItemCount == 1 ? '' : 's'} in cart',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                      Row(
                        children: [
                          Text(
                            total > BigInt.zero ? '$total SPORE' : '0 SPORE',
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                          ),
                          if (total > BigInt.zero)
                            IconButton(
                              tooltip: 'Clear Order',
                              icon: const Icon(Icons.close, size: 20),
                              onPressed: _clearActiveOrder,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SegmentedButton<_PosInputMode>(
                  segments: const [
                    ButtonSegment(
                      value: _PosInputMode.items,
                      icon: Icon(Icons.grid_view_rounded),
                      label: Text('Items'),
                    ),
                    ButtonSegment(
                      value: _PosInputMode.keypad,
                      icon: Icon(Icons.dialpad_rounded),
                      label: Text('Keypad'),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (selection) {
                    setState(() => _mode = selection.first);
                  },
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _mode == _PosInputMode.items
                      ? _buildCatalogGrid(locked)
                      : _buildKeypadGrid(),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: total > BigInt.zero ? _startCheckout : null,
                  icon: Icon(_nfcReady ? Icons.contactless : Icons.qr_code_2),
                  label: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      'Charge $total SPORE • $currentNote',
                      style: const TextStyle(
                        fontSize: 17,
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

  Widget _buildCatalogGrid(bool locked) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_cart.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: _catalog.where((i) => (_cart[i.id] ?? 0) > 0).map((item) {
                final qty = _cart[item.id]!;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InputChip(
                    label: Text('${item.name} ×$qty'),
                    onPressed: () => _decrementCatalogItem(item.id),
                    onDeleted: () => _decrementCatalogItem(item.id),
                  ),
                );
              }).toList(growable: false),
            ),
          ),
        if (_cart.isNotEmpty) const SizedBox(height: 8),
        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.9,
            ),
            itemCount: _catalog.length,
            itemBuilder: (context, index) {
              final item = _catalog[index];
              final qty = _cart[item.id] ?? 0;
              return Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _addCatalogItem(item),
                  onLongPress: locked ? null : () => _removeCatalogItem(item),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                item.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (qty > 0)
                              Badge(label: Text('$qty')),
                          ],
                        ),
                        Text(
                          '${item.priceRaw} SPORE',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildKeypadGrid() {
    return GridView.count(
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
          onPressed: () => _onKeypadTap(label),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      }).toList(growable: false),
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
