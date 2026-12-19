import 'package:flutter/material.dart';

import '../l10n/translations.dart';
import '../theme/arcade_ui.dart';
import 'level_avatar.dart';
import 'team_avatar.dart';

/// Public profile shown when tapping a player avatar during a game.
class PlayerStatsData {
  final String name;
  final int team;
  final int level;
  final int gamesPlayed;
  final int wins;
  final int losses;
  final int totalScore;
  final int winStreak;
  final bool bot;
  final bool guest;
  final int avatarIndex;
  final String frameAsset;

  const PlayerStatsData({
    required this.name,
    required this.team,
    required this.level,
    this.gamesPlayed = 0,
    this.wins = 0,
    this.losses = 0,
    this.totalScore = 0,
    this.winStreak = 0,
    this.bot = false,
    this.guest = false,
    this.avatarIndex = -1,
    this.frameAsset = '',
  });

  factory PlayerStatsData.fromMap(Map<String, dynamic> m, {int team = 0}) =>
      PlayerStatsData(
        name: (m['name'] ?? 'Player').toString(),
        team: team,
        level: (m['level'] as num?)?.toInt() ?? -1,
        gamesPlayed: (m['gamesPlayed'] as num?)?.toInt() ?? 0,
        wins: (m['wins'] as num?)?.toInt() ?? 0,
        losses: (m['losses'] as num?)?.toInt() ?? 0,
        totalScore: (m['totalScore'] as num?)?.toInt() ?? 0,
        winStreak: (m['winStreak'] as num?)?.toInt() ?? 0,
        bot: m['bot'] == true,
        guest: m['guest'] == true,
        avatarIndex: (m['avatar'] as num?)?.toInt() ?? -1,
        frameAsset: (m['frame'] ?? '').toString(),
      );

  /// Practice bots have no account: give each a stable, plausible profile.
  factory PlayerStatsData.bot(String name, int team) {
    var h = 17;
    for (final c in name.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    final games = 24 + h % 140;
    final rate = 0.35 + (h % 25) / 100.0;
    final wins = (games * rate).round();
    return PlayerStatsData(
      name: name,
      team: team,
      level: -1,
      gamesPlayed: games,
      wins: wins,
      losses: games - wins,
      totalScore: wins * 42 + h % 300,
      winStreak: 1 + h % 8,
      bot: true,
    );
  }

  int get winPercent =>
      gamesPlayed == 0 ? 0 : ((wins / gamesPlayed) * 100).round();
}

Future<void> showPlayerStats(BuildContext context, PlayerStatsData stats) {
  return showDialog<void>(
    context: context,
    barrierColor: ArcadeColors.navyDeep.withValues(alpha: 0.6),
    builder: (_) => PlayerStatsDialog(stats: stats),
  );
}

class PlayerStatsDialog extends StatelessWidget {
  final PlayerStatsData stats;

  const PlayerStatsDialog({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    final team = teamColor(stats.team);
    final role = stats.bot
        ? tr('BOT')
        : stats.guest
        ? tr('GUEST')
        : tr('ONLINE');

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        width: 360,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF173F7A), ArcadeColors.navyDeep],
          ),
          border: Border.all(color: team.withValues(alpha: 0.55), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: ArcadeColors.navyDeep.withValues(alpha: 0.5),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 10, 12),
              child: Row(
                children: [
                  LevelAvatar(
                    name: stats.name,
                    team: stats.team,
                    level: stats.level,
                    size: 72,
                    avatarIndex: stats.avatarIndex,
                    frameAsset: stats.frameAsset,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stats.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _chip(tr(teamName(stats.team)), team),
                            _chip(role, Colors.white.withValues(alpha: 0.14)),
                            _chip(
                              stats.level >= 0
                                  ? '${tr('LEVEL')} ${stats.level}'
                                  : '${tr('LEVEL')} ${tr('UNRANKED')}',
                              ArcadeColors.gold.withValues(alpha: 0.2),
                              textColor: ArcadeColors.gold,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      color: Colors.white.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 1, color: Colors.white.withValues(alpha: 0.1)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
              child: Column(
                children: [
                  if (stats.guest)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        tr('Guest account — no saved stats yet'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.65),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      _stat('GAMES PLAYED', '${stats.gamesPlayed}'),
                      const SizedBox(width: 10),
                      _stat('WINS', '${stats.wins}'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _stat('LOSSES', '${stats.losses}'),
                      const SizedBox(width: 10),
                      _stat('WIN RATE', '${stats.winPercent}%'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _stat('TOTAL SCORE', '${stats.totalScore}'),
                      const SizedBox(width: 10),
                      _stat('WIN STREAK', '${stats.winStreak}'),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, Color color, {Color? textColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: textColor ?? Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.6,
        ),
      ),
    );
  }

  Widget _stat(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(label),
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.55),
                fontSize: 8.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
