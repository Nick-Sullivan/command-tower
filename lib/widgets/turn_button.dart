import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'turn_clock.dart';

/// The turn: how long it's been going, in a solid pill that's also the
/// button that ends it. Before the first turn begins ([elapsed] null) it says
/// "Push to start". Wrap it in whatever catches the tap.
class TurnPill extends StatelessWidget {
  const TurnPill({
    super.key,
    required this.height,
    required this.color,
    this.elapsed,
    this.raised = false,
    this.flow,
    this.flowing = true,
  });

  final double height;
  final Color color;
  final ValueGetter<Duration>? elapsed;

  /// Casts a shadow, for a pill sitting over the panels rather than in a bar.
  final bool raised;

  /// Which way the turn passes, in the pill's own frame: ripples flow across
  /// it that way, pointing at the next player. Plain white without.
  final Offset? flow;

  /// Whether the ripples move; they hold still while the turn is paused.
  final bool flowing;

  @override
  Widget build(BuildContext context) {
    final elapsed = this.elapsed;
    final flow = this.flow;
    final style = TextStyle(
      color: color,
      fontSize: height * 0.5,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final content = Padding(
      padding: EdgeInsets.only(left: height * 0.3, right: height * 0.15),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timer, size: height * 0.5, color: color),
          SizedBox(width: height * 0.15),
          if (elapsed == null)
            Text('Push to start', style: style)
          else
            TurnClock(elapsed: elapsed, style: style),
          SizedBox(width: height * 0.15),
        ],
      ),
    );
    return Container(
      height: height,
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: Colors.white,
        shadows: raised
            ? const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 12,
                  offset: Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: flow == null
          ? content
          : ClipPath(
              clipper: const ShapeBorderClipper(shape: StadiumBorder()),
              child: _Ripples(
                flow: flow,
                tint: Color.lerp(Colors.white, color, 0.3)!,
                flowing: flowing,
                child: content,
              ),
            ),
    );
  }
}

/// Bands of [tint] rolling across [child] in the direction [flow], each one
/// bowed forward like a ripple, so the whole reads as pointing that way.
class _Ripples extends StatefulWidget {
  const _Ripples({
    required this.flow,
    required this.tint,
    required this.flowing,
    required this.child,
  });

  final Offset flow;
  final Color tint;
  final bool flowing;
  final Widget child;

  @override
  State<_Ripples> createState() => _RipplesState();
}

class _RipplesState extends State<_Ripples>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void didUpdateWidget(_Ripples oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.flowing != widget.flowing) _run();
  }

  void _run() {
    if (widget.flowing) {
      _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _RipplePainter(
        flow: widget.flow,
        tint: widget.tint,
        phase: _controller,
      ),
      child: widget.child,
    );
  }
}

class _RipplePainter extends CustomPainter {
  _RipplePainter({required this.flow, required this.tint, required this.phase})
    : super(repaint: phase);

  final Offset flow;
  final Color tint;
  final Animation<double> phase;

  /// From one band to the next.
  static const _wavelength = 30.0;

  /// Colour stops per band: enough for a smooth wave.
  static const _steps = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (flow == Offset.zero) return;
    // Rings round a point behind the pill, so each band arrives bowed
    // forward, like a ")" pointing the way.
    final centre = rect.center - flow * size.longestSide * 0.5;
    final p = phase.value;
    final colors = [
      for (var i = 0; i <= _steps; i++)
        Color.lerp(
          Colors.white,
          tint,
          0.5 - 0.5 * cos(2 * pi * (i / _steps - p)),
        )!,
    ];
    final stops = [for (var i = 0; i <= _steps; i++) i / _steps];
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          centre,
          _wavelength,
          colors,
          stops,
          TileMode.repeated,
        ),
    );
  }

  @override
  bool shouldRepaint(_RipplePainter old) =>
      old.flow != flow || old.tint != tint || old.phase != phase;
}
