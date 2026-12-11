import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/screens.dart';
import 'package:photoedit/widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('drag pass cost and identical pixels', () async {
    final Uint8List bytes = File('/tmp/snap/big12mp.jpg').readAsBytesSync();
    final ui.Codec c = await ui.instantiateImageCodec(bytes);
    final ui.Image full = (await c.getNextFrame()).image;
    final ui.Image pv = await scaleToLongSide(full, kFilterPreviewSide);
    final ui.Image dp = await scaleToLongSide(pv, kFilterDragSide);
    final Uint8List dpx = await rawRgba(dp);
    final Uint8List pvpx = await rawRgba(pv);
    final Uint8List table = Uint8List(512 * 512 * 4);
    for (int i = 0; i < table.length; i += 4) {
      table[i] = 255 - (i ~/ 4 % 256);
      table[i + 1] = (i ~/ 4) % 256;
      table[i + 2] = (i ~/ 7) % 256;
      table[i + 3] = 255;
    }
    // grade once, off the UI thread
    final List<double> g = await compute<List<dynamic>, List<double>>(filterGradeJob, <dynamic>[pvpx, table]);
    final FilterGrade gm = FilterGrade(g[0], g[1], <double>[g[2], g[3], g[4]], g[5], g[6]);

    final Uint8List direct = applyFilterPixelsSync(dpx, table, 0.7, grade: gm);
    final Uint8List viaJob = await compute<List<dynamic>, Uint8List>(filterPixelsJob, <dynamic>[
      dpx, table, 0.7, gm.blackPoint, gm.gamma, gm.gains[0], gm.gains[1], gm.gains[2], gm.shadowFloor, gm.minChroma
    ]);
    expect(viaJob.length, direct.length);
    int diff = 0;
    for (int i = 0; i < direct.length; i++) {
      if (direct[i] != viaJob[i]) diff++;
    }
    expect(diff, 0, reason: 'the isolate must produce exactly the same pixels');

    // what the UI thread pays per drag step: the call and the copy, not the work
    int uiMs = 0;
    int workMs = 0;
    const int n = 5;
    for (int k = 0; k < n; k++) {
      final Stopwatch s1 = Stopwatch()..start();
      final Future<Uint8List> f = compute<List<dynamic>, Uint8List>(filterPixelsJob, <dynamic>[
        dpx, table, 0.7, gm.blackPoint, gm.gamma, gm.gains[0], gm.gains[1], gm.gains[2], gm.shadowFloor, gm.minChroma
      ]);
      uiMs += s1.elapsedMilliseconds;
      final Stopwatch s2 = Stopwatch()..start();
      await f;
      workMs += s2.elapsedMilliseconds;
    }
    final Stopwatch s3 = Stopwatch()..start();
    final ui.Image im = await imageFromPixels(viaJob, dp.width, dp.height);
    final int imgMs = s3.elapsedMilliseconds;
    im.dispose();
    // ignore: avoid_print
    print('DRAG ${dp.width}x${dp.height} handoff=${uiMs ~/ n}ms total=${workMs ~/ n}ms image=$imgMs ms  (full preview pass would be 900x675)');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
