import 'package:command_tower/game/dice.dart';
import 'package:command_tower/game/game.dart';
import 'package:command_tower/game/layouts.dart';
import 'package:command_tower/main.dart';
import 'package:command_tower/settings/app_settings.dart';
import 'package:command_tower/sound/sounds.dart';
import 'package:command_tower/widgets/player_panel.dart';
import 'package:command_tower/widgets/skull.dart';
import 'package:command_tower/widgets/turn_button.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Seats in the default 4-player layout, clockwise from the top end.
const _top = 0, _right = 1, _bottom = 2;

Finder _seat(int i) => find.byKey(ValueKey(('seat', i)));

Finder _textInSeat(int i, String text) =>
    find.descendant(of: _seat(i), matching: find.text(text));

/// Records what would have played, instead of playing it.
class _FakeSounds implements SoundPlayer {
  final played = <SoundChoice>[];
  final volumes = <double>[];

  @override
  void play(SoundChoice sound, {double volume = 1}) {
    played.add(sound);
    volumes.add(volume);
  }
}

/// Stands in for the phone's file picker: [next] is what the next import
/// returns, or [tooBig] makes it fail.
class _FakeSoundFiles implements SoundFiles {
  String? next;
  bool tooBig = false;

  @override
  String path(String file) => '/imported/$file';

  @override
  Future<String?> import() async {
    if (tooBig) throw const SoundTooBig();
    return next;
  }

  var _recordings = 0;
  final discarded = <String>[];

  @override
  String newRecording() => '.recording-${++_recordings}.m4a';

  @override
  Future<String> keepRecording(String file, String name) async => '$name.m4a';

  @override
  Future<void> discard(String file) async => discarded.add(file);
}

/// Stands in for the microphone: [permitted] is whether it may be used, and
/// [calls] what was asked of it.
class _FakeRecorder implements SoundRecorder {
  bool permitted = true;
  final calls = <String>[];

  @override
  Future<bool> hasPermission() async => permitted;

  @override
  Future<void> start(String path) async => calls.add('start $path');

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> cancel() async => calls.add('cancel');
}

late _FakeSounds _sounds;
late _FakeSoundFiles _soundFiles;
late _FakeRecorder _recorder;
late Game _game;

Future<AppSettings> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2220);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final game = _game = Game();
  addTearDown(game.dispose);
  // One sound each, so what a tap plays is known.
  SharedPreferences.setMockInitialValues({
    'sounds.minus': ['hurt'],
    'sounds.plus': ['doubleCoin'],
    'sounds.knockedOut': ['fall'],
  });
  final settings = await AppSettings.open();
  addTearDown(settings.dispose);
  _sounds = _FakeSounds();
  _soundFiles = _FakeSoundFiles();
  _recorder = _FakeRecorder();
  await tester.pumpWidget(
    MyApp(
      game: game,
      settings: settings,
      sounds: _sounds,
      soundFiles: _soundFiles,
      recorder: _recorder,
    ),
  );
  return settings;
}

/// Switches the menu to [label]'s tab. The tabs scroll when they don't all
/// fit, as with the test font's wide letters, so bring it into view first.
Future<void> _tapTab(WidgetTester tester, String label) async {
  final tab = find.widgetWithText(Tab, label);
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
}

/// Lets the running delta fade and any counter view time out, so no timers
/// are left pending.
Future<void> _settle(WidgetTester tester) =>
    tester.pump(const Duration(seconds: 6));

void main() {
  testWidgets('tapping the left half lowers life, the right raises it', (
    tester,
  ) async {
    await _pumpApp(tester);
    final rect = tester.getRect(_seat(_bottom));

    await tester.tapAt(Offset(rect.left + rect.width / 4, rect.center.dy));
    await tester.pump();
    expect(_textInSeat(_bottom, '39'), findsOneWidget);
    expect(_textInSeat(_bottom, '−1'), findsOneWidget);

    await tester.tapAt(Offset(rect.right - rect.width / 4, rect.center.dy));
    await tester.tapAt(Offset(rect.right - rect.width / 4, rect.center.dy));
    await tester.pump();
    expect(_textInSeat(_bottom, '41'), findsOneWidget);
    expect(_textInSeat(_bottom, '+1'), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('left and right are from the seat, on a rotated panel', (
    tester,
  ) async {
    await _pumpApp(tester);
    // The right-side player faces left across the table, so their left hand
    // is toward the bottom of the screen.
    final rect = tester.getRect(_seat(_right));

    await tester.tapAt(Offset(rect.center.dx, rect.bottom - rect.height / 4));
    await tester.pump();
    expect(_textInSeat(_right, '39'), findsOneWidget);

    // The top-end player is upside down, so their left is the screen's right.
    final top = tester.getRect(_seat(_top));
    await tester.tapAt(Offset(top.right - top.width / 4, top.center.dy));
    await tester.pump();
    expect(_textInSeat(_top, '39'), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('no haptic click once Vibration is turned off', (tester) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') haptics.add(call);
        return null;
      },
    );
    await _pumpApp(tester);
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    await _tapTab(tester, 'Device');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SwitchListTile, 'Vibration'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    final rect = tester.getRect(_seat(_bottom));
    await tester.tapAt(Offset(rect.left + rect.width / 4, rect.center.dy));
    await tester.pump();
    expect(_textInSeat(_bottom, '39'), findsOneWidget);
    expect(haptics, isEmpty);
    await _settle(tester);
  });

  testWidgets('every change gives a light haptic tick', (tester) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    await _pumpApp(tester);
    final rect = tester.getRect(_seat(_bottom));

    await tester.tapAt(Offset(rect.left + rect.width / 4, rect.center.dy));
    await tester.tapAt(Offset(rect.right - rect.width / 4, rect.center.dy));
    // Switching to commander damage and back isn't a change, so no click.
    final swords = find.descendant(
      of: _seat(_bottom),
      matching: find.byKey(const ValueKey('commander-damage')),
    );
    await tester.tap(swords);
    await tester.pump();
    await tester.tap(swords);
    await tester.pump();
    expect(haptics, [
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.lightImpact',
    ]);
    await _settle(tester);
  });

  testWidgets('the pressed half lights up until released', (tester) async {
    await _pumpApp(tester);
    final rect = tester.getRect(_seat(_bottom));
    Color? halfColor(int sign) {
      final half = find.descendant(
        of: _seat(_bottom),
        matching: find.byKey(ValueKey(('half', sign))),
      );
      final box = tester.widget<AnimatedContainer>(half).decoration;
      return (box as BoxDecoration?)?.color;
    }

    final gesture = await tester.startGesture(
      Offset(rect.left + rect.width / 4, rect.center.dy),
    );
    await tester.pump();
    expect(halfColor(-1)!.a, greaterThan(0));
    expect(halfColor(1)!.a, 0);

    await gesture.up();
    await tester.pump();
    expect(halfColor(-1)!.a, 0);
    await _settle(tester);
  });

  testWidgets('life totals stay the same size from 40 down to 9', (
    tester,
  ) async {
    await _pumpApp(tester);
    final before = tester.getRect(_textInSeat(_bottom, '40'));
    _game.changeLife(_bottom, -31);
    await tester.pump();
    final after = tester.getRect(_textInSeat(_bottom, '9'));
    expect(after.height, closeTo(before.height, 0.5));
  });

  testWidgets('holding repeats in steps of 10', (tester) async {
    await _pumpApp(tester);
    final rect = tester.getRect(_seat(_bottom));

    final gesture = await tester.startGesture(
      Offset(rect.left + rect.width / 4, rect.center.dy),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(_textInSeat(_bottom, '30'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(_textInSeat(_bottom, '20'), findsOneWidget);
    expect(_textInSeat(_bottom, '−20'), findsOneWidget);
    await gesture.up();
    await tester.pump(const Duration(seconds: 1));
    expect(_textInSeat(_bottom, '20'), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('at 0 life the panel fogs over but keeps working', (
    tester,
  ) async {
    await _pumpApp(tester);
    final rect = tester.getRect(_seat(_bottom));
    final minus = Offset(rect.left + rect.width / 4, rect.center.dy);
    final plus = Offset(rect.right - rect.width / 4, rect.center.dy);
    double fog() => tester
        .widget<AnimatedOpacity>(
          find.descendant(
            of: _seat(_bottom),
            matching: find.byKey(const ValueKey('fog')),
          ),
        )
        .opacity;

    // Hold to drop from 40 to 0.
    final gesture = await tester.startGesture(minus);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 600));
    }
    await gesture.up();
    expect(_textInSeat(_bottom, '0'), findsOneWidget);
    expect(fog(), 1);
    double skull() => tester
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.descendant(
                  of: _seat(_bottom),
                  matching: find.byKey(const ValueKey('knocked-out-skull')),
                ),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    // The running change shows first; the skull once it fades.
    expect(skull(), 0);
    await tester.pump(const Duration(seconds: 3));
    expect(skull(), 1);

    // Still going below 0, and back up again.
    await tester.tapAt(minus);
    await tester.pump();
    expect(_textInSeat(_bottom, '−1'), findsWidgets);
    await tester.tapAt(plus);
    await tester.tapAt(plus);
    await tester.pump();
    expect(_textInSeat(_bottom, '1'), findsOneWidget);
    expect(fog(), 0);
    expect(skull(), 0);
    await _settle(tester);
  });

  group('commander damage', () {
    Finder swords(int seat) => find.descendant(
      of: _seat(seat),
      matching: find.byKey(const ValueKey('commander-damage')),
    );
    Finder damageFrom(int seat, int from) => find.descendant(
      of: _seat(seat),
      matching: find.byKey(ValueKey(('damage-from', from))),
    );

    testWidgets('the swords open damage mode with one area per opponent, '
        'and close it again', (tester) async {
      await _pumpApp(tester);
      expect(damageFrom(_bottom, _top), findsNothing);

      await tester.tap(swords(_bottom));
      await tester.pump();
      for (final from in [0, 1, 3]) {
        expect(damageFrom(_bottom, from), findsOneWidget);
      }
      expect(damageFrom(_bottom, _bottom), findsNothing);
      // Other panels are unaffected.
      expect(damageFrom(_top, _bottom), findsNothing);

      await tester.tap(swords(_bottom));
      await tester.pump();
      expect(damageFrom(_bottom, _top), findsNothing);
      expect(_textInSeat(_bottom, '40'), findsOneWidget);
    });

    testWidgets('lethal damage shows a skull and keeps the colour', (
      tester,
    ) async {
      await _pumpApp(tester);
      await tester.tap(swords(_bottom));
      await tester.pump();
      final area = tester.getRect(damageFrom(_bottom, _top));
      final plus = Offset(area.right - area.width / 4, area.center.dy);
      Finder skull() => find.descendant(
        of: damageFrom(_bottom, _top),
        matching: find.byType(Skull),
      );

      for (var i = 0; i < 20; i++) {
        await tester.tapAt(plus);
      }
      await tester.pump();
      expect(skull(), findsNothing);

      await tester.tapAt(plus);
      await tester.pump();
      expect(skull(), findsOneWidget);
      final material = tester.widget<Material>(
        find
            .descendant(
              of: damageFrom(_bottom, _top),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, playerColors[_top]);
      await _settle(tester);
    });

    testWidgets('goes back to life 5 seconds after the last tap', (
      tester,
    ) async {
      await _pumpApp(tester);
      await tester.tap(swords(_bottom));
      await tester.pump();
      final area = tester.getRect(damageFrom(_bottom, _top));

      // Each tap restarts the countdown.
      await tester.pump(const Duration(seconds: 4));
      await tester.tapAt(Offset(area.right - area.width / 4, area.center.dy));
      await tester.pump(const Duration(seconds: 4));
      expect(damageFrom(_bottom, _top), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      expect(damageFrom(_bottom, _top), findsNothing);
      expect(_textInSeat(_bottom, '39'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('opponent areas sit where those players sit', (tester) async {
      await _pumpApp(tester);
      await tester.tap(swords(_bottom));
      await tester.pump();
      // From the bottom end: left side (3), top end (0), right side (1).
      final xs = [
        for (final from in [3, 0, 1])
          tester.getCenter(damageFrom(_bottom, from)).dx,
      ];
      expect(xs[0], lessThan(xs[1]));
      expect(xs[1], lessThan(xs[2]));
    });

    testWidgets('with more than three opponents, those to either side get '
        'their own row', (tester) async {
      await _pumpApp(tester);
      for (final (count, narrowest) in [(5, 100.0), (6, 70.0)]) {
        _game.newGame(playerCount: count, layoutIndex: 0, startingLife: 40);
        await tester.pump();
        // The top right side panel: as its player sees it, left is down the
        // screen and near is to the right.
        await tester.tap(swords(0));
        await tester.pump();
        final others = othersLeftToRight(
          _game.layout,
          0,
          const Size(1080, 2220),
        );
        final areas = [
          for (final o in others) tester.getRect(damageFrom(0, o)),
        ];
        final across = areas.sublist(1, areas.length - 1);
        for (final area in areas) {
          expect(area.height, greaterThan(narrowest));
        }
        for (final area in across) {
          expect(area.center.dx, closeTo(across.first.center.dx, 0.1));
          expect(area.right, lessThan(areas.first.left));
        }
        expect(areas.last.center.dx, closeTo(areas.first.center.dx, 0.1));
        expect(areas.first.center.dy, greaterThan(areas.last.center.dy));

        final target = areas[1];
        final plus = Offset(target.center.dx, target.top + target.height / 4);
        final minus = Offset(
          target.center.dx,
          target.bottom - target.height / 4,
        );
        await tester.tapAt(plus);
        await tester.tapAt(plus);
        await tester.tapAt(minus);
        await tester.pump();
        expect(_game.commanderDamage(to: 0, from: others[1]), 1);
        await _settle(tester);
      }
    });

    testWidgets('adding damage takes it off life, and minus gives it back', (
      tester,
    ) async {
      await _pumpApp(tester);
      await tester.tap(swords(_bottom));
      await tester.pump();
      final area = tester.getRect(damageFrom(_bottom, _top));
      final plus = Offset(area.right - area.width / 4, area.center.dy);
      final minus = Offset(area.left + area.width / 4, area.center.dy);

      for (var i = 0; i < 3; i++) {
        await tester.tapAt(plus);
      }
      await tester.pump();
      expect(
        find.descendant(
          of: damageFrom(_bottom, _top),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );
      expect(_textInSeat(_bottom, '37'), findsOneWidget);

      await tester.tapAt(minus);
      await tester.pump();
      expect(_textInSeat(_bottom, '38'), findsOneWidget);

      // Below zero does nothing.
      for (var i = 0; i < 4; i++) {
        await tester.tapAt(minus);
      }
      await tester.pump();
      expect(_textInSeat(_bottom, '40'), findsOneWidget);

      // Damage is still there after closing and reopening.
      await tester.tapAt(plus);
      await tester.tap(swords(_bottom));
      await tester.pump();
      expect(_textInSeat(_bottom, '39'), findsOneWidget);
      await tester.tap(swords(_bottom));
      await tester.pump();
      expect(
        find.descendant(
          of: damageFrom(_bottom, _top),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      await _settle(tester);
    });
  });

  group('counters', () {
    Finder counterButton(int seat, Counter c) => find.descendant(
      of: _seat(seat),
      matching: find.byKey(ValueKey(('counter', c.name))),
    );
    Finder counterArea(int seat, Counter c) => find.descendant(
      of: _seat(seat),
      matching: find.byKey(ValueKey(('counter-area', c.name))),
    );

    testWidgets('turned on from More settings, they appear on every panel', (
      tester,
    ) async {
      await _pumpApp(tester);
      expect(counterButton(_bottom, Counter.poison), findsNothing);

      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      await _tapTab(tester, 'Tracking');
      await tester.pumpAndSettle();
      // Counters apply as they're chosen, so there's nothing to Start.
      expect(find.text('Start'), findsNothing);
      await tester.tap(find.text('Poison'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      for (var seat = 0; seat < 4; seat++) {
        expect(counterButton(seat, Counter.poison), findsOneWidget);
      }
      expect(counterButton(_bottom, Counter.energy), findsNothing);
    });

    testWidgets('a counter button shows it big, with − and + halves', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      settings.setCounter(Counter.poison, true);
      settings.setCounter(Counter.commanderTax, true);
      await tester.pump();

      await tester.tap(counterButton(_bottom, Counter.poison));
      await tester.pump();
      final area = tester.getRect(counterArea(_bottom, Counter.poison));
      final plus = Offset(area.right - area.width / 4, area.center.dy);
      await tester.tapAt(plus);
      await tester.tapAt(plus);
      await tester.pump();
      expect(
        find.descendant(
          of: counterArea(_bottom, Counter.poison),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      // Life is untouched, and still shown beside the buttons.
      expect(_textInSeat(_bottom, '40'), findsOneWidget);

      // Back to life, with the value on the button.
      await tester.tap(counterButton(_bottom, Counter.poison));
      await tester.pump();
      expect(counterArea(_bottom, Counter.poison), findsNothing);
      expect(
        find.descendant(
          of: counterButton(_bottom, Counter.poison),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );

      // Commander tax goes up 2 per tap.
      await tester.tap(counterButton(_bottom, Counter.commanderTax));
      await tester.pump();
      final tax = tester.getRect(counterArea(_bottom, Counter.commanderTax));
      await tester.tapAt(Offset(tax.right - tax.width / 4, tax.center.dy));
      await tester.pump();
      expect(
        find.descendant(
          of: counterArea(_bottom, Counter.commanderTax),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );

      // The swords switch straight from a counter to commander damage.
      await tester.tap(
        find.descendant(
          of: _seat(_bottom),
          matching: find.byKey(const ValueKey('commander-damage')),
        ),
      );
      await tester.pump();
      expect(counterArea(_bottom, Counter.commanderTax), findsNothing);
      expect(
        find.descendant(
          of: _seat(_bottom),
          matching: find.byKey(const ValueKey(('damage-from', _top))),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a counter goes back to life 5 seconds after the last tap', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      settings.setCounter(Counter.poison, true);
      await tester.pump();
      await tester.tap(counterButton(_bottom, Counter.poison));
      await tester.pump();
      final area = tester.getRect(counterArea(_bottom, Counter.poison));

      // Each tap restarts the countdown.
      await tester.pump(const Duration(seconds: 4));
      await tester.tapAt(Offset(area.right - area.width / 4, area.center.dy));
      await tester.pump(const Duration(seconds: 4));
      expect(counterArea(_bottom, Counter.poison), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      expect(counterArea(_bottom, Counter.poison), findsNothing);
      expect(_textInSeat(_bottom, '40'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('the buttons stay centred in every view', (tester) async {
      final settings = await _pumpApp(tester);
      final panel = tester.getRect(_seat(_bottom));
      final swords = find.descendant(
        of: _seat(_bottom),
        matching: find.byKey(const ValueKey('commander-damage')),
      );
      expect(tester.getCenter(swords).dx, closeTo(panel.center.dx, 1));

      // With two counters, the swords + tax + poison group is centred.
      settings.setCounter(Counter.poison, true);
      settings.setCounter(Counter.commanderTax, true);
      await tester.pump();
      double groupCentre() =>
          (tester.getRect(swords).left +
              tester.getRect(counterButton(_bottom, Counter.poison)).right) /
          2;
      expect(groupCentre(), closeTo(panel.center.dx, 1));

      // Still centred with the life total showing beside them.
      await tester.tap(counterButton(_bottom, Counter.poison));
      await tester.pump();
      expect(groupCentre(), closeTo(panel.center.dx, 1));
    });

    testWidgets('commander damage can be turned off and on from Tracking', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      final swords = find.descendant(
        of: _seat(_bottom),
        matching: find.byKey(const ValueKey('commander-damage')),
      );
      expect(settings.commanderDamage, isTrue);
      await tester.tap(swords);
      await tester.pump();

      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      await _tapTab(tester, 'Tracking');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Commander damage'));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // The swords are gone, and the panel that was showing damage is back
      // on life.
      expect(swords, findsNothing);
      expect(_textInSeat(_bottom, '40'), findsOneWidget);

      settings.setCommanderDamage(true);
      await tester.pump();
      expect(swords, findsOneWidget);
    });

    testWidgets('turning a counter off while it is shown goes back to life', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      settings.setCounter(Counter.energy, true);
      await tester.pump();
      await tester.tap(counterButton(_bottom, Counter.energy));
      await tester.pump();
      expect(counterArea(_bottom, Counter.energy), findsOneWidget);

      settings.setCounter(Counter.energy, false);
      await tester.pump();
      expect(counterArea(_bottom, Counter.energy), findsNothing);
      expect(_textInSeat(_bottom, '40'), findsOneWidget);
    });
  });

  testWidgets('Share app, last in Device, shares the Play listing', (
    tester,
  ) async {
    final shared = <Object?>[];
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      shared.add((call.method, (call.arguments as Map)['uri']));
      return 'shared';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    // Sound is off, which greys out the sounds but not this.
    final settings = await _pumpApp(tester);
    expect(settings.soundOn, isFalse);
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    await _tapTab(tester, 'Device');
    await tester.pumpAndSettle();
    final share = find.widgetWithText(ListTile, 'Share app');
    await tester.ensureVisible(share);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(share).top,
      greaterThan(
        tester
            .getRect(find.byKey(const ValueKey(('volume', 'knockedOut'))))
            .bottom,
      ),
    );
    await tester.tap(share);
    await tester.pumpAndSettle();
    expect(shared, [
      (
        'share',
        'https://play.google.com/store/apps/details?id=com.nicksullivan.command_tower',
      ),
    ]);
  });

  group('sound', () {
    testWidgets('silent until turned on', (tester) async {
      await _pumpApp(tester);
      final rect = tester.getRect(_seat(_bottom));
      await tester.tapAt(Offset(rect.left + rect.width / 4, rect.center.dy));
      expect(_sounds.played, isEmpty);
      await _settle(tester);
    });

    testWidgets('each half plays its sound, on life, damage and counters', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      settings.setSoundOn(true);
      settings.setCounter(Counter.poison, true);
      await tester.pump();
      final rect = tester.getRect(_seat(_bottom));

      await tester.tapAt(Offset(rect.left + rect.width / 4, rect.center.dy));
      await tester.tapAt(Offset(rect.right - rect.width / 4, rect.center.dy));
      expect(_sounds.played, [
        ...settings.sounds(SoundRole.minus),
        ...settings.sounds(SoundRole.plus),
      ]);

      // Adding commander damage takes life away, so it plays the − sound.
      await tester.tap(
        find.descendant(
          of: _seat(_bottom),
          matching: find.byKey(const ValueKey('commander-damage')),
        ),
      );
      await tester.pump();
      final area = tester.getRect(
        find.descendant(
          of: _seat(_bottom),
          matching: find.byKey(const ValueKey(('damage-from', _top))),
        ),
      );
      await tester.tapAt(Offset(area.right - area.width / 4, area.center.dy));
      expect(_sounds.played.last, settings.sounds(SoundRole.minus).single);
      await _settle(tester);
    });

    testWidgets('counters are silent: sound is for health only', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      settings.setSoundOn(true);
      settings.setCounter(Counter.poison, true);
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: _seat(_bottom),
          matching: find.byKey(const ValueKey(('counter', 'poison'))),
        ),
      );
      await tester.pump();
      final area = tester.getRect(
        find.descendant(
          of: _seat(_bottom),
          matching: find.byKey(const ValueKey(('counter-area', 'poison'))),
        ),
      );
      await tester.tapAt(Offset(area.right - area.width / 4, area.center.dy));
      await tester.tapAt(Offset(area.left + area.width / 4, area.center.dy));
      expect(_sounds.played, isEmpty);
      await _settle(tester);
    });

    testWidgets('being knocked out plays its sound, once', (tester) async {
      final settings = await _pumpApp(tester);
      settings.setSoundOn(true);
      await tester.pump();
      final rect = tester.getRect(_seat(_bottom));
      final minus = Offset(rect.left + rect.width / 4, rect.center.dy);

      // Hold to drop from 40 to 0, then one more tap below 0.
      final gesture = await tester.startGesture(minus);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 600));
      }
      await gesture.up();
      await tester.tapAt(minus);
      await tester.pump();
      final knockOut = settings.sounds(SoundRole.knockedOut).single;
      expect(_sounds.played.where((s) => s == knockOut), hasLength(1));
      expect(_sounds.played, isNot(contains(SoundChoice.none)));
      await _settle(tester);
    });

    testWidgets('ticking sounds in the Device tab plays and keeps them', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      await _tapTab(tester, 'Device');
      await tester.pumpAndSettle();
      // The row is there but greyed out until sound is on.
      final plusRow = find.byKey(const ValueKey(('sound', 'plus')));
      bool enabled() => tester
          .widget<InputDecorator>(
            find.descendant(of: plusRow, matching: find.byType(InputDecorator)),
          )
          .decoration
          .enabled;
      expect(enabled(), isFalse);
      await tester.tap(plusRow);
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxMenuButton), findsNothing);
      await tester.tap(find.widgetWithText(SwitchListTile, 'Sound'));
      await tester.pumpAndSettle();
      expect(enabled(), isTrue);

      // Each row only offers its own kind of sound.
      await tester.tap(plusRow);
      await tester.pumpAndSettle();
      Finder entry(String label) =>
          find.widgetWithText(CheckboxMenuButton, label);
      expect(entry('Phaser up'), findsOneWidget);
      expect(entry('Hurt'), findsNothing);

      // The list scrolls: bring an entry into view before tapping it.
      Future<void> tick(String label) async {
        await tester.ensureVisible(entry(label));
        await tester.pumpAndSettle();
        await tester.tap(entry(label));
        await tester.pumpAndSettle();
      }

      // Ticking keeps the list open, to tick another.
      await tick('Phaser up');
      await tick('Pickup');
      expect(settings.sounds(SoundRole.plus), [
        Sound.doubleCoin.choice,
        Sound.pickup.choice,
        Sound.phaserUp.choice,
      ]);
      expect(_sounds.played, [Sound.phaserUp.choice, Sound.pickup.choice]);

      // Unticking is silent; the field lists what's ticked.
      await tick('Double coin');
      expect(_sounds.played, hasLength(2));
      expect(
        find.descendant(of: plusRow, matching: find.text('Pickup, Phaser up')),
        findsOneWidget,
      );
      await tick('Pickup');
      await tick('Phaser up');
      expect(settings.sounds(SoundRole.plus), isEmpty);
      expect(
        find.descendant(of: plusRow, matching: find.text('None')),
        findsOneWidget,
      );
    });

    testWidgets('each row has its own volume, under its sounds', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      settings.setSoundOn(true);
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      await _tapTab(tester, 'Device');
      await tester.pumpAndSettle();
      final slider = find.byKey(const ValueKey(('volume', 'minus')));
      final field = find.byKey(const ValueKey(('sound', 'minus')));
      final next = find.byKey(const ValueKey(('sound', 'plus')));
      // Between its own row and the next.
      expect(
        tester.getRect(slider).top,
        greaterThan(tester.getRect(field).top),
      );
      expect(tester.getRect(slider).top, lessThan(tester.getRect(next).top));

      // Dragging to the far left; letting go plays a sound at that volume.
      final rect = tester.getRect(slider);
      await tester.dragFrom(rect.center, Offset(-rect.width, 0));
      await tester.pumpAndSettle();
      expect(settings.soundVolume(SoundRole.minus), 0);
      expect(settings.soundVolume(SoundRole.plus), 1);
      expect(_sounds.volumes.last, 0);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // In the game, that row plays at its volume; the others at theirs.
      settings.setSoundVolume(SoundRole.minus, 0.4);
      _sounds.played.clear();
      _sounds.volumes.clear();
      final seat = tester.getRect(_seat(_bottom));
      await tester.tapAt(Offset(seat.left + seat.width / 4, seat.center.dy));
      await tester.tapAt(Offset(seat.right - seat.width / 4, seat.center.dy));
      expect(_sounds.volumes, [0.4, 1]);
      await _settle(tester);
    });

    testWidgets('a tap plays one of the ticked sounds', (tester) async {
      final settings = await _pumpApp(tester);
      settings
        ..setSoundOn(true)
        ..setSound(SoundRole.plus, Sound.rising.choice);
      await tester.pump();
      final rect = tester.getRect(_seat(_bottom));
      for (var i = 0; i < 20; i++) {
        await tester.tapAt(Offset(rect.right - rect.width / 4, rect.center.dy));
      }
      expect(_sounds.played.toSet(), {
        Sound.doubleCoin.choice,
        Sound.rising.choice,
      });
      await _settle(tester);
    });

    group('importing', () {
      final plusMenu = find.byKey(const ValueKey(('sound', 'plus')));

      /// "Import…" and "Record…" are last in the list, which can scroll;
      /// bring the entry into view.
      Future<void> tapEntry(WidgetTester tester, String label) async {
        final entry = find.widgetWithText(MenuItemButton, label);
        await tester.ensureVisible(entry);
        await tester.pumpAndSettle();
        await tester.tap(entry);
        await tester.pumpAndSettle();
      }

      Future<void> tapImport(WidgetTester tester) =>
          tapEntry(tester, 'Import…');

      Future<AppSettings> openPlusMenu(
        WidgetTester tester, {
        String? importing,
        bool tooBig = false,
      }) async {
        final settings = await _pumpApp(tester);
        _soundFiles
          ..next = importing
          ..tooBig = tooBig;
        settings.setSoundOn(true);
        await tester.tap(find.byIcon(Icons.settings));
        await tester.pumpAndSettle();
        await _tapTab(tester, 'Device');
        await tester.pumpAndSettle();
        await tester.tap(plusMenu);
        await tester.pumpAndSettle();
        return settings;
      }

      testWidgets('Import… adds a file, chooses it and plays it', (
        tester,
      ) async {
        final settings = await openPlusMenu(
          tester,
          importing: 'life points.mp3',
        );
        await tapImport(tester);
        await tester.pumpAndSettle();

        const imported = SoundChoice.file('life points.mp3');
        // Ticked alongside what was already ticked.
        expect(settings.sounds(SoundRole.plus), [
          Sound.doubleCoin.choice,
          imported,
        ]);
        expect(_sounds.played, [imported]);
        // The field shows it, and every row can now choose it.
        expect(
          find.descendant(
            of: plusMenu,
            matching: find.text('Double coin, life points'),
          ),
          findsOneWidget,
        );
        expect(settings.soundChoices(SoundRole.minus), contains(imported));
      });

      testWidgets('an imported sound can be deleted, once confirmed', (
        tester,
      ) async {
        final settings = await openPlusMenu(tester, importing: 'Ouch.m4a');
        await tapImport(tester);
        await tester.tap(plusMenu);
        await tester.pumpAndSettle();
        // Only imported sounds can be deleted.
        final delete = find.byKey(const ValueKey(('delete-sound', 'Ouch.m4a')));
        expect(
          find.descendant(
            of: find.widgetWithText(CheckboxMenuButton, 'Double coin'),
            matching: find.byIcon(Icons.delete_outline),
          ),
          findsNothing,
        );

        await tester.ensureVisible(delete);
        await tester.pumpAndSettle();
        await tester.tap(delete);
        await tester.pumpAndSettle();
        expect(find.text('Delete "Ouch"?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(settings.importedSounds, ['Ouch.m4a']);
        expect(_soundFiles.discarded, isEmpty);

        await tester.tap(plusMenu);
        await tester.pumpAndSettle();
        await tester.ensureVisible(delete);
        await tester.pumpAndSettle();
        await tester.tap(delete);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        expect(settings.importedSounds, isEmpty);
        expect(settings.sounds(SoundRole.plus), [Sound.doubleCoin.choice]);
        expect(_soundFiles.discarded, ['Ouch.m4a']);
      });

      testWidgets('a long name leaves its delete button within reach', (
        tester,
      ) async {
        const file = 'A really long name for a sound, on and on.wav';
        await openPlusMenu(tester, importing: file);
        await tapImport(tester);
        await tester.tap(plusMenu);
        await tester.pumpAndSettle();
        final field = tester.getRect(plusMenu);
        final delete = tester.getRect(
          find.byKey(const ValueKey(('delete-sound', file))),
        );
        expect(delete.right, lessThanOrEqualTo(field.right));
      });

      testWidgets('backing out of the picker changes nothing', (tester) async {
        final settings = await openPlusMenu(tester);
        final before = settings.sounds(SoundRole.plus);
        await tapImport(tester);
        await tester.pumpAndSettle();
        expect(settings.sounds(SoundRole.plus), before);
        expect(settings.importedSounds, isEmpty);
      });

      testWidgets('a file over 2 MB is turned away', (tester) async {
        final settings = await openPlusMenu(tester, tooBig: true);
        final before = settings.sounds(SoundRole.plus);
        await tapImport(tester);
        await tester.pumpAndSettle();
        expect(find.textContaining('too big'), findsOneWidget);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(settings.sounds(SoundRole.plus), before);
        expect(settings.importedSounds, isEmpty);
      });

      group('recording', () {
        final mic = find.byKey(const ValueKey('record'));
        final save = find.widgetWithText(FilledButton, 'Save');
        bool saveEnabled(WidgetTester tester) =>
            tester.widget<FilledButton>(save).onPressed != null;

        Future<void> hold(WidgetTester tester, Duration time) async {
          final gesture = await tester.startGesture(tester.getCenter(mic));
          await tester.pump(time);
          await gesture.up();
          await tester.pumpAndSettle();
        }

        testWidgets('hold to record, name it and save it', (tester) async {
          final settings = await openPlusMenu(tester);
          await tapEntry(tester, 'Record…');
          expect(find.text('Recording 1'), findsOneWidget);
          expect(saveEnabled(tester), isFalse);

          await hold(tester, const Duration(seconds: 1));
          expect(_recorder.calls, ['start /imported/.recording-1.m4a', 'stop']);
          // It plays back on release.
          expect(_sounds.played, [const SoundChoice.file('.recording-1.m4a')]);
          expect(saveEnabled(tester), isTrue);

          await tester.enterText(
            find.byKey(const ValueKey('recording-name')),
            'Ouch',
          );
          await tester.tap(save);
          await tester.pumpAndSettle();

          const kept = SoundChoice.file('Ouch.m4a');
          expect(settings.importedSounds, ['Ouch.m4a']);
          expect(settings.sounds(SoundRole.plus), contains(kept));
          expect(_sounds.played.last, kept);
          expect(_soundFiles.discarded, isEmpty);
        });

        testWidgets('play hears it again before saving', (tester) async {
          await openPlusMenu(tester);
          await tapEntry(tester, 'Record…');
          final play = find.byKey(const ValueKey('play-recording'));
          expect(play, findsNothing);
          await hold(tester, const Duration(seconds: 1));
          _sounds.played.clear();
          await tester.tap(play);
          await tester.pump();
          expect(_sounds.played, [const SoundChoice.file('.recording-1.m4a')]);
          // Play sits beside the mic, level with it.
          expect(tester.getCenter(play).dy, tester.getCenter(mic).dy);
          expect(
            tester.getCenter(play).dx,
            greaterThan(tester.getCenter(mic).dx),
          );

          // A tap on the mic is too short to replace the recording.
          await hold(tester, const Duration(milliseconds: 100));
          expect(_recorder.calls.last, 'cancel');
          await tester.tap(play);
          await tester.pump();
          expect(
            _sounds.played.last,
            const SoundChoice.file('.recording-1.m4a'),
          );
        });

        testWidgets('recording stops by itself after 5 seconds', (
          tester,
        ) async {
          await openPlusMenu(tester);
          await tapEntry(tester, 'Record…');
          final gesture = await tester.startGesture(tester.getCenter(mic));
          await tester.pump(const Duration(seconds: 6));
          await tester.pump();
          expect(_recorder.calls.last, 'stop');
          expect(saveEnabled(tester), isTrue);
          await gesture.up();
          await tester.pumpAndSettle();
          expect(_recorder.calls.where((c) => c == 'stop'), hasLength(1));
        });

        testWidgets('cancel keeps nothing', (tester) async {
          final settings = await openPlusMenu(tester);
          final before = settings.sounds(SoundRole.plus);
          await tapEntry(tester, 'Record…');
          await hold(tester, const Duration(seconds: 1));
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(settings.importedSounds, isEmpty);
          expect(settings.sounds(SoundRole.plus), before);
          expect(_soundFiles.discarded, ['.recording-1.m4a']);
        });

        testWidgets('without the microphone, it says so', (tester) async {
          await openPlusMenu(tester);
          _recorder.permitted = false;
          await tapEntry(tester, 'Record…');
          expect(find.text('Allow microphone access to record.'), findsOne);
          expect(mic, findsNothing);
          await tester.tap(find.text('OK'));
          await tester.pumpAndSettle();
          expect(_recorder.calls, isEmpty);
        });
      });
    });
  });

  group('dice', () {
    final diceButton = find.byKey(const ValueKey('dice-button'));

    testWidgets('turned on in Tracking, they add a button beside the ⚙', (
      tester,
    ) async {
      await _pumpApp(tester);
      expect(diceButton, findsNothing);
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      await _tapTab(tester, 'Tracking');
      await tester.pumpAndSettle();
      // Which dice to offer only shows once dice are on.
      expect(find.byKey(const ValueKey('dice-shown')), findsNothing);
      await tester.tap(find.text('Dice'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dice-shown')), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(diceButton, findsOneWidget);
      // Side by side, centred together.
      final gear = tester.getRect(
        find.ancestor(
          of: find.byIcon(Icons.settings),
          matching: find.byType(IconButton),
        ),
      );
      final dice = tester.getRect(diceButton);
      final screen = tester.getRect(find.byType(Scaffold));
      expect((gear.left + dice.right) / 2, closeTo(screen.center.dx, 1));
    });

    testWidgets('the button pops out the chosen dice; tap one to roll it', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      settings.setDice(true);
      settings.setDieShown(Die.d8, true);
      await tester.pump();
      Finder die(Die d) => find.byKey(ValueKey(('die', d.name)));
      Finder dieResult(Die d) => find.byKey(ValueKey(('die-result', d.name)));
      String resultOf(Die d) => tester.widget<Text>(dieResult(d)).data!;

      await tester.tap(diceButton);
      await tester.pump();
      // Just the dice chosen in Tracking, each showing its name.
      for (final d in Die.values) {
        expect(
          die(d),
          settings.diceShown.contains(d) ? findsOneWidget : findsNothing,
        );
      }
      expect(dieResult(Die.d20), findsNothing);

      // Tapping a die rolls it in place.
      await tester.tap(die(Die.d20));
      await tester.pump(const Duration(milliseconds: 700));
      expect(int.parse(resultOf(Die.d20)), inInclusiveRange(1, 20));
      await tester.tap(die(Die.coin));
      await tester.pump(const Duration(milliseconds: 700));
      expect(['Heads', 'Tails'], contains(resultOf(Die.coin)));
      // Each die keeps its own result.
      expect(dieResult(Die.d20), findsOneWidget);

      // Tapping off the dice tucks them away.
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      expect(die(Die.d20), findsNothing);
      expect(_game.life, [40, 40, 40, 40]);
    });

    testWidgets('the last die chosen stays on, and isn\'t greyed out', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      settings.setDice(true);
      settings.setDieShown(Die.coin, false);
      settings.setDieShown(Die.d6, false);
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      await _tapTab(tester, 'Tracking');
      await tester.pumpAndSettle();
      final d20 = find.widgetWithText(FilterChip, 'd20');
      expect(tester.widget<FilterChip>(d20).onSelected, isNotNull);
      await tester.tap(d20);
      await tester.pump();
      expect(settings.diceShown, [Die.d20]);
      expect(tester.widget<FilterChip>(d20).selected, isTrue);
    });
  });

  group('turn timer', () {
    Finder inSeat(int seat, Key key) =>
        find.descendant(of: _seat(seat), matching: find.byKey(key));
    const borderKey = ValueKey('turn-border');
    Finder border(int seat) => inSeat(seat, borderKey);
    final anyBorder = find.byKey(borderKey);
    Finder endButton(int seat) => find.byKey(ValueKey(('end-turn', seat)));
    Finder startButton(int seat) => find.byKey(ValueKey(('start-turn', seat)));
    const clockKey = ValueKey('turn-clock');
    String clockIn(WidgetTester tester, int seat) => tester
        .widget<Text>(
          find.descendant(of: endButton(seat), matching: find.byKey(clockKey)),
        )
        .data!;
    // In each bar while anyone may go first; between the panels once it's
    // someone's turn.
    const startKey = ValueKey('start-turn');
    Future<void> pushToStart(WidgetTester tester, int seat) async {
      final inBar = inSeat(seat, startKey);
      await tester.tap(inBar.evaluate().isNotEmpty ? inBar : startButton(seat));
      await tester.pump();
    }

    testWidgets('off by default: no turns shown', (tester) async {
      await _pumpApp(tester);
      await tester.pump();
      expect(anyBorder, findsNothing);
      expect(_game.turnPlayer, isNull);
    });

    testWidgets('outlines whose turn it is, times it, and passes it on', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      settings.setTurnTimer(true);
      await tester.pump();
      await tester.pump();
      // With nobody picked to go first, everyone can push to start, and
      // it's nobody's turn yet.
      expect(_game.turnPlayer, isNull);
      expect(anyBorder, findsNothing);
      expect(find.byKey(clockKey), findsNothing);
      for (var seat = 0; seat < 4; seat++) {
        expect(
          find.descendant(
            of: inSeat(seat, startKey),
            matching: find.text('Push to start'),
          ),
          findsOneWidget,
        );
      }

      // Whoever pushes first goes first, from 0:00.
      await tester.pump(const Duration(seconds: 30));
      await pushToStart(tester, 0);
      expect(_game.turnPlayer, 0);
      expect(find.byKey(startKey), findsNothing);
      expect(border(0), findsOneWidget);
      expect(anyBorder, findsOneWidget);
      // The time is part of the end-turn button itself.
      expect(clockIn(tester, 0), '0:00');

      // The button straddles the seam between the top end and the next
      // player clockwise, the right side, and faces the top end.
      final button = tester.getRect(endButton(0));
      expect(button.overlaps(tester.getRect(_seat(_top))), isTrue);
      expect(button.overlaps(tester.getRect(_seat(_right))), isTrue);
      expect(
        tester
            .widget<RotatedBox>(
              find.ancestor(
                of: endButton(0),
                matching: find.byType(RotatedBox),
              ),
            )
            .quarterTurns,
        2,
      );
      // Its ripples flow down the screen toward the right side: "up" for
      // the top end, who sits upside down.
      expect(
        tester
            .widget<TurnPill>(
              find.descendant(
                of: endButton(0),
                matching: find.byType(TurnPill),
              ),
            )
            .flow,
        const Offset(0, -1),
      );

      await tester.pump(const Duration(seconds: 65));
      expect(clockIn(tester, 0), '1:05');

      // Only the active player has the end-turn button.
      expect(endButton(1), findsNothing);
      await tester.tap(endButton(0));
      await tester.pump();
      expect(_game.turnPlayer, 1);
      expect(border(1), findsOneWidget);
      expect(border(0), findsNothing);
      expect(clockIn(tester, 1), '0:00');

      // A second tap where the button was, as it fades, passes nothing on.
      await tester.tapAt(button.center);
      await tester.pump();
      expect(_game.turnPlayer, 1);

      // Once it's faded, the button sits on the next seam.
      await tester.pump(const Duration(seconds: 1));
      expect(endButton(0), findsNothing);
      expect(
        tester.getRect(endButton(1)).overlaps(tester.getRect(_seat(_bottom))),
        isTrue,
      );
    });

    testWidgets('the button stays off the − and +, the ⚙ and the screen edge', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      settings.setTurnTimer(true);
      for (final dice in [false, true]) {
        settings.setDice(dice);
        for (final MapEntry(key: count, value: layouts)
            in tableLayouts.entries) {
          for (var l = 0; l < layouts.length; l++) {
            _game.newGame(playerCount: count, layoutIndex: l, startingLife: 40);
            await tester.pump();
            await tester.pump();
            _game.beginTurn(0);
            for (var player = 0; player < count; player++) {
              await tester.pump();
              await tester.pump(const Duration(seconds: 1));
              final name = '$count players, layout $l, player $player, $dice';
              final pill = tester.getRect(
                find.descendant(
                  of: endButton(player),
                  matching: find.byType(TurnPill),
                ),
              );
              // Nor is it tucked against the edge of the screen. (Two players'
              // sits lengthways beside the ⚙ and dice, where the test font's
              // wide digits take it nearer the edge than real ones do.)
              if (count > 2) {
                final screen = tester.getRect(find.byType(Scaffold).first);
                expect(
                  screen.deflate(32).expandToInclude(pill),
                  screen.deflate(32),
                  reason: name,
                );
              }
              for (final icon in [Icons.remove, Icons.add, Icons.settings]) {
                final found = find.byIcon(icon);
                for (var i = 0; i < found.evaluate().length; i++) {
                  expect(
                    pill.overlaps(tester.getRect(found.at(i))),
                    isFalse,
                    reason: '$name: $icon',
                  );
                }
              }
              _game.endTurn();
            }
          }
        }
      }
    });

    testWidgets('once the game is over, each panel shows its own times', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      Finder times(int seat) =>
          inSeat(seat, const ValueKey('panel-turn-times'));
      List<String?> figures(int seat) => [
        for (final t in tester.widgetList<Text>(
          find.descendant(of: times(seat), matching: find.byType(Text)),
        ))
          t.data,
      ];
      settings.setTurnTimer(true);
      _game.newGame(playerCount: 3, layoutIndex: 0, startingLife: 40);
      await tester.pump();
      await tester.pump();
      _game.beginTurn(0);
      await tester.pump(const Duration(seconds: 30));
      _game.endTurn();
      await tester.pump(const Duration(seconds: 10));
      _game.changeLife(2, -40);
      await tester.pump();
      expect(times(0), findsNothing);
      expect(endButton(1), findsOneWidget);

      _game.changeLife(0, -40);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(figures(0), ['Turns', '1', 'Total', '0:30', 'Average', '0:30']);
      expect(figures(1), ['Turns', '1', 'Total', '0:10', 'Average', '0:10']);
      expect(figures(2), ['Turns', '0', 'Total', '0:00', 'Average', '–']);
      expect(endButton(1), findsNothing);
      expect(anyBorder, findsNothing);

      // Nobody left at all: still there, and life still changes.
      _game.changeLife(1, -40);
      await tester.pump();
      expect(times(1), findsOneWidget);
      await tester.tapAt(tester.getCenter(times(0)) + const Offset(20, 0));
      await tester.pump();
      expect(_game.life[0], isNot(0));
      await _settle(tester);

      // Two back in: play goes on.
      _game
        ..changeLife(0, 5)
        ..changeLife(1, 5);
      await tester.pump();
      expect(times(0), findsNothing);
      expect(endButton(1), findsOneWidget);
      expect(border(1), findsOneWidget);

      _game
        ..changeLife(0, -10)
        ..changeLife(1, -10);
      settings.setTurnTimer(false);
      await tester.pump();
      expect(times(0), findsNothing);
    });

    testWidgets('past someone knocked out, the button stays on the edge of '
        'whose turn it is', (tester) async {
      final settings = await _pumpApp(tester);
      // Two per side: 0 top right, 1 bottom right, 2 bottom left, 3 top left.
      _game.newGame(playerCount: 4, layoutIndex: 1, startingLife: 40);
      settings.setTurnTimer(true);
      await tester.pump();
      await tester.pump();
      _game.beginTurn(0);
      _game.changeLife(1, -40);
      await tester.pump();
      expect(_game.nextTurnPlayer, 2);
      // 0 and 2 only meet at the ⚙: the button slides off it along 0's edge
      // with 1, who's out, not down between 1 and 2, nor between 0 and 3.
      final button = tester.getRect(endButton(0));
      expect(button.overlaps(tester.getRect(_seat(0))), isTrue);
      expect(button.overlaps(tester.getRect(_seat(1))), isTrue);
      expect(button.overlaps(tester.getRect(_seat(2))), isFalse);
      expect(button.overlaps(tester.getRect(_seat(3))), isFalse);
      // Its ripples point down and to the left, at 2.
      var flow = tester
          .widget<TurnPill>(
            find.descendant(of: endButton(0), matching: find.byType(TurnPill)),
          )
          .flow!;
      // On screen: turned clockwise as 0's panel is, three quarter turns.
      for (var t = 0; t < 3; t++) {
        flow = Offset(-flow.dy, flow.dx);
      }
      expect(flow.dx, lessThan(0));
      expect(flow.dy, greaterThan(0));
    });

    testWidgets('turn times sit with the Turn timer chip, atop Tracking', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      Future<void> openStats() async {
        await tester.tap(find.byIcon(Icons.settings));
        await tester.pumpAndSettle();
        await _tapTab(tester, 'Tracking');
        await tester.pumpAndSettle();
      }

      // The Turn timer chip comes first in the tab; no times until it's on.
      await openStats();
      final timerChip = tester.getRect(
        find.widgetWithText(FilterChip, 'Turn timer'),
      );
      for (final other in ['Commander damage', 'Dice', 'Poison']) {
        expect(
          timerChip.top,
          lessThan(tester.getRect(find.widgetWithText(FilterChip, other)).top),
        );
      }
      const button = ValueKey('turn-times');
      expect(find.byKey(button), findsNothing);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // Once it's on, the Turn times button sits right under the chip, in
      // line with it and before anything else, unusable until a turn has
      // started.
      settings.setTurnTimer(true);
      await tester.pump();
      await tester.pump();
      await openStats();
      final chip = tester.getRect(
        find.widgetWithText(FilterChip, 'Turn timer'),
      );
      final buttonRect = tester.getRect(find.byKey(button));
      expect(buttonRect.left, chip.left);
      expect(buttonRect.top, greaterThan(chip.bottom));
      expect(
        buttonRect.bottom,
        lessThan(
          tester
              .getRect(find.widgetWithText(FilterChip, 'Commander damage'))
              .top,
        ),
      );
      expect(tester.widget<ActionChip>(find.byKey(button)).onPressed, isNull);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      await pushToStart(tester, 0);
      await tester.pump(const Duration(seconds: 30));
      await tester.tap(endButton(0));
      await tester.pump();

      await openStats();
      await tester.tap(find.byKey(button));
      await tester.pumpAndSettle();
      expect(find.text('Turn times'), findsWidgets);
      final stats = [
        for (final t in tester.widgetList<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('turn-stats')),
            matching: find.byType(Text),
          ),
        ))
          t.data,
      ].join(' ');
      // Row by row: header, then each player's turns, total and average.
      expect(stats, startsWith('Turns Total Average 1 0:30 0:30 1 0:00 0:00'));

      // The grid: player 0's finished turn and player 1's, in progress, in
      // round 1; nothing yet for the others.
      String? cell(int round, int player) {
        final f = find.byKey(ValueKey(('turn-cell', round, player)));
        if (f.evaluate().isEmpty) return null;
        return tester
            .widget<Text>(find.descendant(of: f, matching: find.byType(Text)))
            .data;
      }

      expect(cell(0, 0), '0:30');
      expect(cell(0, 1), '0:00');
      expect(cell(0, 2), isNull);

      // Back to the menu, still on Tracking.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(button), findsOneWidget);
      await tester.tap(find.text('Done'));
      // The turn button's ripples never settle once the turn runs again.
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a long game\'s turn times open on the latest round', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      settings.setTurnTimer(true);
      await tester.pump();
      await tester.pump();
      await pushToStart(tester, 0);
      for (var i = 0; i < 12 * 4; i++) {
        await tester.pump(Duration(seconds: 20 + i * 7 % 90));
        _game.endTurn();
      }
      await tester.pump();

      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      await _tapTab(tester, 'Tracking');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('turn-times')));
      await tester.pumpAndSettle();

      final screen = tester.getRect(find.byType(Scaffold).last);
      bool onScreen(int round) {
        final rect = tester.getRect(
          find.byKey(ValueKey(('turn-cell', round, 0))),
        );
        return rect.left >= screen.left && rect.right <= screen.right;
      }

      // 13 rounds: the 13th has just begun.
      expect(onScreen(12), isTrue);
      expect(onScreen(0), isFalse);
    });

    group('with a random starting player', () {
      Future<int> startWithRandomPlayer(WidgetTester tester) async {
        final settings = await _pumpApp(tester);
        settings.setTurnTimer(true);
        settings.setRandomStartingPlayer(true);
        await tester.pump();
        await tester.pump();
        await tester.tap(find.byIcon(Icons.settings));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Start'));
        await tester.pump();
        return _game.startingPlayer!;
      }

      testWidgets('the timer waits for the reveal, then starts with them', (
        tester,
      ) async {
        final chosen = await startWithRandomPlayer(tester);
        // Mid-spin: nothing gives the pick away.
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        expect(_game.turnPlayer, isNull);
        expect(anyBorder, findsNothing);
        expect(find.byKey(clockKey), findsNothing);

        // Landed: their turn, waiting for them to push to start.
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        expect(_game.turnPlayer, chosen);
        expect(border(chosen), findsOneWidget);
        expect(startButton(chosen), findsOneWidget);
        expect(find.byKey(startKey), findsNothing);
        expect(find.byKey(clockKey), findsNothing);
        await tester.pump(const Duration(seconds: 20));
        await pushToStart(tester, chosen);
        expect(clockIn(tester, chosen), '0:00');
        await _settle(tester);
      });

      testWidgets('skipping the spin starts with them too', (tester) async {
        final chosen = await startWithRandomPlayer(tester);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tapAt(const Offset(20, 20));
        await tester.pump();
        await tester.pump();
        expect(_game.turnPlayer, chosen);
        await _settle(tester);
      });
    });

    testWidgets('the time stands still while the menu is open', (tester) async {
      final settings = await _pumpApp(tester);
      settings.setTurnTimer(true);
      await tester.pump();
      await tester.pump();
      await pushToStart(tester, 0);
      await tester.pump(const Duration(seconds: 10));
      expect(clockIn(tester, 0), '0:10');

      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 2));
      await tester.tap(find.text('Cancel'));
      // Not pumpAndSettle: the turn button's ripples never settle once the
      // turn runs again.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      // Ten seconds before, the menu's time ignored, then the dialog's close
      // animation and a second's tick: well under the two minutes.
      final shown = clockIn(tester, 0);
      expect(shown.startsWith('0:1'), isTrue, reason: shown);
    });
  });

  group('random starting player', () {
    final highlight = find.byKey(const ValueKey('starting-player-highlight'));

    Future<void> startNewGame(
      WidgetTester tester, {
      required bool random,
    }) async {
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      if (random) {
        await tester.tap(find.text('Random starting player'));
        await tester.pump();
      }
      await tester.tap(find.text('Start'));
      await tester.pump();
    }

    testWidgets('off by default: Start picks nobody', (tester) async {
      await _pumpApp(tester);
      await startNewGame(tester, random: false);
      await tester.pumpAndSettle();
      expect(_game.startingPlayer, isNull);
      expect(highlight, findsNothing);
    });

    testWidgets('spins, lands on the chosen player, and clears on a touch', (
      tester,
    ) async {
      final settings = await _pumpApp(tester);
      await startNewGame(tester, random: true);
      expect(settings.randomStartingPlayer, isTrue);
      final chosen = _game.startingPlayer!;
      expect(chosen, inInclusiveRange(0, 3));
      expect(highlight, findsOneWidget);

      // After the spin, the highlight sits on the chosen player's panel.
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(tester.getRect(highlight), tester.getRect(_seat(chosen)));

      // The first touch clears it, and changes nothing else.
      final rect = tester.getRect(_seat(_bottom));
      await tester.tapAt(Offset(rect.left + rect.width / 4, rect.center.dy));
      await tester.pump();
      expect(_game.startingPlayer, isNull);
      expect(highlight, findsNothing);
      await _settle(tester);
    });

    testWidgets('picks across the whole table', (tester) async {
      await _pumpApp(tester);
      final picked = <int>{};
      for (var i = 0; i < 40 && picked.length < 4; i++) {
        await startNewGame(tester, random: i == 0);
        picked.add(_game.startingPlayer!);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }
      expect(picked, {0, 1, 2, 3});
    });
  });

  testWidgets('a new game applies the chosen players and life', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();

    await tester.tap(find.text('6'));
    await tester.tap(find.text('20'));
    await tester.tap(find.byKey(const ValueKey(('layout', 1))));
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();

    for (var i = 0; i < 6; i++) {
      expect(_textInSeat(i, '20'), findsOneWidget);
    }
  });

  group('Start asks first if it would lose a game in progress', () {
    Future<void> changeLifeThenStart(WidgetTester tester) async {
      final rect = tester.getRect(_seat(_bottom));
      await tester.tapAt(Offset(rect.left + rect.width / 4, rect.center.dy));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
    }

    testWidgets('cancelling keeps the game', (tester) async {
      await _pumpApp(tester);
      await changeLifeThenStart(tester);
      expect(find.text('Start a new game?'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(_game.life[_bottom], 39);
      // Back in the menu, nothing started.
      expect(find.text('Random starting player'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('confirming starts the new game', (tester) async {
      await _pumpApp(tester);
      await changeLifeThenStart(tester);
      await tester.tap(find.byKey(const ValueKey('confirm-start')));
      await tester.pumpAndSettle();
      expect(_game.life[_bottom], 40);
      expect(find.text('Start a new game?'), findsNothing);
      expect(find.text('Random starting player'), findsNothing);
    });

    testWidgets('no question when nothing has happened yet', (tester) async {
      await _pumpApp(tester);
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(find.text('Start a new game?'), findsNothing);
      expect(find.text('Random starting player'), findsNothing);
    });
  });

  testWidgets('cancel leaves the game as it was', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    await tester.tap(find.text('6'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Start'), findsNothing);
    expect(_seat(4), findsNothing);
    expect(_textInSeat(_bottom, '40'), findsOneWidget);
  });
}
