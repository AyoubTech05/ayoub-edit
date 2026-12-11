import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/fast_enhance.dart';

Future<void> dump(String path, String tag) async {
  final Uint8List bytes = File(path).readAsBytesSync();
  final ui.Codec c = await ui.instantiateImageCodec(bytes);
  final ui.FrameInfo f = await c.getNextFrame();
  final int w = f.image.width, h = f.image.height;
  final ByteData? bd = await f.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final Uint8List src = bd!.buffer.asUint8List();
  final Uint8List out = fastEnhanceRgba(Uint8List.fromList(src), w, h);
  Directory('/downloads/fastcheck').createSync(recursive: true);
  Future<void> save(Uint8List px, String name) async {
    final Completer<ui.Image> done = Completer<ui.Image>();
    ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, done.complete);
    final ui.Image img = await done.future;
    final ByteData? png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('/downloads/fastcheck/$name').writeAsBytesSync(png!.buffer.asUint8List());
  }

  await save(src, '${tag}_before.png');
  await save(out, '${tag}_after.png');
  print('VISUAL $tag ${w}x$h');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('write before and after pairs', () async {
    await dump('/tmp/snap/app/photos/ppl_two.jpg', 'dim');
    await dump('/tmp/snap/app/photos/scenery.jpg', 'bright');
    await dump('/tmp/snap/app/photos/person.jpg', 'face');
  });
}
