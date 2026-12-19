import 'dart:async';

/// Abstraction over the ad SDK so the UI does not depend on a specific
/// provider. Rewarded ads stay unavailable until a real SDK verifies that an
/// ad completed; a mock must never issue an in-game reward.
abstract class AdService {
  Future<bool> showRewardedAd({required String rewardType});
  Future<void> showInterstitial();
}

class UnavailableAdService implements AdService {
  @override
  Future<bool> showRewardedAd({required String rewardType}) async {
    // No ad SDK is configured. Returning false prevents any caller from
    // granting currency without a verified completed ad.
    return false;
  }

  @override
  Future<void> showInterstitial() async {}
}

final AdService adService = UnavailableAdService();
