import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../game/progression.dart';

/// One selectable avatar style: a gradient colour the player picks.
class AvatarStyle {
  final String label;
  final Color color;

  const AvatarStyle(this.label, this.color);
}

/// The eight avatars the player can choose from.
const List<AvatarStyle> kAvatars = [
  AvatarStyle('Aqua', Color(0xFF14B39B)),
  AvatarStyle('Gold', Color(0xFFF2A100)),
  AvatarStyle('Emerald', Color(0xFF1E9E3A)),
  AvatarStyle('Rose', Color(0xFFFF5FA2)),
  AvatarStyle('Azure', Color(0xFF2E94EA)),
  AvatarStyle('Ruby', Color(0xFFEF5350)),
  AvatarStyle('Amber', Color(0xFFF57C00)),
  AvatarStyle('Violet', Color(0xFF7E57C2)),
];

/// The player's local account: name, avatar, level and record. Stored with
/// shared_preferences so progress survives restarts on every platform.
class PlayerProfile extends ChangeNotifier {
  PlayerProfile._();

  static final PlayerProfile instance = PlayerProfile._();

  SharedPreferences? _prefs;

  static const _defaultName = 'PLAYER';

  /// Bumped when the progression rules change. Older local profiles used
  /// cosmetic fake values (level 15 / 1240 XP), so they are reset once.
  static const _progressionVersion = 2;

  static const _namePool = <String>[
    'NOVA',
    'RAVEN',
    'KAI',
    'LUNA',
    'ORION',
    'MILA',
    'ZEUS',
    'IRIS',
    'FELIX',
    'SAGE',
    'REX',
    'ACE',
    'NEO',
    'SKY',
    'BOLT',
    'DOM',
  ];

  /// Random one-time name for a brand-new profile, e.g. NOVA482.
  static String randomName() {
    final rng = Random();
    return '${_namePool[rng.nextInt(_namePool.length)]}'
        '${100 + rng.nextInt(900)}';
  }

  String name = _defaultName;
  int avatarIndex = 0;
  String _selectedFrameAsset = '';
  Set<String> _unlockedFrameAssets = <String>{};

  /// The equipped frame only renders after its mission reward is claimed.
  /// Keeping the stored selection separate lets it reappear when the account's
  /// claimed mission data has loaded, without showing locked frames to guests.
  String get frameAsset =>
      _selectedFrameAsset.isEmpty ||
          _unlockedFrameAssets.contains(_selectedFrameAsset)
      ? _selectedFrameAsset
      : '';

  String get selectedFrameAsset => _selectedFrameAsset;

  bool isFrameUnlocked(String asset) =>
      asset.isEmpty || _unlockedFrameAssets.contains(asset);

  /// Refreshes the frame rewards from the signed-in account's claimed
  /// missions. Called by [AccountService] whenever mission data arrives.
  void setUnlockedFrameAssets(Iterable<String> assets) {
    final next = assets.toSet();
    if (_unlockedFrameAssets.length == next.length &&
        _unlockedFrameAssets.containsAll(next)) {
      return;
    }
    _unlockedFrameAssets = next;
    notifyListeners();
  }

  // Everyone starts at zero. Real progress only comes from finished matches
  // (or from the server for a logged-in account).
  int level = 0;
  int xp = 0;
  int coins = 0;
  int gems = 0;

  /// Rewarded-ad rewards a guest device can claim per day (the server enforces
  /// the same cap for logged-in accounts).
  static const int kDailyAdRewards = 10;
  String adRewardDay = '';
  int adRewardsUsedToday = 0;

  String get _todayKey {
    final n = DateTime.now();
    return '${n.year}-${n.month}-${n.day}';
  }

  /// Guest devices keep the count locally; logged-in accounts use the server.
  int get adRewardsLeftToday {
    if (adRewardDay != _todayKey) return kDailyAdRewards;
    return (kDailyAdRewards - adRewardsUsedToday).clamp(0, kDailyAdRewards);
  }

  void recordGuestAdReward() {
    final today = _todayKey;
    if (adRewardDay != today) {
      adRewardDay = today;
      adRewardsUsedToday = 0;
    }
    adRewardsUsedToday += 1;
    final p = _prefs;
    if (p != null) {
      unawaited(p.setString('profile.adRewardDay', adRewardDay));
      unawaited(p.setInt('profile.adRewardsUsed', adRewardsUsedToday));
    }
    notifyListeners();
  }
  int wins = 0;
  int losses = 0;
  int streak = 0;
  int bestStreak = 0;

  // Guest progress waiting to be merged into an account after login.
  int pendingGames = 0;
  int pendingWins = 0;
  int pendingLosses = 0;
  int pendingXp = 0;
  int pendingCoins = 0;

  bool get hasPendingProgress =>
      pendingGames > 0 ||
      pendingWins > 0 ||
      pendingLosses > 0 ||
      pendingXp > 0 ||
      pendingCoins > 0;
  bool sound = true;
  bool music = true;
  bool vibration = true;
  bool hints = false;

  AvatarStyle get avatar => kAvatars[avatarIndex % kAvatars.length];

  String get initial =>
      name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();

  int get xpGoal => Progression.xpGoal(level);

  double get xpFraction => (xp / xpGoal).clamp(0.0, 1.0);

  String get formattedCoins {
    final s = coins.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buffer.write(',');
      buffer.write(s[i]);
    }
    return buffer.toString();
  }

  /// Reads the saved profile. Never throws; falls back to defaults.
  Future<void> load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      return;
    }
    final p = _prefs!;
    final savedName = p.getString('profile.name');
    if (savedName == null || savedName.trim().isEmpty) {
      // First launch ever: give this profile its own random name once.
      name = randomName();
      unawaited(p.setString('profile.name', name));
    } else {
      name = savedName;
    }
    avatarIndex = p.getInt('profile.avatar') ?? avatarIndex;
    _selectedFrameAsset = p.getString('profile.frame') ?? _selectedFrameAsset;
    // The original generated Legend PNGs had a baked square backdrop. Move
    // existing equipped frames to their cleaned transparent counterparts.
    const cleanedFrameAssets = <String, String>{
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
    };
    final migratedFrame = cleanedFrameAssets[_selectedFrameAsset];
    if (migratedFrame != null) {
      _selectedFrameAsset = migratedFrame;
      unawaited(p.setString('profile.frame', _selectedFrameAsset));
    }
    level = p.getInt('profile.level') ?? level;
    xp = p.getInt('profile.xp') ?? xp;
    coins = p.getInt('profile.coins') ?? coins;
    gems = p.getInt('profile.gems') ?? gems;
    adRewardDay = p.getString('profile.adRewardDay') ?? adRewardDay;
    adRewardsUsedToday =
        p.getInt('profile.adRewardsUsed') ?? adRewardsUsedToday;
    wins = p.getInt('profile.wins') ?? wins;
    losses = p.getInt('profile.losses') ?? losses;
    pendingGames = p.getInt('profile.pendingGames') ?? pendingGames;
    pendingWins = p.getInt('profile.pendingWins') ?? pendingWins;
    pendingLosses = p.getInt('profile.pendingLosses') ?? pendingLosses;
    pendingXp = p.getInt('profile.pendingXp') ?? pendingXp;
    pendingCoins = p.getInt('profile.pendingCoins') ?? pendingCoins;
    streak = p.getInt('profile.streak') ?? streak;
    bestStreak = p.getInt('profile.bestStreak') ?? bestStreak;
    sound = p.getBool('profile.sound') ?? sound;
    music = p.getBool('profile.music') ?? music;
    vibration = p.getBool('profile.vibration') ?? vibration;
    hints = p.getBool('profile.hints') ?? hints;

    final progressionVersion = p.getInt('profile.progressionVersion') ?? 0;
    if (progressionVersion < _progressionVersion) {
      // The old numbers were cosmetic placeholders, not earned progress.
      level = 0;
      xp = 0;
      wins = 0;
      losses = 0;
      streak = 0;
      bestStreak = 0;
      _save();
      unawaited(p.setInt('profile.progressionVersion', _progressionVersion));
    }
    notifyListeners();
  }

  void _save() {
    final p = _prefs;
    if (p == null) return;
    unawaited(p.setString('profile.name', name));
    unawaited(p.setInt('profile.avatar', avatarIndex));
    unawaited(p.setString('profile.frame', _selectedFrameAsset));
    unawaited(p.setInt('profile.level', level));
    unawaited(p.setInt('profile.xp', xp));
    unawaited(p.setInt('profile.coins', coins));
    unawaited(p.setInt('profile.gems', gems));
    unawaited(p.setInt('profile.wins', wins));
    unawaited(p.setInt('profile.losses', losses));
    unawaited(p.setInt('profile.pendingGames', pendingGames));
    unawaited(p.setInt('profile.pendingWins', pendingWins));
    unawaited(p.setInt('profile.pendingLosses', pendingLosses));
    unawaited(p.setInt('profile.pendingXp', pendingXp));
    unawaited(p.setInt('profile.pendingCoins', pendingCoins));
    unawaited(p.setInt('profile.streak', streak));
    unawaited(p.setInt('profile.bestStreak', bestStreak));
    unawaited(p.setBool('profile.sound', sound));
    unawaited(p.setBool('profile.music', music));
    unawaited(p.setBool('profile.vibration', vibration));
    unawaited(p.setBool('profile.hints', hints));
    unawaited(p.setInt('profile.progressionVersion', _progressionVersion));
  }

  void _changed() {
    _save();
    notifyListeners();
  }

  void setName(String value) {
    final clean = value.trim();
    if (clean.isEmpty) return;
    name = clean.toUpperCase();
    _changed();
  }

  void setAvatar(int index) {
    avatarIndex = index % kAvatars.length;
    _changed();
  }

  void setFrame(String asset) {
    if (asset.isNotEmpty && !_unlockedFrameAssets.contains(asset)) return;
    _selectedFrameAsset = asset;
    _changed();
  }

  void setSound(bool value) {
    sound = value;
    _changed();
  }

  void setMusic(bool value) {
    music = value;
    _changed();
  }

  void setVibration(bool value) {
    vibration = value;
    _changed();
  }

  void setHints(bool value) {
    hints = value;
    _changed();
  }

  void addCoins(int amount) {
    coins += amount;
    _changed();
  }

  void addGems(int amount) {
    gems += amount;
    _changed();
  }

  void setCoins(int value) {
    coins = value;
    _changed();
  }

  void setGems(int value) {
    gems = value;
    _changed();
  }

  void setWins(int value) {
    wins = value;
    _changed();
  }

  void setLosses(int value) {
    losses = value;
    _changed();
  }

  void setLevel(int value, [int? xpValue]) {
    final nextLevel = value < 0 ? 0 : value;
    final nextXp = xpValue == null ? xp : (xpValue < 0 ? 0 : xpValue);
    if (level == nextLevel && xp == nextXp) return;
    level = nextLevel;
    xp = nextXp;
    _changed();
  }

  void addXp(int amount) {
    final next = Progression.apply(level, xp, amount);
    level = next.level;
    xp = next.xp;
    _changed();
  }

  /// Credits one finished match to the local profile.
  ///
  /// [matchPoints] is the team's final match score (0..100). Both wins and
  /// losses give XP; a win is always worth more.
  void recordMatch({
    required bool win,
    int matchPoints = 0,
    bool guest = false,
  }) {
    final rewardCoins = win ? 60 : 20;
    if (win) {
      wins += 1;
      streak += 1;
      if (streak > bestStreak) bestStreak = streak;
      coins += rewardCoins;
    } else {
      losses += 1;
      streak = 0;
      coins += rewardCoins;
    }
    final gained = Progression.matchXp(
      win: win,
      matchPoints: matchPoints,
      winStreak: streak,
    );
    if (guest) {
      pendingGames += 1;
      if (win) {
        pendingWins += 1;
      } else {
        pendingLosses += 1;
      }
      pendingXp += gained;
      pendingCoins += rewardCoins;
    }
    addXp(gained);
  }

  /// Clears guest progress once the account has accepted the merge.
  void clearPendingProgress() {
    pendingGames = 0;
    pendingWins = 0;
    pendingLosses = 0;
    pendingXp = 0;
    pendingCoins = 0;
    _changed();
  }

  void resetProgress() {
    level = 0;
    xp = 0;
    wins = 0;
    losses = 0;
    streak = 0;
    bestStreak = 0;
    _changed();
  }
}
