import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class AccountFrontier {
  final String accountHex;
  final String? frontierHashHex;
  final BigInt balance;
  final String representativeHex;
  final bool forkWarning;

  const AccountFrontier({
    required this.accountHex,
    required this.frontierHashHex,
    required this.balance,
    required this.representativeHex,
    required this.forkWarning,
  });
}

class LedgerBlockRecord {
  final String hashHex;
  final String accountHex;
  final String previousHex;
  final String representativeHex;
  final BigInt balance;
  final BigInt amountDelta;
  final String linkHex;
  final String counterpartyHex;
  final String blockType;
  final String? note;
  final int finalityTier;
  final int createdAtMs;

  const LedgerBlockRecord({
    required this.hashHex,
    required this.accountHex,
    required this.previousHex,
    required this.representativeHex,
    required this.balance,
    required this.amountDelta,
    required this.linkHex,
    required this.counterpartyHex,
    required this.blockType,
    required this.note,
    required this.finalityTier,
    required this.createdAtMs,
  });
}

/// Offline SQLite state-chain ledger, POS receipt log, and Geo-Drop deduplicator.
class LocalLedgerDatabase {
  final Database _db;

  LocalLedgerDatabase._(this._db);

  static Future<LocalLedgerDatabase> open({String? dbPath}) async {
    final resolvedPath =
        dbPath ?? p.join(await getDatabasesPath(), 'spore_ledger.sqlite');

    final db = await openDatabase(
      resolvedPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE frontiers (
            account_hex TEXT PRIMARY KEY,
            frontier_hash_hex TEXT,
            balance_raw TEXT NOT NULL,
            representative_hex TEXT NOT NULL,
            fork_warning INTEGER NOT NULL DEFAULT 0,
            updated_at_ms INTEGER NOT NULL
          );
        ''');

        await db.execute('''
          CREATE TABLE blocks (
            hash_hex TEXT PRIMARY KEY,
            account_hex TEXT NOT NULL,
            previous_hex TEXT NOT NULL,
            representative_hex TEXT NOT NULL,
            balance_raw TEXT NOT NULL,
            amount_delta_raw TEXT NOT NULL,
            link_hex TEXT NOT NULL,
            counterparty_hex TEXT NOT NULL,
            signature_hex TEXT NOT NULL,
            work_hex TEXT NOT NULL,
            block_type TEXT NOT NULL,
            note TEXT,
            finality_tier INTEGER NOT NULL DEFAULT 0,
            created_at_ms INTEGER NOT NULL
          );
        ''');

        await db.execute(
          'CREATE INDEX idx_blocks_account_time ON blocks(account_hex, created_at_ms DESC);',
        );
        await db.execute('CREATE INDEX idx_blocks_link ON blocks(link_hex);');

        await db.execute('''
          CREATE TABLE claimed_drops (
            h3_cell_index INTEGER NOT NULL,
            epoch_id INTEGER NOT NULL,
            claim_hash_hex TEXT NOT NULL,
            claimer_hex TEXT NOT NULL,
            created_at_ms INTEGER NOT NULL,
            PRIMARY KEY (h3_cell_index, epoch_id)
          );
        ''');
      },
    );

    return LocalLedgerDatabase._(db);
  }

  Future<AccountFrontier> getOrCreateFrontier(
    String accountHex, {
    required String defaultRepresentativeHex,
  }) async {
    final normalized = accountHex.toLowerCase();
    final rows = await _db.query(
      'frontiers',
      where: 'account_hex = ?',
      whereArgs: [normalized],
      limit: 1,
    );

    if (rows.isNotEmpty) {
      return _frontierFromRow(rows.first);
    }

    final defaultRep = defaultRepresentativeHex.toLowerCase();
    await _db.insert(
      'frontiers',
      {
        'account_hex': normalized,
        'frontier_hash_hex': null,
        'balance_raw': '0',
        'representative_hex': defaultRep,
        'fork_warning': 0,
        'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    final insertedRows = await _db.query(
      'frontiers',
      where: 'account_hex = ?',
      whereArgs: [normalized],
      limit: 1,
    );
    if (insertedRows.isEmpty) {
      throw StateError('Frontier insert did not produce an account row.');
    }
    return _frontierFromRow(insertedRows.first);
  }

  Future<bool> hasBlockWithLink(String linkHex) async {
    final rows = await _db.query(
      'blocks',
      columns: ['hash_hex'],
      where: 'link_hex = ?',
      whereArgs: [linkHex.toLowerCase()],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> commitBlock({
    required String hashHex,
    required String accountHex,
    required String previousHex,
    required String representativeHex,
    required BigInt newBalance,
    required BigInt amountDelta,
    required String linkHex,
    required String counterpartyHex,
    required String signatureHex,
    required String workHex,
    required String blockType,
    String? note,
    required int finalityTier,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final normHash = hashHex.toLowerCase();
    final normAccount = accountHex.toLowerCase();
    final normRep = representativeHex.toLowerCase();

    await _db.transaction((txn) async {
      final insertedId = await txn.insert(
        'blocks',
        {
          'hash_hex': normHash,
          'account_hex': normAccount,
          'previous_hex': previousHex.toLowerCase(),
          'representative_hex': normRep,
          'balance_raw': newBalance.toString(),
          'amount_delta_raw': amountDelta.toString(),
          'link_hex': linkHex.toLowerCase(),
          'counterparty_hex': counterpartyHex.toLowerCase(),
          'signature_hex': signatureHex.toLowerCase(),
          'work_hex': workHex.toLowerCase(),
          'block_type': blockType,
          'note': note,
          'finality_tier': finalityTier,
          'created_at_ms': nowMs,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      if (insertedId == 0) return;

      await txn.insert(
        'frontiers',
        {
          'account_hex': normAccount,
          'frontier_hash_hex': normHash,
          'balance_raw': newBalance.toString(),
          'representative_hex': normRep,
          'fork_warning': 0,
          'updated_at_ms': nowMs,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<bool> isDropClaimed({
    required int h3CellIndex,
    required int epochId,
  }) async {
    final rows = await _db.query(
      'claimed_drops',
      columns: ['claim_hash_hex'],
      where: 'h3_cell_index = ? AND epoch_id = ?',
      whereArgs: [h3CellIndex, epochId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<bool> recordClaimedDrop({
    required int h3CellIndex,
    required int epochId,
    required String claimHashHex,
    required String claimerHex,
  }) async {
    final inserted = await _db.insert(
      'claimed_drops',
      {
        'h3_cell_index': h3CellIndex,
        'epoch_id': epochId,
        'claim_hash_hex': claimHashHex.toLowerCase(),
        'claimer_hex': claimerHex.toLowerCase(),
        'created_at_ms': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    return inserted > 0;
  }

  Future<List<LedgerBlockRecord>> getTransactionHistory(
    String accountHex, {
    int limit = 100,
  }) async {
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'Must be > 0');
    }

    final rows = await _db.query(
      'blocks',
      where: 'account_hex = ?',
      whereArgs: [accountHex.toLowerCase()],
      orderBy: 'created_at_ms DESC',
      limit: limit,
    );

    return rows
        .map(
          (row) => LedgerBlockRecord(
            hashHex: row['hash_hex'] as String,
            accountHex: row['account_hex'] as String,
            previousHex: row['previous_hex'] as String,
            representativeHex: row['representative_hex'] as String,
            balance: BigInt.parse(row['balance_raw'] as String),
            amountDelta: BigInt.parse(row['amount_delta_raw'] as String),
            linkHex: row['link_hex'] as String,
            counterpartyHex: row['counterparty_hex'] as String,
            blockType: row['block_type'] as String,
            note: row['note'] as String?,
            finalityTier: row['finality_tier'] as int,
            createdAtMs: row['created_at_ms'] as int,
          ),
        )
        .toList(growable: false);
  }

  Future<String> exportPosSalesCsv(String accountHex, {int? sinceMs}) async {
    final where = sinceMs == null
        ? "account_hex = ? AND block_type IN ('open', 'receive')"
        : "account_hex = ? AND block_type IN ('open', 'receive') AND created_at_ms >= ?";
    final whereArgs = sinceMs == null
        ? <Object>[accountHex.toLowerCase()]
        : <Object>[accountHex.toLowerCase(), sinceMs];

    final rows = await _db.query(
      'blocks',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'created_at_ms ASC',
    );

    final buffer =
        StringBuffer('timestamp_ms,tx_hash,sender,amount_raw,inline_note\n');
    for (final row in rows) {
      buffer.writeln(
        '${row['created_at_ms']},${row['hash_hex']},${row['counterparty_hex']},${row['amount_delta_raw']},${_csvCell(row['note'] as String? ?? '', protectFormula: true)}',
      );
    }
    return buffer.toString();
  }

  Future<void> close() => _db.close();

  static AccountFrontier _frontierFromRow(Map<String, Object?> row) =>
      AccountFrontier(
        accountHex: row['account_hex'] as String,
        frontierHashHex: row['frontier_hash_hex'] as String?,
        balance: BigInt.parse(row['balance_raw'] as String),
        representativeHex: row['representative_hex'] as String,
        forkWarning: (row['fork_warning'] as int) != 0,
      );

  static String _csvCell(String value, {bool protectFormula = false}) {
    final safeValue = protectFormula &&
            RegExp(r'^\s*[=+\-@]').hasMatch(value)
        ? "'$value"
        : value;
    return '"${safeValue.replaceAll('"', '""')}"';
  }
}
