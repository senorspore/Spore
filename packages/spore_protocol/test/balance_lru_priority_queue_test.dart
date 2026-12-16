import 'dart:typed_data';

import 'package:spore_protocol/spore_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('BalanceLruPriorityQueue', () {
    test('maps balances into bounded logarithmic buckets', () {
      expect(BalanceLruPriorityQueue.bucketForBalance(BigInt.from(-1)), 0);
      expect(BalanceLruPriorityQueue.bucketForBalance(BigInt.zero), 0);
      expect(BalanceLruPriorityQueue.bucketForBalance(BigInt.one), 0);
      expect(BalanceLruPriorityQueue.bucketForBalance(BigInt.from(4)), 1);
      expect(
        BalanceLruPriorityQueue.bucketForBalance(
          (BigInt.one << 128) - BigInt.one,
        ),
        62,
      );
      expect(BalanceLruPriorityQueue.bucketForBalance(BigInt.one << 200), 62);
    });

    test(
      'deduplicates, dequeues LRU within a bucket, and round-robins buckets',
      () {
        final queue = BalanceLruPriorityQueue();
        final oldest = _block('oldest', 'a', 1, 20);
        final lru = _block('lru', 'b', 1, 10);
        final higherBucket = _block('higher', 'c', 4, 1);

        expect(queue.enqueue(oldest), isTrue);
        expect(queue.enqueue(lru), isTrue);
        expect(queue.enqueue(higherBucket), isTrue);
        expect(queue.enqueue(lru), isFalse);
        expect(queue.length, 3);

        expect(queue.dequeueNext()?.blockHashHex, 'lru');
        expect(queue.dequeueNext()?.blockHashHex, 'higher');
        expect(queue.dequeueNext()?.blockHashHex, 'oldest');
        expect(queue.dequeueNext(), isNull);
        expect(queue.isEmpty, isTrue);
      },
    );

    test('per-account cap evicts only a strictly lower-priority block', () {
      final queue = BalanceLruPriorityQueue(maxBlocksPerAccount: 1);
      final current = _block('current', 'account', 1, 20);

      expect(queue.enqueue(current), isTrue);
      expect(queue.enqueue(_block('same-priority', 'account', 1, 20)), isFalse);
      expect(queue.enqueue(_block('newer', 'account', 1, 30)), isFalse);

      final higherPriority = _block('higher-priority', 'account', 1, 10);
      expect(queue.enqueue(higherPriority), isTrue);
      expect(queue.containsHash('current'), isFalse);
      expect(queue.containsHash('higher-priority'), isTrue);
      expect(queue.countForAccount('account'), 1);
    });

    test('global cap rejects ties and evicts lower-priority entries', () {
      final queue = BalanceLruPriorityQueue(maxTotalBlocks: 2);
      expect(queue.enqueue(_block('first', 'a', 1, 20)), isTrue);
      expect(queue.enqueue(_block('second', 'b', 1, 10)), isTrue);
      expect(queue.enqueue(_block('tie', 'c', 1, 20)), isFalse);

      expect(queue.enqueue(_block('higher', 'd', 4, 0)), isTrue);
      expect(queue.length, 2);
      expect(queue.containsHash('higher'), isTrue);
      expect(queue.containsHash('first'), isFalse);
      expect(queue.countForAccount('a'), 0);
      expect(queue.countForAccount('b'), 1);
    });

    test(
      'remove, clear, and queued hash snapshots keep bookkeeping consistent',
      () {
        final queue = BalanceLruPriorityQueue();
        queue.enqueue(_block('one', 'a', 1, 1));
        queue.enqueue(_block('two', 'b', 1, 2));
        final snapshot = queue.queuedHashes;

        expect(snapshot.toSet(), {'one', 'two'});
        expect(() => snapshot.add('three'), throwsUnsupportedError);
        expect(queue.removeByHash('one'), isTrue);
        expect(queue.removeByHash('missing'), isFalse);
        expect(snapshot.toSet(), {'one', 'two'});
        expect(queue.countForAccount('a'), 0);

        queue.clear();
        expect(queue.isEmpty, isTrue);
        expect(queue.queuedHashes, isEmpty);
        expect(queue.countForAccount('b'), 0);
      },
    );

    test('rejects invalid capacity limits', () {
      expect(
        () => BalanceLruPriorityQueue(maxTotalBlocks: 0),
        throwsArgumentError,
      );
      expect(
        () => BalanceLruPriorityQueue(maxBlocksPerAccount: 0),
        throwsArgumentError,
      );
    });
  });
}

QueuedBlock _block(
  String hash,
  String account,
  int balance,
  int timestamp,
) =>
    QueuedBlock(
      blockHashHex: hash,
      accountHex: account,
      balance: BigInt.from(balance),
      lastUsedTimestampMs: timestamp,
      rawPayload: Uint8List(0),
    );
