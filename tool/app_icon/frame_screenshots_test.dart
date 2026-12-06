// Puts each raw emulator screenshot in store/raw/ into a phone frame for the
// Play Store listing, writing store/screenshot_<name>.png:
//
//   flutter test tool/app_icon/frame_screenshots_test.dart
//
// Run from the repo root. (A test only so it can use Flutter's canvas, like
// generate_icons_test.dart.)
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Phone body around the screen.
const _bezel = 40.0;
const _bodyRadius = 130.0;
const _screenRadius = 95.0;

/// Play rejects screenshots whose long side is over twice the short side, so
/// pad the frame out to exactly 2:1.
const _aspect = 2.0;
const _margin = 60.0;

const _background = Color(0xFF12141B);
const _body = Color(0xFF1C1D22);
const _edge = Color(0xFF3A3B42);

Future<void> _frame(File source, String out) async {
  final codec = await instantiateImageCodec(source.readAsBytesSync());
  final shot = (await codec.getNextFrame()).image;
  final screen = Size(shot.width.toDouble(), shot.height.toDouble());

  final phone = Size(screen.width + _bezel * 2, screen.height + _bezel * 2);
  final height = phone.height + _margin * 2;
  final width = height / _aspect;
  final canvasSize = Size(width, height);

  final recorder = PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawRect(Offset.zero & canvasSize, Paint()..color = _background);

  final phoneRect = Rect.fromCenter(
    center: canvasSize.center(Offset.zero),
    width: phone.width,
    height: phone.height,
  );
  final bodyShape = RRect.fromRectAndRadius(
    phoneRect,
    const Radius.circular(_bodyRadius),
  );

  // Side buttons: power and volume on the right edge.
  final buttons = Paint()..color = _edge;
  for (final (top, length) in [(.22, .07), (.33, .12)]) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          phoneRect.right - 4,
          phoneRect.top + phone.height * top,
          12,
          phone.height * length,
        ),
        const Radius.circular(6),
      ),
      buttons,
    );
  }

  canvas
    ..drawRRect(bodyShape, Paint()..color = _body)
    ..drawRRect(
      bodyShape.deflate(2),
      Paint()
        ..color = _edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );

  final screenRect = phoneRect.deflate(_bezel);
  canvas
    ..save()
    ..clipRRect(
      RRect.fromRectAndRadius(screenRect, const Radius.circular(_screenRadius)),
    )
    ..drawImage(
      shot,
      screenRect.topLeft,
      Paint()..filterQuality = FilterQuality.high,
    )
    ..restore()
    // Punch-hole camera.
    ..drawCircle(
      Offset(screenRect.center.dx, screenRect.top + 34),
      17,
      Paint()..color = const Color(0xFF000000),
    );

  final image = await recorder.endRecording().toImage(
    width.round(),
    height.round(),
  );
  final png = (await image.toByteData(
    format: ImageByteFormat.png,
  ))!.buffer.asUint8List();
  // Play wants screenshots without an alpha channel.
  File(out).writeAsBytesSync(
    img.encodePng(img.decodePng(png)!.convert(numChannels: 3)),
  );
}

void main() {
  testWidgets('frame store screenshots', (tester) async {
    await tester.runAsync(() async {
      final raw = Directory(
        'store/raw',
      ).listSync().whereType<File>().where((f) => f.path.endsWith('.png'));
      for (final file in raw) {
        final name = file.uri.pathSegments.last;
        await _frame(file, 'store/screenshot_$name');
      }
    });
  });
}
