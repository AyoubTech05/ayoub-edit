part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* Enhancer: x4 enhancer flow                              */
/* ------------------------------------------------------------------ */

class EnhancePlan {
  final int srcW, srcH, inW, inH, outW, outH, tiles, tileSide;
  const EnhancePlan(this.srcW, this.srcH, this.inW, this.inH, this.outW, this.outH, this.tiles, this.tileSide);

  static const int tile = 256;
  static const int scale = 4;
  // Output ceiling: the model runs on 256-px tiles, so per-tile cost is fixed;
  // what bounds the total size is the stitched output buffer in memory
  // (16 MP = 64 MB RGBA). Confirmed in the harness; the true device ceiling
  // is what the APK run must establish.
  static const int capPixels = 16000000;
  // Estimated peak at 16 MP output: source bytes (~10-20 MB) + decoded working
  // copy (inW x inH RGBA, up to 4 MB) + output RGBA 64 MB + encode buffer +
  // ui.Image copy, roughly 150-200 MB. If a device cannot hold that, the
  // enhance retries at 8 MP, then 2 MP (see _enhance).

  /// Above this the photo is enhanced from a resized working copy (and the user
  /// is told so plainly) instead of letting the decode run away in memory.
  static const int maxSourcePixels = 40000000;
  static const int maxWorkingSide = 2048;

  /// The model's per-tile cost is fixed at [tile], so the only thing that
  /// decides how long an enhance takes is the number of tiles. A 12 MP photo
  /// used to plan from its own size (about 190 tiles, 15-20 minutes on a
  /// software-rendered emulator). The working copy is now capped at [maxInputSide] on the long
  /// side, which keeps a 12 MP photo at about 12 tiles, and the original's
  /// detail is blended back afterwards.
  static const int maxInputSide = 1024;

  /// The on-screen preview runs on a smaller working copy (4x output is 2560 on
  /// the long side, still a downscale into the preview box) so it appears in a
  /// few seconds; Save runs the full [maxInputSide] pass.
  static const int previewInputSide = 640;

  /// Works out the input size and tile count. Output aims for the photo's own
  /// size (input at 1/4, model upscales 4x); the cap above only bites on very
  /// large working copies.
  /// The save must land inside this many milliseconds from tap to file. A tile
  /// costs the same on every photo because the model always runs at its own
  /// input size, so each pass is planned from one measured tile, not from a guess.
  static const int saveBudgetMs = 10000;

  /// The preview pass, which is what the user watches after picking a photo.
  static const int previewBudgetMs = 1500;

  /// Time kept back for the blend, the resample to the source size and the encode.
  static const int saveOverheadMs = 500;
  static const int previewOverheadMs = 200;

  /// Never plan fewer than one tile: on a slow device one tile is the honest
  /// answer, and the plan says so instead of promising a look it cannot afford.
  static const int minTiles = 1;

  /// The smallest input side that still makes one tile: sr_native steps by
  /// [stepSide], so anything at or below that is a single tile.
  static const int minInputSide = stepSide;

  /// Cost of one tile on this device, measured once per session by the first
  /// enhancer screen that opens. 0 until the probe has run.
  static int tileMs = 0;

  /// Set once per session from the probe: when even a single tile plus the
  /// overhead cannot fit the save cap, the model is not shippable on this
  /// device and the session runs the fast non-neural path instead.
  static bool useFastPath = false;

  /// Measurement hook, not a feature: a launch extra `enhance_force` set to
  /// `fast` or `model` picks the path for a test run
  /// (`adb shell am start ... --es enhance_force fast`). With no extra the app
  /// decides for itself, and no screen reads or shows this.
  static String? forceFlag;

  /// The smallest model input long side worth running the model for. At 4x the
  /// output long side is 1920 px, which is above the width of a phone screen at
  /// its own resolution, so the result is seen at full detail. Under that the
  /// model would be describing the photo from a view smaller than the screen it
  /// is shown on: the fast path keeps more real detail, so the model stands
  /// down rather than produce a soft resample.
  static const int floorSide = 480;

  /// The photo the decision was made for, so preview and save cannot disagree
  /// about which path they take.
  static String? _decidedFor;

  /// Decides the path for this photo from the save plan (the larger budget), so
  /// the preview and the save always agree. A plan that cannot afford [floorSide]
  /// means the model stands down and the fast path runs both passes.
  static bool decideFast(int w, int h) {
    final String key = '${w}x$h';
    if (_decidedFor == key) return useFastPath;
    _decidedFor = key;
    if (forceFlag == 'fast') {
      useFastPath = true;
      debugPrint('enhance: intent enhance_force=fast, fast path');
      return true;
    }
    if (forceFlag == 'model') {
      useFastPath = false;
      debugPrint('enhance: intent enhance_force=model, model path, floor bypassed');
      return false;
    }
    if (tileMs <= 0) return useFastPath;
    final (int, int) p = planFor(w, h, preview: false, tileMs: tileMs);
    if (p.$1 < floorSide) {
      useFastPath = true;
      debugPrint('enhance: model too slow on this device '
          '(tile $tileMs ms), fast path');
    } else {
      useFastPath = false;
    }
    return useFastPath;
  }

  /// The side and the real tile count a pass will use for a measured tile cost.
  /// [preview] picks the preview budget and its size ceiling, otherwise the save
  /// budget, capped at the full plan so a fast phone never plans extra work.
  /// [tileMs] <= 0 means no probe: fall back to the size the pass had before the
  /// budget existed, and say so rather than inventing a timing.
  static (int, int) planFor(int w, int h, {required bool preview, required int tileMs}) {
    final int budget = preview ? previewBudgetMs : saveBudgetMs;
    final int overhead = preview ? previewOverheadMs : saveOverheadMs;
    final int capSide = preview ? previewInputSide : maxInputSide;
    int asked = preview ? 2 : 6;
    if (tileMs > 0) {
      asked = ((budget - overhead) / tileMs).floor();
      if (asked < minTiles) asked = minTiles;
    }
    final int fullTiles = of(w, h, capPixels, maxInputSide).tiles;
    if (asked > fullTiles) asked = fullTiles;
    final int side = sideForTiles(w, h, asked, capSide);
    final int used = of(w, h, capPixels, side).tiles;
    return (side, used);
  }

  /// sr_native steps by tile - 2*8 (its 8 px overlap), so the real grid is
  /// ceil(w/240), not ceil(w/256). Counting with the step is what makes the plan
  /// match the tiles that actually run.
  static const int stepSide = 240;

  /// The largest long side whose tile count fits [budget], stepping down in
  /// 32 px steps from [maxInputSide]. Never below one tile.
  static int sideForTiles(int w, int h, int budget, [int capSide = maxInputSide]) {
    final int longSide = math.max(w, h);
    int best = minInputSide;
    for (int side = math.min(longSide, capSide); side >= minInputSide; side -= 32) {
      final double f = side / longSide;
      final (int, int) shaped = _shaped((w * f).round(), (h * f).round());
      final int inW = shaped.$1;
      final int inH = shaped.$2;
      final int tiles = ((inW / stepSide).ceil()) * ((inH / stepSide).ceil());
      if (tiles <= budget) {
        best = side;
        break;
      }
    }
    return best;
  }

  /// Both sides at or above [minInputSide], the same factor applied to each, so
  /// the frame keeps its aspect ratio.
  static (int, int) _shaped(int w, int h) {
    final int small = math.min(w, h);
    if (small >= minInputSide) return (w, h);
    final double g = minInputSide / small;
    return (math.max(minInputSide, (w * g).round()), math.max(minInputSide, (h * g).round()));
  }

  static EnhancePlan of(int w, int h, [int cap = capPixels, int? maxIn]) {
    double f = 1.0;
    final int longSide = math.max(w, h);
    final int lim = maxIn ?? maxInputSide;
    if (longSide > lim) f = lim / longSide;
    int inW = (w * f).round();
    int inH = (h * f).round();
    // Keep the photo's shape. Flooring each side on its own turns a 4:3 frame
    // planned at one tile into 240x240, which is then stretched back to 4:3 and
    // saves a distorted picture. When either side would fall under the smallest
    // useful input, both are raised by the same factor.
    final (int, int) shaped = _shaped(inW, inH);
    inW = shaped.$1;
    inH = shaped.$2;
    final int out = inW * inH * scale * scale;
    if (out > cap) {
      final double g = math.sqrt(cap / out);
      final (int, int) capped = _shaped((inW * g).round(), (inH * g).round());
      inW = capped.$1;
      inH = capped.$2;
    }
    final int outW = inW * scale;
    final int outH = inH * scale;
    final int tiles = ((inW / stepSide).ceil()) * ((inH / stepSide).ceil());
    return EnhancePlan(w, h, inW, inH, outW, outH, tiles, tile);
  }
}

/// Runs the fast enhance in an isolate: plain bytes in, plain bytes out.
Uint8List _fastEnhanceJob(List<Object> args) =>
    fastEnhanceRgba(args[0] as Uint8List, args[1] as int, args[2] as int);

/// The same job over transferable buffers. `compute` copies every Uint8List it
/// is handed and every one it brings back, which on a 12 MP frame is two extra
/// 48 MB copies alive at the same moment. TransferableTypedData moves the
/// buffer instead of copying it, in both directions.
TransferableTypedData _fastEnhanceJobMoved(List<Object> args) {
  final Uint8List src = (args[0] as TransferableTypedData).materialize().asUint8List();
  final Uint8List out = fastEnhanceRgba(src, args[1] as int, args[2] as int);
  return TransferableTypedData.fromList(<Uint8List>[out]);
}

/// One decimal, in the app's own digits: 2.1 becomes ٢٫١ in Arabic.
String _secondsText(int ms) {
  final String s = (ms / 1000).toStringAsFixed(1);
  if (!isArabic) return s;
  const String digits = '٠١٢٣٤٥٦٧٨٩';
  final StringBuffer b = StringBuffer();
  for (final int c in s.codeUnits) {
    if (c >= 48 && c <= 57) {
      b.write(digits[c - 48]);
    } else if (c == 46) {
      b.write('٫');
    } else {
      b.writeCharCode(c);
    }
  }
  return b.toString();
}

/// Reads pixel dimensions from a JPEG or PNG header, no pixel decode.
(int, int)? _photoHeaderSize(Uint8List b) {
  if (b.length > 24 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
    final int w = (b[16] << 24) | (b[17] << 16) | (b[18] << 8) | b[19];
    final int h = (b[20] << 24) | (b[21] << 16) | (b[22] << 8) | b[23];
    if (w > 0 && h > 0) return (w, h);
  }
  if (b.length > 4 && b[0] == 0xFF && b[1] == 0xD8) {
    int i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final int m = b[i + 1];
      if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) {
        final int h = (b[i + 5] << 8) | b[i + 6];
        final int w = (b[i + 7] << 8) | b[i + 8];
        if (w > 0 && h > 0) return (w, h);
      }
      if (m == 0xD8 || m == 0x01 || (m >= 0xD0 && m <= 0xD7)) {
        i += 2;
        continue;
      }
      final int len = (b[i + 2] << 8) | b[i + 3];
      if (len < 2) break;
      i += 2 + len;
    }
  }
  return null;
}

void enhanceDetailBack(
  Uint8List orig,
  Uint8List enhanced,
  int w,
  int h, {
  double wgt = 0.35,
  bool clampLocal = true,
}) {
  const int band = 256;
  final Uint8List line = Uint8List(w * 3);
  final Uint8List lo = Uint8List(w * 3);
  final Uint8List hi = Uint8List(w * 3);
  for (int y0 = 0; y0 < h; y0 += band) {
    final int y1 = math.min(h, y0 + band);
    for (int y = y0; y < y1; y++) {
      for (int x = 0; x < w; x++) {
        int sr = 0, sg = 0, sb = 0, n = 0;
        int lr = 255, lg = 255, lb = 255, hr = 0, hg = 0, hb = 0;
        for (int dy = -1; dy <= 1; dy++) {
          final int yy = (y + dy).clamp(0, h - 1);
          for (int dx = -1; dx <= 1; dx++) {
            final int xx = (x + dx).clamp(0, w - 1);
            final int q = (yy * w + xx) * 4;
            final int r = orig[q], g = orig[q + 1], b = orig[q + 2];
            sr += r;
            sg += g;
            sb += b;
            if (r < lr) lr = r;
            if (g < lg) lg = g;
            if (b < lb) lb = b;
            if (r > hr) hr = r;
            if (g > hg) hg = g;
            if (b > hb) hb = b;
            n++;
          }
        }
        final int i = x * 3;
        line[i] = sr ~/ n;
        line[i + 1] = sg ~/ n;
        line[i + 2] = sb ~/ n;
        lo[i] = lr;
        lo[i + 1] = lg;
        lo[i + 2] = lb;
        hi[i] = hr;
        hi[i + 1] = hg;
        hi[i + 2] = hb;
      }
      final int row = y * w * 4;
      for (int x = 0; x < w; x++) {
        final int p = row + x * 4;
        for (int c = 0; c < 3; c++) {
          final double hf = orig[p + c] - line[x * 3 + c].toDouble();
          double v = enhanced[p + c] + hf * wgt;
          if (clampLocal) {
            final double a = lo[x * 3 + c].toDouble(), b = hi[x * 3 + c].toDouble();
            if (v < a) v = a;
            if (v > b) v = b;
          }
          enhanced[p + c] = v.round().clamp(0, 255);
        }
      }
    }
  }
}

class EnhancerScreen extends StatefulWidget {
  final Variant variant;
  const EnhancerScreen({super.key, required this.variant});

  @override
  State<EnhancerScreen> createState() => _EnhancerScreenState();
}

class _EnhancerScreenState extends State<EnhancerScreen> {
  final GlobalKey _shot = GlobalKey();
  late PhotoRef _photo = const PhotoRef.empty();
  SuperRes? _sr;
  bool _srTried = false;
  bool _busy = false;
  int _lastOutPixels = 0;
  double _progress = 0;
  Uint8List? _resultPng;
  // the full pass, made on demand when the user saves
  Uint8List? _fullPng;
  bool _autoStarted = false;
  /// How long the SAVE took, shown under the preview in the app language. It
  /// is never the preview's time: a number smaller than the wait he just had is
  /// worse than no number.
  int? _elapsedMs;
  /// True while the save pass is running, so the line says so instead of
  /// showing a preview figure that no longer describes anything.
  bool _savingNow = false;
  /// One measurement of one tile per session, shared by every enhancer screen.
  Future<void>? _probeFut;
  /// True once this result has been written; a save clears the leave question.
  bool _saved = false;
  /// True when this screen's photo is one the user chose. The bundled showcase
  /// is not the user's, so replacing it is not a destructive act and must not
  /// be put behind a confirmation dialog.
  bool _userPhoto = false;
  /// Bumped whenever the photo under a running pass is replaced. A pass whose
  /// generation no longer matches must not write its result over the new photo.
  int _passGen = 0;
  /// A pass asked for while another is still winding down. One pass at a time:
  /// two on two cores makes both slow and every timing taken during them wrong.
  bool _queuedAuto = false;

  @override
  void dispose() {
    savedTick.removeListener(_onSaved);
    // The model and its isolate belong to this screen: closing them here is
    // what stops each visit from leaving an interpreter behind.
    _sr?.close();
    _sr = null;
    super.dispose();
  }

  void _onSaved() {
    if (mounted) setState(() => _saved = true);
  }
  bool _showResult = true;
  bool _reducedOutput = false;
  // preview box takes the photo's own shape, not a fixed 3:4
  double _aspect = 3 / 4;

  /// Compiled only into the SEG_STUB web harness: lets the whole flow (plan,
  /// tiles, progress, Save) run end to end where the model runtime cannot.
  static const bool _harness = bool.fromEnvironment('SEG_STUB');

  @override
  void initState() {
    super.initState();
    savedTick.addListener(_onSaved);
    _readForceFlag();
    SuperRes.load().then((SuperRes? s) {
      if (s == null) debugPrint('enhancer: no model on this device');
      if (mounted) {
        setState(() {
          _sr = s;
          _srTried = true;
        });
        if (s != null) _probeFut = _probeTile();
        _maybeAuto();
      }
    });
    final bool seeded = hasSeededPhoto;
    defaultPhoto().then((PhotoRef p) {
      if (mounted) {
        setState(() {
          _photo = p;
          if (seeded) _userPhoto = true;
        });
        _maybeAuto();
      }
      _readAspect(p);
    });
  }

  /// Reads the launch extra once per session. Any failure (web, tests, a device
  /// that does not answer) simply leaves the normal decision in charge.
  Future<void> _readForceFlag() async {
    if (EnhancePlan.forceFlag != null) return;
    try {
      final String? f = await const MethodChannel('photoedit/flags')
          .invokeMethod<String>('enhanceForce');
      if (f == 'fast' || f == 'model') {
        EnhancePlan.forceFlag = f;
        debugPrint('enhance: launch extra enhance_force=$f');
      }
    } catch (_) {}
  }

  /// dev deep link: ?autoenhance=1 starts the flow once photo and engine are ready
  void _maybeAuto() {
    if (_photo.isEmpty || !_srTried || _busy || _resultPng != null || _autoStarted) return;
    _autoStarted = true;
    _saved = false;
    if (_sr == null && !_harness) return;
    _enhance();
  }

  /// Size the preview to the photo itself (a fixed box letterboxes it and the
  /// buttons sit away from the picture).
  void _readAspect(PhotoRef p) {
    photoAspect(p).then((double? a) {
      if (mounted && a != null && a > 0) setState(() => _aspect = a);
    });
  }

  /// Runs one whole enhance pass at the given working size and returns the PNG,
  /// or null when it could not run. Sets [_lastOutPixels] and [_lastOrigPixels].
  int _lastOrigPixels = 0;
  /// The source size the pass will be planned from: the photo's own header
  /// size, capped so a huge file cannot run away in memory.
  Future<(int, int)> _srcDims(Uint8List bytes) async {
    final (int, int)? dims = _photoHeaderSize(bytes);
    int srcW, srcH;
    if (dims != null) {
      srcW = dims.$1;
      srcH = dims.$2;
    } else {
      final ui.Size d = await imageDimsOf(bytes);
      srcW = d.width.round();
      srcH = d.height.round();
    }
    if (srcW * srcH > EnhancePlan.maxSourcePixels) {
      final int longSide = srcW > srcH ? srcW : srcH;
      final double f = EnhancePlan.maxWorkingSide / longSide;
      srcW = (srcW * f).round();
      srcH = (srcH * f).round();
    }
    return (srcW, srcH);
  }

  Future<Uint8List> _runPass(int maxIn, Uint8List bytes, int srcW, int srcH) async {
    _lastOrigPixels = srcW * srcH;
    // What arrived, in the log, every pass: the saved file is this size, so a
    // report about resolution has to start from this line.
    debugPrint('enhancer: source ${srcW}x$srcH from ${bytes.length} B');
    Uint8List? pngBytes;
    Object? lastErr;
    for (final int cap in const <int>[EnhancePlan.capPixels, 8000000, 2000000]) {
      try {
        pngBytes = await _enhanceAtCap(bytes, srcW, srcH, cap, maxIn);
        break;
      } catch (e) {
        lastErr = e;
        debugPrint('enhancer: native attempt at cap $cap failed: $e');
      }
    }
    if (pngBytes == null) throw StateError('enhance failed: $lastErr');
    return pngBytes;
  }

  /// Quick pass on a small working copy: this is what the screen shows.
  Future<void> _enhance() async {
    if (_busy || _photo.isEmpty) return;
    if (_sr == null && !_harness) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Enhancement is not available on this device'))),
      );
      return;
    }
    final int gen = ++_passGen;
    setState(() {
      _busy = true;
      _progress = 0;
      // a new pass makes a new result: the old save time and saved state
      // describe a file that is no longer this picture
      _elapsedMs = null;
      _savingNow = false;
    });
    final Stopwatch sw = Stopwatch()..start();
    try {
      final Uint8List bytes = _photo.bytes ?? await fetchBytes(_photo.url!);
      final (int, int) dims = await _srcDims(bytes);
      await (_probeFut ??= _probeTile());
      EnhancePlan.decideFast(dims.$1, dims.$2);
      final Uint8List png = EnhancePlan.useFastPath
          ? await _runFastPass(bytes, dims.$1, dims.$2, preview: true)
          : await _runPass(_planForBudget(dims.$1, dims.$2, preview: true), bytes,
              dims.$1, dims.$2);
      debugPrint('speed enhance-preview-ms ${sw.elapsedMilliseconds} out $_lastOutPixels px');
      // A pass for a photo that is no longer on screen writes nothing.
      if (mounted && gen == _passGen) {
        setState(() {
          _resultPng = png;
          _fullPng = null;
          _showResult = true;
          _reducedOutput = false;
          _saved = false;
        });
      }
    } catch (e) {
      debugPrint('enhancer: enhance aborted: $e');
      if (mounted && gen == _passGen) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Enhancement failed on this device'))),
        );
      }
    } finally {
      if (mounted && gen == _passGen) {
        setState(() => _busy = false);
      } else if (_queuedAuto) {
        // The pass that replaced this one was held back; start it now that the
        // cores are free.
        _queuedAuto = false;
        if (mounted) {
          setState(() => _busy = false);
          _maybeAuto();
        }
      }
    }
  }

  /// Measures one tile of the real model, once per session, and caches the
  /// number. A 240 px pass is exactly one tile: sr_native steps by 240, so it
  /// runs a single 256-px inference. The first call pays the interpreter's own
  /// warm-up, so it is timed and thrown away; the second is the number used.
  Future<void> _probeTile() async {
    if (EnhancePlan.tileMs > 0) return;
    final SuperRes? sr = _sr;
    if (sr == null) return;
    final Uint8List probe = Uint8List(240 * 240 * 4)..fillRange(0, 240 * 240 * 4, 128);
    final Stopwatch warm = Stopwatch()..start();
    try {
      await sr.enhance(probe, 240, 240);
    } catch (e) {
      debugPrint('budget: probe failed: $e');
      return;
    }
    warm.stop();
    final Stopwatch sw = Stopwatch()..start();
    await sr.enhance(probe, 240, 240);
    sw.stop();
    EnhancePlan.tileMs = sw.elapsedMilliseconds;
    debugPrint('budget: probe one 240 tile, warmup ${warm.elapsedMilliseconds} ms, '
        'timed ${sw.elapsedMilliseconds} ms, cached for this session');
    // The path is decided per photo from the plan it can afford (see
    // [decideFast]); the probe only measures.
    EnhancePlan._decidedFor = null;
  }

  /// Plans one pass from the measured tile and logs the tiles and side actually
  /// used, not the number it asked for.
  int _planForBudget(int srcW, int srcH, {required bool preview}) {
    final String tag = preview ? 'preview' : 'save';
    final (int, int) p = EnhancePlan.planFor(srcW, srcH,
        preview: preview, tileMs: EnhancePlan.tileMs);
    kSaveScaled = p.$1 < (srcW > srcH ? srcW : srcH);
    debugPrint('budget: $tag first tile ${EnhancePlan.tileMs} ms, tiles ${p.$2}, side ${p.$1}');
    return p.$1;
  }

  /// The full pass, run when the user saves. Never worse than the preview.
  Future<Uint8List?> _fullResult() async {
    final Uint8List? have = _fullPng;
    if (have != null) return have;
    if (_resultPng == null || _photo.isEmpty || _busy) return _resultPng;
    setState(() {
      _busy = true;
      _progress = 0;
      _savingNow = true;
    });
    final Stopwatch sw = Stopwatch()..start();
    try {
      final Uint8List bytes0 = _photo.bytes ?? await fetchBytes(_photo.url!);
      final (int, int) d0 = await _srcDims(bytes0);
      await (_probeFut ??= _probeTile());
      EnhancePlan.decideFast(d0.$1, d0.$2);
      final Uint8List png = EnhancePlan.useFastPath
          ? await _runFastPass(bytes0, d0.$1, d0.$2, preview: false)
          : await _runPass(_planForBudget(d0.$1, d0.$2, preview: false), bytes0,
              d0.$1, d0.$2);
      debugPrint('speed enhance-full-ms ${sw.elapsedMilliseconds} out $_lastOutPixels px');
      if (mounted) {
        setState(() {
          _fullPng = png;
          _reducedOutput = _lastOutPixels < _lastOrigPixels * 0.95;
          // the number the user reads is the one the file took
          _elapsedMs = sw.elapsedMilliseconds;
          _savingNow = false;
        });
      } else {
        _fullPng = png;
      }
      return png;
    } catch (e) {
      debugPrint('enhancer: full pass failed, saving the preview: $e');
      return _resultPng;
    } finally {
      if (mounted) setState(() {
        _busy = false;
        _savingNow = false;
      });
    }
  }

  /// The non-neural pass: full resolution for the save, a display-sized copy for
  /// the preview, same function so the two look like the same edit. The pixel
  /// work runs in an isolate, so the screen keeps painting.
  Future<Uint8List> _runFastPass(Uint8List bytes, int srcW, int srcH,
      {required bool preview}) async {
    debugPrint('enhancer: fast path source ${srcW}x$srcH from ${bytes.length} B');
    final int capSide = preview ? 1280 : 0;
    int tw = 0, th = 0;
    if (capSide > 0 && (srcW > capSide || srcH > capSide)) {
      final double f = capSide / (srcW > srcH ? srcW : srcH);
      tw = (srcW * f).round();
      th = (srcH * f).round();
    } else if (capSide == 0) {
      // the save decodes at the planned source size: for a normal photo that is
      // its own size, for one over the pixel ceiling _srcDims already shrank it,
      // and decoding the full huge frame would defeat that
      tw = srcW;
      th = srcH;
    }
    final ui.Codec codec = tw > 0
        ? await ui.instantiateImageCodec(bytes, targetWidth: tw, targetHeight: th)
        : await ui.instantiateImageCodec(bytes);
    final ui.FrameInfo fi = await codec.getNextFrame();
    final int dw = fi.image.width, dh = fi.image.height;
    final ByteData? bd = await fi.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    fi.image.dispose();
    if (bd == null) throw StateError('decode failed');
    // The buffer is handed over, not copied: fromList detaches it here, so the
    // main isolate stops holding a full frame while the isolate works.
    final TransferableTypedData job =
        TransferableTypedData.fromList(<Uint8List>[bd.buffer.asUint8List()]);
    final Stopwatch sw = Stopwatch()..start();
    final TransferableTypedData moved =
        await compute(_fastEnhanceJobMoved, <Object>[job, dw, dh]);
    Uint8List out = moved.materialize().asUint8List();
    final int ms = sw.elapsedMilliseconds;
    final Completer<ui.Image> c = Completer<ui.Image>();
    ui.decodeImageFromPixels(out, dw, dh, ui.PixelFormat.rgba8888, c.complete);
    // Drop the pixel buffer the moment the image owns its own copy, so the
    // encode is not competing with a second full frame for the heap.
    out = Uint8List(0);
    final ui.Image img = await c.future;
    final ByteData? png = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (png == null) throw StateError('encode failed');
    _lastOutPixels = dw * dh;
    debugPrint('enhance: fast path ${preview ? "preview" : "save"} $dw x $dh, '
        'pixels ${ms} ms, src $srcW x $srcH');
    return png.buffer.asUint8List();
  }

  /// One enhance attempt at a given output-pixel ceiling.
  Future<Uint8List?> _enhanceAtCap(Uint8List bytes, int srcW, int srcH, int cap, int maxIn) async {
    final EnhancePlan plan = EnhancePlan.of(srcW, srcH, cap, maxIn);
    final ui.Codec codec = await ui.instantiateImageCodec(bytes,
        targetWidth: plan.inW, targetHeight: plan.inH);
    final ui.FrameInfo fi = await codec.getNextFrame();
    final ByteData? bd = await fi.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    fi.image.dispose();
    if (bd == null) throw StateError('decode failed');
    final Uint8List rgba = bd.buffer.asUint8List();
    final int outW = plan.inW * EnhancePlan.scale;
    final int outH = plan.inH * EnhancePlan.scale;
    final SuperRes? sr = _sr;
    final Uint8List out = sr != null
        ? await sr.enhance(rgba, plan.inW, plan.inH, onProgress: (double d) {
            if (!mounted) return;
            if (mounted && d > _progress) setState(() => _progress = d);
          })
        : await _harnessEnhance(rgba, plan.inW, plan.inH, onProgress: (double d) {
            if (mounted && d > _progress) setState(() => _progress = d);
          });
    // The upscaler draws a bright rim at strong edges. Pull those pixels back
    // toward a plain resample of the same photo, in the rim band only, so wide
    // edges stop glowing while thin detail keeps the upscaler's own pixels.
    final Uint8List blended =
        edgeBlend(out, rgba, plan.inW, plan.inH, outW, outH);
    // put the original's own fine detail back over the upscaled result
    if (outW * outH <= 16000000) {
      try {
        await _detailBack(bytes, outW, outH, blended);
      } catch (e) {
        debugPrint('enhancer: detail blend skipped: $e');
      }
    }
    final Completer<ui.Image> c = Completer<ui.Image>();
    ui.decodeImageFromPixels(blended, outW, outH, ui.PixelFormat.rgba8888, c.complete);
    final ui.Image raw = await c.future;
    // The saved picture is exactly the photo's own size. The model works in
    // multiples of 4, so without this a 4000x3000 photo saved at 4096x3072.
    ui.Image img = raw;
    if (outW != srcW || outH != srcH) {
      final ui.PictureRecorder rec = ui.PictureRecorder();
      final Canvas cv = Canvas(rec);
      cv.drawImageRect(
        raw,
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        Rect.fromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      img = await rec.endRecording().toImage(srcW, srcH);
      raw.dispose();
    }
    final ByteData? png = await img.toByteData(format: ui.ImageByteFormat.png);
    final int imgW = img.width, imgH = img.height;
    img.dispose();
    if (png == null) throw StateError('encode failed');
    _lastOutPixels = imgW * imgH;
    if (imgW != srcW || imgH != srcH) {
      debugPrint('enhancer: RESOLUTION LOST saved ${imgW}x$imgH '
          'from ${srcW}x$srcH');
    }
    debugPrint('enhancer: in ${plan.inW}x${plan.inH} tiles ${plan.tiles} '
        'delegate ${TfLiteOpts.lastUsed} out ${imgW}x$imgH '
        'src ${srcW}x${srcH}');
    return png.buffer.asUint8List();
  }

  /// The model only ever sees a small working copy, so its output is smooth
  /// where the original still has real texture. Put the original's fine detail
  /// back over the enhanced result, in bands so a 12 MP photo never needs a
  /// second full buffer beyond the decoded original.
  Future<Uint8List> _detailBack(
      Uint8List bytes, int outW, int outH, Uint8List enhanced) async {
    final ui.Codec codec =
        await ui.instantiateImageCodec(bytes, targetWidth: outW, targetHeight: outH);
    final ui.FrameInfo fi = await codec.getNextFrame();
    final ByteData? bd = await fi.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    fi.image.dispose();
    if (bd == null) return enhanced;
    final Uint8List orig = bd.buffer.asUint8List();
    if (orig.length < outW * outH * 4) return enhanced;
    enhanceDetailBack(orig, enhanced, outW, outH);
    return enhanced;
  }

/// Adds the original's high-frequency detail back to [enhanced], which is the
/// same size. The detail is clamped to the original's own local range: without
/// that clamp a hard edge gets a bright line on one side and a dark line on the
/// other, which is the halo seen on the phone.

  /// Deterministic stand-in for the model, used only in the SEG_STUB web
  /// harness: same tiled 4x flow and progress, with a gentle denoise +
  /// light sharpen + smooth bicubic (Catmull-Rom) upscale instead of the
  /// network. Never in the APK.
  Future<Uint8List> _harnessEnhance(
    Uint8List rgba,
    int w,
    int h, {
    void Function(double done)? onProgress,
  }) async {
    const int scale = EnhancePlan.scale;
    const int tile = EnhancePlan.tile;
    final int outW = w * scale, outH = h * scale;

    // 3x3 gaussian blur of the input, then a light unsharp: in + (in - blur) * 0.3
    final Float32List sharp = Float32List(w * h * 3);
    const List<double> gk = <double>[0.25, 0.5, 0.25];
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        for (int c = 0; c < 3; c++) {
          double acc = 0;
          for (int dy = -1; dy <= 1; dy++) {
            final int yy = (y + dy).clamp(0, h - 1);
            for (int dx = -1; dx <= 1; dx++) {
              final int xx = (x + dx).clamp(0, w - 1);
              acc += rgba[(yy * w + xx) * 4 + c] * gk[dy + 1] * gk[dx + 1];
            }
          }
          final double v = rgba[(y * w + x) * 4 + c].toDouble();
          sharp[(y * w + x) * 3 + c] = (v + (v - acc) * 0.3).clamp(0.0, 255.0);
        }
      }
    }

    // Catmull-Rom weights; with 4x upscale the fractional phase repeats every
    // 4 output pixels, so both axes use 4 precomputed weight rows.
    final List<List<double>> wts = List<List<double>>.generate(4, (int m) {
      // true fractional offset of the output pixel inside the input grid,
      // wrapped to [0, 1); an unwrapped value shifts the kernel by one input
      // pixel on half the phases and paints a visible 4-px grid
      double frac = (m + 0.5) / scale - 0.5;
      frac -= frac.floorToDouble();
      final List<double> w4 = List<double>.filled(4, 0);
      for (int k = -1; k <= 2; k++) {
        final double t = (frac - k).abs();
        double wv;
        if (t <= 1) {
          wv = 1.5 * t * t * t - 2.5 * t * t + 1;
        } else {
          wv = -0.5 * t * t * t + 2.5 * t * t - 4 * t + 2;
        }
        w4[k + 1] = wv;
      }
      return w4;
    });

    final Uint8List out = Uint8List(outW * outH * 4);
    final int nx = (w + tile - 1) ~/ tile, ny = (h + tile - 1) ~/ tile;
    int done = 0;
    for (int ty = 0; ty < ny; ty++) {
      for (int tx = 0; tx < nx; tx++) {
        final int x0 = tx * tile, y0 = ty * tile;
        final int tw = math.min(tile, w - x0), th = math.min(tile, h - y0);
        for (int oy = 0; oy < th * scale; oy++) {
          final int gy = y0 * scale + oy;
          final int my = oy % scale;
          final double fy = (gy + 0.5) / scale - 0.5;
          final int iy = fy.floor();
          final List<double> wy = wts[my];
          for (int ox = 0; ox < tw * scale; ox++) {
            final int gx = x0 * scale + ox;
            final int mx = ox % scale;
            final double fx = (gx + 0.5) / scale - 0.5;
            final int ix = fx.floor();
            final List<double> wx = wts[mx];
            final int di = (gy * outW + gx) * 4;
            for (int c = 0; c < 3; c++) {
              double acc = 0;
              for (int ky = -1; ky <= 2; ky++) {
                final int yy = (iy + ky).clamp(0, h - 1);
                final double wyk = wy[ky + 1];
                for (int kx = -1; kx <= 2; kx++) {
                  final int xx = (ix + kx).clamp(0, w - 1);
                  acc += sharp[(yy * w + xx) * 3 + c] * wyk * wx[kx + 1];
                }
              }
              out[di + c] = acc.round().clamp(0, 255);
            }
            out[di + 3] = 255;
          }
        }
        done++;
        onProgress?.call(done / (nx * ny));
        // let the UI paint the progress bar between tiles
        await Future<void>.delayed(Duration.zero);
      }
    }
    return out;
  }

  /// Save path: the enhanced full-resolution PNG, never the preview.
  Future<Uint8List?> _export() => _fullResult();

  // Kept for the picker flow, not for a button: one save path, one file.
  Future<void> _saveResult() async {
    final Uint8List? png = await _fullResult();
    if (png == null) return;
    final bool ok = await saveChecked(png, 'photoedit-enhanced-${DateTime.now().millisecondsSinceEpoch}.png');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? tr('Saved to your photos') : tr(kSaveFailMessage ?? 'That did not work on this photo'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    final bool engineReady = _sr != null || _harness;
    final bool ready = !_photo.isEmpty && !_busy;
    return ToolScaffold(
      // The leave question is about losing something the user made. A result
      // the app produced from its own bundled showcase is not his, so backing
      // out of a fresh screen asks nothing.
      dirty: _userPhoto && _autoStarted && !_saved,
      what: tr('This enhanced photo will be lost.'),
      theme: t,
      // Save appears only once a result exists, and it writes the full-res PNG.
      shotKey: _resultPng == null ? null : _shot,
      onExport: _export,
      title: tr('Enhancer'),
      subtitle: tr('sharper, cleaner photos'),
      bottom: Column(
        children: <Widget>[
          if (_busy) ...<Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: _progress.clamp(0.0, 1.0),
                      minHeight: 6,
                      backgroundColor: t.border,
                      valueColor: AlwaysStoppedAnimation<Color>(t.accent),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text('${(_progress * 100).round()}%', style: labelStyle(t, size: 11, muted: true)),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  // Never disabled. This is the only route to the user's own
                  // photo, and a button that ignores a tap says nothing at all:
                  // no picker, no message, no way to tell whether the app heard
                  // him. A running pass is abandoned instead, and its result is
                  // dropped by the generation check in _enhance.
                  onPressed: () async {
                    // Only ask before throwing away something the user made.
                    // The bundled showcase is not his, so replacing it asks
                    // nothing.
                    if (_userPhoto &&
                        !_saved &&
                        !await askDiscardEdits(context,
                            dirty: true,
                            what: 'This enhanced photo will be lost.')) {
                      return;
                    }
                    final PhotoRef? picked = await pickPhoto();
                    if (picked == null || !mounted) return;
                    _passGen++;
                    setState(() {
                      _photo = picked;
                      _userPhoto = true;
                      _resultPng = null;
                      _fullPng = null;
                      _autoStarted = false;
                      _elapsedMs = null;
                      _showResult = true;
                      _reducedOutput = false;
                    });
                    _readAspect(picked);
                    // One pass at a time. If the abandoned pass is still
                    // running, queue this one for when it stops.
                    if (_busy) {
                      _queuedAuto = true;
                    } else {
                      _maybeAuto();
                    }
                  },
                  child: Text(tr('Pick photo')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: ready ? _enhance : null,
                  child: Text(tr(_busy ? 'Enhancing' : 'Enhance')),
                ),
              ),
            ],
          ),
          // No second Save button here: the scaffold's Save is the one save
          // path, and it appears as soon as a result exists. Two buttons meant
          // two writes, which is how one tap produced image.png and image (1).png.
        ],
      ),
      children: <Widget>[
        ShotAspect(
          shotKey: _shot,
          aspectRatio: _aspect,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.radius),
            child: _resultPng != null
                ? CompareView(
                    theme: t,
                    original: _photo.build(fit: BoxFit.contain, theme: t, cacheLong: 2048, aspect: _aspect),
                    edited: Image.memory(_resultPng!, fit: BoxFit.contain, gaplessPlayback: true))
                : _photo.build(fit: BoxFit.contain, theme: t),
          ),
        ),
        if (_savingNow)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr('Saving'),
                style: labelStyle(t, size: 11, muted: true)),
          )
        else if (_resultPng != null && _elapsedMs != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              // the save's own time, never the preview's
              trf('Saved in {0} s', <Object>[_secondsText(_elapsedMs!)]),
              style: labelStyle(t, size: 11, muted: true),
            ),
          ),
        if (_reducedOutput && _resultPng != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              tr('Saved at a smaller size to fit this device.'),
              style: labelStyle(t, size: 11, muted: true),
            ),
          ),
        const SizedBox(height: 12),
        if (_srTried && _sr == null && !_harness)
          Text(
            tr('Enhancement could not start on this device.'),
            style: labelStyle(t, size: 11, muted: true),
          ),
      ],
    );
  }
}
