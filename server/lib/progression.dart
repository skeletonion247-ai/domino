/// Shared level / XP rules for Domino.
///
/// IMPORTANT: keep these numbers in sync with `lib/game/progression.dart` in
/// the Flutter app. The server is authoritative for online matches; the client
/// uses the same formula to draw progress and to award practice matches.
class Progression {
  Progression._();

  static const int winBaseXp = 50;
  static const int lossBaseXp = 20;
  static const int maxScoreBonus = 20;
  static const int maxStreakBonus = 10;

  /// XP needed to go from [level] to [level] + 1.
  static int xpGoal(int level) => 100 + (level < 0 ? 0 : level) * 50;

  static int scoreBonus(int matchPoints) =>
      (matchPoints ~/ 5).clamp(0, maxScoreBonus);

  static int streakBonus(int winStreak) =>
      winStreak <= 1 ? 0 : ((winStreak - 1) * 2).clamp(0, maxStreakBonus);

  static int matchXp({
    required bool win,
    required int matchPoints,
    int winStreak = 0,
  }) {
    final base = win ? winBaseXp : lossBaseXp;
    final bonus = scoreBonus(matchPoints) +
        (win ? streakBonus(winStreak) : 0);
    return base + bonus;
  }

  static ({int level, int xp}) apply(int level, int xp, int gained) {
    var l = level < 0 ? 0 : level;
    var x = (xp < 0 ? 0 : xp) + (gained < 0 ? 0 : gained);
    while (x >= xpGoal(l)) {
      x -= xpGoal(l);
      l += 1;
    }
    return (level: l, xp: x);
  }
}