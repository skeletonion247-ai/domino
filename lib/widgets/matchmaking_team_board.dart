import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/translations.dart';
import '../theme/arcade_ui.dart';
import 'level_avatar.dart';
import 'menu_ui.dart';
import 'team_avatar.dart';

/// A player's public lobby information. No private hand data belongs here.
class MatchmakingSeatData {
  final String name;
  final bool you;
  final bool bot;
  final int level;
  final int avatarIndex;
  final String frameAsset;

  const MatchmakingSeatData({
    this.name = '',
    this.you = false,
    this.bot = false,
    this.level = -1,
    this.avatarIndex = -1,
    this.frameAsset = '',
  });

  bool get isOpen => name.isEmpty;
}

/// Matchmaking lobby: the main menu backdrop, cut into four quadrants by one
/// vertical and one horizontal line, with one player in each quadrant.
class MatchmakingLobby extends StatelessWidget {
  final List<MatchmakingSeatData> seats;
  final String status;
  final String? error;
  final VoidCallback onCancel;
  final Widget? banner;

  const MatchmakingLobby({
    super.key,
    required this.seats,
    required this.status,
    required this.onCancel,
    this.error,
    this.banner,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: MenuBackdrop()),
          SafeArea(
            child: Column(
              children: [
                if (banner != null) banner!,
                const SizedBox(height: 12),
                ArcadePanel(
                  radius: 14,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 8,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      status,
                      maxLines: 1,
                      style: const TextStyle(
                        color: ArcadeColors.navy,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.6,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(child: MatchmakingTeamBoard(seats: seats)),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      tr(error!),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                SizedBox(
                  width: 170,
                  child: ArcadeButton(
                    onTap: onCancel,
                    height: 44,
                    depth: 5,
                    radius: 14,
                    faceColors: const [Colors.white, ArcadeColors.frost],
                    edgeColor: ArcadeColors.frostEdge,
                    child: Center(
                      child: Text(
                        tr('CANCEL'),
                        style: const TextStyle(
                          color: ArcadeColors.navy,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.8,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The split between the two teams: one vertical and one horizontal line that
/// cut the board area into four quadrants.
class _CrossLinesPainter extends CustomPainter {
  const _CrossLinesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final shadow = Paint()
      ..color = const Color(0x400B2A5B)
      ..strokeWidth = 4;
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..strokeWidth = 2;
    final vx = size.width / 2;
    final hy = size.height / 2;
    canvas.drawLine(Offset(vx, 0), Offset(vx, size.height), shadow);
    canvas.drawLine(Offset(0, hy), Offset(size.width, hy), shadow);
    canvas.drawLine(Offset(vx, 0), Offset(vx, size.height), line);
    canvas.drawLine(Offset(0, hy), Offset(size.width, hy), line);
  }

  @override
  bool shouldRepaint(covariant _CrossLinesPainter oldDelegate) => false;
}

/// Four quadrants: top-left / bottom-left are Green seats, top-right /
/// bottom-right are Red seats. Pass seats in server order (0,1,2,3).
class MatchmakingTeamBoard extends StatelessWidget {
  final List<MatchmakingSeatData> seats;

  const MatchmakingTeamBoard({super.key, required this.seats});

  MatchmakingSeatData _seat(int index) =>
      index < seats.length ? seats[index] : const MatchmakingSeatData();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final avatarSize =
            (math.min(constraints.maxWidth / 2, constraints.maxHeight / 2) *
                    0.32)
                .clamp(44.0, 68.0);
        return Stack(
          children: [
            Positioned.fill(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: _Quadrant(
                            seat: _seat(0),
                            team: 0,
                            avatarSize: avatarSize,
                          ),
                        ),
                        Expanded(
                          child: _Quadrant(
                            seat: _seat(2),
                            team: 0,
                            avatarSize: avatarSize,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: _Quadrant(
                            seat: _seat(1),
                            team: 1,
                            avatarSize: avatarSize,
                          ),
                        ),
                        Expanded(
                          child: _Quadrant(
                            seat: _seat(3),
                            team: 1,
                            avatarSize: avatarSize,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // The cross lines sit exactly on the quadrant borders.
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _CrossLinesPainter()),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Quadrant extends StatelessWidget {
  final MatchmakingSeatData seat;
  final int team;
  final double avatarSize;

  const _Quadrant({
    required this.seat,
    required this.team,
    required this.avatarSize,
  });

  @override
  Widget build(BuildContext context) {
    final color = teamColor(team);
    return Center(
      child: seat.isOpen
          ? const _OpenSeat()
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Soft team-coloured halo behind the avatar.
                Container(
                  width: avatarSize * 1.7,
                  height: avatarSize * 1.7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        color.withValues(alpha: 0.38),
                        color.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                  child: Center(
                    child: LevelAvatar(
                      name: seat.name,
                      team: team,
                      level: seat.level,
                      size: avatarSize,
                      avatarIndex: seat.avatarIndex,
                      frameAsset: seat.frameAsset,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: 130,
                  child: Text(
                    seat.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: seat.you ? const Color(0xFFFFE082) : Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.3,
                      shadows: const [
                        Shadow(
                          color: Color(0xAA0B2A5B),
                          blurRadius: 6,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                _levelChip(seat.level, seat.you),
              ],
            ),
    );
  }

  /// Small gold badge with the player's level, like the main menu profile.
  Widget _levelChip(int level, bool you) {
    final text = level < 0 ? '·' : '${tr('LEVEL')} $level';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [ArcadeColors.gold, ArcadeColors.goldDeep],
        ),
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        text,
        style: TextStyle(
          color: you ? ArcadeColors.navy : ArcadeColors.navyDeep,
          fontSize: 8,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _OpenSeat extends StatefulWidget {
  const _OpenSeat();

  @override
  State<_OpenSeat> createState() => _OpenSeatState();
}

class _OpenSeatState extends State<_OpenSeat>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(
        begin: 0.4,
        end: 0.9,
      ).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
      child: const Text(
        '···',
        style: TextStyle(
          color: Colors.white,
          fontSize: 28,
          fontWeight: FontWeight.w900,
          height: 1,
          letterSpacing: 2,
          shadows: [
            Shadow(
              color: Color(0xAA0B2A5B),
              blurRadius: 6,
              offset: Offset(0, 1),
            ),
          ],
        ),
      ),
    );
  }
}
