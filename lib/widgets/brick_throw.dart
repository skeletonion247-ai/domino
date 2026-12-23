import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/translations.dart';
import '../services/audio_service.dart';
import 'emote_picker.dart';

/// Angry brick throw: the hand trembles, steam comes out of the player, then
/// the brick is hurled fast and flat with speed lines and a hard impact.
class BrickThrow {
  BrickThrow._();

  static const int durationMs = 1800;
  static const double _launchMs = 480;
  static const double _hitMs = 720;

  /// A real hand (cut-out photo) grips and flings the brick. The painted
  /// fallback is used when the asset is missing.
  static const String handAsset = 'assets/ui/hand_throw.png';
  static const String brickAsset = 'assets/ui/memebrick.png';
  // Drawn size of the photo hand.
  static const double handW = 172;
  static const double handH = 124;
  // Palm centre inside the hand image (where the brick rests).
  static const double gripFx = 0.66;
  static const double gripFy = 0.30;
  static const double brickW = 40;
  static const double brickH = 50;

  static BrickThrowRun? play({
    required BuildContext context,
    required TickerProvider vsync,
    required Offset from,
    required Offset to,
  }) {
    final overlay = Overlay.of(context);
    final controller = AnimationController(
      vsync: vsync,
      duration: const Duration(milliseconds: durationMs),
    );
    final launchFrom = _grip(from, _launchMs);
    final entry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            final ms = controller.value * durationMs;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                if (ms > 150 && ms < 620) _steam(from, ms),
                if (ms < _launchMs) _heldBrick(from, ms),
                if (ms < 960) _hand(from, ms),
                if (ms > _hitMs - 60 && ms < 1420) _ring(to, ms),
                if (ms > _hitMs - 60 && ms < 1340) _dust(to, ms),
                if (ms > _hitMs - 60 && ms < 1600) _dizzy(to, ms),
                if (ms > _hitMs - 80 && ms < 1540) _bonk(to, ms),
                for (var i = 4; i >= 1; i--)
                  if (ms > _launchMs + i * 26 && ms < _hitMs)
                    _brickAt(launchFrom, to, ms - i * 26, ghost: i),
                if (ms >= _launchMs && ms < _hitMs + 400)
                  _brickAt(launchFrom, to, ms),
                if (ms > _hitMs - 20 && ms < _hitMs + 170) _flash(ms),
              ],
            );
          },
        ),
      ),
    );
    overlay.insert(entry);
    final timers = <Timer>[
      Timer(const Duration(milliseconds: 450), () {
        AudioService.instance.playWhoosh();
      }),
      Timer(const Duration(milliseconds: 700), () {
        AudioService.instance.playTonk();
      }),
    ];
    final run = BrickThrowRun._(controller, entry, timers);
    controller.forward(from: 0).whenCompleteOrCancel(run._finish);
    return run;
  }

  /// Base angle of the photo hand: the forearm runs off the bottom of the
  /// screen and the fingers point up and forward.
  static const double _baseAngle = -0.75;

  static (Offset pos, double angle) _handPose(Offset from, double ms) {
    if (ms < 140) {
      final p = Curves.easeOut.transform((ms / 140).clamp(0.0, 1.0));
      return (from + Offset(0, 30 * (1 - p)), _baseAngle + 0.35 * (1 - p));
    }
    if (ms < _launchMs) {
      // Long, trembling wind-up: the hand pulls back before the throw.
      final p = ((ms - 140) / (_launchMs - 140)).clamp(0.0, 1.0);
      final tremble = math.sin(ms * 0.09) * 0.05 * p;
      return (
        from +
            Offset(
              -14 * Curves.easeOut.transform(p),
              math.sin(ms * 0.07) * 1.6 * p,
            ),
        _baseAngle - 0.55 * Curves.easeIn.transform(p) + tremble,
      );
    }
    if (ms < 590) {
      // Violent snap forward.
      final p = ((ms - _launchMs) / 110).clamp(0.0, 1.0);
      return (
        from + Offset(-14 * (1 - p), 0),
        _baseAngle - 0.55 + 1.15 * Curves.easeIn.transform(p),
      );
    }
    final p = ((ms - 590) / 370).clamp(0.0, 1.0);
    return (from + Offset(0, 44 * p), _baseAngle + 0.60 + 0.35 * p);
  }

  /// The brick rests in the open palm.
  static Offset _grip(Offset from, double ms) {
    final (pos, angle) = _handPose(from, ms);
    return pos + const Offset(0, -6);
  }

  static double _handOpacity(double ms) {
    if (ms < 140) return (ms / 140).clamp(0.0, 1.0);
    if (ms < 590) return 1;
    return (1 - (ms - 590) / 370).clamp(0.0, 1.0);
  }

  static Widget _hand(Offset from, double ms) {
    final (pos, angle) = _handPose(from, ms);
    final angry = ms > 160 && ms < _launchMs;
    final opacity = _handOpacity(ms);
    // Motion trail: the hand leaves a blur behind while it snaps forward.
    final trail = ms > _launchMs && ms < _launchMs + 220
        ? (1 - (ms - _launchMs) / 220).clamp(0.0, 1.0)
        : 0.0;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 3; i >= 1; i--)
          if (trail > 0.02)
            _handImage(
              pos,
              angle - i * 0.16 * trail,
              opacity * 0.22 * trail / i,
              key: 'hand-trail-$i',
            ),
        if (angry)
          Positioned(
            left: pos.dx - 54,
            top: pos.dy - 54,
            width: 108,
            height: 108,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFF3B30).withValues(alpha: 0.32),
                    blurRadius: 26,
                    spreadRadius: 6,
                  ),
                ],
              ),
            ),
          ),
        _handImage(pos, angle, opacity, key: 'brick-hand'),
      ],
    );
  }

  /// The photo hand, rotated around the palm.
  static Widget _handImage(
    Offset pos,
    double angle,
    double opacity, {
    required String key,
  }) {
    return Positioned(
      left: pos.dx - gripFx * handW,
      top: pos.dy - gripFy * handH,
      width: handW,
      height: handH,
      child: Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: Transform.rotate(
          angle: angle,
          // Rotate around the palm so the wrist swings, not the fingers.
          alignment: Alignment(gripFx * 2 - 1, gripFy * 2 - 1),
          child: Image.asset(
            handAsset,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const CustomPaint(
              key: Key('brick-hand-fallback'),
              painter: _HandPainter(),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _heldBrick(Offset from, double ms) {
    final grip = _grip(from, ms);
    final (_, angle) = _handPose(from, ms);
    final tremble = ms > 160 ? math.sin(ms * 0.11) * 1.8 : 0.0;
    return Positioned(
      left: grip.dx - brickW / 2 + tremble,
      top: grip.dy - brickH / 2,
      width: brickW,
      height: brickH,
      child: Opacity(
        opacity: _handOpacity(ms).clamp(0.0, 1.0),
        child: Transform.rotate(
          angle: angle + tremble * 0.02,
          child: _brickImage(),
        ),
      ),
    );
  }

  static Widget _brickImage() {
    return Image.asset(
      brickAsset,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => const BrickView(width: 34),
    );
  }

  static Widget _brickAt(Offset from, Offset to, double ms, {int ghost = 0}) {
    const width = brickW;
    const height = brickH;
    Offset pos;
    double angle;
    double scale;
    double opacity = 1;

    if (ms < _hitMs) {
      // Fast and flat: a hard, angry throw rather than a friendly lob.
      final p = Curves.easeInQuad.transform(
        ((ms - _launchMs) / (_hitMs - _launchMs)).clamp(0.0, 1.0),
      );
      pos = Offset.lerp(from, to, p)! + Offset(0, -80 * 4 * p * (1 - p));
      angle = p * math.pi * 6;
      scale = 1.0 + 0.12 * p;
    } else if (ms < _hitMs + 130) {
      final p = ((ms - _hitMs) / 130).clamp(0.0, 1.0);
      pos = to + Offset(22 * p, -54 * math.sin(p * math.pi));
      angle = math.pi * 6 + p * 2.0;
      scale = 1.12;
    } else {
      final t = ((ms - _hitMs - 130) / 650).clamp(0.0, 1.0);
      pos = to + Offset(22 + 40 * t, 820 * t * t);
      angle = math.pi * 6 + 2.0 + t * 8;
      scale = 1.12;
      opacity = (1 - (t - 0.5).clamp(0.0, 1) / 0.5).clamp(0.0, 1.0);
    }

    if (ghost > 0) {
      opacity = (0.32 / ghost).clamp(0.0, 1.0);
      scale *= 0.95;
    }

    return Positioned(
      left: pos.dx - width / 2,
      top: pos.dy - height / 2,
      width: width,
      height: height,
      child: Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: Transform.rotate(
          angle: angle,
          child: Transform.scale(scale: scale, child: _brickImage()),
        ),
      ),
    );
  }

  static Widget _steam(Offset from, double ms) {
    final t = ((ms - 150) / 470).clamp(0.0, 1.0);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < 4; i++)
          Positioned(
            left:
                from.dx -
                6 +
                (i.isEven ? -18 : 16) +
                math.sin(ms / 120 + i) * 6,
            top: from.dy - 46 - (14 + 26 * t) - i * 4,
            width: 12 + 8 * t,
            height: 12 + 8 * t,
            child: Opacity(
              opacity: ((1 - t) * 0.5).clamp(0.0, 1.0),
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFF2F2F2),
                ),
              ),
            ),
          ),
      ],
    );
  }

  static Widget _flash(double ms) {
    final t = ((ms - (_hitMs - 20)) / 190).clamp(0.0, 1.0);
    return Positioned.fill(
      child: IgnorePointer(
        child: ColoredBox(color: Color.fromRGBO(255, 70, 60, 0.28 * (1 - t))),
      ),
    );
  }

  static Widget _ring(Offset to, double ms) {
    final t = ((ms - (_hitMs - 60)) / 600).clamp(0.0, 1.0);
    final size = 18 + 62 * Curves.easeOut.transform(t);
    return Positioned(
      left: to.dx - size / 2,
      top: to.dy - size / 2,
      width: size,
      height: size,
      child: Opacity(
        opacity: (1 - t).clamp(0.0, 1.0) * 0.85,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: const Color(0xFFFF6B5A),
              width: 3.5 * (1 - t) + 1,
            ),
          ),
        ),
      ),
    );
  }

  static Widget _dust(Offset to, double ms) {
    final t = ((ms - (_hitMs - 60)) / 540).clamp(0.0, 1.0);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < 8; i++)
          Positioned(
            left: to.dx + math.cos(i * 0.85 + 0.4) * (10 + 46 * t) - 3.5,
            top: to.dy + math.sin(i * 0.85 + 0.4) * (8 + 34 * t) - 3.5,
            width: 7,
            height: 7,
            child: Opacity(
              opacity: ((1 - t) * 0.6).clamp(0.0, 1.0),
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFE8DCC8),
                ),
              ),
            ),
          ),
      ],
    );
  }

  static Widget _bonk(Offset to, double ms) {
    final t = ((ms - (_hitMs - 80)) / 560).clamp(0.0, 1.0);
    final pop = Curves.easeOutBack.transform((t * 2.6).clamp(0.0, 1.0));
    final fade = t < 0.6 ? 1.0 : 1 - (t - 0.6) / 0.4;
    return Positioned(
      left: to.dx - 70,
      top: to.dy - 86,
      width: 140,
      child: Opacity(
        opacity: fade.clamp(0.0, 1.0),
        child: Transform.rotate(
          angle: -0.22 + 0.07 * math.sin(t * 22),
          child: Transform.scale(
            scale: 0.4 + 0.85 * pop,
            child: Text(
              tr('BONK!'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFFFFD84D),
                fontSize: 30,
                fontWeight: FontWeight.w900,
                letterSpacing: 1,
                shadows: [
                  Shadow(
                    color: Color(0xFFB3261E),
                    blurRadius: 0,
                    offset: Offset(2, 2),
                  ),
                  Shadow(color: Colors.black87, blurRadius: 7),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _dizzy(Offset to, double ms) {
    final t = ((ms - (_hitMs - 60)) / 800).clamp(0.0, 1.0);
    final opacity = t < 0.2 ? t / 0.2 : 1 - (t - 0.2) / 0.8;
    final centre = to - const Offset(0, 18);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < 3; i++)
          Positioned(
            left: centre.dx + math.cos(ms / 160 + i * 2.1) * 28 - 4,
            top: centre.dy + math.sin(ms / 160 + i * 2.1) * 12 - 4,
            width: 9,
            height: 9,
            child: Opacity(
              opacity: (opacity * 0.95).clamp(0.0, 1.0),
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFFFD84D),
                  boxShadow: [BoxShadow(color: Colors.black45, blurRadius: 3)],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Arm gripping the brick: long fingers over the front, thumb on the side,
/// wrist and a tapering forearm running off the bottom of the screen.
class _HandPainter extends CustomPainter {
  const _HandPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final skin = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFE3CB), Color(0xFFF4BE95), Color(0xFFC98253)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    final highlight = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.20),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    final outline = Paint()
      ..color = const Color(0x8C8A5330)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;

    final crease = Paint()
      ..color = const Color(0x2E7A4A2B)
      ..strokeWidth = 1.1;

    // Forearm, tapering down off the bottom edge.
    final arm = Path()
      ..moveTo(w * 0.30, h * 0.50)
      ..lineTo(w * 0.20, h * 1.04)
      ..lineTo(w * 0.80, h * 1.04)
      ..lineTo(w * 0.70, h * 0.50)
      ..close();
    canvas.drawPath(arm, skin);
    canvas.drawPath(arm, highlight);
    canvas.drawPath(arm, outline);

    // Rolled sleeve at the far end.
    final sleeve = Path()
      ..moveTo(w * 0.21, h * 0.90)
      ..lineTo(w * 0.20, h * 1.04)
      ..lineTo(w * 0.80, h * 1.04)
      ..lineTo(w * 0.79, h * 0.90)
      ..close();
    canvas.drawPath(
      sleeve,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF42A5F5), Color(0xFF1456B8)],
        ).createShader(Rect.fromLTWH(0, h * 0.90, w, h * 0.14)),
    );

    // Wrist crease.
    canvas.drawLine(
      Offset(w * 0.28, h * 0.55),
      Offset(w * 0.72, h * 0.55),
      crease,
    );

    // Palm.
    final palm = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.14, h * 0.30, w * 0.72, h * 0.30),
      const Radius.circular(14),
    );
    canvas.drawRRect(palm, skin);
    canvas.drawRRect(palm, highlight);
    canvas.drawRRect(palm, outline);

    // Thumb, behind the fingers.
    canvas.save();
    canvas.translate(w * 0.23, h * 0.46);
    canvas.rotate(-0.95);
    final thumb = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w * 0.21, height: h * 0.28),
      Radius.circular(w * 0.105),
    );
    canvas.drawRRect(thumb, skin);
    canvas.drawRRect(thumb, outline);
    canvas.restore();

    // Four fingers of different lengths, curled over the brick.
    const lengths = [0.30, 0.32, 0.30, 0.27];
    for (var i = 0; i < 4; i++) {
      final x = w * (0.11 + i * 0.195);
      final fw = w * 0.175;
      final fl = h * lengths[i];
      final finger = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, h * 0.015, fw, fl),
        Radius.circular(fw / 2),
      );
      canvas.drawRRect(finger, skin);
      canvas.drawRRect(finger, highlight);
      canvas.drawRRect(finger, outline);

      // Nail.
      final nail = Rect.fromCenter(
        center: Offset(x + fw / 2, h * 0.055),
        width: fw * 0.55,
        height: h * 0.042,
      );
      canvas.drawOval(nail, Paint()..color = const Color(0xFFFFEDE0));
      canvas.drawOval(
        nail,
        Paint()
          ..color = const Color(0x228A5330)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );

      // Knuckle creases.
      canvas.drawLine(
        Offset(x + fw * 0.12, h * 0.19),
        Offset(x + fw * 0.88, h * 0.19),
        crease,
      );
      canvas.drawLine(
        Offset(x + fw * 0.12, h * 0.27),
        Offset(x + fw * 0.88, h * 0.27),
        crease,
      );
    }

    // Shadow where the fingers meet the palm.
    canvas.drawLine(
      Offset(w * 0.15, h * 0.31),
      Offset(w * 0.85, h * 0.31),
      Paint()
        ..color = const Color(0x266E3D22)
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Handle to one running throw.
class BrickThrowRun {
  BrickThrowRun._(this._controller, this._entry, this._timers);

  final AnimationController _controller;
  final List<Timer> _timers;
  OverlayEntry? _entry;
  final Completer<void> _done = Completer<void>();
  bool _closed = false;

  Future<void> get done => _done.future;

  void _finish() {
    if (_closed) return;
    _closed = true;
    for (final timer in _timers) {
      timer.cancel();
    }
    try {
      if (_entry?.mounted ?? false) _entry!.remove();
    } catch (_) {}
    _entry = null;
    _controller.dispose();
    if (!_done.isCompleted) _done.complete();
  }

  void dispose() => _finish();
}
