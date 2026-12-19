/// Shared level / XP rules for Domino.
///
/// The same numbers are mirrored on the server (`server/bin/progression.dart`)
/// so online matches, practice matches and the profile page all agree.
///
/// Design goals:
/// * A brand-new account starts at level 0 with 0 XP.
/// * Every finished match gives XP, win or lose — playing is what levels you.
/// * Winning is always worth more than losing, and doing well (more match
///   points) plus win streaks give a small extra bonus.
class Progression {
  Progression._();

  /// XP for finishing a match you won, before bonuses.
  static const int winBaseXp = 50;

  /// XP for finishing a match you lost, before bonuses. Always > 0 so a
  /// losing player still progresses.
  static const int lossBaseXp = 20;

  /// Maximum bonus from the match score (0..100 points).
  static const int maxScoreBonus = 20;

  /// Maximum bonus for a win streak.
  static const int maxStreakBonus = 10;

  /// XP needed to go from [level] to [level] + 1.
  ///
  /// Level 0 -> 1 needs 100 XP, then each level adds 50 XP to the goal.
  static int xpGoal(int level) => 100 + (level < 0 ? 0 : level) * 50;

  /// Small performance bonus: 1 XP per 5 match points, capped.
  static int scoreBonus(int matchPoints) =>
      (matchPoints ~/ 5).clamp(0, maxScoreBonus);

  /// Streak bonus: 2 XP for every consecutive win after the first, capped.
  static int streakBonus(int winStreak) =>
      winStreak <= 1 ? 0 : ((winStreak - 1) * 2).clamp(0, maxStreakBonus);

  /// Total XP earned for one finished match.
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

  /// Adds [gained] XP to a `(level, xp)` pair, rolling over as many levels as
  /// needed. Returns the new values.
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