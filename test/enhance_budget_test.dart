import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

/// The budget arithmetic on its own: given a measured tile cost, which side and
/// how many real tiles each pass plans. This is the same code the screen runs,
/// so the printed line is the line the app prints (minus the device timing).
void main() {
  test('budget lines for a 12 MP photo at several tile costs', () {
    const int w = 4000, h = 3000;
    final int full = EnhancePlan.of(w, h, EnhancePlan.capPixels, EnhancePlan.maxInputSide).tiles;
    print('full plan for ${w}x$h: ${EnhancePlan.maxInputSide} px side, $full tiles');
    for (final int tileMs in <int>[3400, 2600, 1000, 400, 150, 60]) {
      for (final bool preview in <bool>[true, false]) {
        final (int, int) p = EnhancePlan.planFor(w, h, preview: preview, tileMs: tileMs);
        final int cap = preview ? EnhancePlan.previewBudgetMs : EnhancePlan.saveBudgetMs;
        final String tag = preview ? 'preview' : 'save';
        print('budget: $tag first tile $tileMs ms, tiles ${p.$2}, side ${p.$1}');
        expect(p.$1, lessThanOrEqualTo(preview ? EnhancePlan.previewInputSide : EnhancePlan.maxInputSide),
            reason: '$tag side must stay inside its ceiling');
        // One tile cannot be split: when a single tile already costs more than
        // the whole budget, the plan is one tile and the line says so.
        // The floor is the smallest plan that keeps the photo's shape, and for
        // a 4:3 frame that is two tiles, so the floor can cost more than the
        // budget on a slow device. Above the floor the budget must still hold.
        final EnhancePlan floorPlan = EnhancePlan.of(4000, 3000, EnhancePlan.capPixels, EnhancePlan.minInputSide);
        if (p.$2 > floorPlan.tiles) {
          expect(p.$2 * tileMs, lessThanOrEqualTo(cap),
              reason: '$tag $tileMs ms/tile must fit $cap ms');
        } else {
          // The floor keeps the photo's shape, so a 4:3 frame at the smallest
          // useful side is 320x240, which is two tiles, not one square tile.
          // A square 240x240 plan was the old behaviour and it stretched the
          // saved photo back to 4:3.
          expect(p.$2, floorPlan.tiles,
              reason: '$tag cannot fit $tileMs ms in $cap ms, so it must plan the shaped floor');
          expect(p.$2, greaterThanOrEqualTo(EnhancePlan.minTiles));
        }
        expect(p.$2, greaterThanOrEqualTo(EnhancePlan.minTiles),
            reason: '$tag must always plan at least one tile');
        if (!preview) {
          expect(p.$2, lessThanOrEqualTo(full), reason: 'save never plans more than the full pass');
        }
      }
    }
    // the emulator case: the smallest plan that keeps the photo's shape is the
    // honest answer and the plan says so. For a 4:3 frame that floor is two
    // tiles at 320x240, not one square 240x240 tile.
    final (int, int) slowPreview = EnhancePlan.planFor(w, h, preview: true, tileMs: 3400);
    expect(slowPreview.$1, EnhancePlan.minInputSide);
    expect(slowPreview.$2, EnhancePlan.of(w, h, EnhancePlan.capPixels, EnhancePlan.minInputSide).tiles);
    // a fast phone gets the full-quality save, not more
    final (int, int) fastSave = EnhancePlan.planFor(w, h, preview: false, tileMs: 60);
    expect(fastSave.$2, full);
    expect(fastSave.$1, EnhancePlan.maxInputSide);
  });

  test('no probe falls back to the old size and never claims a timing', () {
    for (final bool preview in <bool>[true, false]) {
      final (int, int) p = EnhancePlan.planFor(4000, 3000, preview: preview, tileMs: 0);
      print('budget: ${preview ? "preview" : "save"} first tile 0 ms, tiles ${p.$2}, side ${p.$1}');
      expect(p.$1, greaterThan(0));
      expect(p.$2, greaterThanOrEqualTo(EnhancePlan.minTiles));
    }
  });
}
