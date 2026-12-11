import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

/// A plan must never change the shape of the photo. The old floor raised width
/// and height to 240 separately, so a 4:3 frame planned at one tile became
/// 240x240 and was stretched back to 4:3 on save: a distorted picture.
void main() {
  test('a one-tile plan keeps the aspect ratio', () {
    for (final (int, int) src in <(int, int)>[(4000, 3000), (3000, 4000), (6000, 1000)]) {
      final EnhancePlan p = EnhancePlan.of(src.$1, src.$2, EnhancePlan.capPixels, EnhancePlan.minInputSide);
      final double srcAspect = src.$1 / src.$2;
      final double inAspect = p.inW / p.inH;
      expect((inAspect - srcAspect).abs(), lessThan(0.06),
          reason: '${src.$1}x${src.$2} planned ${p.inW}x${p.inH} must keep its shape');
      expect(p.outW / p.outH, closeTo(srcAspect, 0.06));
    }
  });

  test('a normal plan still comes out at the source shape', () {
    final EnhancePlan p = EnhancePlan.of(4000, 3000, EnhancePlan.capPixels, EnhancePlan.maxInputSide);
    expect(p.inW / p.inH, closeTo(4 / 3, 0.02));
    expect(p.outW / p.outH, closeTo(4 / 3, 0.02));
  });
}
