import 'dart:collection';
import 'dart:typed_data';

/// Represents a validated block waiting in the local relay or unpocketed queue.
class QueuedBlock {
  final String blockHashHex;
  final String accountHex;
  final BigInt balance;
  final int lastUsedTimestampMs;
  final Uint8List rawPayload;

  const QueuedBlock({
    required this.blockHashHex,
    required this.accountHex,
    required this.balance,
    required this.lastUsedTimestampMs,
    required this.rawPayload,
  });
}

/// Nano V28-inspired Balance + LRU Priority Queue with Bounded Block Backlog (BBB).
///
/// - Partitions blocks into 63 logarithmic balance buckets (`0..62`).
/// - Within each bucket, serves the least-recently-used (oldest timestamp)
///   entry first.
/// - Dequeues across active buckets in round-robin order so small accounts are
///   never starved while high-stake traffic retains priority bandwidth.
/// - Enforces strict memory bounds (`maxTotalBlocks` and `maxBlocksPerAccount`),
///   evicting only strictly lower-priority entries when full.
class BalanceLruPriorityQueue {
  static const int bucketCount = 63;

  final int maxTotalBlocks;
  final int maxBlocksPerAccount;

  final List<List<QueuedBlock>> _buckets =
      List.generate(bucketCount, (_) => <QueuedBlock>[]);
  final Map<String, int> _bucketByHash = {};
  final Map<String, int> _accountCounts = {};

  int _totalBlocks = 0;
  int _roundRobinCursor = 0;

  BalanceLruPriorityQueue({
    this.maxTotalBlocks = 500,
    this.maxBlocksPerAccount = 16,
  }) {
    if (maxTotalBlocks <= 0) {
      throw ArgumentError.value(maxTotalBlocks, 'maxTotalBlocks', 'Must be > 0');
    }
    if (maxBlocksPerAccount <= 0) {
      throw ArgumentError.value(
        maxBlocksPerAccount,
        'maxBlocksPerAccount',
        'Must be > 0',
      );
    }
  }

  int get length => _totalBlocks;
  bool get isEmpty => _totalBlocks == 0;
  bool get isNotEmpty => _totalBlocks > 0;

  bool containsHash(String blockHashHex) =>
      _bucketByHash.containsKey(blockHashHex);

  int countForAccount(String accountHex) => _accountCounts[accountHex] ?? 0;

  /// Maps a uint128 raw balance into one of 63 logarithmic buckets (`0..62`).
  static int bucketForBalance(BigInt balance) {
    if (balance <= BigInt.zero) return 0;
    final idx = (balance.bitLength - 1) >> 1;
    if (idx < 0) return 0;
    if (idx >= bucketCount) return bucketCount - 1;
    return idx;
  }

  /// Inserts [block] into the queue if deduplicated and permitted by BBB caps.
  /// Returns `true` if inserted, `false` if duplicate or rejected due to lower
  /// priority.
  bool enqueue(QueuedBlock block) {
    if (_bucketByHash.containsKey(block.blockHashHex)) {
      return false;
    }

    final bucketIdx = bucketForBalance(block.balance);
    final currentAccountCount = _accountCounts[block.accountHex] ?? 0;

    if (currentAccountCount >= maxBlocksPerAccount) {
      final evicted = _evictLowestPriorityForAccount(
        accountHex: block.accountHex,
        candidateBucket: bucketIdx,
        candidateTimestampMs: block.lastUsedTimestampMs,
      );
      if (!evicted) return false;
    }

    if (_totalBlocks >= maxTotalBlocks) {
      final evicted = _evictGlobalLowestPriority(
        candidateBucket: bucketIdx,
        candidateTimestampMs: block.lastUsedTimestampMs,
      );
      if (!evicted) return false;
    }

    _buckets[bucketIdx].add(block);
    _bucketByHash[block.blockHashHex] = bucketIdx;
    _accountCounts[block.accountHex] =
        (_accountCounts[block.accountHex] ?? 0) + 1;
    _totalBlocks++;
    return true;
  }

  /// Dequeues the next block using round-robin across buckets and LRU within
  /// the selected bucket.
  QueuedBlock? dequeueNext() {
    if (_totalBlocks == 0) return null;

    for (var offset = 0; offset < bucketCount; offset++) {
      final idx = (_roundRobinCursor + offset) % bucketCount;
      final bucket = _buckets[idx];
      if (bucket.isEmpty) continue;

      var lruPos = 0;
      for (var i = 1; i < bucket.length; i++) {
        if (bucket[i].lastUsedTimestampMs <
            bucket[lruPos].lastUsedTimestampMs) {
          lruPos = i;
        }
      }

      final removed = bucket.removeAt(lruPos);
      _decrementBookkeeping(removed);
      _roundRobinCursor = (idx + 1) % bucketCount;
      return removed;
    }

    return null;
  }

  /// Removes a specific block by hash (e.g., once confirmed or pocketed).
  bool removeByHash(String blockHashHex) {
    final bucketIdx = _bucketByHash[blockHashHex];
    if (bucketIdx == null) return false;

    final bucket = _buckets[bucketIdx];
    final pos = bucket.indexWhere((block) => block.blockHashHex == blockHashHex);
    if (pos == -1) return false;

    final removed = bucket.removeAt(pos);
    _decrementBookkeeping(removed);
    return true;
  }

  void clear() {
    for (final bucket in _buckets) {
      bucket.clear();
    }
    _bucketByHash.clear();
    _accountCounts.clear();
    _totalBlocks = 0;
    _roundRobinCursor = 0;
  }

  /// Evicts the lowest-priority entry for [accountHex] only if the incoming
  /// candidate has strictly higher priority.
  bool _evictLowestPriorityForAccount({
    required String accountHex,
    required int candidateBucket,
    required int candidateTimestampMs,
  }) {
    int? victimBucket;
    int? victimPos;
    QueuedBlock? victim;

    for (var b = 0; b <= candidateBucket; b++) {
      final list = _buckets[b];
      for (var i = 0; i < list.length; i++) {
        final item = list[i];
        if (item.accountHex != accountHex) continue;

        final isStrictlyLower = b < candidateBucket ||
            (b == candidateBucket &&
                item.lastUsedTimestampMs > candidateTimestampMs);
        if (!isStrictlyLower) continue;

        if (victim == null ||
            b < victimBucket! ||
            (b == victimBucket &&
                item.lastUsedTimestampMs > victim.lastUsedTimestampMs)) {
          victimBucket = b;
          victimPos = i;
          victim = item;
        }
      }
    }

    if (victim == null || victimBucket == null || victimPos == null) {
      return false;
    }

    _buckets[victimBucket].removeAt(victimPos);
    _decrementBookkeeping(victim);
    return true;
  }

  /// Evicts the lowest-priority entry across the queue only if it is strictly
  /// lower priority than the candidate.
  bool _evictGlobalLowestPriority({
    required int candidateBucket,
    required int candidateTimestampMs,
  }) {
    for (var b = 0; b <= candidateBucket; b++) {
      final list = _buckets[b];
      if (list.isEmpty) continue;

      int? victimPos;
      for (var i = 0; i < list.length; i++) {
        final item = list[i];
        final isStrictlyLower = b < candidateBucket ||
            (b == candidateBucket &&
                item.lastUsedTimestampMs > candidateTimestampMs);
        if (!isStrictlyLower) continue;

        if (victimPos == null ||
            item.lastUsedTimestampMs > list[victimPos].lastUsedTimestampMs) {
          victimPos = i;
        }
      }

      if (victimPos != null) {
        final removed = list.removeAt(victimPos);
        _decrementBookkeeping(removed);
        return true;
      }
    }
    return false;
  }

  void _decrementBookkeeping(QueuedBlock block) {
    _bucketByHash.remove(block.blockHashHex);
    final prevCount = _accountCounts[block.accountHex] ?? 0;
    if (prevCount <= 1) {
      _accountCounts.remove(block.accountHex);
    } else {
      _accountCounts[block.accountHex] = prevCount - 1;
    }
    _totalBlocks--;
  }

  /// Read-only snapshot of queued hashes for diagnostics and tests.
  UnmodifiableListView<String> get queuedHashes =>
      UnmodifiableListView(_bucketByHash.keys.toList());
}
