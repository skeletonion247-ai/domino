import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:domino/services/player_profile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final entry in const <String, String>{
    'assets/frames/legend_crimson_dragon.png':
        'assets/frames/legend_crimson_dragon_frame.png',
    'assets/frames/legend_aether_wings.png':
        'assets/frames/legend_aether_wings_frame.png',
    'assets/frames/legend_golden_dragon.png':
        'assets/frames/legend_golden_dragon_frame.png',
    'assets/frames/user_added/frame_aether_wings.png':
        'assets/frames/user_added/frame_aether_wings_sized.png',
    'assets/frames/user_added/frame_peacock.png':
        'assets/frames/user_added/frame_peacock_sized.png',
    'assets/frames/user_added/frame_cosmic.png':
        'assets/frames/user_added/frame_cosmic_sized.png',
    'assets/frames/user_added/frame_forest_guardian.png':
        'assets/frames/user_added/frame_forest_guardian_sized.png',
    'assets/frames/user_added/frame_ossuary.png':
        'assets/frames/user_added/frame_ossuary_sized.png',
    'assets/frames/user_added/frame_iron_dragon.png':
        'assets/frames/user_added/frame_iron_dragon_sized.png',
    'assets/frames/user_added/frame_bone_crown.png':
        'assets/frames/user_added/frame_bone_crown_sized.png',
    'assets/frames/user_added/frame_crimson_wyrm.png':
        'assets/frames/user_added/frame_crimson_wyrm_sized.png',
    'assets/frames/user_added/frame_aether_orbit.png':
        'assets/frames/user_added/frame_aether_orbit_sized.png',
  }.entries) {
    test(
      'migrates equipped ${entry.key.split('/').last} to transparent asset',
      () async {
        SharedPreferences.setMockInitialValues({'profile.frame': entry.key});

        final profile = PlayerProfile.instance;
        await profile.load();

        expect(profile.selectedFrameAsset, entry.value);
        // Legacy local selections remain stored, but are not rendered until the
        // account's claimed-mission data confirms the reward.
        expect(profile.frameAsset, isEmpty);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('profile.frame'), entry.value);
      },
    );
  }
}
