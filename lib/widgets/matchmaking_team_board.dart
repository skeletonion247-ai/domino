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

/// Four seat panels clustered around the middle of the screen: one per
/// quadrant (top-left / bottom-left are Green seats, top-right / bottom-right
/// are Red seats). Pass seats in server order (0,1,2,3).
class MatchmakingTeamBoard extends StatelessWidget {
  final List<MatchmakingSeatData> seats;

  const MatchmakingTeamBoard({super.key, required this.seats});

  MatchmakingSeatData _seat(int index) =>
      index < seats.length ? seats[index] : const MatchmakingSeatData();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Big avatars, but the whole group stays in the middle of the table.
        final avatarSize = (math.min(
          constraints.maxWidth / 2.4,
          constraints.maxHeight / 2.4,
        )).clamp(56.0, 96.0);
        // The cell holds the halo, the name and the level badge.
        final halo = avatarSize * 1.55;
        final cellW = math.max(halo, avatarSize + 26) + 4;
        final cellH = halo + 36;
        const gap = 4.0;

        Widget cell(int seatIndex, int team) => SizedBox(
          width: cellW,
          height: cellH,
          child: _Quadrant(
            seat: _seat(seatIndex),
            team: team,
            avatarSize: avatarSize,
          ),
        );

        return Stack(
          children: [
            // The cross lines cut the whole screen into four quadrants.
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _CrossLinesPainter()),
              ),
            ),
            // The four seats sit right around the middle point.
            Positioned.fill(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        cell(0, 0),
                        const SizedBox(width: gap),
                        cell(1, 1),
                      ],
                    ),
                    const SizedBox(height: gap),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        cell(2, 0),
                        const SizedBox(width: gap),
                        cell(3, 1),
                      ],
                    ),
                  ],
                ),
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Soft team-coloured halo behind the avatar.
        Container(
          width: avatarSize * 1.55,
          height: avatarSize * 1.55,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                color.withValues(alpha: 0.4),
                color.withValues(alpha: 0.0),
              ],
            ),
          ),
          child: Center(
            child: seat.isOpen
                ? const _OpenSeat()
                : LevelAvatar(
                    name: seat.name,
                    team: team,
                    level: seat.level,
                    size: avatarSize,
                    avatarIndex: seat.avatarIndex,
                    frameAsset: seat.frameAsset,
                  ),
          ),
        ),
        const SizedBox(height: 2),
        if (!seat.isOpen) ...[
          SizedBox(
            width: avatarSize + 24,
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
          const SizedBox(height: 2),
          _levelChip(seat.level),
        ],
      ],
    );
  }

  /// Small gold badge with the player's level (number only: the frame
  /// already carries a level medallion).
  Widget _levelChip(int level) {
    final text = level < 0 ? '·' : '$level';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [ArcadeColors.gold, ArcadeColors.goldDeep],
        ),
        borderRadius: BorderRadius.circular(7),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 5,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: ArcadeColors.navyDeep,
          fontSize: 8,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.4,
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
