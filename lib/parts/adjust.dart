part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* Adjustments: light, contrast, colour, warmth, vignette     */
/* ------------------------------------------------------------------ */

class AdjustmentsScreen extends StatefulWidget {
  final Variant variant;
  final PhotoRef? photo;
  const AdjustmentsScreen({super.key, required this.variant, this.photo});

  @override
  State<AdjustmentsScreen> createState() => _AdjustmentsScreenState();
}

class _AdjustmentsScreenState extends State<AdjustmentsScreen> with Undoable<AdjustmentsScreen> {
  final GlobalKey _shot = GlobalKey();
  late PhotoRef _photo = widget.photo ?? const PhotoRef.empty();
  double _aspect = 3 / 4;
  Uint8List? _result;
  bool _busy = false;
  bool _saving = false;
  bool _showOriginal = false;
  Timer? _deb;
  // bumped whenever the photo changes, so a render still running for the old
  // photo cannot land on the new one
  int _photoGen = 0;
  double _brightness = 0;
  double _contrast = 1;
  double _saturation = 1;
  double _warmth = 0;
  double _vignette = 0;
  double _clarity = 0;
  double _fade = 0;
  // The values as of the last load or save: dirty means the picture is different
  // right now, not that an undo step exists.
  List<double> _snap = <double>[0, 1, 1, 0, 0, 0, 0];
  List<double> get _now => <double>[_brightness, _contrast, _saturation, _warmth, _vignette, _clarity, _fade];
  bool get _dirtyVsSaved {
    for (int i = 0; i < 7; i++) {
      if ((_now[i] - _snap[i]).abs() > 0.001) return true;
    }
    return false;
  }
  void _markSaved() {
    if (!mounted) return;
    setState(() => _snap = _now);
  }


  @override
  void initState() {
    super.initState();
    savedTick.addListener(_markSaved);
    // dev deep link: ?adj=1 opens the screen with non-default values
    if (Uri.base.queryParameters['adj'] == '1') {
      _brightness = 0.18;
      _contrast = 1.3;
      _saturation = 1.4;
      _warmth = 0.35;
      _vignette = 0.45;
    }
    final Map<String, String> q = Uri.base.queryParameters;
    final double? pc = double.tryParse(q['adjc'] ?? '');
    final double? ps = double.tryParse(q['adjs'] ?? '');
    final double? pb = double.tryParse(q['adjb'] ?? '');
    final double? pw = double.tryParse(q['adjw'] ?? '');
    final double? pv = double.tryParse(q['adjv'] ?? '');
    final bool devSet = pc != null || ps != null || pb != null || pw != null || pv != null;
    if (pc != null) _contrast = pc.clamp(0.7, 1.3);
    if (ps != null) _saturation = ps.clamp(0.3, 1.4);
    if (pb != null) _brightness = pb.clamp(-0.35, 0.35);
    if (pw != null) _warmth = pw.clamp(-1.0, 1.0);
    if (pv != null) _vignette = pv.clamp(0.0, 0.7);
    if (_photo.isEmpty) {
      defaultPhoto().then((PhotoRef p) {
        if (!mounted) return;
        setState(() => _photo = p);
        _readAspect(p);
        if (devSet) _kick();
      });
    } else if (devSet) {
      _kick();
    }
  }

  @override
  void dispose() {
    savedTick.removeListener(_markSaved);
    _deb?.cancel();
    super.dispose();
  }

  void _kick() {
    _deb?.cancel();
    _deb = Timer(const Duration(milliseconds: 140), _apply);
  }

  /// Soft shoulder: keeps the top of the range from turning into flat white.
  static double _knee(double v) {
    const double t = 0.80;
    if (v <= t) return v;
    return t + (1 - t) * (1 - math.exp(-(v - t) / (1 - t)));
  }

  Future<void> _apply() async {
    if (_busy) {
      _kick();
      return;
    }
    final int pg = _photoGen;
    final Stopwatch swA = Stopwatch()..start();
    final Uint8List? b = await _render(previewLongSide(context));
    debugPrint('speed adjust-preview-ms ${swA.elapsedMilliseconds}');
    if (!mounted || pg != _photoGen) return;
    if (b != null) setState(() => _result = b);
  }

  /// Save path: same maths, run on the original pixels at full size.
  Future<Uint8List?> _export() async {
    if (mounted) setState(() => _saving = true);
    final Stopwatch sw = Stopwatch()..start();
    try {
      // full size first, exactly as before; the 2400 attempt is the memory
      // fallback only, and the user is told when it is used.
      final Uint8List? full = await _render(1 << 30, save: true);
      if (full != null) return full;
      final Uint8List? small = await _render(2400, save: true);
      if (small != null) await noteSaveSize(_photo.bytes, 2400);
      return small;
    } finally {
      debugPrint('adjust-export-ms ${sw.elapsedMilliseconds}');
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<Uint8List?> _render(int maxSide, {bool save = false}) async {
    if (_photo.isEmpty) return null;
    _busy = true;
    try {
      final Uint8List bytes = _photo.bytes ?? await fetchBytes(_photo.url!);
      final ui.Size dims0 = await imageDimsOf(bytes);
      final int w0 = dims0.width.round(), h0 = dims0.height.round();
      final int longSide = w0 > h0 ? w0 : h0;
      final double sc = longSide > maxSide ? maxSide / longSide : 1.0;
      final int w = (w0 * sc).round(), h = (h0 * sc).round();
      debugPrint('adjust ${save ? 'SAVE' : 'preview'} render source ${w0}x$h0 -> $w x $h (maxSide ${maxSide > (1 << 29) ? 'full' : '$maxSide'})');
      final ui.Codec codec = await ui.instantiateImageCodec(bytes, targetWidth: w, targetHeight: h);
      final ui.FrameInfo fi = await codec.getNextFrame();
      final ByteData? bd = await fi.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bd == null) throw StateError('decode failed');
      final Uint8List px = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
      // Optional 3x3 unsharp-mask clarity pass on luminance before tone mapping.
      Uint8List? lumSnap;
      if (_clarity > 0.01) {
        lumSnap = Uint8List(w * h);
        for (int i = 0; i < w * h; i++) {
          final int p = i * 4;
          lumSnap[i] = ((px[p] * 54 + px[p + 1] * 183 + px[p + 2] * 19) >> 8).clamp(0, 255);
        }
      }
      // each pixel is read before it is written, so the result goes back into
      // the same buffer: no second full-size copy (about 27 MB at 6.8 MP)
      final Uint8List out = px;
      final double cEff = 1 + (_contrast - 1) * 0.75;
      final double sBase = 1 + (_saturation - 1) * 0.30;
      final double bAdd = _brightness * 0.20;
      final double warm = _warmth * 0.04;
      final double fadeAmt = _fade * 0.45;
      final double clarityAmt = _clarity * 0.85;
      // how dark is the photo? the shadow lift scales with need, so an already
      // bright photo keeps its contrast instead of washing out
      double meanSum = 0;
      int meanN = 0;
      for (int i = 0; i < w * h; i += 5) {
        final int p = i * 4;
        final double mr = px[p] / 255.0 * (1 + warm);
        final double mg = px[p + 1] / 255.0;
        final double mb = px[p + 2] / 255.0 * (1 - warm);
        meanSum += 0.2126 * mr + 0.7152 * mg + 0.0722 * mb;
        meanN++;
      }
      final double meanL = meanN == 0 ? 0.5 : meanSum / meanN;
      final double gk = 1.2 * ((0.55 - meanL) / 0.35).clamp(0.15, 1.0);
      // positive brightness also opens the shadows with an exposure-style gamma,
      // so a dark photo lifts for real instead of only nudging mid-tones
      final double gam = _brightness > 0 ? 1.0 / (1.0 + _brightness * gk) : 1.0;
      final double cx = (w - 1) / 2, cy = (h - 1) / 2;
      final double maxR = math.sqrt(cx * cx + cy * cy);
      // pivot contrast on the photo's own mid-tone (after warmth and gamma, the
      // same light the main pass sees) so a dark photo opens up instead of crushing
      final List<int> hist = List<int>.filled(64, 0);
      int seen = 0;
      for (int i = 0; i < w * h; i += 5) {
        final int p = i * 4;
        double sr = px[p] / 255.0, sg = px[p + 1] / 255.0, sb = px[p + 2] / 255.0;
        sr *= (1 + warm);
        sb *= (1 - warm);
        if (gam != 1.0) {
          sr = math.pow(sr < 0 ? 0 : sr, gam).toDouble();
          sg = math.pow(sg < 0 ? 0 : sg, gam).toDouble();
          sb = math.pow(sb < 0 ? 0 : sb, gam).toDouble();
        }
        final int l = ((0.2126 * sr + 0.7152 * sg + 0.0722 * sb) * 63).round().clamp(0, 63);
        hist[l]++;
        seen++;
      }
      int acc = 0, med = 32;
      for (int i = 0; i < 64; i++) {
        acc += hist[i];
        if (acc * 2 >= seen) {
          med = i;
          break;
        }
      }
      final double pivot = (med + 0.5) / 64;
      // gamma through byte LUTs so the main loop does no per-pixel pow()
      final List<double> lutR = List<double>.filled(256, 0);
      final List<double> lutG = List<double>.filled(256, 0);
      final List<double> lutB = List<double>.filled(256, 0);
      for (int i = 0; i < 256; i++) {
        final double v = i / 255.0;
        if (gam != 1.0) {
          lutR[i] = math.pow((v * (1 + warm)).clamp(0.0, 1.0), gam).toDouble();
          lutG[i] = math.pow(v, gam).toDouble();
          lutB[i] = math.pow((v * (1 - warm)).clamp(0.0, 1.0), gam).toDouble();
        } else {
          lutR[i] = v * (1 + warm);
          lutG[i] = v;
          lutB[i] = v * (1 - warm);
        }
      }
      for (int y = 0; y < h; y++) {
        if (y % 64 == 63) await Future<void>.delayed(Duration.zero);
        for (int x = 0; x < w; x++) {
          final int p = (y * w + x) * 4;
          double r = lutR[px[p]], g = lutG[px[p + 1]], b = lutB[px[p + 2]];
          final double l0 = 0.2126 * r + 0.7152 * g + 0.0722 * b;
          // highlight-protected brightness: the flat add fades out on bright
          // pixels so max brightness lifts shadows without washing the photo
          final double sw = 1 - l0.clamp(0.0, 1.0);
          final double ba = bAdd * sw * sw;
          r = (r + ba - pivot) * cEff + pivot;
          g = (g + ba - pivot) * cEff + pivot;
          b = (b + ba - pivot) * cEff + pivot;
          final double l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
          // keep hue natural where the photo is already bright (skin, sky)
          final double sEff = 1 + (sBase - 1) * (1 - 0.6 * l.clamp(0.0, 1.0));
          r = l + (r - l) * sEff;
          g = l + (g - l) * sEff;
          b = l + (b - l) * sEff;
          // shoulder on brightness, not per channel, so hue is preserved
          final double lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
          if (lum > 0.74) {
            final double k = _knee(lum) / lum;
            r *= k;
            g *= k;
            b *= k;
          }
          // then cap the strongest channel so no single channel burns out
          final double mx = math.max(r, math.max(g, b));
          if (mx > 0.93) {
            final double target = 0.93 + 0.05 * (1 - math.exp(-(mx - 0.93) / 0.05));
            final double k2 = target / mx;
            r *= k2;
            g *= k2;
            b *= k2;
          }
          if (_vignette > 0) {
            final double dx = x - cx, dy = y - cy;
            final double d = math.sqrt(dx * dx + dy * dy) / maxR;
            final double f = 1 - _vignette * 0.35 * math.pow(d, 2.4).toDouble();
            r *= f;
            g *= f;
            b *= f;
          }
          if (lumSnap != null && x > 0 && x < w - 1 && y > 0 && y < h - 1) {
            final int idx = y * w + x;
            final int avg = (lumSnap[idx - 1] +
                    lumSnap[idx + 1] +
                    lumSnap[idx - w] +
                    lumSnap[idx + w]) >>
                2;
            final double delta = (lumSnap[idx] - avg) / 255.0 * clarityAmt;
            r += delta;
            g += delta;
            b += delta;
          }
          if (fadeAmt > 0) {
            r = fadeAmt + r * (1 - fadeAmt);
            g = fadeAmt + g * (1 - fadeAmt);
            b = fadeAmt + b * (1 - fadeAmt);
          }
          out[p] = (r * 255).round().clamp(0, 255);
          out[p + 1] = (g * 255).round().clamp(0, 255);
          out[p + 2] = (b * 255).round().clamp(0, 255);
        }
      }
      final Completer<ui.Image> cc = Completer<ui.Image>();
      ui.decodeImageFromPixels(out, w, h, ui.PixelFormat.rgba8888, cc.complete);
      final ui.Image img = await cc.future;
      final ByteData? png = await img.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('encode failed');
      return png.buffer.asUint8List();
    } catch (_) {
      return null;
    } finally {
      _busy = false;
    }
  }

  /// Size the preview to the photo itself: a fixed box leaves the chips and the
  /// divider floating outside a letterboxed photo.
  void _readAspect(PhotoRef p) {
    if (p.isEmpty) return;
    Future<void> run() async {
      try {
        final Uint8List b = p.bytes ?? await fetchBytes(p.url!);
        final ui.Codec c = await ui.instantiateImageCodec(b);
        final ui.FrameInfo f = await c.getNextFrame();
        final double a = f.image.width / f.image.height;
        f.image.dispose();
        if (!mounted) return;
        if (mounted && a > 0) setState(() => _aspect = a);
      } catch (_) {}
    }

    run();
  }

  void _pickNew() async {
    if (!await askDiscardEdits(context, dirty: _dirtyVsSaved, what: tr('Your adjustments will be lost.'))) return;
    final PhotoRef? p = await pickPhoto();
    if (p != null && mounted) {
      _readAspect(p);
      _photoGen++;
      setState(() {
        _photo = p;
        _result = null;
        _showOriginal = false;
        _snap = <double>[0, 1, 1, 0, 0, 0, 0];
        _brightness = 0;
        _contrast = 1;
        _saturation = 1;
        _warmth = 0;
        _vignette = 0;
        _clarity = 0;
        _fade = 0;
      });
    }
  }

  void _applyPreset(double b, double c, double s, double w, double v, double cl, double fd) {
    final double ob = _brightness, oc = _contrast, os = _saturation, ow = _warmth, ov = _vignette, ocl = _clarity, ofd = _fade;
    record(() {
      _brightness = ob;
      _contrast = oc;
      _saturation = os;
      _warmth = ow;
      _vignette = ov;
      _clarity = ocl;
      _fade = ofd;
    });
    setState(() {
      _brightness = b;
      _contrast = c;
      _saturation = s;
      _warmth = w;
      _vignette = v;
      _clarity = cl;
      _fade = fd;
    });
    _kick();
  }

  static const List<(String, double, double, double, double, double, double, double)> _presets =
      <(String, double, double, double, double, double, double, double)>[
    ('Auto', 0.08, 1.14, 1.15, 0.08, 0.14, 0.22, 0.0),
    ('Natural', 0.04, 1.06, 1.08, 0.04, 0.05, 0.12, 0.0),
    ('Vivid', 0.06, 1.18, 1.34, 0.10, 0.10, 0.30, 0.0),
    ('Warm', 0.05, 1.08, 1.12, 0.45, 0.14, 0.10, 0.04),
    ('Moody', -0.06, 1.22, 0.85, -0.15, 0.36, 0.25, 0.08),
    ('Cinema', 0.02, 1.16, 0.92, -0.12, 0.28, 0.20, 0.14),
    ('Matte', 0.04, 1.04, 0.94, 0.06, 0.10, 0.08, 0.26),
    ('B&W', 0.02, 1.22, 0.30, 0.0, 0.25, 0.28, 0.06),
  ];

  Widget _presetStrip(VTheme t) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: SizedBox(
        height: 36,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _presets.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (BuildContext c, int i) {
            final (String name, double b, double ct, double s, double w, double v, double cl, double fd) = _presets[i];
            final bool active = (_brightness - b).abs() < 0.02 &&
                (_contrast - ct).abs() < 0.02 &&
                (_saturation - s).abs() < 0.02 &&
                (_warmth - w).abs() < 0.02 &&
                (_vignette - v).abs() < 0.02 &&
                (_clarity - cl).abs() < 0.02 &&
                (_fade - fd).abs() < 0.02;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _saving ? null : () => _applyPreset(b, ct, s, w, v, cl, fd),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active ? t.accent : t.surface,
                  borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 99),
                  border: Border.all(color: active ? t.accent : t.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (i == 0) ...<Widget>[
                      Icon(
                        Icons.auto_fix_high,
                        size: 14,
                        color: active ? (t.variant == Variant.brutal ? Colors.black : t.bg) : t.accent,
                      ),
                      const SizedBox(width: 5),
                    ],
                    Text(
                      tr(name),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: active ? (t.variant == Variant.brutal ? Colors.black : t.bg) : t.text,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    return ToolScaffold(
      dirty: _dirtyVsSaved,
      what: tr('Your adjustments will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: tr('Adjust'),
      subtitle: tr('light, contrast, colour, warmth'),
      bottom: Column(
        children: <Widget>[
          if (_saving)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        minHeight: 4,
                        backgroundColor: t.border,
                        valueColor: AlwaysStoppedAnimation<Color>(t.accent),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(tr('Saving'), style: labelStyle(t, size: 11, muted: true)),
                ],
              ),
            ),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: _saving ? null : _pickNew,
                  child: Text(tr('Pick photo')),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: tr('Undo'),
                onPressed: canUndo && !_saving
                    ? () {
                        undo();
                        _kick();
                      }
                    : null,
                icon: Icon(Icons.undo, size: 18, color: canUndo && !_saving ? t.accent : t.muted),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () {
                          final double ob = _brightness, oc = _contrast, os = _saturation, ow = _warmth, ov = _vignette, ocl = _clarity, ofd = _fade;
                          record(() {
                            _brightness = ob;
                            _contrast = oc;
                            _saturation = os;
                            _warmth = ow;
                            _vignette = ov;
                            _clarity = ocl;
                            _fade = ofd;
                          });
                          setState(() {
                            _brightness = 0;
                            _contrast = 1;
                            _saturation = 1;
                            _warmth = 0;
                            _vignette = 0;
                            _clarity = 0;
                            _fade = 0;
                            _result = null;
                            _showOriginal = false;
                          });
                        },
                  child: Text(tr('Reset')),
                ),
              ),
            ],
          ),
        ],
      ),
      children: <Widget>[
        ShotAspect(
          shotKey: _shot,
          aspectRatio: _aspect,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.radius),
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (_result != null)
                  CompareView(
                    theme: t,
                    original: _photo.build(fit: BoxFit.contain, theme: t, cacheLong: previewLongSide(context), aspect: _aspect),
                    edited: Image.memory(_result!, fit: BoxFit.contain, gaplessPlayback: true),
                  )
                else
                  _photo.build(fit: BoxFit.contain, theme: t),
              ],
            ),
          ),
        ),
        _presetStrip(t),
        sliderRow(t, tr('Brightness'), _brightness, -0.35, 0.35, (double v) { setState(() => _brightness = v); _kick(); },
            onStart: () { final double o = _brightness; record(() => _brightness = o); }),
        sliderRow(t, tr('Contrast'), _contrast, 0.7, 1.3, (double v) { setState(() => _contrast = v); _kick(); },
            onStart: () { final double o = _contrast; record(() => _contrast = o); }),
        sliderRow(t, tr('Saturation'), _saturation, 0.3, 1.4, (double v) { setState(() => _saturation = v); _kick(); },
            onStart: () { final double o = _saturation; record(() => _saturation = o); }),
        sliderRow(t, tr('Warmth'), _warmth, -1, 1, (double v) { setState(() => _warmth = v); _kick(); },
            onStart: () { final double o = _warmth; record(() => _warmth = o); }),
        sliderRow(t, tr('Vignette'), _vignette, 0, 0.7, (double v) { setState(() => _vignette = v); _kick(); },
            onStart: () { final double o = _vignette; record(() => _vignette = o); }),
        sliderRow(t, tr('Clarity'), _clarity, 0, 0.6, (double v) { setState(() => _clarity = v); _kick(); },
            onStart: () { final double o = _clarity; record(() => _clarity = o); }),
        sliderRow(t, tr('Fade'), _fade, 0, 0.35, (double v) { setState(() => _fade = v); _kick(); },
            onStart: () { final double o = _fade; record(() => _fade = o); }),
        const SizedBox(height: 28),
      ],
    );
  }
}
