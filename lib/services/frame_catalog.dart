/// All avatar frames. [openFraction] is the radius of the transparent centre
/// as a fraction of the frame image size, used to fit the avatar inside.
class FrameStyle {
  final String asset;
  final String name;
  final int tier;
  final double openFraction;

  const FrameStyle({
    required this.asset,
    required this.name,
    required this.tier,
    required this.openFraction,
  });

  bool get isLegend => tier >= 6;

  /// Mission claim required to permanently earn this frame tier.
  ///
  /// Frames within a tier share the tier's mission reward. A claimed mission
  /// unlocks the full set in that tier on the account.
  String get missionKey {
    switch (tier) {
      case 1:
        return 'play3';
      case 2:
        return 'doubles5';
      case 3:
        return 'win2';
      case 4:
        return 'score100';
      case 5:
        return 'noPass';
      default:
        return 'inviteFriend';
    }
  }
}

/// Human-readable mission associated with each frame tier.
const Map<String, String> kFrameMissionTitles = {
  'play3': 'Play 3 matches',
  'doubles5': 'Play 5 doubles',
  'win2': 'Win 2 matches in a row',
  'score100': 'Score 100 points',
  'noPass': 'Finish a hand without passing',
  'inviteFriend': 'Invite a friend',
};

const List<FrameStyle> kFrames = [
  // Tier 1 — Rookie
  FrameStyle(
    asset: 'assets/frames/frame_t1_1.png',
    name: 'Rookie Blue',
    tier: 1,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t1_2.png',
    name: 'Rookie Mint',
    tier: 1,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t1_3.png',
    name: 'Rookie Peach',
    tier: 1,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t1_4.png',
    name: 'Rookie Lilac',
    tier: 1,
    openFraction: 0.40,
  ),
  // Tier 2 — Bronze
  FrameStyle(
    asset: 'assets/frames/frame_t2_1.png',
    name: 'Bronze Copper',
    tier: 2,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t2_2.png',
    name: 'Bronze Teal',
    tier: 2,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t2_3.png',
    name: 'Bronze Rose',
    tier: 2,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t2_4.png',
    name: 'Bronze Olive',
    tier: 2,
    openFraction: 0.40,
  ),
  // Tier 3 — Silver
  FrameStyle(
    asset: 'assets/frames/frame_t3_1.png',
    name: 'Silver Steel',
    tier: 3,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t3_2.png',
    name: 'Silver Gunmetal',
    tier: 3,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t3_3.png',
    name: 'Silver Blue',
    tier: 3,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t3_4.png',
    name: 'Silver Champagne',
    tier: 3,
    openFraction: 0.40,
  ),
  // Tier 4 — Gold
  FrameStyle(
    asset: 'assets/frames/frame_t4_1.png',
    name: 'Gold Sun',
    tier: 4,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t4_2.png',
    name: 'Gold Emerald',
    tier: 4,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t4_3.png',
    name: 'Gold Ruby',
    tier: 4,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t4_4.png',
    name: 'Gold Sapphire',
    tier: 4,
    openFraction: 0.40,
  ),
  // Tier 5 — Legend (code-made)
  FrameStyle(
    asset: 'assets/frames/frame_t5_1.png',
    name: 'Legend Prism',
    tier: 5,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t5_2.png',
    name: 'Legend Violet',
    tier: 5,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t5_3.png',
    name: 'Legend Ice',
    tier: 5,
    openFraction: 0.40,
  ),
  FrameStyle(
    asset: 'assets/frames/frame_t5_4.png',
    name: 'Legend Crimson',
    tier: 5,
    openFraction: 0.40,
  ),
  // Mythic — painted legendary frames
  FrameStyle(
    asset: 'assets/frames/legend_crimson_dragon_frame.png',
    name: 'Crimson Dragon',
    tier: 6,
    openFraction: 0.287,
  ),
  FrameStyle(
    asset: 'assets/frames/legend_aether_wings_frame.png',
    name: 'Aether Wings',
    tier: 6,
    openFraction: 0.262,
  ),
  FrameStyle(
    asset: 'assets/frames/legend_golden_dragon_frame.png',
    name: 'Golden Dragon',
    tier: 6,
    openFraction: 0.246,
  ),
  // User-provided designs, cleaned into transparent frame-only PNG overlays.
  FrameStyle(
    asset: 'assets/frames/user_added/frame_aether_wings_sized.png',
    name: 'Aether Wings II',
    tier: 6,
    openFraction: 0.256,
  ),
  FrameStyle(
    asset: 'assets/frames/user_added/frame_peacock_sized.png',
    name: 'Peacock',
    tier: 6,
    openFraction: 0.230,
  ),
  FrameStyle(
    asset: 'assets/frames/user_added/frame_cosmic_sized.png',
    name: 'Astral Cosmos',
    tier: 6,
    openFraction: 0.228,
  ),
  FrameStyle(
    asset: 'assets/frames/user_added/frame_forest_guardian_sized.png',
    name: 'Forest Guardian',
    tier: 6,
    openFraction: 0.227,
  ),
  FrameStyle(
    asset: 'assets/frames/user_added/frame_ossuary_sized.png',
    name: 'Ossuary',
    tier: 6,
    openFraction: 0.282,
  ),
  FrameStyle(
    asset: 'assets/frames/user_added/frame_iron_dragon_sized.png',
    name: 'Iron Dragon',
    tier: 6,
    openFraction: 0.240,
  ),
  FrameStyle(
    asset: 'assets/frames/user_added/frame_bone_crown_sized.png',
    name: 'Bone Crown',
    tier: 6,
    openFraction: 0.291,
  ),
  FrameStyle(
    asset: 'assets/frames/user_added/frame_crimson_wyrm_sized.png',
    name: 'Crimson Wyrm',
    tier: 6,
    openFraction: 0.303,
  ),
  FrameStyle(
    asset: 'assets/frames/user_added/frame_aether_orbit_sized.png',
    name: 'Aether Orbit',
    tier: 6,
    openFraction: 0.246,
  ),
];

FrameStyle? frameByAsset(String asset) {
  for (final f in kFrames) {
    if (f.asset == asset) return f;
  }
  return null;
}

String frameTierName(int tier) {
  switch (tier) {
    case 1:
      return 'ROOKIE';
    case 2:
      return 'BRONZE';
    case 3:
      return 'SILVER';
    case 4:
      return 'GOLD';
    case 5:
      return 'LEGEND';
    default:
      return 'MYTHIC';
  }
}
