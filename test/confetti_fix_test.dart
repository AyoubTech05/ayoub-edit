import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/tools.dart';

Future<ui.Image> _grey(int w, int h) async {
  final Uint8List px = Uint8List(w * h * 4)..fillRange(0, w * h * 4, 128);
  for (int i = 3; i < px.length; i += 4) {
    px[i] = 255;
  }
  final ui.ImmutableBuffer buf = await ui.ImmutableBuffer.fromUint8List(px);
  final ui.ImageDescriptor d = ui.ImageDescriptor.raw(buf, width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
  return (await (await d.instantiateCodec()).getNextFrame()).image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an untouched Confetti screen is not "unsaved"; any visible setting is', () {
    final List<Object?> base = <Object?>[0.5, 0.5, 7, false, const Offset(0.5, 0.35), true, 1.0, const Rect.fromLTWH(0.3, 0.1, 0.4, 0.3)];
    expect(confettiIsDirty(List<Object?>.of(base), List<Object?>.of(base)), false,
        reason: 'the old check was "a photo is open", so back and Pick photo always asked');
    for (int i = 0; i < base.length; i++) {
      final List<Object?> moved = List<Object?>.of(base);
      moved[i] = switch (base[i]) {
        double d => d + 0.2,
        int n => n + 1,
        bool b => !b,
        Offset o => o + const Offset(0.1, 0),
        Rect r => r.shift(const Offset(0.1, 0)),
        _ => null,
      };
      expect(confettiIsDirty(moved, base), true, reason: 'setting #$i');
    }
  });

  test('every Confetti string reads in Arabic with no Latin letters, and in English with no Arabic', () {
    final List<String> bad = <String>[];
    appLang.value = Lang.ar;
    for (final String s in kConfettiStrings) {
      if (RegExp(r'[A-Za-z]').hasMatch(partsText(s))) bad.add('AR: $s');
    }
    appLang.value = Lang.en;
    for (final String s in kConfettiStrings) {
      if (RegExp(r'[\u0600-\u06FF]').hasMatch(partsText(s))) bad.add('EN: $s');
    }
    appLang.value = Lang.ar;
    expect(bad, isEmpty);
  });

  test('saved confetti: same size as the photo, face spot stays clear, pieces fall elsewhere', () async {
    final ui.Image im = await _grey(300, 400);
    const Rect face = Rect.fromLTWH(0.35, 0.1, 0.3, 0.2);
    Future<(ui.Image, ByteData)> run(bool keep) async {
      final Uint8List? png = await confettiRender(im,
          amount: 1, size: 0.5, seed: 7, burst: false, center: const Offset(0.5, 0.5), keepFace: keep, clear: face);
      expect(png, isNotNull);
      final ui.Image out = (await (await ui.instantiateImageCodec(png!)).getNextFrame()).image;
      return (out, (await out.toByteData(format: ui.ImageByteFormat.rawRgba))!);
    }

    bool grey(ByteData bd, int w, int x, int y) {
      final int o = (y * w + x) * 4;
      return bd.getUint8(o) == 128 && bd.getUint8(o + 1) == 128 && bd.getUint8(o + 2) == 128;
    }

    int changedIn(ByteData bd, int w, Rect r) {
      int n = 0;
      for (int y = (r.top * 400).round(); y < (r.bottom * 400).round(); y++) {
        for (int x = (r.left * 300).round(); x < (r.right * 300).round(); x++) {
          if (!grey(bd, w, x, y)) n++;
        }
      }
      return n;
    }

    final (ui.Image, ByteData) kept = await run(true);
    expect(kept.$1.width, 300);
    expect(kept.$1.height, 400);
    // the inner 70 % of the clear oval's bounding box (inside the oval) holds no piece
    final Rect inner = Rect.fromCenter(center: face.center, width: face.width * 0.5, height: face.height * 0.5);
    expect(changedIn(kept.$2, 300, inner), 0, reason: 'a piece landed on the face');
    expect(changedIn(kept.$2, 300, const Rect.fromLTWH(0, 0.5, 1, 0.5)), greaterThan(500), reason: 'no confetti drawn');
    final (ui.Image, ByteData) open = await run(false);
    expect(changedIn(open.$2, 300, inner), greaterThan(0), reason: 'with the toggle off the face is not protected');
  });
}
