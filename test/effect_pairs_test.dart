import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

Future<Uint8List> _decode(String path) async {
  final Uint8List bytes = File(path).readAsBytesSync();
  final ui.Codec c = await ui.instantiateImageCodec(bytes);
  final ui.Image im = (await c.getNextFrame()).image;
  final ByteData? bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
  return Uint8List.fromList(bd!.buffer.asUint8List());
}

Future<void> _savePng(Uint8List px, int w, int h, String path) async {
  final Completer<ui.Image> cc = Completer<ui.Image>();
  ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, cc.complete);
  final ui.Image im = await cc.future;
  final ByteData? png = await im.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  test('effect tiles on one photo', () async {
    const String photo = '/tmp/snap/app/photos/ppl_hair.jpg';
    const int w = 683;
    final Uint8List rgba = await _decode(photo);
    final int h = rgba.length ~/ (w * 4);
    Directory('/tmp/snap/measure/eff').createSync(recursive: true);
    final AiRaster src = aiFromRgba(rgba, w, h);
    await _savePng(rgba, w, h, '/tmp/snap/measure/eff/00_original.png');

    const List<String> names = <String>[
      'Childlike', 'Sunbay', 'Pixel Art', 'Dreamy', 'Fleura', 'Anime',
      'Cartoon', 'Pencil', 'Tower', 'Snowy', 'Bougain', 'Fairy',
    ];
    for (final String name in names) {
      final Stopwatch sw = Stopwatch()..start();
      final AiRaster look = effectRecipeFor(name)(src);
      final AiRaster m = aiMix(src, look, 0.8);
      sw.stop();
      final String safe = name.toLowerCase().replaceAll(' ', '_');
      await _savePng(aiToRgba(m), m.w, m.h, '/tmp/snap/measure/eff/$safe.png');
      print('EFFECT $name ${m.w}x${m.h} ${sw.elapsedMilliseconds} ms');
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
