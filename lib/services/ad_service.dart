import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// AdMob IDs for Dominoes DZ.
const String kAdMobAppId = 'ca-app-pub-7982538022248076~7267495664';
const String kRewardedAdUnitId = 'ca-app-pub-7982538022248076/2436648848';

/// Interstitial unit ID — fill this after creating the unit in AdMob.
const String kInterstitialAdUnitId = '';

/// Google's official sample units: always fill and are safe for development.
const String _testRewardedId = 'ca-app-pub-3940256099942544/5224354917';
const String _testInterstitialId = 'ca-app-pub-3940256099942544/1033173712';

/// Abstraction over the ad SDK so the UI does not depend on a specific
/// provider. Rewarded ads only return true after the SDK verifies the reward.
abstract class AdService {
  Future<void> init();
  Future<bool> showRewardedAd({required String rewardType});
  Future<void> showInterstitial();
}

/// Used on web (AdMob is Android/iOS only) and in tests.
class UnavailableAdService implements AdService {
  @override
  Future<void> init() async {}

  @override
  Future<bool> showRewardedAd({required String rewardType}) async {
    // No ad SDK is available. Returning false prevents any caller from
    // granting a reward without a verified completed ad.
    return false;
  }

  @override
  Future<void> showInterstitial() async {}
}

/// Real AdMob rewarded + interstitial ads (Android/iOS).
///
/// Debug builds use Google's sample units so development never creates
/// invalid traffic on the live unit. Release builds use the real IDs above.
class AdMobAdService implements AdService {
  RewardedAd? _rewarded;
  InterstitialAd? _interstitial;
  Future<void>? _initFuture;

  String get _rewardedId => kDebugMode ? _testRewardedId : kRewardedAdUnitId;

  String get _interstitialId => kDebugMode || kInterstitialAdUnitId.isEmpty
      ? _testInterstitialId
      : kInterstitialAdUnitId;

  @override
  Future<void> init() => _initFuture ??= _initialize();

  Future<void> _initialize() async {
    try {
      await MobileAds.instance.initialize();
    } catch (_) {
      // Missing plugin on non-mobile targets: ads simply stay unavailable.
      return;
    }
    await _loadRewarded();
    await _loadInterstitial();
  }

  Future<void> _loadRewarded() async {
    if (_rewarded != null) return;
    final done = Completer<void>();
    try {
      await RewardedAd.load(
        adUnitId: _rewardedId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            _rewarded = ad;
            if (!done.isCompleted) done.complete();
          },
          onAdFailedToLoad: (error) {
            if (!done.isCompleted) done.complete();
          },
        ),
      ).timeout(
        const Duration(seconds: 12),
        onTimeout: () {
          if (!done.isCompleted) done.complete();
        },
      );
    } catch (_) {
      if (!done.isCompleted) done.complete();
    }
    await done.future;
  }

  Future<void> _loadInterstitial() async {
    if (_interstitial != null) return;
    final done = Completer<void>();
    try {
      await InterstitialAd.load(
        adUnitId: _interstitialId,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _interstitial = ad;
            if (!done.isCompleted) done.complete();
          },
          onAdFailedToLoad: (_) {
            if (!done.isCompleted) done.complete();
          },
        ),
      ).timeout(
        const Duration(seconds: 12),
        onTimeout: () {
          if (!done.isCompleted) done.complete();
        },
      );
    } catch (_) {
      if (!done.isCompleted) done.complete();
    }
    await done.future;
  }

  @override
  Future<bool> showRewardedAd({required String rewardType}) async {
    await init();
    if (_rewarded == null) await _loadRewarded();
    final ad = _rewarded;
    if (ad == null) return false;
    _rewarded = null;

    final closed = Completer<void>();
    var earned = false;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        if (!closed.isCompleted) closed.complete();
        unawaited(_loadRewarded());
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        if (!closed.isCompleted) closed.complete();
        unawaited(_loadRewarded());
      },
    );

    try {
      await ad.show(
        onUserEarnedReward: (ad, reward) {
          earned = true;
        },
      );
    } catch (_) {
      ad.dispose();
      unawaited(_loadRewarded());
      return false;
    }
    await closed.future.timeout(const Duration(seconds: 120), onTimeout: () {});
    return earned;
  }

  @override
  Future<void> showInterstitial() async {
    await init();
    if (_interstitial == null) await _loadInterstitial();
    final ad = _interstitial;
    if (ad == null) return;
    _interstitial = null;

    final closed = Completer<void>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        if (!closed.isCompleted) closed.complete();
        unawaited(_loadInterstitial());
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        if (!closed.isCompleted) closed.complete();
        unawaited(_loadInterstitial());
      },
    );

    try {
      await ad.show();
    } catch (_) {
      ad.dispose();
      unawaited(_loadInterstitial());
      return;
    }
    await closed.future.timeout(const Duration(seconds: 60), onTimeout: () {});
  }
}

final AdService adService = kIsWeb ? UnavailableAdService() : AdMobAdService();
