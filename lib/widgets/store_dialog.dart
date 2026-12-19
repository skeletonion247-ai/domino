import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../l10n/translations.dart';
import '../services/account_service.dart';
import '../services/ad_service.dart';
import '../services/player_profile.dart';
import '../theme/arcade_ui.dart';

/// Rewards for one completed rewarded ad in the store.
const int kAdRewardCoins = 100;
const int kAdRewardGems = 5;

/// Store sheet opened from the coin / gem pills on the main menu.
///
/// Every offer plays a rewarded video ad first and only grants the reward
/// after the SDK confirms it was watched (`onUserEarnedReward`).
class StoreDialog extends StatefulWidget {
  const StoreDialog({super.key});

  @override
  State<StoreDialog> createState() => _StoreDialogState();
}

class _StoreDialogState extends State<StoreDialog> {
  String? _busy;
  String? _notice;
  bool _noticeError = false;

  bool get _loggedIn => AccountService.instance.userId != null;

  void _setNotice(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _notice = message;
      _noticeError = error;
    });
  }

  Future<void> _watch(String type) async {
    if (_busy != null) return;
    if (kIsWeb) {
      _setNotice(tr('Ads are only available in the Android app.'), error: true);
      return;
    }
    if (!_loggedIn && PlayerProfile.instance.adRewardsLeftToday <= 0) {
      _setNotice(tr('Daily ad reward limit reached.'), error: true);
      return;
    }

    setState(() {
      _busy = type;
      _notice = null;
    });

    final earned = await adService.showRewardedAd(rewardType: 'shop_$type');
    if (!mounted) return;
    if (!earned) {
      setState(() => _busy = null);
      final detail = adService.lastRewardedError;
      final base = tr('The ad could not be completed. Try again later.');
      _setNotice(
        detail == null || detail.isEmpty ? base : '$base\n[$detail]',
        error: true,
      );
      return;
    }

    final coins = type == 'coins' ? kAdRewardCoins : 0;
    final gems = type == 'gems' ? kAdRewardGems : 0;

    if (_loggedIn) {
      // The server credits the account wallet and enforces the daily cap.
      final result = await AccountService.instance.claimAdReward(type);
      if (!mounted) return;
      if (result == null || result['ok'] != true) {
        setState(() => _busy = null);
        final reason = result?['message']?.toString();
        _setNotice(
          reason != null && reason.isNotEmpty
              ? tr(reason)
              : tr('Reward not confirmed. Try again.'),
          error: true,
        );
        return;
      }
    } else {
      final profile = PlayerProfile.instance;
      profile.recordGuestAdReward();
      if (coins > 0) profile.addCoins(coins);
      if (gems > 0) profile.addGems(gems);
    }

    if (!mounted) return;
    final parts = <String>[];
    if (coins > 0) parts.add('+$coins ${tr('coins')}');
    if (gems > 0) parts.add('+$gems ${tr('gems')}');
    setState(() => _busy = null);
    _setNotice('${tr('Reward added!')} ${parts.join(' · ')}');
  }

  Widget _balancePill(String asset, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: ArcadeColors.navy.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(asset, width: 22, height: 22),
          const SizedBox(width: 6),
          Text(
            value,
            style: const TextStyle(
              color: ArcadeColors.navy,
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _offerCard({
    required String type,
    required String asset,
    required String amount,
    required String hint,
  }) {
    final busy = _busy == type;
    final locked = _busy != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF7FBFF), Color(0xFFDCEEFF)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: ArcadeColors.skyMid.withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      child: Row(
        children: [
          Image.asset(asset, width: 44, height: 44),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  amount,
                  style: const TextStyle(
                    color: ArcadeColors.navy,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hint,
                  style: TextStyle(
                    color: ArcadeColors.navy.withValues(alpha: 0.65),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 104,
            child: ArcadeButton(
              onTap: locked ? null : () => _watch(type),
              height: 40,
              depth: 5,
              radius: 14,
              faceColors: busy
                  ? const [Color(0xFFB0BEC5), Color(0xFF78909C)]
                  : const [ArcadeColors.aqua, ArcadeColors.aquaDeep],
              edgeColor: const Color(0xFF0D7A6A),
              child: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        valueColor: AlwaysStoppedAnimation(Colors.white),
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          tr('WATCH AD'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: ArcadePanel(
            radius: 26,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            borderColor: ArcadeColors.gold.withValues(alpha: 0.85),
            child: ListenableBuilder(
              listenable: PlayerProfile.instance,
              builder: (context, _) {
                final profile = PlayerProfile.instance;
                final left = profile.adRewardsLeftToday;
                final hint = _loggedIn
                    ? tr('Free rewards reset every day.')
                    : '${tr('Free rewards reset every day.')} '
                          '${tr('Left today')}: $left';
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            tr('STORE'),
                            style: const TextStyle(
                              color: ArcadeColors.navy,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.5,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: tr('Close'),
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: ArcadeColors.navy,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _balancePill(
                          'assets/ui/icon_ico_coin.png',
                          profile.formattedCoins,
                        ),
                        const SizedBox(width: 10),
                        _balancePill(
                          'assets/ui/icon_ico_gem.png',
                          '${profile.gems}',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _offerCard(
                      type: 'coins',
                      asset: 'assets/ui/icon_ico_coin.png',
                      amount: '+$kAdRewardCoins ${tr('coins')}',
                      hint: tr('Watch a short ad to get coins'),
                    ),
                    const SizedBox(height: 10),
                    _offerCard(
                      type: 'gems',
                      asset: 'assets/ui/icon_ico_gem.png',
                      amount: '+$kAdRewardGems ${tr('gems')}',
                      hint: tr('Watch a short ad to get gems'),
                    ),
                    const SizedBox(height: 10),
                    if (_notice != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          _notice!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _noticeError
                                ? const Color(0xFFC62828)
                                : const Color(0xFF1B7F4B),
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      )
                    else
                      Text(
                        hint,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: ArcadeColors.navy.withValues(alpha: 0.55),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
