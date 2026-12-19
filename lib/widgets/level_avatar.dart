import 'package:flutter/material.dart';

import '../services/frame_catalog.dart';
import 'team_avatar.dart';

/// Only high-level players receive a visible glow.
const int kGlowLevel = 60;

class _Tier {
  final Color light;
  final Color mid;
  final Color dark;

  const _Tier(this.light, this.mid, this.dark);
}

_Tier _tierFor(int level) {
  if (level >= 60) {
    return const _Tier(Color(0xFFE7D8FF), Color(0xFF9B74F5), Color(0xFF402575));
  }
  if (level >= 30) {
    return const _Tier(Color(0xFFFFE7A0), Color(0xFFE3A928), Color(0xFF70440D));
  }
  if (level >= 10) {
    return const _Tier(Color(0xFFF7FBFF), Color(0xFFAEBBCB), Color(0xFF46566B));
  }
  return const _Tier(Color(0xFFF3C99F), Color(0xFFB87333), Color(0xFF542E18));
}

int _derivedLevel(String name) {
  if (name.isEmpty) return 1;
  var hash = 11;
  for (final unit in name.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return hash % 30 + 1;
}

/// A custom faceted frame with a small level medallion. The frame uses a
/// softened octagonal silhouette, layered metal, and restrained pip details.
class LevelAvatar extends StatelessWidget {
  final String name;
  final int team;
  final int level;
  final double size;
  final String frameAsset;

  /// Picked avatar (0-based); -1 derives one from the name.
  final int avatarIndex;

  const LevelAvatar({
    super.key,
    required this.name,
    required this.team,
    // -1 means "unknown" (bots / seats without server data): derive a stable
    // cosmetic level from the name. 0 is a real level (brand-new account).
    this.level = -1,
    this.size = 46,
    this.frameAsset = '',
    this.avatarIndex = -1,
  });

  Widget _framed(int actualLevel) {
    final frame = frameByAsset(frameAsset);
    final open = frame?.openFraction ?? 0.40;
    final tier = _tierFor(actualLevel);
    final diameter = size * open * 2;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (actualLevel >= kGlowLevel)
            Container(
              width: size * 0.88,
              height: size * 0.88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: tier.mid.withValues(alpha: 0.55),
                    blurRadius: size * 0.2,
                    spreadRadius: size * 0.02,
                  ),
                ],
              ),
            ),
          ClipOval(
            child: SizedBox(
              width: diameter,
              height: diameter,
              child: OverflowBox(
                minWidth: size * 0.92,
                maxWidth: size * 0.92,
                minHeight: size * 0.92,
                maxHeight: size * 0.92,
                child: Image.asset(
                  avatarAssetForIndex(avatarIndex, name),
                  width: size * 0.92,
                  height: size * 0.92,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => ColoredBox(
                    color: const Color(0xFF263238),
                    child: Center(
                      child: Text(
                        name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: size * 0.22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Image.asset(
            frameAsset,
            width: size,
            height: size,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
          Positioned(
            right: -1,
            bottom: -1,
            child: _LevelMedallion(
              level: actualLevel,
              tier: tier,
              diameter: size * 0.30,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actualLevel = level >= 0 ? level : _derivedLevel(name);
    final tier = _tierFor(actualLevel);
    if (frameAsset.isNotEmpty) return _framed(actualLevel);
    return _circular(actualLevel, tier);
  }

  /// Default look when no frame is selected: a clean circular photo with a
  /// team-coloured ring, matching the frame catalogue instead of the old
  /// octagonal crest.
  Widget _circular(int actualLevel, _Tier tier) {
    final teamTint = teamColor(team);
    final ring = (size * 0.055).clamp(2.0, 4.0);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (actualLevel >= kGlowLevel)
            Container(
              width: size * 0.9,
              height: size * 0.9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: tier.mid.withValues(alpha: 0.48),
                    blurRadius: size * 0.28,
                    spreadRadius: size * 0.025,
                  ),
                ],
              ),
            ),
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF20262E),
              border: Border.all(color: teamTint, width: ring),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  blurRadius: size * 0.12,
                  offset: Offset(0, size * 0.05),
                ),
              ],
            ),
            child: Padding(
              padding: EdgeInsets.all(ring),
              child: ClipOval(
                child: Image.asset(
                  avatarAssetForIndex(avatarIndex, name),
                  width: double.infinity,
                  height: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => ColoredBox(
                    color: const Color(0xFF263238),
                    child: Center(
                      child: Text(
                        name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: size * 0.3,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: -size * 0.02,
            bottom: -size * 0.02,
            child: _LevelMedallion(
              level: actualLevel,
              tier: tier,
              diameter: size * 0.34,
            ),
          ),
        ],
      ),
    );
  }
}

class _LevelMedallion extends StatelessWidget {
  final int level;
  final _Tier tier;
  final double diameter;

  const _LevelMedallion({
    required this.level,
    required this.tier,
    required this.diameter,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: diameter,
      height: diameter,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF141A22),
        border: Border.all(color: tier.mid, width: diameter * 0.085),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: diameter * 0.2,
            offset: Offset(0, diameter * 0.05),
          ),
        ],
      ),
      child: Text(
        '$level',
        maxLines: 1,
        style: TextStyle(
          color: Colors.white,
          fontSize: diameter * (level >= 100 ? 0.34 : 0.42),
          fontWeight: FontWeight.w900,
          height: 1,
        ),
      ),
    );
  }
}
