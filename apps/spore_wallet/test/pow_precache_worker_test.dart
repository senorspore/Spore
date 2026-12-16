import 'dart:typed_data';

import 'package:spore_wallet/pow_precache_worker.dart';
import 'package:test/test.dart';

void main() {
  test('validates root length before starting native work', () {
    final worker = PowPrecacheWorker();
    expect(() => worker.precomputeFor(Uint8List(31)), throwsArgumentError);
    expect(worker.hasCachedWorkFor(Uint8List(32)), isFalse);
  });

  test('validates root length before on-demand generation', () async {
    final worker = PowPrecacheWorker();

    await expectLater(
      worker.consumeOrGenerate(Uint8List(31)),
      throwsArgumentError,
    );
  });
}
