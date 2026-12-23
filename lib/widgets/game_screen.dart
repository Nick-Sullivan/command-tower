import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../game/game.dart';
import '../game/layouts.dart';
import '../settings/app_settings.dart';
import '../sound/sounds.dart';
import 'dice_roller.dart';
import 'game_menu.dart';
import 'player_panel.dart';
import 'plus_minus_area.dart';
import 'starting_player_spin.dart';
import 'turn_button.dart';

/// The table: every player's panel facing their seat, and the menu button
/// where the panels meet.
class GameScreen extends StatelessWidget {
  const GameScreen({super.key, required this.game, required this.settings});

  final Game game;
  final AppSettings settings;

  static const _gap = 6.0;
  static const _menuButtonSize = 48.0;
  static const _menuGap = 8.0;
  static const _turnButtonHeight = 36.0;

  /// Room around the turn button that still catches a tap.
  static const _turnButtonPadding = 6.0;

  /// [rect], on a panel as its player sees it, as it is on the screen: the
  /// panel fills [panel], turned clockwise by [quarterTurns].
  static Rect _onScreen(Rect rect, Rect panel, int quarterTurns) {
    var size = quarterTurns.isOdd ? panel.size.flipped : panel.size;
    for (var t = 0; t < quarterTurns; t++) {
      rect = Rect.fromLTRB(
        size.height - rect.bottom,
        rect.left,
        size.height - rect.top,
        rect.right,
      );
      size = size.flipped;
    }
    return rect.shift(panel.topLeft);
  }

  /// The turn's time and the button that ends it, on the seam between the
  /// player whose turn it is and the next, facing the one whose turn it is,
  /// with a wave flowing across it toward the next. Before the first turn it
  /// says "Push to start" instead.
  Widget _turnButton(
    BuildContext context,
    Size size,
    Rect menu,
    List<Rect> panels,
    int player,
  ) {
    final next = game.nextTurnPlayer ?? player;
    final count = game.playerCount;
    final seam = seamBetween(
      game.layout,
      player,
      next,
      past: [
        for (var s = (player + 1) % count; s != next; s = (s + 1) % count) s,
      ],
    );
    final waiting = game.turnWaiting;
    final quarterTurns = game.layout.seats[player].quarterTurns;
    // Across the seam, toward the next player; straight at them if their
    // panel doesn't share the seam (someone knocked out sits between); or at
    // the middle of the table, with nobody else left...
    final target = next == player
        ? const Offset(.5, .5)
        : game.layout.seats[next].rect.center;
    var flow = seam.shared
        ? (seam.axis == Axis.horizontal
              ? Offset(0, (target.dy - seam.point.dy).sign)
              : Offset((target.dx - seam.point.dx).sign, 0))
        : (target - seam.point).scale(size.width, size.height);
    if (flow != Offset.zero) flow /= flow.distance;
    // ...as seen by the button, which is turned to face its player.
    for (var t = 0; t < quarterTurns; t++) {
      flow = Offset(flow.dy, -flow.dx);
    }
    final horizontal = seam.axis == Axis.horizontal;
    final length = horizontal ? size.width : size.height;
    final buttons =
        (settings.commanderDamage ? 1 : 0) + settings.counters.length;
    final marks = <Rect>[];
    final bars = <Rect>[];
    for (final (i, panel) in panels.indexed) {
      final turns = game.layout.seats[i].quarterTurns;
      final upright = turns.isOdd ? panel.size.flipped : panel.size;
      marks.addAll([
        for (final mark in PlusMinusArea.markRects(upright))
          _onScreen(mark, panel, turns),
      ]);
      bars.add(
        _onScreen(PlayerPanel.barButtonsRect(upright, buttons), panel, turns),
      );
    }
    return CustomSingleChildLayout(
      key: ValueKey(('turn-button', player, next)),
      delegate: _SeamLayout(
        anchor: Offset(seam.point.dx * size.width, seam.point.dy * size.height),
        axis: seam.axis,
        start: seam.start * length,
        end: seam.end * length,
        padding: _turnButtonPadding,
        marks: marks,
        bars: bars,
        // The bar is on the screen's left for a player facing right, and at
        // its top for one facing down.
        barAtStart: horizontal ? quarterTurns == 1 : quarterTurns == 2,
        avoid: menu,
        home: game.layout.seats[player].rect.center.scale(
          size.width,
          size.height,
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: RotatedBox(
          quarterTurns: quarterTurns,
          child: GestureDetector(
            key: ValueKey((waiting ? 'start-turn' : 'end-turn', player)),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              // A button still fading out from a turn just passed does
              // nothing, so a double tap can't pass two turns.
              if (game.turnPlayer != player) return;
              SoundScope.vibrate(context);
              if (game.turnWaiting) {
                game.beginTurn(player);
              } else {
                game.endTurn();
              }
            },
            child: Padding(
              padding: const EdgeInsets.all(_turnButtonPadding),
              child: TurnPill(
                height: _turnButtonHeight,
                color: playerColors[player],
                elapsed: waiting ? null : () => game.turnElapsed,
                raised: true,
                flow: flow,
                // Still while the turn is paused, as the clock is.
                flowing: game.turnPaused == null,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([game, settings]),
          builder: (context, _) {
            final seats = game.layout.seats;
            final counters = settings.counters;
            // With the turn timer on, turns start as soon as the table shows:
            // straight away, or when a new game begins. While a random
            // starting player is being revealed, they wait for it to land (or
            // be skipped), so the timer doesn't give the pick away.
            final turns = settings.turnTimer;
            if (turns && !game.turnsStarted && game.startingPlayer == null) {
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => game.startTurns(),
              );
            }
            return LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.biggest;
                final rects = [
                  for (final seat in seats)
                    Rect.fromLTRB(
                      seat.rect.left * size.width,
                      seat.rect.top * size.height,
                      seat.rect.right * size.width,
                      seat.rect.bottom * size.height,
                    ).deflate(_gap / 2),
                ];
                final startingPlayer = game.startingPlayer;
                // Once the game's over there are no turns left to take: each
                // panel shows its player's times instead.
                final over = turns && game.turnsOver;
                final turnPlayer = turns && !over ? game.turnPlayer : null;
                final menu = Rect.fromCenter(
                  center: size.center(Offset.zero),
                  width: settings.dice
                      ? _menuButtonSize * 2 + _menuGap
                      : _menuButtonSize,
                  height: _menuButtonSize,
                );
                // The first touch anywhere on the table clears the starting
                // player's highlight (and skips the spin, if it's running).
                return Listener(
                  onPointerDown: (_) => game.clearStartingPlayer(),
                  child: Stack(
                    children: [
                      for (var i = 0; i < seats.length; i++)
                        Positioned.fromRect(
                          rect: rects[i],
                          child: RotatedBox(
                            key: ValueKey(('seat', i)),
                            quarterTurns: seats[i].quarterTurns,
                            child: PlayerPanel(
                              key: ValueKey((game.generation, i)),
                              life: game.life[i],
                              color: playerColors[i],
                              knockedOut: game.isKnockedOut(i),
                              opponents: [
                                for (final o in othersLeftToRight(
                                  game.layout,
                                  i,
                                  size,
                                ))
                                  Opponent(
                                    player: o,
                                    color: playerColors[o],
                                    damage: game.commanderDamage(
                                      to: i,
                                      from: o,
                                    ),
                                  ),
                              ],
                              commanderDamage: settings.commanderDamage,
                              isTurn: turnPlayer == i,
                              // With nobody picked to go first, everyone can
                              // start the first turn.
                              turnWaiting:
                                  turns &&
                                  game.turnWaiting &&
                                  turnPlayer == null,
                              onStartTurn: () => game.beginTurn(i),
                              turnTimes: over
                                  ? TurnTimes(
                                      turns: game.turnCount(i),
                                      total: game.turnTotal(i),
                                      average: game.turnAverage(i),
                                    )
                                  : null,
                              counters: [
                                for (final c in counters)
                                  CounterValue(c, game.counter(c, i)),
                              ],
                              onCounterChange: (c, delta) =>
                                  game.changeCounter(c, i, delta),
                              onLifeChange: (delta) =>
                                  game.changeLife(i, delta),
                              onDamageChange: (from, delta) =>
                                  game.changeCommanderDamage(
                                    to: i,
                                    from: from,
                                    delta: delta,
                                  ),
                            ),
                          ),
                        ),
                      if (turnPlayer != null)
                        Positioned.fill(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 300),
                            child: _turnButton(
                              context,
                              size,
                              menu,
                              rects,
                              turnPlayer,
                            ),
                          ),
                        ),
                      // Where the panels meet: the ⚙, and the dice beside it
                      // when they're turned on.
                      Positioned(
                        left: 0,
                        right: 0,
                        top: (size.height - _menuButtonSize) / 2,
                        height: _menuButtonSize,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox.square(
                              dimension: _menuButtonSize,
                              child: GameMenuButton(
                                game: game,
                                settings: settings,
                              ),
                            ),
                            if (settings.dice) ...[
                              const SizedBox(width: _menuGap),
                              SizedBox.square(
                                dimension: _menuButtonSize,
                                child: DiceButton(settings: settings),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (startingPlayer != null)
                        StartingPlayerSpin(
                          // A new game restarts the spin.
                          key: ValueKey(('starting-player', game.generation)),
                          seatRects: rects,
                          chosen: startingPlayer,
                          onLanded: turns ? game.startTurns : null,
                        ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Centres the turn button on [anchor], a point on a seam running along
/// [axis]. If that would put it over the ⚙ ([avoid]), it slides along the
/// seam until it's clear, shrinking to fit the room there if it must. And if
/// that would cover a − or + ([marks]), it goes just past them instead.
class _SeamLayout extends SingleChildLayoutDelegate {
  _SeamLayout({
    required this.anchor,
    required this.axis,
    required this.start,
    required this.end,
    required this.padding,
    required this.marks,
    required this.bars,
    required this.barAtStart,
    required this.avoid,
    required this.home,
  });

  final Offset anchor;
  final Axis axis;
  final Rect avoid;

  /// Where the seam starts and ends, along [axis].
  final double start;
  final double end;

  /// The invisible edge around the button, which may overlap things.
  final double padding;

  /// Every panel's − and + marks, and its bar's buttons.
  final List<Rect> marks;
  final List<Rect> bars;

  /// Which end of the seam is by the player's bar: the way to go past the
  /// marks when both ways are as clear.
  final bool barAtStart;

  /// The middle of the panel whose turn it is: sliding off the ⚙, the button
  /// goes its way, so it stays on that player's edge. (Next to someone
  /// knocked out, the two players' panels may only meet at the ⚙.)
  final Offset home;

  static const _margin = 8.0;

  /// Between a − or + and the button.
  static const _markGap = 8.0;

  Rect get _keepClear => avoid.inflate(_margin);

  /// Whether the seam's middle is under the ⚙, as when two players split the
  /// screen down the middle.
  bool get _onMenu => _keepClear.contains(anchor);

  /// The room along the seam before and after the ⚙.
  (double, double) _room(Size size) => axis == Axis.horizontal
      ? (_keepClear.left, size.width - _keepClear.right)
      : (_keepClear.top, size.height - _keepClear.bottom);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final loose = constraints.loosen();
    if (!_onMenu) return loose;
    final (before, after) = _room(constraints.biggest);
    final room = max(before, after);
    return axis == Axis.horizontal
        ? loose.copyWith(maxWidth: room)
        : loose.copyWith(maxHeight: room);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final middle = _middle(size, childSize) & childSize;
    if (_covered(middle, marks) == 0) return middle.topLeft;
    final near = _pastMarks(size, childSize, middle, toStart: barAtStart);
    final far = _pastMarks(size, childSize, middle, toStart: !barAtStart);
    final byMarks = _covered(far, marks) - _covered(near, marks);
    final byBars = _covered(far, bars) - _covered(near, bars);
    final farIsClearer = byMarks < 0 || (byMarks == 0 && byBars < 0);
    return (farIsClearer ? far : near).topLeft;
  }

  /// How much of [things] the button at [rect] would hide.
  double _covered(Rect rect, List<Rect> things) {
    final visible = rect.deflate(padding);
    var area = 0.0;
    for (final thing in things) {
      if (!visible.overlaps(thing)) continue;
      final hidden = visible.intersect(thing);
      area += hidden.width * hidden.height;
    }
    return area;
  }

  /// The button moved from [middle] just past the marks it covers there,
  /// toward one end of the seam, or just past the ⚙ if that's in the way.
  /// Beside the marks rather than at the very end, to stay in from the edge
  /// of the screen.
  Rect _pastMarks(
    Size size,
    Size childSize,
    Rect middle, {
    required bool toStart,
  }) {
    final horizontal = axis == Axis.horizontal;
    final half = (horizontal ? childSize.width : childSize.height) / 2;
    final reach = half - padding + _markGap;
    final visible = middle.deflate(padding);
    final along = [
      for (final mark in marks)
        if (visible.overlaps(mark))
          toStart
              ? (horizontal ? mark.left : mark.top) - reach
              : (horizontal ? mark.right : mark.bottom) + reach,
    ].reduce(toStart ? min : max);
    Rect at(double along) => Rect.fromCenter(
      center: horizontal ? Offset(along, anchor.dy) : Offset(anchor.dx, along),
      width: childSize.width,
      height: childSize.height,
    );
    var rect = at(toStart ? max(along, start + half) : min(along, end - half));
    if (rect.overlaps(_keepClear)) {
      final (low, high) = horizontal
          ? (_keepClear.left, _keepClear.right)
          : (_keepClear.top, _keepClear.bottom);
      rect = at(toStart ? high + half : low - half);
    }
    return _onto(size, rect.topLeft, childSize) & childSize;
  }

  /// [position], moved if it must be to keep the button on the screen.
  Offset _onto(Size size, Offset position, Size childSize) => Offset(
    position.dx.clamp(0, max(0, size.width - childSize.width)),
    position.dy.clamp(0, max(0, size.height - childSize.height)),
  );

  /// Centred on [anchor], or slid along the seam just clear of the ⚙.
  Offset _middle(Size size, Size childSize) {
    var rect = Rect.fromCenter(
      center: anchor,
      width: childSize.width,
      height: childSize.height,
    );
    if (rect.overlaps(_keepClear)) {
      final (before, after) = _room(size);
      final horizontal = axis == Axis.horizontal;
      double along(Offset p) => horizontal ? p.dx : p.dy;
      final towardHome = along(home) - along(anchor);
      final forward = !_onMenu
          ? along(anchor) >= along(avoid.center)
          : towardHome.abs() > 1e-6
          ? towardHome > 0
          : after >= before;
      rect = horizontal
          ? rect.translate(
              forward
                  ? _keepClear.right - rect.left
                  : _keepClear.left - rect.right,
              0,
            )
          : rect.translate(
              0,
              forward
                  ? _keepClear.bottom - rect.top
                  : _keepClear.top - rect.bottom,
            );
    }
    return _onto(size, rect.topLeft, childSize);
  }

  @override
  bool shouldRelayout(_SeamLayout oldDelegate) =>
      oldDelegate.anchor != anchor ||
      oldDelegate.axis != axis ||
      oldDelegate.start != start ||
      oldDelegate.end != end ||
      oldDelegate.barAtStart != barAtStart ||
      !listEquals(oldDelegate.marks, marks) ||
      !listEquals(oldDelegate.bars, bars) ||
      oldDelegate.avoid != avoid ||
      oldDelegate.home != home;
}
