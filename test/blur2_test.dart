import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

void main() {
  test('blur on many photos', () async {
    await TestWidgetsFlutterBinding.ensureInitialized().runAsync(() async {
      for (final FileSystemEntity e in Directory('/tmp/bl/ph').listSync()) {
        if (!e.path.endsWith('.jpg')) continue;
        final String n = e.path.split('/').last.replaceAll('.jpg', '');
        final photo = File(e.path).readAsBytesSync();
        final mi = await p8Decode(File('/tmp/bl/ph/$n.hyb.png').readAsBytesSync(), 4096);
        final m0 = Float32List(mi.w * mi.h);
        for (int i = 0; i < m0.length; i++) m0[i] = mi.rgba[i * 4] / 255.0;
        final m = p8KeepIslands(m0, mi.w, mi.h);
        final im = await p8Decode(photo, 3000);
        final sh = p8Share(m);
        final out = p8BlurJob(<dynamic>[im.rgba, im.w, im.h, m, mi.w, mi.h, 0.5, 0.5]);
        final png = await p8ToPng(out, im.w, im.h);
        File('/tmp/bl/out2_$n.png').writeAsBytesSync(png!);
        // ignore: avoid_print
        print('RES $n ${im.w}x${im.h} share=${sh.toStringAsFixed(3)} ${(sh < 0.02 || sh > 0.85) ? "NO-SUBJECT" : "ok"}');
      }
    });
  });
}
