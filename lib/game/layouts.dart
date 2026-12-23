import 'dart:math';

import 'package:flutter/painting.dart';

/// Which edge of the phone a player sits at, as clockwise quarter turns that
/// make their panel read upright for them. The phone lies flat, portrait.
const _bottom = 0;
const _left = 1;
const _top = 2;
const _right = 3;

/// One player's place at the table: where their panel sits, as fractions of
/// the screen, and how many clockwise quarter turns make it face them.
class Seat {
  const Seat(this.rect, this.quarterTurns);

  final Rect rect;
  final int quarterTurns;
}

/// A seating arrangement. Seats run clockwise around the table, viewed from
/// above.
class TableLayout {
  const TableLayout(this.seats);

  final List<Seat> seats;
}

/// The other seats in [layout], ordered left to right as the player at [seat]
/// sees them across the table on a screen of [screen] size.
List<int> othersLeftToRight(TableLayout layout, int seat, Size screen) {
  Offset centre(int i) {
    final r = layout.seats[i].rect;
    return Offset(r.center.dx * screen.width, r.center.dy * screen.height);
  }

  final me = centre(seat);
  final turns = layout.seats[seat].quarterTurns;
  double angle(int other) {
    var v = centre(other) - me;
    // Undo the seat's clockwise quarter turns to see v from the player's
    // point of view, where forward is up (-y).
    for (var t = 0; t < turns; t++) {
      v = Offset(v.dy, -v.dx);
    }
    // 0 is straight ahead; negative is to their left, positive to their right.
    return atan2(v.dx, -v.dy);
  }

  final others = [
    for (var i = 0; i < layout.seats.length; i++)
      if (i != seat) i,
  ];
  others.sort((a, b) => angle(a).compareTo(angle(b)));
  return others;
}

/// Where [from]'s seat meets [to]'s, as fractions of the screen, and which
/// way the edge between them runs. Seats that share an edge meet at its
/// middle. Otherwise (someone knocked out sits between them) it's the point
/// on [from]'s edge nearest [to], or nearest the middle of the table when
/// they're the same seat; where that's a corner, on the edge with a seat the
/// turn passes over ([past]) if there is one, so it doesn't look like the
/// turn goes to whoever sits along the other. [shared] says whether they
/// share an edge. The edge runs from [start] to [end] along [axis]: the part
/// they share, or else the whole of [from]'s.
({Offset point, Axis axis, bool shared, double start, double end}) seamBetween(
  TableLayout layout,
  int from,
  int to, {
  Iterable<int> past = const [],
}) {
  final a = layout.seats[from].rect;
  final b = layout.seats[to].rect;
  bool same(double x, double y) => (x - y).abs() < 1e-9;
  if (from != to) {
    final besideRight = same(a.right, b.left);
    if (besideRight || same(a.left, b.right)) {
      final top = max(a.top, b.top);
      final bottom = min(a.bottom, b.bottom);
      if (bottom > top) {
        return (
          point: Offset(besideRight ? a.right : a.left, (top + bottom) / 2),
          axis: Axis.vertical,
          shared: true,
          start: top,
          end: bottom,
        );
      }
    }
    final above = same(a.bottom, b.top);
    if (above || same(a.top, b.bottom)) {
      final left = max(a.left, b.left);
      final right = min(a.right, b.right);
      if (right > left) {
        return (
          point: Offset((left + right) / 2, above ? a.bottom : a.top),
          axis: Axis.horizontal,
          shared: true,
          start: left,
          end: right,
        );
      }
    }
  }
  final target = from == to ? const Offset(.5, .5) : b.center;
  final x = target.dx.clamp(a.left, a.right);
  final y = target.dy.clamp(a.top, a.bottom);
  final toEdge = [x - a.left, a.right - x, y - a.top, a.bottom - y];
  final closest = toEdge.reduce(min);
  bool bordersPast(int edge) => past.any((s) {
    final p = layout.seats[s].rect;
    return switch (edge) {
      0 => same(a.left, p.right),
      1 => same(a.right, p.left),
      2 => same(a.top, p.bottom),
      _ => same(a.bottom, p.top),
    };
  });
  final tied = [
    for (var e = 0; e < 4; e++)
      if (same(toEdge[e], closest)) e,
  ];
  final nearest = tied.firstWhere(bordersPast, orElse: () => tied.first);
  final vertical = nearest < 2;
  return (
    point: switch (nearest) {
      0 => Offset(a.left, y),
      1 => Offset(a.right, y),
      2 => Offset(x, a.top),
      _ => Offset(x, a.bottom),
    },
    axis: vertical ? Axis.vertical : Axis.horizontal,
    shared: false,
    start: vertical ? a.top : a.left,
    end: vertical ? a.bottom : a.right,
  );
}

const minPlayers = 2;
const maxPlayers = 6;

/// Preset layouts per player count; the first is the default.
const Map<int, List<TableLayout>> tableLayouts = {
  2: [
    // One at each end.
    TableLayout([
      Seat(Rect.fromLTRB(0, 0, 1, .5), _top),
      Seat(Rect.fromLTRB(0, .5, 1, 1), _bottom),
    ]),
    // One on each side.
    TableLayout([
      Seat(Rect.fromLTRB(.5, 0, 1, 1), _right),
      Seat(Rect.fromLTRB(0, 0, .5, 1), _left),
    ]),
    // Side by side, on the same side.
    TableLayout([
      Seat(Rect.fromLTRB(0, .5, 1, 1), _left),
      Seat(Rect.fromLTRB(0, 0, 1, .5), _left),
    ]),
  ],
  3: [
    TableLayout([
      Seat(Rect.fromLTRB(0, 0, 1, .4), _top),
      Seat(Rect.fromLTRB(.5, .4, 1, 1), _right),
      Seat(Rect.fromLTRB(0, .4, .5, 1), _left),
    ]),
    TableLayout([
      Seat(Rect.fromLTRB(.5, 0, 1, .6), _right),
      Seat(Rect.fromLTRB(0, .6, 1, 1), _bottom),
      Seat(Rect.fromLTRB(0, 0, .5, .6), _left),
    ]),
    // One on one side, two on the other.
    TableLayout([
      Seat(Rect.fromLTRB(.5, 0, 1, 1), _right),
      Seat(Rect.fromLTRB(0, .5, .5, 1), _left),
      Seat(Rect.fromLTRB(0, 0, .5, .5), _left),
    ]),
  ],
  4: [
    // One on each edge, as around a square table.
    TableLayout([
      Seat(Rect.fromLTRB(0, 0, 1, .3), _top),
      Seat(Rect.fromLTRB(.5, .3, 1, .7), _right),
      Seat(Rect.fromLTRB(0, .7, 1, 1), _bottom),
      Seat(Rect.fromLTRB(0, .3, .5, .7), _left),
    ]),
    // Two on each side.
    TableLayout([
      Seat(Rect.fromLTRB(.5, 0, 1, .5), _right),
      Seat(Rect.fromLTRB(.5, .5, 1, 1), _right),
      Seat(Rect.fromLTRB(0, .5, .5, 1), _left),
      Seat(Rect.fromLTRB(0, 0, .5, .5), _left),
    ]),
  ],
  5: [
    TableLayout([
      Seat(Rect.fromLTRB(.5, 0, 1, .35), _right),
      Seat(Rect.fromLTRB(.5, .35, 1, .7), _right),
      Seat(Rect.fromLTRB(0, .7, 1, 1), _bottom),
      Seat(Rect.fromLTRB(0, .35, .5, .7), _left),
      Seat(Rect.fromLTRB(0, 0, .5, .35), _left),
    ]),
    TableLayout([
      Seat(Rect.fromLTRB(0, 0, 1, .3), _top),
      Seat(Rect.fromLTRB(.5, .3, 1, .65), _right),
      Seat(Rect.fromLTRB(.5, .65, 1, 1), _right),
      Seat(Rect.fromLTRB(0, .65, .5, 1), _left),
      Seat(Rect.fromLTRB(0, .3, .5, .65), _left),
    ]),
    // Three on one side, two on the other.
    TableLayout([
      Seat(Rect.fromLTRB(.5, 0, 1, 1 / 3), _right),
      Seat(Rect.fromLTRB(.5, 1 / 3, 1, 2 / 3), _right),
      Seat(Rect.fromLTRB(.5, 2 / 3, 1, 1), _right),
      Seat(Rect.fromLTRB(0, .5, .5, 1), _left),
      Seat(Rect.fromLTRB(0, 0, .5, .5), _left),
    ]),
  ],
  6: [
    // Three on each side.
    TableLayout([
      Seat(Rect.fromLTRB(.5, 0, 1, 1 / 3), _right),
      Seat(Rect.fromLTRB(.5, 1 / 3, 1, 2 / 3), _right),
      Seat(Rect.fromLTRB(.5, 2 / 3, 1, 1), _right),
      Seat(Rect.fromLTRB(0, 2 / 3, .5, 1), _left),
      Seat(Rect.fromLTRB(0, 1 / 3, .5, 2 / 3), _left),
      Seat(Rect.fromLTRB(0, 0, .5, 1 / 3), _left),
    ]),
    // Two on each side and one at each end.
    TableLayout([
      Seat(Rect.fromLTRB(0, 0, 1, .25), _top),
      Seat(Rect.fromLTRB(.5, .25, 1, .5), _right),
      Seat(Rect.fromLTRB(.5, .5, 1, .75), _right),
      Seat(Rect.fromLTRB(0, .75, 1, 1), _bottom),
      Seat(Rect.fromLTRB(0, .5, .5, .75), _left),
      Seat(Rect.fromLTRB(0, .25, .5, .5), _left),
    ]),
  ],
};
