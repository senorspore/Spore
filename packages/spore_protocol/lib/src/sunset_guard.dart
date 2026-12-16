/// Hardcoded 365-day / 100% supply cap sunset enforcement.
class SunsetGuard {
  static const int maxDistributionEpoch = 365;
  static final BigInt totalSupplyCap =
      BigInt.parse('100000000000000000000000000000');

  static bool isSunsetActive({
    required int currentEpoch,
    required BigInt totalMintedSupply,
  }) {
    return currentEpoch > maxDistributionEpoch ||
        totalMintedSupply >= totalSupplyCap;
  }

  static bool shouldAcceptGeoClaim({
    required int claimEpoch,
    required int currentEpoch,
    required BigInt totalMintedSupply,
    required BigInt claimAmount,
  }) {
    if (isSunsetActive(
      currentEpoch: currentEpoch,
      totalMintedSupply: totalMintedSupply,
    )) {
      return false;
    }
    if (claimEpoch < 1 || claimEpoch > maxDistributionEpoch) return false;
    if (claimAmount <= BigInt.zero) return false;
    if (totalMintedSupply + claimAmount > totalSupplyCap) return false;
    return true;
  }
}
