// Runs the enhancer's edge-band blend on a real photo pair produced by the
// desktop prototype, so the port is checked against the same picture.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/edge_blend.dart';

Uint8List _px(String path, List<int> dims) {
  final Uint8List raw = File(path).readAsBytesSync();
  final ByteData bd = ByteData.sublistView(raw);
  dims[0] = bd.getInt32(0, Endian.little);
  dims[1] = bd.getInt32(4, Endian.little);
  return Uint8List.fromList(raw.sublist(8));
}

void main() {
  test('edge blend on the landscape pair', () {
    final List<int> sd = <int>[0, 0], od = <int>[0, 0];
    final Uint8List src = _px('/tmp/bl/eb_src.bin', sd);
    final Uint8List out = _px('/tmp/bl/eb_out.bin', od);
    final Stopwatch sw = Stopwatch()..start();
    final Uint8List res = edgeBlend(out, src, sd[0], sd[1], od[0], od[1]);
    sw.stop();
    int changed = 0;
    for (int i = 0; i < res.length; i += 4) {
      if (res[i] != out[i] || res[i + 1] != out[i + 1] || res[i + 2] != out[i + 2]) {
        changed++;
      }
    }
    // ignore: avoid_print
    print('edgeBlend ${od[0]}x${od[1]}: ${sw.elapsedMilliseconds} ms, '
        '${(100 * changed / (od[0] * od[1])).toStringAsFixed(1)}% of pixels changed');
    expect(changed, greaterThan(0));
    File('/tmp/bl/eb_dart.rgba').writeAsBytesSync(res);
  });
}
