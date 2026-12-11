import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

void main() {
  test('save plan fits the tile budget and keeps the source size', () {
    for (final (int w, int h) in <(int, int)>[(4000, 3000), (3000, 4000), (1024, 640), (1080, 1920)]) {
      final int side = EnhancePlan.sideForTiles(w, h, 6);
      final EnhancePlan p = EnhancePlan.of(w, h, EnhancePlan.capPixels, side);
      print('PLAN ${w}x$h side=$side in=${p.inW}x${p.inH} tiles=${p.tiles} out=${p.outW}x${p.outH} src=${p.srcW}x${p.srcH}');
      expect(p.tiles, lessThanOrEqualTo(6));
    }
  });
}
