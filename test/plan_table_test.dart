import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

void main() {
  test('plan table', () {
    // 1200x900 is the emulator's landscape source; 4000x3000 is a 12 MP photo.
    for (final int t in [4600, 8000, 15000, 22000]) {
      final (int, int) a = EnhancePlan.planFor(1200, 900, preview: false, tileMs: t);
      final (int, int) b = EnhancePlan.planFor(4000, 3000, preview: false, tileMs: t);
      final bool fast = a.$1 < EnhancePlan.floorSide;
      print('PLAN tile $t ms -> 1200x900: side ${a.$1} tiles ${a.$2} '
          '| 12MP: side ${b.$1} tiles ${b.$2} | fast=$fast');
    }
  });
}
