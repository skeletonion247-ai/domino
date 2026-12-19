import 'package:flutter_test/flutter_test.dart';

import 'package:domino/services/frame_catalog.dart';
import 'package:domino/services/player_profile.dart';

void main() {
  test('default is free; a frame requires its tier mission to be claimed', () {
    final profile = PlayerProfile.instance;
    profile.setFrame('');
    profile.setUnlockedFrameAssets(const []);

    final rookie = kFrames.firstWhere((frame) => frame.tier == 1);
    expect(rookie.missionKey, 'play3');
    expect(profile.isFrameUnlocked(''), isTrue);
    expect(profile.isFrameUnlocked(rookie.asset), isFalse);

    // Trying to equip a locked frame is ignored.
    profile.setFrame(rookie.asset);
    expect(profile.selectedFrameAsset, isEmpty);
    expect(profile.frameAsset, isEmpty);

    // The mission claim grants every frame in the tier, not just one preview.
    final rookieSet = kFrames
        .where((frame) => frame.missionKey == rookie.missionKey)
        .map((frame) => frame.asset)
        .toSet();
    expect(rookieSet, isNotEmpty);
    profile.setUnlockedFrameAssets(rookieSet);
    expect(profile.isFrameUnlocked(rookie.asset), isTrue);
    profile.setFrame(rookie.asset);
    expect(profile.frameAsset, rookie.asset);
  });

  test('each frame tier is earned from a mission, never open by default', () {
    expect(kFrames, isNotEmpty);
    expect(kFrames.every((frame) => frame.missionKey.isNotEmpty), isTrue);
    expect(kFrames.map((frame) => frame.missionKey).toSet(), {
      'play3',
      'doubles5',
      'win2',
      'score100',
      'noPass',
      'inviteFriend',
    });
  });
}
