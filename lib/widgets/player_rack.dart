import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/translations.dart';
import '../models/domino_tile.dart';
import 'level_avatar.dart';
import 'sprite_domino_tile.dart';

/// The player's hand tray: bench background, tiles, sort and pass buttons.
class PlayerRack extends StatelessWidget {
  final List<DominoTile> hand;
  final Set<DominoTile> playable;
  final bool isMyTurn;
  final double turnFraction;
  final void Function(DominoTile tile, Rect? fromRect) onTileTap;
  final VoidCallback onSort;
  final void Function(int oldIndex, int newIndex) onReorder;
  final ValueChanged<DominoTile?>? onPlayDragChanged;

  /// Opens the emote picker.
  final VoidCallback? onAvatarTap;

  /// Key for the avatar circle (emotes launch from it).
  final Key? avatarKey;

  /// Hides the tiles but keeps the tray, e.g. while the end-of-hand reveal
  /// shows them face-up on the table.
  final bool hideTiles;

  /// Local player's display name (drives the avatar image).
  final String playerName;

  /// Local player's team (0 = green, 1 = red).
  final int team;

  /// Local player's level (drives the frame tier and glow).
  final int level;

  /// Tile deliberately staged as the player's intended next move.
  final DominoTile? stagedTile;

  /// Selected frame image for the local player.
  final String frameAsset;

  /// Picked avatar for the local player (0-based; -1 derives from the name).
  final int avatarIndex;

  const PlayerRack({
    super.key,
    required this.hand,
    required this.playable,
    required this.isMyTurn,
    required this.turnFraction,
    required this.onTileTap,
    required this.onSort,
    required this.onReorder,
    this.onPlayDragChanged,
    this.hideTiles = false,
    this.onAvatarTap,
    this.avatarKey,
    this.playerName = 'You',
    this.team = 0,
    this.level = 0,
    this.stagedTile,
    this.avatarIndex = -1,
    this.frameAsset = '',
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 100,
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 0),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF8D6E63),
                    Color(0xFF5D4037),
                    Color(0xFF3A2520),
                  ],
                  stops: [0.0, 0.45, 1.0],
                ),
                border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.4),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 64,
            right: 12,
            top: 2,
            bottom: 2,
            child: hideTiles
                ? const SizedBox.shrink()
                : hand.isEmpty
                ? Center(
                    child: Text(
                      tr('No tiles'),
                      style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 13,
                      ),
                    ),
                  )
                : _SmoothHand(
                    hand: hand,
                    playable: playable,
                    isMyTurn: isMyTurn,
                    stagedTile: stagedTile,
                    onTileTap: onTileTap,
                    onReorder: onReorder,
                    onPlayDragChanged: onPlayDragChanged,
                  ),
          ),
          Positioned(
            left: 4,
            top: 4,
            child: GestureDetector(
              key: avatarKey,
              behavior: HitTestBehavior.opaque,
              onTap: onAvatarTap,
              child: SizedBox(
                width: 58,
                height: 58,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    if (isMyTurn)
                      SizedBox(
                        width: 66,
                        height: 66,
                        child: CircularProgressIndicator(
                          value: turnFraction.clamp(0.0, 1.0),
                          strokeWidth: 5,
                          strokeCap: StrokeCap.round,
                          backgroundColor: Colors.black.withValues(alpha: 0.55),
                          valueColor: const AlwaysStoppedAnimation(
                            Color(0xFFFFD700),
                          ),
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
                          if (isMyTurn)
                            BoxShadow(
                              color: const Color(
                                0xFFFFD700,
                              ).withValues(alpha: 0.5),
                              blurRadius: 12,
                            ),
                        ],
                      ),
                      child: LevelAvatar(
                        name: tr(playerName),
                        team: team,
                        level: level,
                        size: 58,
                        frameAsset: frameAsset,
                        avatarIndex: avatarIndex,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A hand of tiles that can be reordered with a responsive horizontal drag.
///
/// The grabbed tile follows the finger, while the remaining tiles glide to
/// their new slots with an implicit animation.
class _SmoothHand extends StatefulWidget {
  final List<DominoTile> hand;
  final Set<DominoTile> playable;
  final bool isMyTurn;
  final DominoTile? stagedTile;
  final void Function(DominoTile tile, Rect? fromRect) onTileTap;
  final void Function(int oldIndex, int newIndex) onReorder;
  final ValueChanged<DominoTile?>? onPlayDragChanged;

  const _SmoothHand({
    required this.hand,
    required this.playable,
    required this.isMyTurn,
    required this.stagedTile,
    required this.onTileTap,
    required this.onReorder,
    this.onPlayDragChanged,
  });

  @override
  State<_SmoothHand> createState() => _SmoothHandState();
}

class _SmoothHandState extends State<_SmoothHand>
    with SingleTickerProviderStateMixin {
  /// Two quick pulses when it becomes my turn.
  late final AnimationController _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  int? _dragIndex;
  int? _targetIndex;
  Rect? _tapRect;
  bool _droppedInHand = false;

  /// The tile just dropped: it snaps to its slot instead of sliding across
  /// the whole hand (the others are already in place from the preview).
  DominoTile? _droppedTile;

  // Layout metrics cached from the last build so drag callbacks can map a
  // global pointer position to a slot index.
  double _leftPad = 0;
  double _slotW = 1;
  int _count = 0;

  @override
  void didUpdateWidget(covariant _SmoothHand oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isMyTurn && widget.isMyTurn) {
      _flash.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final n = widget.hand.length;
        final scale = ((constraints.maxWidth / n - 4) / 60)
            .clamp(0.25, 0.67)
            .toDouble();
        final tileW = 60 * scale;
        final tileH = 130 * scale;
        final slotW = tileW + 4;
        final totalW = n * slotW - 4;
        final leftPad = (constraints.maxWidth - totalW) / 2;
        final topPad = (constraints.maxHeight - tileH) / 2;

        _leftPad = leftPad;
        _slotW = slotW;
        _count = n;

        double xFor(int i) {
          final from = _dragIndex;
          final to = _targetIndex;
          final base = leftPad + i * slotW;
          if (from == null || to == null) return base;
          if (i == from) return base;
          if (from < to && i > from && i <= to) {
            return leftPad + (i - 1) * slotW;
          }
          if (from > to && i >= to && i < from) {
            return leftPad + (i + 1) * slotW;
          }
          return base;
        }

        return DragTarget<DominoTile>(
          onWillAcceptWithDetails: (_) => true,
          onMove: (details) => _updateTarget(details.offset),
          onAcceptWithDetails: (details) {
            _droppedInHand = true;
            _updateTarget(details.offset);
            _finishDrag();
          },
          builder: (context, candidate, rejected) {
            final tiles = Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i < n; i++)
                  _buildTile(i, xFor(i), topPad, scale, tileW, tileH, slotW),
              ],
            );
            return AnimatedBuilder(
              animation: _flash,
              child: tiles,
              builder: (context, child) {
                // Two pulses: sin^2 completes one cycle every 0.5.
                final pulse = math
                    .pow(math.sin(2 * math.pi * _flash.value), 2)
                    .toDouble();
                if (pulse < 0.02) return child!;
                return ColorFiltered(
                  colorFilter: ColorFilter.mode(
                    Color.fromRGBO(255, 255, 255, pulse * 0.55),
                    BlendMode.srcATop,
                  ),
                  child: child!,
                );
              },
            );
          },
        );
      },
    );
  }

  void _updateTarget(Offset global) {
    if (_count == 0) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final local = box.globalToLocal(global);
    final t = ((local.dx - _leftPad) / _slotW).round().clamp(0, _count - 1);
    if (t != _targetIndex) {
      setState(() => _targetIndex = t);
    }
  }

  void _finishDrag() {
    final from = _dragIndex;
    final to = _targetIndex;
    final dropped = _droppedInHand;
    _droppedInHand = false;
    if (dropped && from != null && to != null && from != to) {
      _droppedTile = widget.hand[from];
      widget.onReorder(from, to);
    }
    setState(() {
      _dragIndex = null;
      _targetIndex = null;
    });
    if (_droppedTile != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _droppedTile = null);
      });
    }
  }

  Widget _buildTile(
    int i,
    double x,
    double topPad,
    double scale,
    double tileW,
    double tileH,
    double slotW,
  ) {
    final tile = widget.hand[i];
    final canPlay = widget.isMyTurn && widget.playable.contains(tile);
    final isStaged = widget.stagedTile == tile;
    // The tile's extruded side and shadow reach right and down; shift the box
    // up-left by half of that so the visible tile sits centred in its slot.
    final shiftX = 1.4 * scale;
    final shiftY = 2.0 * scale;

    return AnimatedPositioned(
      key: ValueKey(tile),
      duration: tile == _droppedTile
          ? Duration.zero
          : const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      left: x - shiftX,
      top: topPad - shiftY,
      width: tileW,
      height: tileH,
      child: Draggable<DominoTile>(
        data: tile,
        feedback: Material(
          color: Colors.transparent,
          child: SpriteDominoTile(tile: tile, scale: scale, isSelected: true),
        ),
        childWhenDragging: const SizedBox.shrink(),
        onDragStarted: () {
          setState(() {
            _dragIndex = i;
            _targetIndex = i;
          });
          widget.onPlayDragChanged?.call(tile);
        },
        onDragUpdate: (details) => _updateTarget(details.globalPosition),
        onDragEnd: (_) {
          widget.onPlayDragChanged?.call(null);
          _finishDrag();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) {
            final tileOrigin = details.globalPosition - details.localPosition;
            _tapRect = Rect.fromLTWH(
              tileOrigin.dx,
              tileOrigin.dy,
              tileW,
              tileH,
            );
          },
          onTap: () => widget.onTileTap(tile, _tapRect),
          child: SpriteDominoTile(
            tile: tile,
            scale: scale,
            isSelected: isStaged,
            isPlayable: canPlay,
            dimmed: widget.isMyTurn && !canPlay,
          ),
        ),
      ),
    );
  }
}
