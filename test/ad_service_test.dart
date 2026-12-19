import 'package:flutter_test/flutter_test.dart';

import 'package:domino/services/ad_service.dart';

void main() {
  test('unavailable rewarded ads never approve a reward', () async {
    final service = UnavailableAdService();
    expect(await service.showRewardedAd(rewardType: 'coins'), isFalse);
    expect(await service.showRewardedAd(rewardType: 'gems'), isFalse);
  });
}
