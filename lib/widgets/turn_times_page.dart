import 'package:flutter/material.dart';

import '../game/game.dart';
import 'player_panel.dart';
import 'turn_clock.dart';
import 'turn_stats.dart';

/// Everyone's turn times this game: each player's figures, then every turn
/// round by round. Opened from the menu, which keeps the clock paused.
class TurnTimesPage extends StatelessWidget {
  const TurnTimesPage({super.key, required this.game});

  final Game game;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Turn times')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TurnStats(game: game),
          const SizedBox(height: 32),
          _TurnGrid(game: game),
        ],
      ),
    );
  }
}

/// Every turn's time: a row per player, a column per round. Each cell is
/// shaded in the player's colour, deeper the longer the turn, so long turns
/// stand out. Long games scroll sideways, opening on the latest round.
class _TurnGrid extends StatelessWidget {
  const _TurnGrid({required this.game});

  final Game game;

  static const _rowHeight = 40.0;
  static const _columnWidth = 60.0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: game,
      builder: (context, _) {
        final rounds = game.turnRounds;
        if (rounds.isEmpty) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final header = theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        );
        final players = [for (var p = 0; p < game.playerCount; p++) p];
        final cells = [
          for (final round in rounds)
            {for (final (player, time) in round) player: time},
        ];
        final longest = rounds
            .expand((round) => round)
            .map((turn) => turn.$2)
            .reduce((a, b) => a > b ? a : b);
        final inProgress = game.turnStarted != null && game.turnPlayer != null
            ? (rounds.length - 1, game.turnPlayer!)
            : null;

        Widget headerCell(String text) => SizedBox(
          height: _rowHeight,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(text, style: header),
            ),
          ),
        );

        return Row(
          key: const ValueKey('turn-grid'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Who each row is, fixed while the rounds scroll.
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                headerCell('Round'),
                for (final p in players)
                  SizedBox(
                    height: _rowHeight,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: playerColors[p],
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                // Opens on the latest round; earlier ones are a swipe away.
                reverse: true,
                child: Row(
                  children: [
                    for (var r = 0; r < rounds.length; r++)
                      SizedBox(
                        width: _columnWidth,
                        child: Column(
                          children: [
                            headerCell('${r + 1}'),
                            for (final p in players)
                              _cell(
                                context,
                                key: ValueKey(('turn-cell', r, p)),
                                player: p,
                                time: cells[r][p],
                                longest: longest,
                                current: inProgress == (r, p),
                              ),
                          ],
                        ),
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

  Widget _cell(
    BuildContext context, {
    required Key key,
    required int player,
    required Duration? time,
    required Duration longest,
    required bool current,
  }) {
    if (time == null) return const SizedBox(height: _rowHeight);
    final depth = longest == Duration.zero
        ? 0.0
        : time.inMilliseconds / longest.inMilliseconds;
    final theme = Theme.of(context);
    // Exactly a row tall, margin included, to line up with the player dots.
    return Container(
      key: key,
      height: _rowHeight - 4,
      margin: const EdgeInsets.all(2),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: playerColors[player].withValues(alpha: 0.15 + 0.85 * depth),
        borderRadius: BorderRadius.circular(6),
        border: current
            ? Border.all(color: theme.colorScheme.onSurface, width: 2)
            : null,
      ),
      child: Text(
        TurnClock.format(time),
        style: theme.textTheme.titleSmall?.copyWith(
          color: Colors.white,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
