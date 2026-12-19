import 'package:flutter/material.dart';

import '../l10n/translations.dart';
import 'level_avatar.dart';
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

/// Animated, high-visibility 2v2 lobby board. Pass seats in server order;
/// seats 0/2 are Green and 1/3 are Red.
class MatchmakingTeamBoard extends StatelessWidget {
  final List<MatchmakingSeatData> seats;

  const MatchmakingTeamBoard({super.key, required this.seats});

  MatchmakingSeatData _seat(int index) =>
      index < seats.length ? seats[index] : const MatchmakingSeatData();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _TeamRow(title: 'GREEN TEAM', team: 0, seats: [_seat(0), _seat(2)]),
        const SizedBox(height: 11),
        _TeamRow(title: 'RED TEAM', team: 1, seats: [_seat(1), _seat(3)]),
      ],
    );
  }
}

class _TeamRow extends StatelessWidget {
  final String title;
  final int team;
  final List<MatchmakingSeatData> seats;

  const _TeamRow({
    required this.title,
    required this.team,
    required this.seats,
  });

  @override
  Widget build(BuildContext context) {
    final color = teamColor(team);
    final filled = seats.where((seat) => !seat.isOpen).length;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: filled == 2 ? 0.14 : 0.085),
            color.withValues(alpha: 0.035),
          ],
        ),
        borderRadius: BorderRadius.circular(21),
        border: Border.all(
          color: color.withValues(alpha: filled == 2 ? 0.45 : 0.26),
          width: filled == 2 ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: filled == 2 ? 0.12 : 0.055),
            blurRadius: 13,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: 0.55),
                      blurRadius: 7,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                tr(title),
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.35,
                ),
              ),
              const Spacer(),
              Text(
                '$filled / 2 ${tr('PLAYERS')}',
                style: TextStyle(
                  color: color.withValues(alpha: 0.78),
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.7,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _SeatSlot(seat: seats[0], team: team),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: _SeatSlot(seat: seats[1], team: team),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SeatSlot extends StatelessWidget {
  final MatchmakingSeatData seat;
  final int team;

  const _SeatSlot({required this.seat, required this.team});

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 420),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.84, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: seat.isOpen
          ? _OpenSeat(key: const ValueKey('open-seat'), team: team)
          : _OccupiedSeat(
              key: ValueKey(
                '${seat.name}|${seat.you}|${seat.bot}|${seat.level}',
              ),
              seat: seat,
              team: team,
            ),
    );
  }
}

class _OccupiedSeat extends StatelessWidget {
  final MatchmakingSeatData seat;
  final int team;

  const _OccupiedSeat({super.key, required this.seat, required this.team});

  @override
  Widget build(BuildContext context) {
    final accent = teamColor(team);
    final label = seat.you
        ? tr('YOU')
        : seat.bot
        ? tr('BOT')
        : tr('PLAYER');

    return Container(
      constraints: const BoxConstraints(minHeight: 76),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFF0F5FB)],
        ),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: seat.you ? const Color(0xFFFFC84A) : Colors.white,
          width: seat.you ? 1.8 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0B2A5B).withValues(alpha: 0.13),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          LevelAvatar(
            name: seat.name,
            team: team,
            level: seat.level,
            size: 48,
            avatarIndex: seat.avatarIndex,
            frameAsset: seat.frameAsset,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  seat.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF102749),
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: seat.you
                        ? const Color(0xFFFFF1C9)
                        : accent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: seat.you ? const Color(0xFF8A5A00) : accent,
                      fontSize: 8,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OpenSeat extends StatefulWidget {
  final int team;

  const _OpenSeat({super.key, required this.team});

  @override
  State<_OpenSeat> createState() => _OpenSeatState();
}

class _OpenSeatState extends State<_OpenSeat>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = teamColor(widget.team);
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_pulse.value);
        return Container(
          constraints: const BoxConstraints(minHeight: 76),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.025 + 0.035 * t),
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: color.withValues(alpha: 0.18 + 0.16 * t)),
          ),
          child: Center(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Transform.scale(
                  scale: 0.94 + 0.1 * t,
                  child: Icon(
                    Icons.person_add_alt_1_rounded,
                    color: color.withValues(alpha: 0.55 + 0.3 * t),
                    size: 19,
                  ),
                ),
                const SizedBox(width: 7),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('OPEN SEAT'),
                      style: TextStyle(
                        color: color.withValues(alpha: 0.78),
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr('WAITING…'),
                      style: TextStyle(
                        color: const Color(0xFF0B2A5B).withValues(alpha: 0.55),
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
