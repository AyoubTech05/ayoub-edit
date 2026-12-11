part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* Shared helpers for Relight and Light match (pixel pipeline)         */
/* ------------------------------------------------------------------ */

class _RlPx {
  final Uint8List rgba;
  final int w;
  final int h;
  _RlPx(this.rgba, this.w, this.h);
}

Future<_RlPx> _rlDecode(Uint8List bytes, int maxLong) async {
  final ui.Size dims0 = await imageDimsOf(bytes);
  final int w0 = dims0.width.round(), h0 = dims0.height.round();
  final int ls = w0 > h0 ? w0 : h0;
  final double sc = ls > maxLong ? maxLong / ls : 1.0;
  final int w = (w0 * sc).round(), h = (h0 * sc).round();
  final ui.Codec codec = sc < 1.0
      ? await ui.instantiateImageCodec(bytes, targetWidth: w, targetHeight: h)
      : await ui.instantiateImageCodec(bytes);
  final ui.FrameInfo fi = await codec.getNextFrame();
  final ByteData? bd = await fi.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (bd == null) throw StateError('decode');
  final int rw = fi.image.width, rh = fi.image.height;
  return _RlPx(Uint8List.fromList(bd.buffer.asUint8List()), rw, rh);
}

Future<Uint8List> _rlEncode(Uint8List rgba, int w, int h) async {
  final Completer<ui.Image> cc = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, cc.complete);
  final ui.Image img = await cc.future;
  final ByteData? png = await img.toByteData(format: ui.ImageByteFormat.png);
  if (png == null) throw StateError('encode');
  return png.buffer.asUint8List();
}

/// Soft shoulder: values above 0.75 bend toward 1 and never reach past it.
double _rlRoll(double x) {
  const double t = 0.75;
  if (x <= t) return x;
  final double u = (x - t) / (1 - t);
  final double e = math.exp(2 * u);
  return t + (1 - t) * ((e - 1) / (e + 1));
}

void _rlBox(Float32List src, Float32List dst, int w, int h, int r) {
  // horizontal
  final Float32List tmp = Float32List(w * h);
  for (int y = 0; y < h; y++) {
    final int o = y * w;
    double s = 0;
    for (int k = -r; k <= r; k++) {
      s += src[o + k.clamp(0, w - 1)];
    }
    for (int x = 0; x < w; x++) {
      tmp[o + x] = (s / (2 * r + 1)).toDouble();
      s += src[o + (x + r + 1).clamp(0, w - 1)] - src[o + (x - r).clamp(0, w - 1)];
    }
  }
  for (int x = 0; x < w; x++) {
    double s = 0;
    for (int k = -r; k <= r; k++) {
      s += tmp[k.clamp(0, h - 1) * w + x];
    }
    for (int y = 0; y < h; y++) {
      dst[y * w + x] = (s / (2 * r + 1)).toDouble();
      s += tmp[(y + r + 1).clamp(0, h - 1) * w + x] - tmp[(y - r).clamp(0, h - 1) * w + x];
    }
  }
}

/// Light maps computed once at analysis size (about 900px): how lit each spot is, the relief, and how
/// much brighter its surroundings are. They are sampled smoothly for any output size, so Save on a large
/// photo never needs full-size blur buffers.
class _RlMaps {
  final int w, h;
  final Float32List lit, relief, around;
  _RlMaps(this.w, this.h, this.lit, this.relief, this.around);
}

_RlMaps _rlMaps(_RlPx src, int dir) {
  final int w = src.w, h = src.h;
  final Uint8List px = src.rgba;
  final int n = w * h;
  final Float32List l = Float32List(n);
  for (int i = 0; i < n; i++) {
    l[i] = (px[i * 4] * 0.2126 + px[i * 4 + 1] * 0.7152 + px[i * 4 + 2] * 0.0722) / 255.0;
  }
  final int r = math.max(2, (math.min(w, h) * 0.06).round());
  final Float32List b1 = Float32List(n), b2 = Float32List(n);
  _rlBox(l, b1, w, h, r);
  _rlBox(b1, b2, w, h, r);
  final bool left = dir == 0 || dir == 2;
  final bool top = dir < 2;
  final double lx = left ? 0.0 : 1.0, ly = top ? 0.0 : 1.0;
  final double vx = left ? -1.0 : 1.0, vy = top ? -1.0 : 1.0;
  const double inv = 0.70710678;
  final int step = math.max(2, (r * 1.2).round());
  final int sx = (vx * inv * step).round(), sy = (vy * inv * step).round();
  final double aspect = w / h;
  final Float32List lit = Float32List(n), relief = Float32List(n), around = Float32List(n);
  for (int y = 0; y < h; y++) {
    final double ny = y / (h - 1);
    for (int x = 0; x < w; x++) {
      final double nx = x / (w - 1);
      final double dx = (nx - lx) * (aspect > 1 ? 1.0 : aspect);
      final double dy = (ny - ly) * (aspect > 1 ? 1 / aspect : 1.0);
      final double d = math.sqrt(dx * dx + dy * dy) / 1.15;
      double v = 1.0 - d;
      if (v < 0) v = 0;
      final int i = y * w + x;
      lit[i] = v * v * (3 - 2 * v);
      final int xa = (x + sx).clamp(0, w - 1), ya = (y + sy).clamp(0, h - 1);
      final int xb = (x - sx).clamp(0, w - 1), yb = (y - sy).clamp(0, h - 1);
      final double dd = (b2[ya * w + xa] - b2[yb * w + xb]) * 1.4;
      relief[i] = 0.03 * dd / (1.0 + dd.abs() * 6.0) * 6.0;
      around[i] = b1[i] - l[i];
    }
  }
  return _RlMaps(w, h, lit, relief, around);
}

double _rlSample(Float32List m, int mw, int mh, double fx, double fy) {
  final int x0 = fx.floor().clamp(0, mw - 1), y0 = fy.floor().clamp(0, mh - 1);
  final int x1 = math.min(x0 + 1, mw - 1), y1 = math.min(y0 + 1, mh - 1);
  final double tx = fx - x0, ty = fy - y0;
  final double a = m[y0 * mw + x0] * (1 - tx) + m[y0 * mw + x1] * tx;
  final double b = m[y1 * mw + x0] * (1 - tx) + m[y1 * mw + x1] * tx;
  return a * (1 - ty) + b * ty;
}

/// Applies the light to src (any size) using maps from the analysis copy. Same code for preview and Save.
/// strength 0..1, exposure -0.2..0.2 stops.
Uint8List _rlRelightJob(List<Object> a) =>
    _rlRelight(a[0] as _RlPx, a[1] as _RlMaps, a[2] as double, a[3] as double);

Uint8List _rlRelight(_RlPx src, _RlMaps mp, double strength, double exposure) {
  final int w = src.w, h = src.h;
  final Uint8List px = src.rgba;
  final Uint8List out = Uint8List.fromList(px);
  final double expo = math.pow(2.0, exposure).toDouble();
  final double kx = w > 1 ? (mp.w - 1) / (w - 1) : 0.0, ky = h > 1 ? (mp.h - 1) / (h - 1) : 0.0;
  for (int y = 0; y < h; y++) {
    final double fy = y * ky;
    for (int x = 0; x < w; x++) {
      final double fx = x * kx;
      final int p = (y * w + x) * 4;
      final double rr = px[p] / 255.0, gg = px[p + 1] / 255.0, bb = px[p + 2] / 255.0;
      final double m = math.max(rr, math.max(gg, bb));
      if (m < 0.004) continue;
      final double lit = _rlSample(mp.lit, mp.w, mp.h, fx, fy);
      final double sh = _rlSample(mp.relief, mp.w, mp.h, fx, fy);
      final double dlt = _rlSample(mp.around, mp.w, mp.h, fx, fy);
      // near-white areas (sky, bright cloth) keep their tone: the light fades out there
      final double hiT = ((m - 0.72) / 0.26).clamp(0.0, 1.0).toDouble();
      final double hiKeep = 1.0 - hiT * hiT * (3 - 2 * hiT);
      // shadows on the lit side come up the most: this is what makes a face in shade look lit
      final double st = ((m - 0.08) / 0.5).clamp(0.0, 1.0).toDouble();
      final double shadow = 1.0 - st * st * (3 - 2 * st);
      double gain = expo * (1.0 + strength * (0.62 * lit - 0.18)) * (1.0 + strength * sh * hiKeep);
      gain *= 1.0 + strength * 1.05 * (0.06 + 0.94 * lit * lit) * shadow;
      gain = 1.0 + (gain - 1.0) * (gain > 1.0 ? hiKeep : (0.3 + 0.7 * hiKeep));
      // a dark pixel right next to a much brighter area (hair against sky) gets less lift, so no bright fringe forms
      if (gain > 1.0 && dlt > 0.07) gain = 1.0 + (gain - 1.0) / (1.0 + (dlt - 0.07) * 16.0);
      double mo = m * gain;
      if (gain > 1.0) mo = math.min(1.0, m + (_rlRoll(mo) - _rlRoll(m)));
      final double k = mo / m;
      out[p] = (px[p] * k).round().clamp(0, 255);
      out[p + 1] = (px[p + 1] * k).round().clamp(0, 255);
      out[p + 2] = (px[p + 2] * k).round().clamp(0, 255);
    }
  }
  return out;
}

/* ------------------------------------------------------------------ */
/* Relight screen                                                      */
/* ------------------------------------------------------------------ */

class RelightScreen extends StatefulWidget {
  final Variant variant;
  final int initialDir;
  final double initialStrength;
  final double initialExposure;
  final String? title;
  final String? subtitle;
  const RelightScreen({
    super.key,
    required this.variant,
    this.initialDir = 0,
    this.initialStrength = 0.5,
    this.initialExposure = 0.0,
    this.title,
    this.subtitle,
  });

  @override
  State<RelightScreen> createState() => _RelightScreenState();
}

class _RelightScreenState extends State<RelightScreen> with Undoable<RelightScreen> {
  final GlobalKey _shot = GlobalKey();
  Uint8List? _bytes;
  double _aspect = 3 / 4;
  _RlPx? _prev;
  late int _dir = widget.initialDir; // 0 top-left, 1 top-right, 2 bottom-left, 3 bottom-right
  late double _strength = widget.initialStrength;
  late double _exposure = widget.initialExposure;
  late double _snapS = widget.initialStrength, _snapE = widget.initialExposure;
  bool get _dirtyVsSaved =>
      (_strength - _snapS).abs() > 0.001 || (_exposure - _snapE).abs() > 0.001;
  void _markSaved() {
    if (!mounted) return;
    setState(() {
        _snapS = _strength;
        _snapE = _exposure;
      });
  }
  Uint8List? _shown;
  bool _showBefore = false;
  Timer? _timer;
  int _gen = 0;
  _RlMaps? _maps;
  int _mapsDir = -1;

  @override
  void initState() {
    super.initState();
    savedTick.addListener(_markSaved);
    const String hook = String.fromEnvironment('P2_HARNESS');
    if (hook.isNotEmpty) {
      final Map<String, String> q = Uri.base.queryParameters;
      _dir = int.tryParse(q['rld'] ?? '') ?? _dir;
      _strength = double.tryParse(q['rls'] ?? '') ?? _strength;
      _exposure = double.tryParse(q['rle'] ?? '') ?? _exposure;
    }
    defaultPhoto().then(_load);
  }

  @override
  void dispose() {
    savedTick.removeListener(_markSaved);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load(PhotoRef p) async {
    if (p.isEmpty) return;
    final Uint8List b = p.bytes ?? await fetchBytes(p.url!);
    final _RlPx px = await _rlDecode(b, previewLongSide(context));
    if (!mounted) return;
    _bytes = b;
    _prev = px;
    _aspect = px.w / px.h;
    _maps = null;
    _shown = null;
    _steps.clear();
    await _render();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 90), _render);
  }

  Future<void> _render() => timedPreview('relight', _renderImpl);

  Future<void> _renderImpl() async {
    final _RlPx? p = _prev;
    if (p == null) return;
    final int gen = ++_gen;
    if (_maps == null || _mapsDir != _dir) {
      _maps = _rlMaps(p, _dir);
      _mapsDir = _dir;
    }
    final Uint8List out = _rlRelight(p, _maps!, _strength, _exposure);
    final Uint8List png = await _rlEncode(out, p.w, p.h);
    if (!mounted || gen != _gen) return;
    setState(() => _shown = png);
  }

  Future<Uint8List?> _export() async {
    final Uint8List? b = _bytes;
    if (b == null) return null;
    try {
      final _RlPx full = await _rlDecode(b, 4096);
      final _RlPx small = await _rlDecode(b, 900);
      final Uint8List out = await compute(_rlRelightJob, <Object>[full, _rlMaps(small, _dir), _strength, _exposure]);
      await noteSaveSize(b, math.max(full.w, full.h));
      return await _rlEncode(out, full.w, full.h);
    } catch (_) {
      return null;
    }
  }

  void _recordAll() {
    final int d = _dir;
    final double s = _strength, e = _exposure;
    record(() {
      _dir = d;
      _strength = s;
      _exposure = e;
    });
  }

  void _undo() {
    undo();
    _render();
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    final Widget preview = PinnedPreview(
      child: Center(
        child: AspectRatio(
          aspectRatio: _aspect,
          child: ClipRRect(
        borderRadius: BorderRadius.circular(t.radius),
        child: Shot(
          shotKey: _shot,
          child: (_shown == null)
              ? (_bytes == null
                  ? const Center(child: CircularProgressIndicator())
                  : Image.memory(_bytes!, fit: BoxFit.contain, gaplessPlayback: true))
              : CompareView(
                  theme: t,
                  original: compareOriginal(_bytes!, previewLongSide(context), aspect: _aspect),
                  edited: Image.memory(_shown!, fit: BoxFit.contain, gaplessPlayback: true),
                ),
            ),
          ),
        ),
      ),
    );
    return ToolScaffold(
      dirty: _dirtyVsSaved,
      what: tr('This relight will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: tr(widget.title ?? 'Relight'),
      subtitle: tr(widget.subtitle ?? 'add a soft light from one side'),
      bottom: Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                if (!await askDiscardEdits(context, dirty: _dirtyVsSaved, what: 'This relight will be lost.')) return;
                final PhotoRef? p = await pickPhoto();
                if (p != null && mounted) {
                  await _load(p);
                  _markSaved();
                }
              },
              child: Text(tr('Pick photo')),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: tr('Undo'),
            onPressed: canUndo ? _undo : null,
            icon: Icon(Icons.undo, size: 18, color: canUndo ? t.accent : t.muted),
          ),
        ],
      ),
      children: <Widget>[
        preview,
        sectionTitle(t, tr('Light direction')),
        Row(
          children: <Widget>[
            for (int i = 0; i < 4; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (_dir == i) return;
                      _recordAll();
                      setState(() {
                        _dir = i;
                        _showBefore = false;
                      });
                      _schedule();
                    },
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: cardDecoration(t, selected: _dir == i),
                      child: Icon(
                        const <IconData>[
                          Icons.north_west,
                          Icons.north_east,
                          Icons.south_west,
                          Icons.south_east,
                        ][i],
                        size: 16,
                        color: _dir == i ? t.accent : t.muted,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        sliderRow(t, tr('Light strength'), _strength, 0, 1, (double v) {
          setState(() {
            _strength = v;
            _showBefore = false;
          });
          _schedule();
        }, onStart: _recordAll),
        sliderRow(t, tr('Brightness'), _exposure, -0.2, 0.2, (double v) {
          setState(() {
            _exposure = v;
            _showBefore = false;
          });
          _schedule();
        }, onStart: _recordAll),
      ],
    );
  }
}
