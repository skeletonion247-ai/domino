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

  /// Why the last rewarded ad attempt did not grant a reward, for
  /// diagnostics shown to the player. Null when the last call succeeded.
  String? get lastRewardedError => null;
}

/// Used on web (AdMob is Android/iOS only) and in tests.
class UnavailableAdService implements AdService {
  @override
  String? get lastRewardedError => null;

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
  Future<void>? _rewardedLoad;
  String? _lastRewardedError;
  String? _lastRewardedLoadError;
  String? _initError;

  @override
  String? get lastRewardedError => _lastRewardedError;

  String get _rewardedId => kDebugMode ? _testRewardedId : kRewardedAdUnitId;

  String get _interstitialId => kDebugMode || kInterstitialAdUnitId.isEmpty
      ? _testInterstitialId
      : kInterstitialAdUnitId;

  @override
  Future<void> init() => _initFuture ??= _initialize();

  Future<void> _initialize() async {
    try {
      await MobileAds.instance.initialize();
    } catch (error) {
      // Missing plugin on non-mobile targets: ads simply stay unavailable.
      _initError = 'MobileAds init: $error';
      debugPrint('AdMob $_initError');
      return;
    }
    debugPrint(
      'AdMob initialized; rewarded unit=$_rewardedId interstitial=$_interstitialId',
    );
    await _loadRewarded();
    await _loadInterstitial();
  }

  Future<void> _loadRewarded() {
    if (_rewarded != null) return Future.value();
    return _rewardedLoad ??= _doLoadRewarded().whenComplete(
      () => _rewardedLoad = null,
    );
  }

  Future<void> _doLoadRewarded() async {
    if (_rewarded != null) return;
    _lastRewardedLoadError = null;
    final done = Completer<void>();
    try {
      await RewardedAd.load(
        adUnitId: _rewardedId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            debugPrint('AdMob rewarded ad loaded.');
            _rewarded = ad;
            if (!done.isCompleted) done.complete();
          },
          onAdFailedToLoad: (error) {
            _lastRewardedLoadError =
                'load code ${error.code}: ${error.message}';
            debugPrint('AdMob rewarded $_lastRewardedLoadError');
            if (!done.isCompleted) done.complete();
          },
        ),
      ).timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          _lastRewardedLoadError ??= 'load timed out after 15s';
          debugPrint('AdMob rewarded $_lastRewardedLoadError');
          if (!done.isCompleted) done.complete();
        },
      );
    } catch (error) {
      _lastRewardedLoadError = 'load failed: $error';
      debugPrint('AdMob rewarded $_lastRewardedLoadError');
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
    _lastRewardedError = null;
    await init();
    if (_rewarded == null) await _loadRewarded();
    final ad = _rewarded;
    if (ad == null) {
      _lastRewardedError =
          _lastRewardedLoadError ?? _initError ?? 'no ad available';
      debugPrint('AdMob rewarded unavailable: $_lastRewardedError');
      return false;
    }
    _rewarded = null;

    final closed = Completer<void>();
    var earned = false;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (ad) {
        debugPrint('AdMob rewarded ad shown.');
      },
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        if (!earned) {
          _lastRewardedError ??= 'ad closed before it finished';
        }
        if (!closed.isCompleted) closed.complete();
        unawaited(_loadRewarded());
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        _lastRewardedError = 'show code ${error.code}: ${error.message}';
        debugPrint('AdMob rewarded $_lastRewardedError');
        ad.dispose();
        if (!closed.isCompleted) closed.complete();
        unawaited(_loadRewarded());
      },
    );

    try {
      await ad.show(
        onUserEarnedReward: (ad, reward) {
          earned = true;
          debugPrint('AdMob rewarded earned: ${reward.type} ${reward.amount}');
        },
      );
    } catch (error) {
      _lastRewardedError = 'show failed: $error';
      debugPrint('AdMob rewarded $_lastRewardedError');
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
