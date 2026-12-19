import 'package:flutter/material.dart';

import 'turn_clock.dart';

/// The turn: how long it's been going, in a solid white pill that's also the
/// button that ends it. Before the first turn begins ([elapsed] null) it says
/// "Push to start". Wrap it in whatever catches the tap.
class TurnPill extends StatelessWidget {
  const TurnPill({
    super.key,
    required this.height,
    required this.color,
    this.elapsed,
    this.raised = false,
  });

  final double height;
  final Color color;
  final ValueGetter<Duration>? elapsed;

  /// Casts a shadow, for a pill sitting over the panels rather than in a bar.
  final bool raised;

  @override
  Widget build(BuildContext context) {
    final elapsed = this.elapsed;
    final style = TextStyle(
      color: color,
      fontSize: height * 0.5,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Container(
      height: height,
      padding: EdgeInsets.only(left: height * 0.3, right: height * 0.15),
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
  }
}
