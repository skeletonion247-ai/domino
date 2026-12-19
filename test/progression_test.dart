import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:domino/game/progression.dart';
import 'package:domino/services/player_profile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('level goals start small and grow slowly', () {
    expect(Progression.xpGoal(0), 100);
    expect(Progression.xpGoal(1), 150);
    expect(Progression.xpGoal(10), 600);
    expect(Progression.xpGoal(100), 5100);
  });

  test('every match gives XP, and a win is always worth more', () {
    final loss = Progression.matchXp(win: false, matchPoints: 60);
    final win = Progression.matchXp(win: true, matchPoints: 60);
    expect(loss, greaterThanOrEqualTo(Progression.lossBaseXp));
    expect(win, greaterThan(loss));
    // A bad loss still progresses.
    expect(
      Progression.matchXp(win: false, matchPoints: 0),
      Progression.lossBaseXp,
    );
    // More match points help, but are capped.
    expect(
      Progression.scoreBonus(100),
      Progression.maxScoreBonus,
    );
  });

  test('win streaks add a small bonus, capped', () {
    expect(Progression.streakBonus(0), 0);
    expect(Progression.streakBonus(1), 0);
    expect(Progression.streakBonus(3), 4);
    expect(
      Progression.streakBonus(50),
      Progression.maxStreakBonus,
    );
  });

  test('apply rolls over multiple levels', () {
    final one = Progression.apply(0, 0, 100);
    expect(one.level, 1);
    expect(one.xp, 0);

    final many = Progression.apply(0, 0, 100 + 150 + 200 + 10);
    expect(many.level, 3);
    expect(many.xp, 10);
  });

  test('a brand-new profile starts at level 0', () async {
    SharedPreferences.setMockInitialValues({});
    final p = PlayerProfile.instance;
    await p.load();
    p.resetProgress();

    expect(p.level, 0);
    expect(p.xp, 0);
    expect(p.wins, 0);
    expect(p.losses, 0);
  });

  test('practice/online wins and losses both progress the profile', () async {
    SharedPreferences.setMockInitialValues({});
    final p = PlayerProfile.instance;
    await p.load();
    p.resetProgress();

    // A loss still earns XP.
    p.recordMatch(win: false, matchPoints: 30);
    expect(p.losses, 1);
    expect(p.xp, greaterThan(0));
    expect(p.level, 0);

    // A win earns more and counts toward the level goal.
    final before = p.xp;
    p.recordMatch(win: true, matchPoints: 100);
    expect(p.wins, 1);
    expect(p.xp, greaterThan(before));

    // Enough wins eventually level the account up.
    for (var i = 0; i < 20; i++) {
      p.recordMatch(win: true, matchPoints: 100);
    }
    expect(p.level, greaterThan(0));
  });
}