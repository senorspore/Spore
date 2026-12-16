import 'package:spore_protocol/spore_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('SunsetGuard', () {
    test('activates after epoch 365 or once supply reaches the cap', () {
      expect(
        SunsetGuard.isSunsetActive(
          currentEpoch: 365,
          totalMintedSupply: BigInt.zero,
        ),
        isFalse,
      );
      expect(
        SunsetGuard.isSunsetActive(
          currentEpoch: 366,
          totalMintedSupply: BigInt.zero,
        ),
        isTrue,
      );
      expect(
        SunsetGuard.isSunsetActive(
          currentEpoch: 1,
          totalMintedSupply: SunsetGuard.totalSupplyCap,
        ),
        isTrue,
      );
    });

    test('accepts valid claims only while within epoch and supply limits', () {
      expect(
        SunsetGuard.shouldAcceptGeoClaim(
          claimEpoch: 365,
          currentEpoch: 365,
          totalMintedSupply: BigInt.zero,
          claimAmount: BigInt.one,
        ),
        isTrue,
      );
      expect(
        SunsetGuard.shouldAcceptGeoClaim(
          claimEpoch: 366,
          currentEpoch: 365,
          totalMintedSupply: BigInt.zero,
          claimAmount: BigInt.one,
        ),
        isFalse,
      );
      expect(
        SunsetGuard.shouldAcceptGeoClaim(
          claimEpoch: 1,
          currentEpoch: 365,
          totalMintedSupply: SunsetGuard.totalSupplyCap - BigInt.one,
          claimAmount: BigInt.from(2),
        ),
        isFalse,
      );
      expect(
        SunsetGuard.shouldAcceptGeoClaim(
          claimEpoch: 1,
          currentEpoch: 366,
          totalMintedSupply: BigInt.zero,
          claimAmount: BigInt.one,
        ),
        isFalse,
      );
    });
  });
}
