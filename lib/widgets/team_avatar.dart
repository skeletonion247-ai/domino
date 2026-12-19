import 'package:flutter/material.dart';

/// Team colours used everywhere in the game: team 0 = green, team 1 = red.
const Color kTeamGreen = Color(0xFF43A047);
const Color kTeamRed = Color(0xFFE53935);

Color teamColor(int team) => team == 0 ? kTeamGreen : kTeamRed;
String teamName(int team) => team == 0 ? 'GREEN' : 'RED';

const int kAvatarCount = 8;

/// Stable avatar index derived from the player name, so every device shows the
/// same face for the same player.
int avatarIndexFor(String name) {
  if (name.isEmpty) return 0;
  var h = 7;
  for (final c in name.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h % kAvatarCount;
}

String avatarAssetFor(String name) =>
    'assets/avatars/avatar_${avatarIndexFor(name) + 1}.png';

/// The avatar the player picked (0-based). Falls back to the stable name hash
/// when the server has no choice for that seat (bots, old clients).
String avatarAssetForIndex(int index, String name) => index < 0
    ? avatarAssetFor(name)
    : 'assets/avatars/avatar_${index % kAvatarCount + 1}.png';

/// Circular avatar image with a optional team-coloured ring.
class TeamAvatar extends StatelessWidget {
  final String name;
  final int team;
  final double size;
  final bool showTeamRing;

  const TeamAvatar({
    super.key,
    required this.name,
    required this.team,
    this.size = 38,
    this.showTeamRing = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF1E1E1E),
        border: Border.all(
          color: showTeamRing ? teamColor(team) : Colors.white24,
          width: showTeamRing ? 2.5 : 1.5,
        ),
      ),
      child: ClipOval(
        child: Image.asset(
          avatarAssetFor(name),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Center(
            child: Text(
              name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: size * 0.4,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small "GREEN" / "RED" pill.
class TeamBadge extends StatelessWidget {
  final int team;
  final double fontSize;

  const TeamBadge({super.key, required this.team, this.fontSize = 8});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: teamColor(team),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        teamName(team),
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}
