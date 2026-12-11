import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

/// The saved file is the source's own pixel size. These are the numbers the
/// plan produces for a 12 MP photo, checked so a report can cite them.
void main() {
  test('12 MP plan still covers the source before the final resample', () {
    final EnhancePlan full = EnhancePlan.of(4000, 3000);
    print('RES 12MP plan in ${full.inW}x${full.inH} out ${full.outW}x${full.outH} '
        'tiles ${full.tiles}');
    // the model output must be at least the source, or the resample would
    // enlarge a smaller picture instead of shrinking a bigger one
    expect(full.outW, greaterThanOrEqualTo(4000));
    expect(full.outH, greaterThanOrEqualTo(3000));

    final (int, int) p = EnhancePlan.planFor(4000, 3000, preview: false, tileMs: 4586);
    print('RES 12MP at 4586 ms/tile: side ${p.$1} tiles ${p.$2}');
    expect(p.$2, lessThanOrEqualTo(2));

    final EnhancePlan used = EnhancePlan.of(4000, 3000, EnhancePlan.capPixels, p.$1);
    print('RES 12MP working ${used.inW}x${used.inH} -> ${used.outW}x${used.outH} '
        'then resampled to 4000x3000');
    expect(used.outW, greaterThan(0));
    // a 1200x900 source is what the emulator run actually enhanced
    final EnhancePlan small = EnhancePlan.of(1200, 900, EnhancePlan.capPixels, 320);
    print('RES 1200x900 working ${small.inW}x${small.inH} -> ${small.outW}x${small.outH}');
    expect(small.outW, 1280);
    expect(small.outH, 960);
  });
}
