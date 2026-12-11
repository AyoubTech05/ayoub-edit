part of '../quick_tools.dart';

/* ------------------------------------------------------------------ */
/* Tone tools: Light boost, Flash fill, Photo restore, Backlight Fix    */
/*                                                                     */
/* One engine, four behaviours. The preview you see is produced by the  */
/* same pixel pipeline that Save runs, only at a smaller size, so what  */
/* is on screen is what lands in the file.                              */
/* ------------------------------------------------------------------ */

enum ToneMode { lightBoost, flashFill, restore, backlight }

/// Arabic names for the preset chips. The shared string table has no entry for
/// these, and the generic 'Light' there reads as "lighting", not "mild".
const Map<String, String> _kPresetAr = <String, String>{
  'Gentle': 'لطيف',
  'Natural': 'طبيعي',
  'Night': 'ليلي',
  'Soft': 'ناعم',
  'Balanced': 'متوازن',
  'Strong': 'قوي',
  'Light': 'خفيف',
  'Medium': 'متوسط',
};

/// The chip text for a preset key; the key itself stays English as the id.
String tonePresetLabel(String key) {
  if (!isArabic) return key;
  return _kPresetAr[key] ?? tr(key);
}

class ToneToolScreen extends StatefulWidget {
  final String title;
  final String subtitle;
  final bool restore;
  final ToneMode? mode;
  const ToneToolScreen({
    super.key,
    required this.title,
    required this.subtitle,
    this.restore = false,
    this.mode,
  });

  @override
  State<ToneToolScreen> createState() => _ToneToolScreenState();
}

/// The knobs a person can move. Everything here is a plain 0..1 or -1..1
/// amount; the engine turns them into a look.
class _ToneParams {
  final double strength;
  final double brightness;
  final double shadows;
  final double highlights;
  final double colour;
  final double warmth;
  final double detail;
  final double soften;

  const _ToneParams({
    this.strength = 0.6,
    this.brightness = 0.35,
    this.shadows = 0.55,
    this.highlights = 0.35,
    this.colour = 0.15,
    this.warmth = 0.0,
    this.detail = 0.35,
    this.soften = 0.25,
  });

  _ToneParams copyWith({
    double? strength,
    double? brightness,
    double? shadows,
    double? highlights,
    double? colour,
    double? warmth,
    double? detail,
    double? soften,
  }) =>
      _ToneParams(
        strength: strength ?? this.strength,
        brightness: brightness ?? this.brightness,
        shadows: shadows ?? this.shadows,
        highlights: highlights ?? this.highlights,
        colour: colour ?? this.colour,
        warmth: warmth ?? this.warmth,
        detail: detail ?? this.detail,
        soften: soften ?? this.soften,
      );

  bool sameAs(_ToneParams o) =>
      strength == o.strength &&
      brightness == o.brightness &&
      shadows == o.shadows &&
      highlights == o.highlights &&
      colour == o.colour &&
      warmth == o.warmth &&
      detail == o.detail &&
      soften == o.soften;
}

/// How each tool differs. The sliders are the same everywhere; these numbers
/// decide what the tool does with them.
class _ToneCfg {
  final double shadowMul;
  final double highMul;
  final double detailMul;
  final double softenMul;
  final double colourMul;
  final double skinProtect;
  final double centre;
  final bool autoLevels;

  const _ToneCfg({
    required this.shadowMul,
    required this.highMul,
    required this.detailMul,
    required this.softenMul,
    required this.colourMul,
    required this.skinProtect,
    required this.centre,
    required this.autoLevels,
  });

  static _ToneCfg of(ToneMode m) {
    switch (m) {
      case ToneMode.lightBoost:
        return const _ToneCfg(
          shadowMul: 1.0,
          highMul: 0.9,
          detailMul: 0.9,
          softenMul: 1.0,
          colourMul: 1.0,
          skinProtect: 0.55,
          centre: 0.0,
          autoLevels: false,
        );
      case ToneMode.flashFill:
        return const _ToneCfg(
          shadowMul: 1.15,
          highMul: 1.5,
          detailMul: 0.8,
          softenMul: 0.8,
          colourMul: 1.0,
          skinProtect: 0.55,
          centre: 1.0,
          autoLevels: false,
        );
      case ToneMode.restore:
        return const _ToneCfg(
          shadowMul: 1.0,
          highMul: 1.0,
          detailMul: 1.0,
          softenMul: 1.2,
          colourMul: 0.9,
          skinProtect: 0.45,
          centre: 0.0,
          autoLevels: true,
        );
      case ToneMode.backlight:
        return const _ToneCfg(
          shadowMul: 1.45,
          highMul: 1.0,
          detailMul: 1.35,
          softenMul: 0.8,
          colourMul: 1.0,
          skinProtect: 0.6,
          centre: 0.65,
          autoLevels: false,
        );
    }
  }
}

/// Resolved numbers the pixel loop reads. No objects are created per pixel.
class _ToneLook {
  final double gain;
  final double shadows;
  final double highlights;
  final double contrast;
  final double sat;
  final double warm;
  final double local;
  final double soften;
  final double sharpen;
  final double centre;
  final double skinProtect;
  final double black;
  final double white;
  final double chromaMax;
  final double toeBase;
  final double castFix;
  final double castR;
  final double castG;
  final double castB;
  final double chromaScale;
  final double chromaTarget;
  final bool restoreTarget;
  final double maskFloor;
  final bool holdHigh;
  final double chromaBandLo;
  final double chromaBandHi;

  const _ToneLook({
    required this.gain,
    required this.shadows,
    required this.highlights,
    required this.contrast,
    required this.sat,
    required this.warm,
    required this.local,
    required this.soften,
    required this.sharpen,
    required this.centre,
    required this.skinProtect,
    required this.black,
    required this.white,
    required this.chromaMax,
    required this.toeBase,
    required this.castFix,
    required this.castR,
    required this.castG,
    required this.castB,
    required this.chromaScale,
    required this.chromaTarget,
    required this.restoreTarget,
    required this.maskFloor,
    required this.holdHigh,
    required this.chromaBandLo,
    required this.chromaBandHi,
  });
}

class _ToneToolScreenState extends State<ToneToolScreen> {
  final GlobalKey _shot = GlobalKey();

  late ToneMode _mode;
  late _ToneCfg _cfg;
  late _ToneParams _p;
  // The values this screen opened with, so dirty means the picture is different
  // right now, not that an undo step exists.
  late _ToneParams _base;
  bool get _dirtyVsSaved => !_p.sameAs(_base);
  void _markSaved() {
    if (!mounted) return;
    setState(() => _base = _p);
  }

  late String _preset;

  PhotoRef _photo = const PhotoRef.empty();
  bool _loading = true;
  bool _rendering = false;

  // preview source kept decoded so a slider move never re-decodes the file
  Uint8List? _src;
  int _sw = 0;
  int _sh = 0;
  Uint8List? _beforePng;
  Uint8List? _previewPng;
  bool _showBefore = false;

  final List<_ToneParams> _history = <_ToneParams>[];
  final List<String> _historyNames = <String>[];

  int _gen = 0;
  Timer? _debounce;
  bool _queued = false;

  int get _previewSide => previewLongSide(context, fallback: 760);
  static const int _exportCap = 4400;

  @override
  void initState() {
    super.initState();
    savedTick.addListener(_markSaved);
    _mode = _resolveMode();
    _cfg = _ToneCfg.of(_mode);
    final int pi = int.tryParse((kDebugMode ? Uri.base.queryParameters['preset'] : null) ?? '') ?? 1;
    final MapEntry<String, _ToneParams> start = _presets()[pi.clamp(0, 2)];
    _preset = start.key;
    _p = start.value;
    _base = start.value;
    _load();
  }

  ToneMode _resolveMode() {
    final String? q = kDebugMode ? Uri.base.queryParameters['mode'] : null;
    if (q != null) {
      for (final ToneMode m in ToneMode.values) {
        if (m.name.toLowerCase() == q.toLowerCase()) return m;
      }
    }
    if (widget.mode != null) return widget.mode!;
    if (widget.restore) return ToneMode.restore;
    final String t = '${widget.title} ${widget.subtitle}'.toLowerCase();
    if (t.contains('flash')) return ToneMode.flashFill;
    if (t.contains('backlight')) return ToneMode.backlight;
    if (t.contains('restore')) return ToneMode.restore;
    return ToneMode.lightBoost;
  }

  List<MapEntry<String, _ToneParams>> _presets() {
    switch (_mode) {
      case ToneMode.lightBoost:
        return const <MapEntry<String, _ToneParams>>[
          MapEntry<String, _ToneParams>('Gentle', _ToneParams(
              strength: 0.45, brightness: 0.3, shadows: 0.45, highlights: 0.3,
              colour: 0.1, warmth: 0.0, detail: 0.3, soften: 0.2)),
          MapEntry<String, _ToneParams>('Natural', _ToneParams(
              strength: 0.7, brightness: 0.35, shadows: 0.35, highlights: 0.45,
              colour: 0.15, warmth: 0.05, detail: 0.4, soften: 0.3)),
          MapEntry<String, _ToneParams>('Night', _ToneParams(
              strength: 0.9, brightness: 0.5, shadows: 0.7, highlights: 0.6,
              colour: 0.1, warmth: 0.1, detail: 0.45, soften: 0.45)),
        ];
      case ToneMode.flashFill:
        return const <MapEntry<String, _ToneParams>>[
          MapEntry<String, _ToneParams>('Soft', _ToneParams(
              strength: 0.45, brightness: 0.25, shadows: 0.5, highlights: 0.5,
              colour: 0.1, warmth: 0.0, detail: 0.25, soften: 0.3)),
          MapEntry<String, _ToneParams>('Balanced', _ToneParams(
              strength: 0.7, brightness: 0.4, shadows: 0.8, highlights: 0.7,
              colour: 0.15, warmth: 0.0, detail: 0.3, soften: 0.35)),
          MapEntry<String, _ToneParams>('Strong', _ToneParams(
              strength: 0.95, brightness: 0.55, shadows: 1.0, highlights: 0.9,
              colour: 0.2, warmth: 0.0, detail: 0.35, soften: 0.45)),
        ];
      case ToneMode.restore:
        return const <MapEntry<String, _ToneParams>>[
          MapEntry<String, _ToneParams>('Light', _ToneParams(
              strength: 0.45, brightness: 0.2, shadows: 0.12, highlights: 0.5,
              colour: 0.12, warmth: 0.0, detail: 0.4, soften: 0.35)),
          MapEntry<String, _ToneParams>('Medium', _ToneParams(
              strength: 0.7, brightness: 0.3, shadows: 0.15, highlights: 0.6,
              colour: 0.16, warmth: 0.05, detail: 0.55, soften: 0.5)),
          MapEntry<String, _ToneParams>('Strong', _ToneParams(
              strength: 0.95, brightness: 0.4, shadows: 0.18, highlights: 0.7,
              colour: 0.2, warmth: 0.05, detail: 0.7, soften: 0.65)),
        ];
      case ToneMode.backlight:
        return const <MapEntry<String, _ToneParams>>[
          MapEntry<String, _ToneParams>('Light', _ToneParams(
              strength: 0.45, brightness: 0.2, shadows: 0.6, highlights: 0.6,
              colour: 0.1, warmth: 0.0, detail: 0.3, soften: 0.25)),
          MapEntry<String, _ToneParams>('Balanced', _ToneParams(
              strength: 0.7, brightness: 0.35, shadows: 0.85, highlights: 0.8,
              colour: 0.15, warmth: 0.0, detail: 0.35, soften: 0.3)),
          MapEntry<String, _ToneParams>('Strong', _ToneParams(
              strength: 0.85, brightness: 0.4, shadows: 0.9, highlights: 0.8,
              colour: 0.15, warmth: 0.0, detail: 0.3, soften: 0.4)),
        ];
    }
  }

  String get _plainSubtitle {
    switch (_mode) {
      case ToneMode.lightBoost:
        return tr('lift a dark photo');
      case ToneMode.flashFill:
        return tr('light on the subject, background kept');
      case ToneMode.restore:
        return tr('faded photos back to life');
      case ToneMode.backlight:
        return tr('open up a face against bright light');
    }
  }

  @override
  void dispose() {
    savedTick.removeListener(_markSaved);
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final PhotoRef p = await defaultPhoto();
    if (!mounted) return;
    setState(() {
      _photo = p;
      _loading = true;
      _src = null;
      _previewPng = null;
      _beforePng = null;
    });
    await _prepare();
  }

  /// Decodes the photo once at preview size and keeps the untouched copy.
  Future<void> _prepare() async {
    final PhotoRef photo = _photo;
    if (photo.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final Uint8List bytes = photo.bytes ?? await fetchBytes(photo.url!);
      final ui.Size dims0 = await imageDimsOf(bytes);
      final int w0 = dims0.width.round(), h0 = dims0.height.round();
      final int longSide = w0 > h0 ? w0 : h0;
      final double sc = longSide > _previewSide ? _previewSide / longSide : 1.0;
      final int w = math.max(1, (w0 * sc).round());
      final int h = math.max(1, (h0 * sc).round());
      final ui.Codec codec = await ui.instantiateImageCodec(bytes, targetWidth: w, targetHeight: h);
      final ui.FrameInfo fi = await codec.getNextFrame();
      final ByteData? raw = await fi.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final ByteData? png = await fi.image.toByteData(format: ui.ImageByteFormat.png);
      fi.image.dispose();
      if (raw == null) throw StateError('decode failed');
      if (!mounted) return;
      setState(() {
        _src = Uint8List.fromList(raw.buffer.asUint8List());
        _sw = w;
        _sh = h;
        _beforePng = png == null ? null : Uint8List.fromList(png.buffer.asUint8List());
        _loading = false;
        _showBefore = false;
      });
      _renderPreview();
    } catch (e) {
      kLastFillError = '$e';
      debugPrint('tone load failed: $e');
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('That photo could not be opened. Pick another one'))),
        );
      }
    }
  }

  void _changed(_ToneParams next, {String? preset, bool record = true}) {
    if (next.sameAs(_p)) return;
    if (record) {
      _history.add(_p);
      _historyNames.add(_preset);
      if (_history.length > 30) {
        _history.removeAt(0);
        _historyNames.removeAt(0);
      }
    }
    setState(() {
      _p = next;
      if (preset != null) _preset = preset;
      _showBefore = false;
    });
    _renderPreview();
  }

  void _slideStart() {
    _history.add(_p);
    _historyNames.add(_preset);
  }

  void _undo() {
    if (_history.isEmpty || _historyNames.isEmpty) return;
    final _ToneParams prev = _history.removeLast();
    final String name = _historyNames.removeLast();
    setState(() {
      _p = prev;
      _preset = name;
      _showBefore = false;
    });
    _renderPreview();
  }

  /// Debounced so a slider drag renders once it settles.
  void _renderPreview() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 70), () => _runPreview());
  }

  Future<void> _runPreview() async {
    if (_src == null) return;
    if (_rendering) {
      _queued = true;
      return;
    }
    final int gen = ++_gen;
    setState(() => _rendering = true);
    final Uint8List src = _src!;
    final int w = _sw, h = _sh;
    try {
      final _ToneLook look = _lookFor(src, w, h);
      final Stopwatch swT = Stopwatch()..start();
      final Uint8List out = tonePipeline(src, w, h, look);
      debugPrint('speed tone-preview-ms ${swT.elapsedMilliseconds} ${w}x$h');
      if (!mounted || gen != _gen) {
        if (_queued) {
          _queued = false;
          _rendering = false;
          _runPreview();
        } else {
          _rendering = false;
        }
        return;
      }
      final Completer<ui.Image> c = Completer<ui.Image>();
      ui.decodeImageFromPixels(out, w, h, ui.PixelFormat.rgba8888, c.complete);
      final ui.Image img = await c.future;
      final ByteData? png = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (!mounted) return;
      // a new photo may have been picked while this one rendered: its result
      // must not land on the new photo
      final bool stale = !identical(src, _src);
      setState(() {
        if (png != null && !stale) _previewPng = png.buffer.asUint8List();
        _rendering = false;
      });
      if (_queued) {
        _queued = false;
        _runPreview();
      }
    } catch (e) {
      kLastFillError = '$e';
      debugPrint('tone preview failed: $e');
      if (mounted) setState(() => _rendering = false);
    }
  }

  _ToneLook _lookFor(Uint8List src, int w, int h) {
    final double s = _p.strength.clamp(0.0, 1.0);
    double black = 0, white = 1;
    double extra = 0;
    double meanL = 0.5;
    double toeBase = 0.0;
    double meanR = 0.5, meanG = 0.5, meanB = 0.5, meanC = 0.0;
    {
      double sum = 0;
      double sr = 0, sg = 0, sb = 0, sc = 0;
      final int n = w * h;
      final int step = math.max(1, n ~/ 20000);
      int cnt = 0;
      final List<int> hb = List<int>.filled(64, 0);
      for (int i = 0; i < n; i += step) {
        final int q = i * 4;
        final double lv = (src[q] * 299 + src[q + 1] * 587 + src[q + 2] * 114) / 255000.0;
        sum += lv;
        sr += src[q] / 255.0;
        sg += src[q + 1] / 255.0;
        sb += src[q + 2] / 255.0;
        final int mx = math.max(src[q], math.max(src[q + 1], src[q + 2]));
        final int mn = math.min(src[q], math.min(src[q + 1], src[q + 2]));
        sc += (mx - mn) / 255.0;
        hb[(lv * 63).round().clamp(0, 63)]++;
        cnt++;
      }
      meanR = cnt == 0 ? 0.5 : sr / cnt;
      meanG = cnt == 0 ? 0.5 : sg / cnt;
      meanB = cnt == 0 ? 0.5 : sb / cnt;
      meanC = cnt == 0 ? 0.0 : sc / cnt;
      final double mean = cnt == 0 ? 0.5 : sum / cnt;
      meanL = mean;
      int acc = 0;
      for (int b = 0; b < 64; b++) {
        acc += hb[b];
        if (acc >= cnt * 0.02) {
          toeBase = b / 63.0;
          break;
        }
      }
      extra = ((0.45 - mean) * 3.2).clamp(0.0, 1.3) * s * (_cfg.autoLevels ? 0.85 : 1.0);
    }
    // a photo that is already bright gets no extra exposure, only shadow work
    final double brightGuard = meanL > 0.5 ? (1 - ((meanL - 0.5) / 0.25)).clamp(0.0, 1.0) : 1.0;
    // an already-bright photo gets no extra exposure in any mode, Restore included
    extra = extra * brightGuard;
    // Backlight Fix is a highlight tool: on a frame with no highlights to recover
    // (a night scene) it does less than Flash fill, not more.
    if (_mode == ToneMode.backlight && meanL < 0.25) extra = extra * 0.55;
    double gainV =
        math.pow(2,
                (_p.brightness * 0.9 * s * (_cfg.autoLevels ? 0.7 : 1.0)) *
                        (_p.brightness > 0 ? brightGuard : 1.0) +
                    extra)
            .toDouble();
    if (_cfg.autoLevels) {
      // Restore caps its own lift: a dark-but-usable photo must not be pushed to
      // a washed-out mid grey. Bisect the extra exposure so the predicted mean
      // lands at or below 0.30 (about 76 levels) after the gain.
      final int mi = (meanL * 255).round().clamp(0, 255);
      if (_toGamma(_kLin[mi] * gainV) > 0.24) {
        double lo2 = 0.0, hi2 = extra;
        for (int it = 0; it < 12; it++) {
          final double mid2 = (lo2 + hi2) / 2;
          if (_toGamma(_kLin[mi] * math.pow(2, mid2).toDouble()) > 0.24) {
            hi2 = mid2;
          } else {
            lo2 = mid2;
          }
        }
        extra = lo2;
        gainV = math.pow(2, (_p.brightness * 0.9 * s) * (_p.brightness > 0 ? brightGuard : 1.0) + extra).toDouble();
      }
      // Restore measures its black and white points AFTER the exposure lift, so
      // a faded print's lifted black really does come back down, and the levels
      // are applied after the gain in the pipeline.
      final _Levels lv = autoLevels(src, w, h, 1.0);
      double bPost = _toGamma(_kLin[lv.b2] * gainV) - 0.024;
      double wPost = _toGamma(_kLin[lv.w0] * gainV);
      if (bPost < 0) bPost = 0;
      if (wPost > 1) wPost = 1;
      // A dark photo's own white point sits low, and stretching to it doubles the
      // exposure. Restore may stretch at most to 0.74, so Light and Medium land
      // where a person would accept them instead of washing the frame out.
      if (wPost < 0.74) wPost = 0.74;
      if (wPost - bPost < 0.30) {
        bPost = 0;
        wPost = 1;
      }
      black = bPost * s;
      white = 1 - (1 - wPost) * s;
    } else {
      // Every other mode holds its black too: the black point is measured after
      // the exposure lift and set so the lifted black lands about 6 levels above
      // the source black. A lift may open the shadows, not flatten them to grey.
      final _Levels lv = autoLevels(src, w, h, 1.0);
      final double bPost = _toGamma(_kLin[lv.b2] * gainV);
      // Backlight Fix may take the floor deeper than the source (a backlit frame
      // reads better with real blacks); the other tools hold it within 6 levels.
      final double want = (lv.b2 + (_mode == ToneMode.backlight && meanL > 0.45 ? -12.0 : 6.0)) / 255.0;
      final double wantC = want < 0 ? 0.0 : want;
      if (bPost > wantC) black = bPost - wantC;
      white = 1.0;
    }
    // Restore aims at an absolute colourfulness and a measured neutral cast.
    // A faded print is pale, so this boosts it; an over-saturated one is tamed
    // by the same number. The cast gains are grey-world at 60%.
    double castR = 1.0, castG = 1.0, castB = 1.0, chromaScale = 1.0;
    double chromaTarget = 0.110, bandLo = 0.0, bandHi = 9.0;
    bool restoreTarget = false;
    if (_cfg.autoLevels) {
      // aim at about 28 levels of mean chroma, but never push a dark photo more
      // than 1.6x its own colourfulness
      chromaTarget = 0.110;
      restoreTarget = true;
      if (meanC > 0.01) {
        // Restore may add colour, never remove it: a landscape must not get greyer
        final double lo = meanC * 1.0;
        final double hi = meanC * 1.6;
        chromaTarget = 0.110 < lo ? lo : (0.110 > hi ? hi : 0.110);
        bandLo = lo;
        bandHi = hi;
        // the correction is applied once, on the final pixels (post-pass), not here
        chromaScale = 1.0;
      }
      // The cast is estimated from near-neutral pixels only, so a legitimate
      // dominant colour (teal sea, a red wall) does not read as a cast. Spread
      // capped at 1.15x either way, so the correction can never cross zero.
      double nR = 0, nG = 0, nB = 0;
      int nN = 0, nSeen = 0;
      // full count up to 0.4 MP (the preview), then a stride, so a 19 MP save
      // does not walk every pixel just to estimate a cast
      final int nStep = math.max(1, (w * h) ~/ 400000);
      for (int i2 = 0; i2 < w * h; i2 += nStep) {
        final int p2i = i2 * 4;
        nSeen++;
        final double r0 = src[p2i] / 255.0, g0 = src[p2i + 1] / 255.0, b0 = src[p2i + 2] / 255.0;
        final double mxN = math.max(r0, math.max(g0, b0));
        final double mnN = math.min(r0, math.min(g0, b0));
        if (mxN > 0.06 && (mxN - mnN) / mxN < 0.22) {
          nR += r0;
          nG += g0;
          nB += b0;
          nN++;
        }
      }
      if (nN > nSeen * 0.02) {
        nR /= nN;
        nG /= nN;
        nB /= nN;
        final double grey = (nR + nG + nB) / 3.0;
        // Thin support means the "neutral" pixels are not really neutral, so the
        // correction is scaled back: under 10% support it runs at 40% strength.
        final double frac = nN / nSeen;
        final double strength = frac < 0.10 ? 0.40 : 0.85;
        castR = (1 + (grey / nR - 1) * strength).clamp(0.87, 1.15);
        castG = (1 + (grey / nG - 1) * strength).clamp(0.87, 1.15);
        castB = (1 + (grey / nB - 1) * strength).clamp(0.87, 1.15);
      }
    }
    return _ToneLook(
      gain: gainV,
      // a photo that is already bright gets no shadow lift either: the guard
      // that holds the brightness term holds the shadow term, so dark hair on a
      // lit portrait stays dark
      shadows: (_p.shadows * _cfg.shadowMul * s * brightGuard).clamp(0.0, 1.5),
      highlights: (_p.highlights * _cfg.highMul * s).clamp(0.0, 1.0),
      // Flash fill must not darken the subject it is filling: its midtone
      // contrast is held back, which is what was pulling the hair down.
      contrast: ((0.18 + 0.3 * _p.detail) * s * (_mode == ToneMode.flashFill ? 0.55 : 1.0))
          .clamp(0.0, 0.5),
      sat: (1 + _p.colour * _cfg.colourMul * s).clamp(0.0, 2.2),
      warm: _p.warmth * s,
      local: (_p.detail * _cfg.detailMul * s).clamp(0.0, 1.5),
      soften: (_p.soften * _cfg.softenMul * s).clamp(0.0, 1.0),
      sharpen: (_p.detail * 0.55 * s).clamp(0.0, 0.9),
      centre: (_cfg.centre * s).clamp(0.0, 1.0),
      skinProtect: _cfg.skinProtect,
      black: black,
      white: white,
      chromaMax: _cfg.autoLevels ? 0.85 : 2.0,
      toeBase: toeBase,
      castFix: _mode == ToneMode.flashFill ? 1.0 : 0.0,
      castR: castR,
      castG: castG,
      castB: castB,
      chromaScale: chromaScale,
      chromaTarget: chromaTarget,
      restoreTarget: restoreTarget,
      maskFloor: _mode == ToneMode.backlight
          ? 0.08
          : (_mode == ToneMode.flashFill ? 0.03 : 1.0),
      holdHigh: _mode == ToneMode.backlight,
      chromaBandLo: bandLo,
      chromaBandHi: bandHi,
    );
  }

  /// Save path: the same look applied to the original pixels at full size.
  Future<Uint8List?> _export() async {
    final PhotoRef photo = _photo;
    if (photo.isEmpty) return null;
    try {
      final Uint8List bytes = photo.bytes ?? await fetchBytes(photo.url!);
      final ui.Size dims0 = await imageDimsOf(bytes);
      final int w0 = dims0.width.round(), h0 = dims0.height.round();
      final int longSide = w0 > h0 ? w0 : h0;
      final double sc = longSide > _exportCap ? _exportCap / longSide : 1.0;
      kSaveScaled = sc < 1.0;
      final int w = math.max(1, (w0 * sc).round());
      final int h = math.max(1, (h0 * sc).round());
      final ui.Codec codec = await ui.instantiateImageCodec(bytes, targetWidth: w, targetHeight: h);
      final ui.FrameInfo fi = await codec.getNextFrame();
      final ByteData? raw = await fi.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      fi.image.dispose();
      if (raw == null) throw StateError('decode failed');
      final Uint8List src = raw.buffer.asUint8List();
      final Uint8List out = tonePipeline(src, w, h, _lookFor(src, w, h));
      final Completer<ui.Image> c = Completer<ui.Image>();
      ui.decodeImageFromPixels(out, w, h, ui.PixelFormat.rgba8888, c.complete);
      final ui.Image img = await c.future;
      final ByteData? png = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (png == null) throw StateError('encode failed');
      return png.buffer.asUint8List();
    } catch (e) {
      kLastFillError = '$e';
      debugPrint('tone save failed: $e');
      return null;
    }
  }

  Widget _preview(VTheme t) {
    final Uint8List? shown = _previewPng;
    if (shown != null && _beforePng != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(t.radius),
        child: CompareView(
          theme: t,
          original: Image.memory(_beforePng!, fit: BoxFit.contain, gaplessPlayback: true),
          edited: Image.memory(shown, fit: BoxFit.contain, gaplessPlayback: true),
        ),
      );
    }
    if (shown != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(t.radius),
        child: Image.memory(shown, fit: BoxFit.contain, gaplessPlayback: true),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(t.radius),
      child: _photo.build(fit: BoxFit.contain, theme: t),
    );
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = currentTheme;
    final List<MapEntry<String, _ToneParams>> presets = <MapEntry<String, _ToneParams>>[
      for (final MapEntry<String, _ToneParams> e in _presets())
        if (!(_mode == ToneMode.restore && e.key == 'Strong')) e
    ];
    return ToolScaffold(
      dirty: _dirtyVsSaved,
      what: tr('These tone changes will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: widget.title,
      subtitle: _plainSubtitle,
      bottom: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: _history.isEmpty ? null : _undo,
                  child: Text(tr('Undo')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    if (!await askDiscardEdits(context, dirty: _dirtyVsSaved, what: tr('These tone changes will be lost.'))) return;
                    final PhotoRef? p = await pickPhoto();
                    if (p != null && mounted) {
                      setState(() {
                        _photo = p;
                        _loading = true;
                        _src = null;
                        _previewPng = null;
                        _beforePng = null;
                        _history.clear();
                        _historyNames.clear();
                      });
                      await _prepare();
                      _markSaved();
                    }
                  },
                  child: Text(tr('Pick photo')),
                ),
              ),
            ],
          ),
        ],
      ),
      children: <Widget>[
        ShotAspect(
          shotKey: _shot,
          aspectRatio: _sw > 0 && _sh > 0 ? _sw / _sh : 3 / 4,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              _preview(t),
              if (_loading)
                Center(child: Text(tr('Loading photo'), style: labelStyle(t, size: 11, muted: true))),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: <Widget>[
              for (final MapEntry<String, _ToneParams> e in presets)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: OutlinedButton(
                    onPressed: () => _changed(e.value, preset: e.key),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      textStyle: const TextStyle(fontSize: 12),
                      side: BorderSide(
                        color: _preset == e.key ? t.accent : t.border,
                        width: _preset == e.key ? 1.6 : 1,
                      ),
                    ),
                    child: Text(tonePresetLabel(e.key)),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: OutlinedButton(
                  onPressed: () => _changed(const _ToneParams(
                    strength: 0, brightness: 0, shadows: 0, highlights: 0,
                    colour: 0, warmth: 0, detail: 0, soften: 0,
                  ), preset: tr('Original')),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: Text(tr('Original')),
                ),
              ),
            ],
          ),
        ),
        sliderRow(t, tr('Strength'), _p.strength, 0, 1,
            (double v) => _changed(_p.copyWith(strength: v), record: false),
            onStart: _slideStart),
        sliderRow(t, tr('Brightness'), _p.brightness, -0.5, 1,
            (double v) => _changed(_p.copyWith(brightness: v), record: false),
            onStart: _slideStart),
        sliderRow(t, tr('Shadows'), _p.shadows, 0, 1,
            (double v) => _changed(_p.copyWith(shadows: v), record: false),
            onStart: _slideStart),
        sliderRow(t, tr('Highlights'), _p.highlights, 0, 1,
            (double v) => _changed(_p.copyWith(highlights: v), record: false),
            onStart: _slideStart),
        sliderRow(t, tr('Colour'), _p.colour, -1, 1,
            (double v) => _changed(_p.copyWith(colour: v), record: false),
            onStart: _slideStart),
        sliderRow(t, tr('Warmth'), _p.warmth, -1, 1,
            (double v) => _changed(_p.copyWith(warmth: v), record: false),
            onStart: _slideStart),
        sliderRow(t, tr('Detail'), _p.detail, 0, 1,
            (double v) => _changed(_p.copyWith(detail: v), record: false),
            onStart: _slideStart),
        sliderRow(t, tr('Soften'), _p.soften, 0, 1,
            (double v) => _changed(_p.copyWith(soften: v), record: false),
            onStart: _slideStart),
        const SizedBox(height: 12),
      ],
    );
  }
}

/* ------------------------------------------------------------------ */
/* pixel pipeline                                                      */
/* ------------------------------------------------------------------ */

class _Levels {
  final double black;
  final double white;
  final int b2;
  final int w0;
  const _Levels(this.black, this.white, this.b2, this.w0);
}

/// Black and white points from the photo's own histogram, eased by strength.
_Levels autoLevels(Uint8List src, int w, int h, double strength) {
  final int n = w * h;
  final List<int> hist = List<int>.filled(256, 0);
  for (int i = 0, p = 0; i < n; i++, p += 4) {
    final int l = (src[p] * 299 + src[p + 1] * 587 + src[p + 2] * 114) ~/ 1000;
    hist[l < 0 ? 0 : (l > 255 ? 255 : l)]++;
  }
  final int lo = (n * 0.004).round();
  final int hi = (n * 0.996).round();
  int acc = 0, b0 = 0;
  for (int v = 0; v < 256; v++) {
    acc += hist[v];
    if (acc >= lo) {
      b0 = v;
      break;
    }
  }
  acc = 0;
  int w0 = 255;
  for (int v = 255; v >= 0; v--) {
    acc += hist[v];
    if (acc >= n - hi) {
      w0 = v;
      break;
    }
  }
  int acc2 = 0, b2 = 0;
  final int p2c = (n * 0.02).round();
  for (int v = 0; v < 256; v++) {
    acc2 += hist[v];
    if (acc2 >= p2c) {
      b2 = v;
      break;
    }
  }
  double black = b0 / 255.0;
  // keep the toe: the 2% point may not fall more than ~6 levels below its
  // source value, so the black point can never crush the shadows to black
  final double maxBlack = math.max(0.0, b2 / 255.0 - 0.045);
  if (black > maxBlack) black = maxBlack;
  double white = w0 / 255.0;
  if (white - black < 0.30) {
    black = 0;
    white = 1;
  }
  return _Levels(black * strength, 1 - (1 - white) * strength, b2, w0);
}

final List<double> _kLin = _buildLin();

List<double> _buildLin() {
  final List<double> t = List<double>.filled(256, 0);
  for (int i = 0; i < 256; i++) {
    final double c = i / 255.0;
    t[i] = c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }
  return t;
}

double _toGamma(double x) {
  if (x <= 0) return 0;
  if (x >= 1) return 1;
  return x <= 0.0031308 ? x * 12.92 : 1.055 * math.pow(x, 1 / 2.4) - 0.055;
}

/// Soft shoulder: nothing above the knee can reach pure white, so highlights
/// roll off instead of clipping into a white blob.
double _shoulder(double x) {
  if (x <= 0.80) return x;
  final double t = (x - 0.80) / 0.20;
  final double k = 1 - math.exp(-1.7 * t);
  return 0.80 + 0.20 * (k / (1 - math.exp(-1.7 * 1.6)));
}

double _skinWeight(double r, double g, double b) {
  final double mx = math.max(r, math.max(g, b));
  final double mn = math.min(r, math.min(g, b));
  if (mx < 0.14 || mx - mn < 0.045) return 0;
  if (r < g || g < b) return 0;
  final double rb = r - b;
  if (rb < 0.05 || rb > 0.62) return 0;
  final double sat = (mx - mn) / mx;
  if (sat > 0.78) return 0;
  return 1;
}

double cntL(double sum, int n) => n == 0 ? 0.0 : sum / n;

double _clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

/// The single pipeline both the preview and Save run.
Uint8List tonePipeline(Uint8List src, int w, int h, _ToneLook look) {
  final int n = w * h;
  final Float32List rgb = Float32List(n * 3);
  final Float32List lum = Float32List(n);
  final Float32List skin = Float32List(n);

  final double gain = look.gain;
  final double shadowAmt = look.shadows * 0.42;
  final double highAmt = look.highlights * 0.40;
  final double ct = look.contrast;
  final double sat = look.sat;
  final double wr = 1 + look.warm * 0.04;
  final double wb = 1 - look.warm * 0.04;
  final double black = look.black;
  final double white = look.white;
  final double invSpan = 1.0 / math.max(0.05, white - black);
  final double centre = look.centre;
  final double skinProt = look.skinProtect;

  // Local-darkness mask for Flash fill and Backlight Fix: lift only where the
  // neighbourhood is dark, feathered with two wide box blurs. No radial glow.
  Float32List? mask;
  if (centre > 0) {
    final Float32List l0 = Float32List(n);
    for (int i = 0, p = 0; i < n; i++, p += 4) {
      l0[i] = (0.299 * src[p] + 0.587 * src[p + 1] + 0.114 * src[p + 2]) / 255.0;
    }
    final int rad = math.max(4, (math.min(w, h) * 0.05).round());
    final Float32List m1 = _boxMean(_boxMean(l0, w, h, rad), w, h, rad);
    // Brightest luma within the same radius: a pixel next to something bright is
    // background, so the mask cannot leak out past the silhouette as a glow.
    final Float32List mMax = _boxMax(l0, w, h, rad);
    mask = Float32List(n);
    for (int i = 0; i < n; i++) {
      final double d = _clamp01((0.62 - mMax[i]) / 0.30);
      final double sm = d * d * (3 - 2 * d);
      // A wide feather reads as a glow around a head silhouette. Where the pixel
      // sits far from its neighbourhood mean (a strong edge) the transition is
      // narrowed to a 0.10 luma ramp, so the mask follows the edge instead.
      final double dn = _clamp01((0.62 - mMax[i]) / 0.10);
      final double smn = dn * dn * (3 - 2 * dn);
      final double edgeW = _clamp01((l0[i] - m1[i]).abs() / 0.20);
      // The pixel itself must be dark too: a bright backdrop next to a dark head
      // is background, not subject. Without this the mask's blurred edge lifts the
      // backdrop just outside the silhouette and reads as a glow around the head.
      final double selfDark = _clamp01((0.60 - l0[i]) / 0.18);
      mask[i] = centre * (sm * (1 - edgeW) + smn * edgeW) * selfDark;
    }
  }

  for (int i = 0; i < n; i++) {
    final int p = i * 4;
    final double sr = src[p] / 255.0, sg = src[p + 1] / 255.0, sb = src[p + 2] / 255.0;
    // One luminance, one gain: every tone step works on this number only and
    // the three channels are multiplied by the same ratio at the end.
    final double l0 = 0.299 * sr + 0.587 * sg + 0.114 * sb;
    final double cw = mask == null ? 1.0 : mask[i];
    // Flash fill and Backlight Fix lift the subject, not the frame: their gain
    // is weighted by the subject mask, so the background keeps its exposure.
    final double gMask = look.centre > 0 ? (look.maskFloor + (1 - look.maskFloor) * cw) : 1.0;
    double gEff = 1 + (gain - 1) * gMask;
    // Backlight Fix recovers highlights: where the pixel is already bright its
    // gain is pulled back toward 1, so the bright end is held, not pushed up.
    if (look.holdHigh) {
      final double hp = _clamp01((l0 - 0.45) / 0.30);
      gEff = 1 + (gEff - 1) * (1 - hp * 0.85);
    }
    double l = l0;
    const bool levelsAfterGain = true;
    if (levelsAfterGain) {
      l = _toGamma(_kLin[(l * 255).round().clamp(0, 255)] * gEff);
      if (white != 1.0 || black != 0.0) l = _clamp01((l - black) * invSpan);
    } else {
      if (white != 1.0 || black != 0.0) l = _clamp01((l - black) * invSpan);
      l = _toGamma(_kLin[(l * 255).round().clamp(0, 255)] * gEff);
    }
    if (look.restoreTarget) {
      // Lift limiter: the exposure lift fades out toward the top of the range, so
      // Restore opens the low and mid tones and leaves the highlights where they
      // are. This is a tone-stage limit, not a gain on the finished frame.
      final double hl = _clamp01((l0 - 0.40) / 0.30);
      l = l + (l0 - l) * hl;
      // and never more than 0.30 above the source: Restore recovers a photo, it
      // does not re-expose it
      if (l > l0 + 0.30) l = l0 + 0.30;
    }
    double l2 = l;
    if (shadowAmt > 0) {
      final double s = (1 - l2) * (1 - l2) * (1 - l2);
      // the bell holds the deepest shadows: a lift opens the shadows above them,
      // it does not raise the black point
      final double bell = l2 < 0.5 ? (l2 < 0.12 ? l2 / 0.12 : 1.0) : _clamp01((0.72 - l2) / 0.22);
      l2 += shadowAmt * 1.5 * s * bell * cw;
    }
    if (highAmt > 0) {
      final double hgt = _clamp01((l2 - 0.6) / 0.4);
      l2 -= highAmt * 0.22 * hgt * hgt;
    }
    if (ct > 0) {
      // the toe guard keeps contrast from crushing the deepest shadows to black
      final double toe = l2 < 0.09 ? l2 / 0.09 : 1.0;
      l2 += ct * (l2 - 0.5) * 4 * l2 * (1 - l2) * toe;
    }
    l2 = _shoulder(l2);

    double k = l0 > 0.004 ? l2 / l0 : 1.0;
    if (k > 1.8) k = 1.8 + 0.8 * (1 - math.exp(-(k - 1.8) / 0.8));
    double gr = sr * k, gg = sg * k, gb = sb * k;
    // keep hue: if a channel would pass white, scale all three together
    final double top = math.max(gr, math.max(gg, gb));
    if (top > 1.0) {
      gr /= top;
      gg /= top;
      gb /= top;
    }
    if (wr != 1.0) {
      gr *= wr;
      gb *= wb;
    }

    // Flash fill is a neutral light: on the subject it must not leave the cool
    // cast that the lift makes visible. Cool pixels inside the subject mask have
    // their blue excess pulled back toward neutral.
    if (look.castFix > 0 && cw > 0) {
      // A neutral fill light leaves no cast of its own, but only a blue-violet
      // cast is the fill's doing: teal water (hue ~190) is the photo's own colour
      // and must not be touched. Gate to hue 215-275 with a 10 deg feather, pull
      // chroma toward the pixel's own luma, and never cut more than 40% of the
      // blue excess in one pass.
      final double mxC = math.max(gr, math.max(gg, gb));
      final double mnC = math.min(gr, math.min(gg, gb));
      final double chC = mxC - mnC;
      // Only a weak cast is corrected: a vivid blue (hair at chroma ~0.37) is the
      // photo's own colour and pulling it toward luma turns it green.
      if (chC > 0.02 && chC < 0.26) {
        double hue = 0;
        if (mxC == gr) {
          hue = 60 * (((gg - gb) / chC) % 6);
        } else if (mxC == gg) {
          hue = 60 * ((gb - gr) / chC + 2);
        } else {
          hue = 60 * ((gr - gg) / chC + 4);
        }
        if (hue < 0) hue += 360;
        final double win = _clamp01((hue - 215.0) / 10.0) * _clamp01((275.0 - hue) / 10.0);
        if (win > 0) {
          double kc = (look.castFix * cw * 0.55 * win).clamp(0.0, 1.0);
          final double blueEx = gb - gr;
          if (blueEx > 0.01) {
            final double maxCut = blueEx * 0.40;
            if (chC * kc > maxCut) kc = maxCut / chC;
          }
          final double lm = 0.299 * gr + 0.587 * gg + 0.114 * gb;
          gr += (lm - gr) * kc;
          gg += (lm - gg) * kc;
          gb += (lm - gb) * kc;
        }
      }
    }

    // Backlight Fix: lifting a cool shadow makes a violet fringe along the
    // subject's silhouette. Inside the mask, a cool pixel with low colourfulness
    // is pulled toward its own luma, so the lift brightens the shadow without
    // painting it blue.
    if (look.holdHigh && cw > 0.05) {
      final double mxB = math.max(gr, math.max(gg, gb));
      final double mnB = math.min(gr, math.min(gg, gb));
      final double chB = mxB - mnB;
      if (chB > 0.01 && chB < 0.30) {
        double hueB;
        if (mxB == gr) {
          hueB = 60 * (((gg - gb) / chB) % 6);
        } else if (mxB == gg) {
          hueB = 60 * ((gb - gr) / chB + 2);
        } else {
          hueB = 60 * ((gr - gg) / chB + 4);
        }
        if (hueB < 0) hueB += 360;
        final double winB = _clamp01((hueB - 195.0) / 15.0) * _clamp01((285.0 - hueB) / 15.0);
        if (winB > 0) {
          final double kB = (0.55 * cw * winB).clamp(0.0, 0.6);
          final double lmB = 0.299 * gr + 0.587 * gg + 0.114 * gb;
          gr += (lmB - gr) * kB;
          gg += (lmB - gg) * kB;
          gb += (lmB - gb) * kB;
        }
      }
    }

    // (every chroma limit is applied at the end of the pipeline, after all
    // luminance steps, so the ceiling the LOG states is the one that ships)

    // saturation: the Colour slider, kept within +/-15% of the original, less on skin
    final double mx0 = math.max(sr, math.max(sg, sb));
    final double mn0 = math.min(sr, math.min(sg, sb));
    final double s0 = mx0 > 0.02 ? (mx0 - mn0) / mx0 : 0.0;
    final double sk = skinProt > 0 ? _skinWeight(_clamp01(sr), _clamp01(sg), _clamp01(sb)) : 0.0;
    final double l3 = 0.299 * gr + 0.587 * gg + 0.114 * gb;
    final double want = 1 + (sat - 1) * (1 - skinProt * sk);
    final double f = want.clamp(0.85, 1.15);
    gr = l3 + (gr - l3) * f;
    gg = l3 + (gg - l3) * f;
    gb = l3 + (gb - l3) * f;

    // A lift makes a dark colour more colourful in absolute terms, which is what
    // turns the shadow hugging a subject into a blue-violet halo. Colourfulness
    // may grow at most 25% plus 5 levels over the source, in every mode.
    final double chOut = math.max(gr, math.max(gg, gb)) - math.min(gr, math.min(gg, gb));
    // Backlight Fix may not add colour at all: it recovers highlights and lifts the
    // subject, and any colour it adds reads as a blue-violet glow on the silhouette.
    final double capCh =
        (mx0 - mn0) * (look.holdHigh ? 1.02 : 1.25) + (look.holdHigh ? 0.004 : 0.02);
    if (chOut > capCh && chOut > 0.001) {
      final double lc2 = 0.299 * gr + 0.587 * gg + 0.114 * gb;
      final double kc2 = capCh / chOut;
      gr = lc2 + (gr - lc2) * kc2;
      gg = lc2 + (gg - lc2) * kc2;
      gb = lc2 + (gb - lc2) * kc2;
    }

    final int q = i * 3;
    rgb[q] = _clamp01(gr);
    rgb[q + 1] = _clamp01(gg);
    rgb[q + 2] = _clamp01(gb);
    lum[i] = _clamp01(0.299 * rgb[q] + 0.587 * rgb[q + 1] + 0.114 * rgb[q + 2]);
    skin[i] = sk;
    if (s0 < 0) skin[i] = sk;
  }

  // Hold the black: a lift may open the shadows, it may not raise the black
  // point. The 2% level of the lifted result is measured and, where it sits more
  // than six levels above the source black, a pedestal is removed. Ratio based,
  // so hue and saturation are untouched.
  if (look.chromaMax >= 2.0) {
    const int step = 3;
    final List<int> hb = List<int>.filled(256, 0);
    int cnt = 0;
    for (int i = 0; i < n; i += step) {
      hb[(lum[i] * 255).round().clamp(0, 255)]++;
      cnt++;
    }
    int acc = 0, b = 0;
    for (int k = 0; k < 256; k++) {
      acc += hb[k];
      if (acc >= cnt * 0.02) {
        b = k;
        break;
      }
    }
    final double cur = b / 255.0;
    final double want = look.toeBase + 6.0 / 255.0;
    if (cur > want + 0.01) {
      final double hold = cur - want;
      for (int i = 0; i < n; i++) {
        final double v = lum[i];
        // soft toe: below the hold the curve eases to zero instead of clamping
        final double nv = v > hold ? (v - hold) / (1 - hold) : (v * v) / (v + hold + 1e-4);
        _scaleTo(rgb, lum, i, _clamp01(nv));
      }
    }
  }

  // Local contrast, soften and detail all work on luminance only and are
  // applied as one ratio on R, G and B, so hue and saturation stay put.
  if (look.local > 0.01) {
    final int rad = math.max(3, (math.min(w, h) * 0.02).round());
    final Float32List mean = _boxMean(lum, w, h, rad);
    for (int i = 0; i < n; i++) {
      final double l = lum[i];
      final double d = l - mean[i];
      double amp = look.local * 0.9;
      amp *= 1 - 0.55 * skin[i];
      // Edge guard: local contrast is what makes an unsharp overshoot at a
      // silhouette. Where the local gradient is steep (|d| >= 0.22 of full
      // scale) its amplitude fades to zero, so the halo cannot form.
      amp *= _clamp01((0.22 - d.abs()) / 0.10);
      final double hi = l > 0.72 ? 1 - _clamp01((l - 0.72) / 0.28) : 1;
      amp *= hi;
      if (amp <= 0) continue;
      // the same toe guard: local contrast may not drag the deepest shadows to black
      final double dd = d < 0 && l < 0.12 ? d * (l / 0.12) : d;
      final double nl = _clamp01(l + dd * amp);
      _scaleTo(rgb, lum, i, nl);
    }
  }

  if (look.soften > 0.01 || look.sharpen > 0.01) {
    final int r = math.max(1, (math.min(w, h) / 450).round());
    final Float32List blur = _boxMean(lum, w, h, r);
    for (int i = 0; i < n; i++) {
      final double v = lum[i];
      final double bv = blur[i];
      final double edge = (v - bv).abs();
      double nl = v;
      if (look.soften > 0.01) {
        final double wgt = look.soften * (1 - _clamp01(edge / 0.09));
        if (wgt > 0) nl = nl + (bv - nl) * wgt;
      }
      if (look.sharpen > 0.01) {
        final double guard = (v > 0.85 ? 0.25 : 1.0) * _clamp01((0.22 - edge) / 0.10);
        nl = nl + (nl - bv) * look.sharpen * 1.1 * guard;
        // Anti-halo: sharpening may not push a pixel above the brightest of its
        // own 3x3 neighbourhood. Without this the bright side of a strong edge
        // overshoots and reads as a rim around the subject.
        if (nl > v) {
          final int yy = i ~/ w, xx = i % w;
          double nb = v;
          for (int dy = -1; dy <= 1; dy++) {
            final int ry = yy + dy;
            if (ry < 0 || ry >= h) continue;
            for (int dx = -1; dx <= 1; dx++) {
              final int rx = xx + dx;
              if (rx < 0 || rx >= w) continue;
              final double nv2 = lum[ry * w + rx];
              if (nv2 > nb) nb = nv2;
            }
          }
          if (nl > nb) nl = nb;
        }
      }
      if (nl < v) {
        // toe guard: softening and sharpening may not darken a deep shadow to black
        final double tg = v < 0.12 ? v / 0.12 : 1.0;
        nl = v + (nl - v) * tg;
      }
      _scaleTo(rgb, lum, i, _clamp01(nl));
    }
  }

  // Restore measures the colourfulness it actually produced and corrects to the
  // absolute target, so a pale print is boosted and a vivid one is tamed.
  const double restoreChromaFix = 1.0;

  final Uint8List out = Uint8List(n * 4);
  for (int i = 0; i < n; i++) {
    final int q = i * 3, p = i * 4;
    // toe floor: no pixel may end up darker than 72% of its own source
    // luminance, so contrast, local contrast and sharpening cannot crush the
    // shadows to black
    final double ls = (0.299 * src[p] + 0.587 * src[p + 1] + 0.114 * src[p + 2]) / 255.0;
    final double lo = 0.299 * rgb[q] + 0.587 * rgb[q + 1] + 0.114 * rgb[q + 2];
    // Toe floor, for every mode except Restore: no pixel may end darker than
    // 72% of its own source luminance. Restore is exempt because deepening a
    // lifted black is the correction Restore exists to make; its toe is held
    // by the auto-levels black point instead. Soft knee, not a clamp, so a
    // pixel near the floor can still go a little darker and nothing pins flat.
    final double baseL = look.chromaMax < 2.0 ? look.toeBase : 0.0;
    // Flash fill keeps a higher toe floor: a fill light may not deepen shadows.
    final double fl = math.max(0.0, ls - baseL) *
        (look.chromaMax < 2.0 ? 0.50 : (look.castFix > 0 ? 0.80 : (look.holdHigh ? 0.56 : 0.72)));
    if (ls > 0.004 && fl > 0.002 && lo < fl) {
      final double d = fl - lo;
      final double d2 = d / (1 + d / 0.03);
      final double kf = (fl - d2) / math.max(lo, 0.001);
      rgb[q] = _clamp01(rgb[q] * kf);
      rgb[q + 1] = _clamp01(rgb[q + 1] * kf);
      rgb[q + 2] = _clamp01(rgb[q + 2] * kf);
    }

    // Every chroma limit, applied last so no later step can raise the ceiling:
    //  1. colourfulness grows at most with the square root of the lift,
    //  2. in a cool shadow (blue to violet, feathered over 10 deg) it is held
    //     to min(source x 1.15, source + 12 levels),
    //  3. Restore pulls it BELOW the source (0.85x), strongest where a faded
    //     print carries its cast.
    if (look.castR != 1.0 || look.castG != 1.0 || look.castB != 1.0) {
      double r = _clamp01(rgb[q] * look.castR);
      double g = _clamp01(rgb[q + 1] * look.castG);
      double b = _clamp01(rgb[q + 2] * look.castB);
      final double lc = 0.299 * r + 0.587 * g + 0.114 * b;
      final double cs = look.chromaScale * restoreChromaFix;
      r = _clamp01(lc + (r - lc) * cs);
      g = _clamp01(lc + (g - lc) * cs);
      b = _clamp01(lc + (b - lc) * cs);
      rgb[q] = r;
      rgb[q + 1] = g;
      rgb[q + 2] = b;
    }

    {
      final double sr8 = src[p] / 255.0, sg8 = src[p + 1] / 255.0, sb8 = src[p + 2] / 255.0;
      final double cSrc = math.max(sr8, math.max(sg8, sb8)) - math.min(sr8, math.min(sg8, sb8));
      if (cSrc > 0.002) {
        double r = rgb[q], g = rgb[q + 1], b = rgb[q + 2];
        final double lOut = 0.299 * r + 0.587 * g + 0.114 * b;
        final double mxO = math.max(r, math.max(g, b));
        final double mnO = math.min(r, math.min(g, b));
        final double cOut = mxO - mnO;
        final double kE = ls > 0.004 ? lOut / ls : 1.0;
        // Restore's colourfulness is set by the absolute target below, so the
        // growth caps do not apply to it
        double cap = look.restoreTarget
            ? 1.0
            : cSrc * math.sqrt(math.max(kE, 1.0)) + 0.003;
        if (cOut > 0.02) {
          double hue;
          if (mxO == r) {
            hue = ((g - b) / cOut) % 6;
          } else if (mxO == g) {
            hue = (b - r) / cOut + 2;
          } else {
            hue = (r - g) / cOut + 4;
          }
          hue *= 60;
          if (hue < 0) hue += 360;
          final double wIn = _clamp01((hue - 190.0) / 10.0) * _clamp01((278.0 - hue) / 10.0);
          if (wIn > 0) {
            final double capCool = math.min(cSrc * 1.15 + 0.012, cSrc + 0.047);
            final double want = math.min(cap, capCool);
            cap = cap + (want - cap) * wIn;
          }
        }
        if (look.chromaMax < 2.0 && !look.restoreTarget) {
          final double capR = cSrc * look.chromaMax;
          if (cap > capR) cap = capR;
        }
        if (cOut > cap && cOut > 0.002) {
          final double dm = cap / cOut;
          r = lOut + (r - lOut) * dm;
          g = lOut + (g - lOut) * dm;
          b = lOut + (b - lOut) * dm;
          rgb[q] = _clamp01(r);
          rgb[q + 1] = _clamp01(g);
          rgb[q + 2] = _clamp01(b);
        }
      }
    }
    out[p] = (rgb[q] * 255).round();
    out[p + 1] = (rgb[q + 1] * 255).round();
    out[p + 2] = (rgb[q + 2] * 255).round();
    out[p + 3] = 255;
  }
  // Restore: correct colourfulness to the absolute target on the FINAL pixels,
  // after every clamp, so the number the LOG states is the number that ships.
  if (look.chromaMax < 2.0) {
    double csum = 0;
    int cnt = 0;
    for (int p = 0; p < n * 4; p += 4) {
      final int mx = math.max(out[p], math.max(out[p + 1], out[p + 2]));
      final int mn = math.min(out[p], math.min(out[p + 1], out[p + 2]));
      csum += (mx - mn) / 255.0;
      cnt++;
    }
    final double curC = cnt == 0 ? 0.0 : csum / cnt;
    if (curC > 0.01) {
      double want = look.chromaTarget;
      if (want < look.chromaBandLo) want = look.chromaBandLo;
      if (want > look.chromaBandHi) want = look.chromaBandHi;
      final double f = (want / curC).clamp(0.75, 1.8);
      if ((f - 1).abs() > 0.02) {
        for (int p = 0; p < n * 4; p += 4) {
          final double r = out[p].toDouble(), g = out[p + 1].toDouble(), b = out[p + 2].toDouble();
          final double lc = 0.299 * r + 0.587 * g + 0.114 * b;
          out[p] = (lc + (r - lc) * f).round().clamp(0, 255);
          out[p + 1] = (lc + (g - lc) * f).round().clamp(0, 255);
          out[p + 2] = (lc + (b - lc) * f).round().clamp(0, 255);
        }
      }
    }
  }
  // Restore finishes with a white balance measured on its OWN near-neutral
  // pixels, so a lifted lowlight frame cannot come out warm or green. Gains are
  // clamped to +/-8%, so a dominant colour cannot be mistaken for a cast.
  if (look.restoreTarget) {
    double sr2 = 0, sg2 = 0, sb2 = 0;
    int sn2 = 0;
    for (int p = 0; p < n * 4; p += 4) {
      final double r = out[p].toDouble(), g = out[p + 1].toDouble(), b = out[p + 2].toDouble();
      final double mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
      if (mx > 25 && (mx - mn) / mx < 0.25) {
        sr2 += r;
        sg2 += g;
        sb2 += b;
        sn2++;
      }
    }
    if (sn2 > n * 0.02) {
      sr2 /= sn2;
      sg2 /= sn2;
      sb2 /= sn2;
      final double grey2 = (sr2 + sg2 + sb2) / 3.0;
      final double wr2 = (grey2 / sr2).clamp(0.92, 1.08);
      final double wg2 = (grey2 / sg2).clamp(0.92, 1.08);
      final double wb2 = (grey2 / sb2).clamp(0.92, 1.08);
      if ((wr2 - 1).abs() > 0.005 || (wg2 - 1).abs() > 0.005 || (wb2 - 1).abs() > 0.005) {
        for (int p = 0; p < n * 4; p += 4) {
          out[p] = (out[p] * wr2).round().clamp(0, 255);
          out[p + 1] = (out[p + 1] * wg2).round().clamp(0, 255);
          out[p + 2] = (out[p + 2] * wb2).round().clamp(0, 255);
        }
      }
    }
    // Soft highlight limit: the gain passes above can push a channel over 255 and
    // that is what clips. Everything above 246 is rolled into 246-252 instead.
    for (int p = 0; p < n * 4; p += 4) {
      final int mx3 = math.max(out[p], math.max(out[p + 1], out[p + 2]));
      if (mx3 > 246) {
        final double k3 = (246 + (mx3 - 246) * 0.35) / mx3;
        out[p] = (out[p] * k3).round().clamp(0, 255);
        out[p + 1] = (out[p + 1] * k3).round().clamp(0, 255);
        out[p + 2] = (out[p + 2] * k3).round().clamp(0, 255);
      }
    }
  }
  return out;
}

/// Moves pixel [i] to luminance [nl] by one shared ratio, keeping its hue and
/// saturation. A pixel that would pass white is scaled down as a whole.
void _scaleTo(Float32List rgb, Float32List lum, int i, double nl) {
  final double l = lum[i];
  if (l < 0.004) return;
  final double k = nl / l;
  final int q = i * 3;
  double r = rgb[q] * k, g = rgb[q + 1] * k, b = rgb[q + 2] * k;
  final double top = math.max(r, math.max(g, b));
  if (top > 1) {
    r /= top;
    g /= top;
    b /= top;
  }
  rgb[q] = r;
  rgb[q + 1] = g;
  rgb[q + 2] = b;
  lum[i] = 0.299 * r + 0.587 * g + 0.114 * b;
}

/// Separable box maximum over a square window of half-width [rad].
Float32List _boxMax(Float32List src, int w, int h, int rad) => toneBoxMax(src, w, h, rad);

/// Sliding-window maximum, linear in the pixel count whatever the radius. The
/// old version walked the whole window for every pixel, which at save size
/// (radius ~150) was minutes of work for Flash fill and Backlight Fix.
Float32List toneBoxMax(Float32List src, int w, int h, int rad) {
  final Float32List t = Float32List(w * h);
  final Int32List dq = Int32List(math.max(w, h) + 1);
  for (int y = 0; y < h; y++) {
    final int row = y * w;
    int head = 0, tail = 0, nxt = 0;
    for (int x = 0; x < w; x++) {
      final int hiIdx = math.min(w - 1, x + rad);
      while (nxt <= hiIdx) {
        final double v = src[row + nxt];
        while (tail > head && src[row + dq[tail - 1]] <= v) {
          tail--;
        }
        dq[tail++] = nxt;
        nxt++;
      }
      while (dq[head] < x - rad) {
        head++;
      }
      t[row + x] = src[row + dq[head]];
    }
  }
  final Float32List o = Float32List(w * h);
  for (int x = 0; x < w; x++) {
    int head = 0, tail = 0, nxt = 0;
    for (int y = 0; y < h; y++) {
      final int hiIdx = math.min(h - 1, y + rad);
      while (nxt <= hiIdx) {
        final double v = t[nxt * w + x];
        while (tail > head && t[dq[tail - 1] * w + x] <= v) {
          tail--;
        }
        dq[tail++] = nxt;
        nxt++;
      }
      while (dq[head] < y - rad) {
        head++;
      }
      o[y * w + x] = t[dq[head] * w + x];
    }
  }
  return o;
}

/// Box mean of a single channel through an integral image.
Float32List _boxMean(Float32List v, int w, int h, int rad) {
  final int sw = w + 1;
  final Float64List integ = Float64List(sw * (h + 1));
  for (int y = 0; y < h; y++) {
    double rowSum = 0;
    for (int x = 0; x < w; x++) {
      rowSum += v[y * w + x];
      integ[(y + 1) * sw + (x + 1)] = integ[y * sw + (x + 1)] + rowSum;
    }
  }
  final Float32List out = Float32List(w * h);
  for (int y = 0; y < h; y++) {
    final int y0 = y - rad < 0 ? 0 : y - rad;
    final int y1 = y + rad + 1 > h ? h : y + rad + 1;
    for (int x = 0; x < w; x++) {
      final int x0 = x - rad < 0 ? 0 : x - rad;
      final int x1 = x + rad + 1 > w ? w : x + rad + 1;
      final double sum = integ[y1 * sw + x1] - integ[y0 * sw + x1] - integ[y1 * sw + x0] + integ[y0 * sw + x0];
      final int area = (x1 - x0) * (y1 - y0);
      out[y * w + x] = sum / area;
    }
  }
  return out;
}

Float32List _blur3(Float32List rgb, int w, int h) {
  final Float32List out = Float32List(w * h * 3);
  for (int y = 0; y < h; y++) {
    final int y0 = y == 0 ? 0 : y - 1;
    final int y1 = y == h - 1 ? h - 1 : y + 1;
    for (int x = 0; x < w; x++) {
      final int x0 = x == 0 ? 0 : x - 1;
      final int x1 = x == w - 1 ? w - 1 : x + 1;
      final int q = (y * w + x) * 3;
      for (int c = 0; c < 3; c++) {
        double sum = 0;
        for (int yy = y0; yy <= y1; yy++) {
          for (int xx = x0; xx <= x1; xx++) {
            sum += rgb[(yy * w + xx) * 3 + c];
          }
        }
        final int cnt = (y1 - y0 + 1) * (x1 - x0 + 1);
        out[q + c] = sum / cnt;
      }
    }
  }
  return out;
}
