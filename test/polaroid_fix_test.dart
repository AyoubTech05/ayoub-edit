import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/tools.dart';

Future<ui.Image> _twoTone(int w, int h) async {
  final Uint8List px = Uint8List(w * h * 4);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int o = (y * w + x) * 4;
      final bool left = x < w ~/ 2;
      px[o] = left ? 220 : 20;
      px[o + 1] = 20;
      px[o + 2] = left ? 20 : 220;
      px[o + 3] = 255;
    }
  }
  final ui.ImmutableBuffer buf = await ui.ImmutableBuffer.fromUint8List(px);
  final ui.ImageDescriptor d = ui.ImageDescriptor.raw(buf, width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
  final ui.Codec c = await d.instantiateCodec();
  return (await c.getNextFrame()).image;
}

Future<(ui.Image, ByteData)> _decode(Uint8List png) async {
  final ui.Codec c = await ui.instantiateImageCodec(png);
  final ui.Image im = (await c.getNextFrame()).image;
  final ByteData bd = (await im.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  return (im, bd);
}

List<int> _px(ui.Image im, ByteData bd, int x, int y) {
  final int o = (y * im.width + x) * 4;
  return <int>[bd.getUint8(o), bd.getUint8(o + 1), bd.getUint8(o + 2)];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the focus cannot go where the window cannot follow', () {
    // 4000 x 3000 at 1x: the square is 3000 wide, so its centre can only be 0.375..0.625 across
    Offset f = polaroidClampFocus(4000, 3000, const Offset(0.95, 0.9), 1);
    expect(f.dx, closeTo(0.625, 1e-9));
    expect(f.dy, closeTo(0.5, 1e-9), reason: 'the square is as tall as the photo, so it cannot move up or down');
    // at 2x the square is 1500 wide: 0.1875 .. 0.8125 across, 0.25 .. 0.75 down
    f = polaroidClampFocus(4000, 3000, const Offset(-3, 3), 2);
    expect(f.dx, closeTo(0.1875, 1e-9));
    expect(f.dy, closeTo(0.75, 1e-9));
    // a focus that is reachable is left alone
    expect(polaroidClampFocus(4000, 3000, const Offset(0.4, 0.5), 1), const Offset(0.4, 0.5));
  });

  testWidgets('a long caption stays on the paper, shrinks first and then ends in an ellipsis', (WidgetTester tester) async {
    for (final int style in <int>[0, 1, 2, 3]) {
      final TextPainter tp = polaroidCaptionPainter('a very long caption ' * 8, style);
      expect(tp.width, lessThanOrEqualTo(1000.0), reason: 'style $style caption is wider than the paper');
    }
    final TextPainter short = polaroidCaptionPainter('hi', 0);
    expect(short.text!.style!.fontSize, 84, reason: 'a short caption keeps its full size');
    final TextPainter ar = polaroidCaptionPainter('صيف 2026', 0);
    expect(ar.textDirection, TextDirection.rtl);
    expect(ar.text!.style!.fontStyle, FontStyle.normal);
  });

  test('the saved size follows the pixels the crop really holds', () {
    const double gw = 1324, gh = 1522;
    expect(polaroidExportScale(gw, gh, 3000), closeTo(3.0, 1e-9));
    expect(polaroidExportScale(gw, gh, 1500), closeTo(1.5, 1e-9), reason: 'a 2x zoom is not stretched back to 3000');
    expect(polaroidExportScale(gw, gh, 100), closeTo(0.6, 1e-9), reason: 'floor of 600 px');
    final double big = polaroidExportScale(gw, gh, 9000);
    expect(gw * big * gh * big, lessThanOrEqualTo(20000000.0), reason: 'stays inside the 20 MP render limit');
  });

  test('caption, crop and zoom changes count as unsaved', () {
    bool dirty({String caption = 'a', Offset focus = const Offset(0.5, 0.5), double zoom = 1}) => polaroidIsDirty(
          style: 0,
          tilt: -0.03,
          caption: caption,
          focus: focus,
          zoom: zoom,
          savedStyle: 0,
          savedTilt: -0.03,
          savedCaption: 'a',
          savedFocus: const Offset(0.5, 0.5),
          savedZoom: 1,
        );
    expect(dirty(), false);
    expect(dirty(caption: 'b'), true, reason: 'the old check ignored the caption');
    expect(dirty(focus: const Offset(0.4, 0.5)), true, reason: 'the old check ignored the crop');
    expect(dirty(zoom: 2), true);
  });

  test('the default caption has an Arabic form', () {
    appLang.value = Lang.ar;
    expect(RegExp(r'[A-Za-z]').hasMatch(partsText('summer 2026')), false);
    appLang.value = Lang.en;
    expect(partsText('summer 2026'), 'summer 2026');
    appLang.value = Lang.ar;
  });

  test('saved polaroid: photo pixels land in the frame, same pixels as the source, caption inside the paper', () async {
    final ui.Image im = await _twoTone(400, 300);
    // 1x: the 300 px square, left half red, right half blue
    final Uint8List? a = await polaroidRender(im, 0, 0, 'x' * 200, const Offset(0.5, 0.5), 1);
    expect(a, isNotNull);
    final (ui.Image, ByteData) da = await _decode(a!);
    final double k = 0.6; // 300 px shown -> clamped up to 600 -> 0.6 px per frame unit
    expect(da.$1.width, (1324 * k).round());
    expect(da.$1.height, (1522 * k).round());
    final List<int> left = _px(da.$1, da.$2, ((162 + 250) * k).round(), ((162 + 500) * k).round());
    final List<int> right = _px(da.$1, da.$2, ((162 + 750) * k).round(), ((162 + 500) * k).round());
    expect(left[0], greaterThan(150), reason: 'left of the photo is red: $left');
    expect(right[2], greaterThan(150), reason: 'right of the photo is blue: $right');
    // no caption ink outside the paper (paper spans 110..1214 across)
    int ink = 0;
    for (int y = ((162 + 1000 + 20) * k).round(); y < ((162 + 1000 + 250) * k).round(); y++) {
      for (int x = 0; x < (100 * k).round(); x++) {
        final List<int> p = _px(da.$1, da.$2, x, y);
        if (p[0] < 100 && p[1] < 100 && p[2] < 100) ink++;
      }
    }
    expect(ink, 0, reason: 'dark caption pixels left of the paper');

    // 2x zoom: the crop holds 150 px, saved at 600 wide-floor, not stretched to the 1x size
    final Uint8List? z = await polaroidRender(im, 0, 0, '', const Offset(0.5, 0.5), 2);
    final (ui.Image, ByteData) dz = await _decode(z!);
    expect(dz.$1.width, (1324 * 0.6).round(), reason: 'floor of 600: 150 px crop is shown at 0.6 per unit');
    final Uint8List? big = await polaroidRender(await _twoTone(4000, 3000), 0, 0, '', const Offset(0.5, 0.5), 2);
    final (ui.Image, ByteData) db = await _decode(big!);
    expect(db.$1.width, (1324 * 1.5).round(), reason: '1500 px crop is saved at 1.5 px per unit');
  });
}
