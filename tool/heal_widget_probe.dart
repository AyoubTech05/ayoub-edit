// Pumps the real Spot heal screen with a 12 MP photo and taps once at the same
// point the device agent tapped, then reads the result the screen produced.
// This is the only harness that covers the screen's own state (preview box,
// aspect, stroke recording), so a displacement that the exported function does
// not show has to appear here.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/quick_tools.dart';
import 'package:photoedit/tools.dart' show setDefaultPhoto;

class Img {
  Img(this.px, this.w, this.h);
  final Uint8List px;
  final int w;
  final int h;
}

Future<Img> decode(Uint8List bytes) async {
  final ui.Codec c = await ui.instantiateImageCodec(bytes);
  final ui.FrameInfo f = await c.getNextFrame();
  final ByteData? bd = await f.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final Img im = Img(Uint8List.fromList(bd!.buffer.asUint8List()), f.image.width, f.image.height);
  f.image.dispose();
  return im;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('12 MP single tap through the real screen', (WidgetTester tester) async {
    tester.view.physicalSize = const ui.Size(540, 1170);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final Uint8List bytes = File('/tmp/snap/app/photos/ground.jpg').readAsBytesSync();
    setDefaultPhoto(bytes);
    final Img src = await decode(bytes);

    print('probe: before pumpWidget');
    await tester.pumpWidget(const MaterialApp(home: HealToolScreen(title: 'Spot heal')));
    print('probe: after pumpWidget');
    for (int i = 0; i < 10; i++) {
      await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 60));
    }

    // one tap where the device agent tapped
    final TestGesture g = await tester.startGesture(const ui.Offset(270, 390));
    await tester.pump(const Duration(milliseconds: 30));
    await g.up();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();

    print('probe: after gesture');
    await tester.tap(find.text('Remove spot'));
    await tester.pump();
    for (int i = 0; i < 80; i++) {
      await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 100));
      final Finder b = find.text('Remove spot');
      if (i % 10 == 0) print('probe: loop $i');
      if (b.evaluate().isNotEmpty && i > 3) break;
    }

    // the result the screen is showing
    Uint8List? result;
    for (final Image w in tester.widgetList<Image>(find.byType(Image))) {
      final ImageProvider p = w.image;
      if (p is MemoryImage && p.bytes.length > 4096 && p.bytes.length != bytes.length) {
        result = p.bytes;
      }
    }
    expect(result, isNotNull, reason: 'no result image on screen');
    print('probe: got result ${result?.length} bytes');
    final Img o = await decode(result!);
    print('screen result ${o.w}x${o.h} source ${src.w}x${src.h}');

    int changed = 0, outside = 0;
    int cx0 = 1 << 30, cy0 = 1 << 30, cx1 = -1, cy1 = -1;
    final List<int> fx = <int>[], fy = <int>[];
    final double sc = o.w / src.w;
    for (int y = 0; y < src.h; y++) {
      for (int x = 0; x < src.w; x++) {
        final int i = (y * src.w + x) * 4;
        final int j = (((y * sc).round() * o.w) + (x * sc).round()) * 4;
        if (j + 2 >= o.px.length) continue;
        final int d = (o.px[j] - src.px[i]).abs() +
            (o.px[j + 1] - src.px[i + 1]).abs() +
            (o.px[j + 2] - src.px[i + 2]).abs();
        if (d <= 10) continue;
        changed++;
        cx0 = math.min(cx0, x);
        cx1 = math.max(cx1, x);
        cy0 = math.min(cy0, y);
        cy1 = math.max(cy1, y);
        fx.add(x);
        fy.add(y);
      }
    }
    // where the tap is, in source pixels: preview rect 21,203 498x373
    final Rect pr = photoRectIn(const ui.Size(498, 373), src.w / src.h);
    final double fx0 = ((270 - 21 - pr.left) / pr.width) * src.w;
    final double fy0 = ((390 - 203 - pr.top) / pr.height) * src.h;
    print('tap at source ${fx0.toStringAsFixed(0)},${fy0.toStringAsFixed(0)} '
        'changed=$changed bbox=($cx0-$cx1,$cy0-$cy1) '
        'frac=${(100 * changed / (src.w * src.h)).toStringAsFixed(2)}%');
    File('/tmp/bl/hw_result.png').writeAsBytesSync(result);
  });
}
