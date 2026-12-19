import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The white outline round the panel whose turn it is. When the turn passes,
/// a soft sheen sweeps from the old panel to the new one, rubbing the old
/// outline out behind it and drawing the new one in ahead of it.
class TurnHighlight extends StatefulWidget {
  const TurnHighlight({super.key, required this.panels, required this.player});

  /// Each player's panel, in screen coordinates.
  final List<Rect> panels;
  final int player;

  static const duration = Duration(milliseconds: 700);

  @override
  State<TurnHighlight> createState() => _TurnHighlightState();
}

class _TurnHighlightState extends State<TurnHighlight>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: TurnHighlight.duration,
    value: 1,
  );
  late final _progress = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOut,
  );

  /// Whose outline is being wiped away, while it is.
  int? _from;

  @override
  void didUpdateWidget(TurnHighlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player == widget.player) return;
    if (oldWidget.panels.length == widget.panels.length) {
      _from = oldWidget.player;
      _controller.forward(from: 0);
    } else {
      _from = null;
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        key: ValueKey(('turn-border', widget.player)),
        size: Size.infinite,
        painter: _WipePainter(
          panels: widget.panels,
          from: _from,
          to: widget.player,
          progress: _progress,
        ),
      ),
    );
  }
}

class _WipePainter extends CustomPainter {
  _WipePainter({
    required this.panels,
    required this.from,
    required this.to,
    required this.progress,
  }) : super(repaint: progress);

  final List<Rect> panels;
  final int? from;
  final int to;
  final Animation<double> progress;

  static const _radius = 16.0;
  static const _width = 4.0;

  /// How soft the edge is where the outline is rubbed out or drawn in.
  static const _feather = 40.0;

  /// Half the width of the sheen.
  static const _sheen = 140.0;

  static final _outlinePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = _width
    ..color = Colors.white;

  /// Drawn just inside the panel, as a border on it would be.
  static RRect _outline(Rect panel) => RRect.fromRectAndRadius(
    panel.deflate(_width / 2),
    const Radius.circular(_radius - _width / 2),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final from = this.from;
    final t = progress.value;
    if (from == null || from == to || t >= 1) {
      canvas.drawRRect(_outline(panels[to]), _outlinePaint);
      return;
    }
    final old = panels[from];
    final next = panels[to];
    final delta = next.center - old.center;
    final dir = delta / delta.distance;
    // Distances along the way the turn travels.
    double along(Offset p) => p.dx * dir.dx + p.dy * dir.dy;
    Iterable<double> corners(Rect r) =>
        [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight].map(along);
    final start = corners(old).reduce(min) - _sheen;
    final end = corners(next).reduce(max) + _sheen;
    final front = ui.lerpDouble(start, end, t)!;
    Offset at(double s) => dir * s;

    const clear = Color(0x00FFFFFF);
    const white = Colors.white;
    final bounds = Offset.zero & size;

    // The old outline, rubbed out behind the front.
    canvas.saveLayer(bounds, Paint());
    canvas.drawRRect(_outline(old), _outlinePaint);
    canvas.drawRect(
      bounds,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          at(front - _feather),
          at(front + _feather),
          const [clear, white],
        ),
    );
    canvas.restore();

    // The new outline, drawn in behind it.
    canvas.saveLayer(bounds, Paint());
    canvas.drawRRect(_outline(next), _outlinePaint);
    canvas.drawRect(
      bounds,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          at(front - _feather),
          at(front + _feather),
          const [white, clear],
        ),
    );
    canvas.restore();

    // The sheen itself, over just the two panels.
    const corner = Radius.circular(_radius);
    canvas.save();
    canvas.clipPath(
      Path()
        ..addRRect(RRect.fromRectAndRadius(old, corner))
        ..addRRect(RRect.fromRectAndRadius(next, corner)),
    );
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = ui.Gradient.linear(
          at(front - _sheen),
          at(front + _sheen),
          const [clear, Color(0x38FFFFFF), clear],
          const [0, .5, 1],
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WipePainter old) =>
      old.panels != panels ||
      old.from != from ||
      old.to != to ||
      old.progress != progress;
}
