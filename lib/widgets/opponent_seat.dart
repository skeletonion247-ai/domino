import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/translations.dart';
import '../models/player.dart';
import 'level_avatar.dart';
import 'sprite_domino_tile.dart';

/// An opponent seat: avatar, name plate, tile fan and turn timer.
class OpponentSeat extends StatelessWidget {
  final Player player;
  final int playerIndex;
  final bool isCurrentTurn;
  final double turnProgress;
  final Axis direction;

  /// On-screen seat (1 = left, 2 = top, 3 = right). Online seats rotate around
  /// the local player, so [playerIndex] (the server seat) cannot be used for
  /// layout. Defaults to [playerIndex] for the fixed practice table.
  final int layoutIndex;

  /// Key for the avatar circle (emotes aim at it).
  final Key? avatarKey;

  /// Hides the face-down tile fan, e.g. while the end-of-hand reveal shows the
  /// same tiles face-up on the table.
  final bool hideTiles;

  /// Player level from the server (0 = derive from name).
  final int level;

  /// Avatar the opponent picked (-1 = derive from name).
  final int avatarIndex;

  /// Frame the opponent equipped ('' = none).
  final String frameAsset;

  /// Server-replicated ready cue only; never carries the tile identity.
  final bool hasStagedTile;

  /// Tapping the avatar opens the opponent's profile/stats.
  final VoidCallback? onAvatarTap;

  const OpponentSeat({
    super.key,
    required this.player,
    required this.playerIndex,
    this.isCurrentTurn = false,
    this.turnProgress = 1.0,
    this.direction = Axis.horizontal,
    this.layoutIndex = -1,
    this.hideTiles = false,
    this.avatarKey,
    this.level = -1,
    this.avatarIndex = -1,
    this.frameAsset = '',
    this.hasStagedTile = false,
    this.onAvatarTap,
  });

  int get _side => layoutIndex < 0 ? playerIndex : layoutIndex;

  /// Fan tile scale: 0.504 scaled up by 20%.
  static const double _tileScale = 0.6048;

  @override
  Widget build(BuildContext context) {
    if (direction == Axis.horizontal) {
      return Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          // Tiles centred; 70% hidden under the top edge (30% visible).
          Transform.translate(
            offset: Offset(0, -(130 * _tileScale) * 0.7),
            child: Padding(
              padding: const EdgeInsets.only(top: 2, left: 8),
              child: _tileFan(context),
            ),
          ),
          // Avatar takes whatever space is free on the right.
          Positioned(right: 6, top: 0, child: _avatarSlot()),
        ],
      );
    }

    // Avatars sit clockwise around the table: left seat on top, right seat
    // at the bottom.
    final avatarDown = _side == 3;
    // Fixed slot sized for a full 7-tile hand, so the avatar never moves:
    // the fan shrinks towards the avatar instead of the whole seat re-centring.
    final slot = _fanMetrics(context, 7);
    return Padding(
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: _side == 1
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        children: [
          if (!avatarDown) _avatarSlot(),
          const SizedBox(height: 3),
          SizedBox(
            width: slot.tileW,
            height: slot.total,
            child: Align(
              alignment: avatarDown
                  ? Alignment.bottomCenter
                  : Alignment.topCenter,
              child: Transform.translate(
                // Hide 70% of the tiles under the side edge (30% visible).
                offset: Offset(
                  (_side == 1 ? -1 : 1) * (130 * _tileScale * 0.7),
                  0,
                ),
                child: _tileFan(context),
              ),
            ),
          ),
          if (avatarDown) ...[const SizedBox(height: 4), _avatarSlot()],
        ],
      ),
    );
  }

  Widget _avatarSlot() => KeyedSubtree(
    key: avatarKey,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onAvatarTap,
      child: _avatar(),
    ),
  );

  Widget _avatar() {
    return SizedBox(
      width: 51,
      height: 51,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (isCurrentTurn)
            SizedBox(
              width: 59,
              height: 59,
              child: CircularProgressIndicator(
                value: turnProgress.clamp(0.0, 1.0),
                strokeWidth: 5,
                strokeCap: StrokeCap.round,
                backgroundColor: Colors.black.withValues(alpha: 0.55),
                valueColor: const AlwaysStoppedAnimation(Color(0xFFFFD700)),
              ),
            ),
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
                if (isCurrentTurn)
                  BoxShadow(
                    color: const Color(0xFFFFD700).withValues(alpha: 0.5),
                    blurRadius: 12,
                  ),
              ],
            ),
            child: LevelAvatar(
              name: tr(player.name),
              team: player.team,
              level: level,
              size: 51,
              avatarIndex: avatarIndex,
              frameAsset: frameAsset,
            ),
          ),
        ],
      ),
    );
  }

  Widget _timer() {
    final f = turnProgress.clamp(0.0, 1.0);
    final color = f > 0.5
        ? const Color(0xFF69F0AE)
        : f > 0.25
        ? const Color(0xFFFFD740)
        : const Color(0xFFFF5252);
    return Container(
      width: direction == Axis.horizontal ? 92 : 60,
      height: 5,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(3),
      ),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: f,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }

  ({double tileW, double tileH, double step, double total}) _fanMetrics(
    BuildContext context,
    int count,
  ) {
    // Keep the big tile size. Tiles overlap only when the row/stack would
    // otherwise not fit, so the whole hand stays on screen.
    const scale = _tileScale;
    final isTop = direction == Axis.horizontal;
    // Side seats lie flat and point at the table; the top seat stands up.
    final tileW =
        (isTop ? SpriteDominoTile.spriteWidth : SpriteDominoTile.spriteHeight) *
        scale;
    final tileH =
        (isTop ? SpriteDominoTile.spriteHeight : SpriteDominoTile.spriteWidth) *
        scale;
    final long = isTop ? tileW : tileH;

    final screen = MediaQuery.sizeOf(context);
    final maxLong = isTop ? screen.width - 130 : screen.height * 0.52;
    final step = count > 1
        ? math.min(
            long + 2,
            math.max(long * 0.45, (maxLong - long) / (count - 1)),
          )
        : long + 2;
    return (
      tileW: tileW,
      tileH: tileH,
      step: step,
      total: long + (count - 1) * step,
    );
  }

  Widget _tileFan(BuildContext context) {
    if (hideTiles) return const SizedBox.shrink();
    final count = player.hand.length.clamp(0, 7);
    if (count == 0) return const SizedBox.shrink();

    const scale = _tileScale;
    final isTop = direction == Axis.horizontal;
    final metrics = _fanMetrics(context, count);

    return SizedBox(
      width: isTop ? metrics.total : metrics.tileW,
      height: isTop ? metrics.tileH : metrics.total,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < count; i++)
            Positioned(
              left: isTop ? i * metrics.step : 0,
              top: isTop ? 0 : i * metrics.step,
              child: Transform.translate(
                offset: hasStagedTile && i == count ~/ 2
                    ? isTop
                          ? Offset(0, 9 * scale)
                          : Offset(_side == 1 ? 9 * scale : -9 * scale, 0)
                    : Offset.zero,
                child: SpriteDominoTile(
                  tile: player.hand[i],
                  faceDown: true,
                  horizontal: !isTop,
                  scale: scale,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
