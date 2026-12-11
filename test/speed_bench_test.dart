import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

const String kPhoto = '/tmp/snap/big12mp.jpg';

void out(String name, int ms, [String extra = '']) =>
    print('BENCH $name ${ms}ms $extra');

Future<void> timed(String name, Future<void> Function() f) async {
  final Stopwatch sw = Stopwatch()..start();
  try {
    await f();
    out(name, sw.elapsedMilliseconds);
  } catch (e) {
    out(name, sw.elapsedMilliseconds, 'ERROR $e');
  }
}

void main() {
  test('decode and encode cost on a 12 MP photo', () async {
    final Uint8List bytes = File(kPhoto).readAsBytesSync();
    print('BENCH file bytes ${bytes.length}');

    // 1. dimensions without decoding the pixels
    await timed('descriptor-dims', () async {
      final ui.ImmutableBuffer buf = await ui.ImmutableBuffer.fromUint8List(bytes);
      final ui.ImageDescriptor d = await ui.ImageDescriptor.encoded(buf);
      print('BENCH descriptor-size ${d.width}x${d.height}');
      d.dispose();
      buf.dispose();
    });

    // 2. full decode, as every tool's dimension probe does today
    await timed('decode-full', () async {
      final ui.Codec c = await ui.instantiateImageCodec(bytes);
      final ui.Image im = (await c.getNextFrame()).image;
      print('BENCH full-size ${im.width}x${im.height}');
      im.dispose();
      c.dispose();
    });

    // 3. decode straight to each preview size
    for (final int side in <int>[720, 760, 900, 1100, 1200, 1800, 2400, 3000]) {
      await timed('decode-$side', () async {
        final ui.Codec c = await ui.instantiateImageCodec(bytes, targetWidth: side, targetHeight: (side * 3 / 4).round());
        final ui.Image im = (await c.getNextFrame()).image;
        im.dispose();
        c.dispose();
      });
    }

    // 4. raw pixels and PNG out of a 900 px preview and of the full photo
    for (final int side in <int>[900, 4000]) {
      final ui.Codec c = await ui.instantiateImageCodec(bytes, targetWidth: side, targetHeight: (side * 3 / 4).round());
      final ui.Image im = (await c.getNextFrame()).image;
      await timed('rawRgba-$side', () async {
        final ByteData? bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (bd == null) throw StateError('null');
      });
      await timed('pngEncode-$side', () async {
        final ByteData? bd = await im.toByteData(format: ui.ImageByteFormat.png);
        if (bd == null) throw StateError('null');
      });
      im.dispose();
      c.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('per-pixel work at preview size and at photo size', () async {
    final Uint8List bytes = File(kPhoto).readAsBytesSync();
    // tone pipeline (4 Tone services)
    for (final int side in <int>[760, 4000]) {
      final ui.Codec c = await ui.instantiateImageCodec(bytes, targetWidth: side, targetHeight: (side * 3 / 4).round());
      final ui.Image im = (await c.getNextFrame()).image;
      final ByteData bd = (await im.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final Uint8List px = Uint8List.fromList(bd.buffer.asUint8List());
      final int w = im.width, h = im.height;
      im.dispose();
      c.dispose();
      print('BENCH raster-$side ${w}x$h px ${px.length}');
    }
    // one drawn AI look at two working sizes
    for (final int side in <int>[1100, 1800, 2400]) {
      final ui.Codec c = await ui.instantiateImageCodec(bytes, targetWidth: side, targetHeight: (side * 3 / 4).round());
      final ui.Image im = (await c.getNextFrame()).image;
      final ByteData bd = (await im.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final AiRaster src = AiRaster(im.width, im.height);
      final Uint8List px = bd.buffer.asUint8List();
      for (int i = 0; i < src.p.length; i++) {
        src.p[i] = px[i] / 255.0;
      }
      im.dispose();
      c.dispose();
      final AiRaster Function(AiRaster) recipe = effectRecipeFor('Sunbay');
      await timed('lookRecipe-$side', () async {
        final AiRaster r = recipe(src);
        print('BENCH lookRecipe-$side ${r.w}x${r.h}');
      });
    }
    // segmentation decode (blur, cutout, heal, hair, selective)
    for (final int side in <int>[720, 3000]) {
      await timed('p8Decode-$side', () async {
        final P8Img im = await p8Decode(bytes, side);
        print('BENCH p8Decode-$side ${im.w}x${im.h}');
      });
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
