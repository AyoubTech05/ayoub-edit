import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kDebugMode, compute;
import 'package:flutter/material.dart';

import 'i18n.dart';
import 'seg_stub.dart' if (dart.library.io) 'seg_native.dart';
import 'hair_stub.dart' if (dart.library.io) 'hair_native.dart';


import 'exemplar.dart';
import 'recolour.dart';
import 'export.dart';
import 'tools.dart';
import 'variants.dart';
import 'widgets.dart';
import 'zoom_canvas.dart';

part 'parts/tone.dart';
part 'parts/spot_heal.dart';
part 'parts/reshape.dart';
part 'parts/paint_tools.dart';
part 'parts/split_view.dart';

String kLastFillError = '';

List<double> mulM(List<double> a, List<double> b) {
  final List<double> out = List<double>.filled(20, 0);
  for (int r = 0; r < 4; r++) {
    for (int c = 0; c < 5; c++) {
      double v = 0;
      for (int k = 0; k < 4; k++) {
        v += a[r * 5 + k] * b[k * 5 + c];
      }
      if (c == 4) v += a[r * 5 + 4];
      out[r * 5 + c] = v;
    }
  }
  return out;
}
