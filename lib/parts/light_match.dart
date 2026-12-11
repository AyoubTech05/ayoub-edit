part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* Light match: white balance read from the photo                      */
/* ------------------------------------------------------------------ */

class _LmRead {
  final List<double> gains; // already blended by confidence
  final double cast; // size of the cast found
  final int status; // 0 cast found, 1 no cast found, 2 not enough to tell
  const _LmRead(this.gains, this.cast, this.status);
}

bool _lmSkin(int r, int g, int b) {
  if (r < 80 || g < 35 || b < 15) return false;
  if (r <= g || r <= b) return false;
  final int mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
  if (mx - mn < 15) return false;
  return (r - g) > 8 && r > b + 10 && (r - g) < 110;
}

/// Reads the colour cast from pixels that are not skin, not clipped, not very dark and not strongly coloured.
_LmRead _lmAnalyse(_RlPx src) {
  final Uint8List p = src.rgba;
  double sr = 0, sg = 0, sb = 0, sy = 0, ar = 0, ag = 0, ab = 0;
  final List<double> lo = <double>[0, 0, 0, 0], hi = <double>[0, 0, 0, 0];
  int n = 0, all = 0;
  final int total = src.w * src.h;
  final int stride = math.max(1, total ~/ 60000);
  for (int i = 0; i < total; i += stride) {
    final int r = p[i * 4], g = p[i * 4 + 1], b = p[i * 4 + 2];
    all++;
    final int mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
    sy += 0.2126 * r + 0.7152 * g + 0.0722 * b;
    ar += r;
    ag += g;
    ab += b;
    if (mx > 250 || mx < 40) continue;
    if ((mx - mn) / mx > 0.5) continue;
    if (_lmSkin(r, g, b)) continue;
    sr += r;
    sg += g;
    sb += b;
    n++;
    final List<double> bk = (0.2126 * r + 0.7152 * g + 0.0722 * b) < 90 ? lo : hi;
    bk[0] += r;
    bk[1] += g;
    bk[2] += b;
    bk[3] += 1;
  }
  if (all == 0 || n < all * 0.05) return const _LmRead(<double>[1, 1, 1], 0, 2);
  // white-patch idea: trust the least coloured of the brighter pixels (clouds, walls, paper),
  // where a real cast is clearest and a coloured scene (water, foliage) does not pull the estimate
  final List<int> hist = List<int>.filled(51, 0);
  int hn = 0;
  for (int i = 0; i < total; i += stride) {
    final int r = p[i * 4], g = p[i * 4 + 1], b = p[i * 4 + 2];
    final int mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
    if (mx > 250 || mx < 40 || _lmSkin(r, g, b)) continue;
    if (0.2126 * r + 0.7152 * g + 0.0722 * b < 70) continue;
    final double sat = (mx - mn) / mx;
    if (sat > 0.5) continue;
    hist[(sat * 100).floor()]++;
    hn++;
  }
  double mr = sr / n, mg = sg / n, mb = sb / n;
  if (hn > all * 0.01) {
    int acc = 0, bin = 0;
    while (bin < 50 && acc + hist[bin] < hn * 0.25) {
      acc += hist[bin];
      bin++;
    }
    final double thr = (bin + 1) / 100.0;
    double er = 0, eg = 0, eb = 0;
    int en = 0;
    for (int i = 0; i < total; i += stride) {
      final int r = p[i * 4], g = p[i * 4 + 1], b = p[i * 4 + 2];
      final int mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
      if (mx > 250 || mx < 40 || _lmSkin(r, g, b)) continue;
      if (0.2126 * r + 0.7152 * g + 0.0722 * b < 70) continue;
      if ((mx - mn) / mx > thr) continue;
      er += r;
      eg += g;
      eb += b;
      en++;
    }
    if (en > 0) {
      mr = er / en;
      mg = eg / en;
      mb = eb / en;
    }
  }
  final double meanY = sy / all / 255.0;
  double gr = mg / math.max(mr, 1), gg = 1.0, gb = mg / math.max(mb, 1);
  // white level per channel (95th percentile of the lit, non-skin pixels). Clipped pixels count as bright evidence.
  final List<List<int>> ch = <List<int>>[List<int>.filled(256, 0), List<int>.filled(256, 0), List<int>.filled(256, 0)];
  int cn = 0;
  for (int i = 0; i < total; i += stride) {
    final int r = p[i * 4], g = p[i * 4 + 1], b = p[i * 4 + 2];
    if (0.2126 * r + 0.7152 * g + 0.0722 * b < 60 || _lmSkin(r, g, b)) continue;
    ch[0][r]++;
    ch[1][g]++;
    ch[2][b]++;
    cn++;
  }
  if (cn > all * 0.05) {
    final List<double> wp = <double>[0, 0, 0];
    for (int c = 0; c < 3; c++) {
      int acc = 0, k = 255;
      while (k > 0 && acc + ch[c][k] < cn * 0.05) {
        acc += ch[c][k];
        k--;
      }
      wp[c] = math.max(k, 1).toDouble();
    }
    final double wr = wp[1] / wp[0], wb = wp[1] / wp[2];
    // use the white level only when the average of the neutral pixels leans the same way (or has no opinion)
    if ((wr - 1) * (gr - 1) >= 0 || (gr - 1).abs() < 0.03) gr = wr;
    else gr = 1.0;
    if ((wb - 1) * (gb - 1) >= 0 || (gb - 1).abs() < 0.03) gb = wb;
    else gb = 1.0;
  }
  final double ly = 0.2126 * gr + 0.7152 * gg + 0.0722 * gb;
  gr /= ly;
  gg /= ly;
  gb /= ly;
  double cl(double v) => v.clamp(0.7, 1.45).toDouble();
  gr = cl(gr);
  gg = cl(gg);
  gb = cl(gb);
  final double cast = math.max((gr - 1).abs(), math.max((gg - 1).abs(), (gb - 1).abs()));
  // less trust in dark scenes and in very strong casts (blue hour, sunset are real colours)
  double conf = 1.0;
  bool unsure = false;
  if (meanY < 0.3) conf *= ((meanY - 0.08) / 0.22).clamp(0.25, 1.0);
  // a real cast shows up the same way in shadows and in highlights; a coloured scene does not
  bool agree = true;
  if (lo[3] > all * 0.015 && hi[3] > all * 0.015) {
    final double lr = lo[1] / math.max(lo[0], 1) - 1, lb = lo[1] / math.max(lo[2], 1) - 1;
    final double hr = hi[1] / math.max(hi[0], 1) - 1, hb = hi[1] / math.max(hi[2], 1) - 1;
    if (lr * hr < 0 || lb * hb < 0) agree = false;
    if ((lr - hr).abs() > 0.25 || (lb - hb).abs() > 0.25) agree = false;
  } else {
    conf *= 0.7;
  }
  if (!agree) {
    conf *= 0.2;
    unsure = true;
  } else if (cast > 0.2) {
    conf *= 0.85;
  }
  if (conf < 0.3) unsure = true;
  // never make the whole picture more tinted than it was
  final double s0 = math.max(ar, math.max(ag, ab)) - math.min(ar, math.min(ag, ab));
  final double fr = ar * gr, fg = ag * gg, fb = ab * gb;
  final double s1 = math.max(fr, math.max(fg, fb)) - math.min(fr, math.min(fg, fb));
  if (s1 > s0) conf *= 0.2;
  // take a capped share of the correction: a grey-world guess can overshoot a scene that is naturally warm or cool
  double share(double gv) => math.pow(gv, 0.85 * conf).toDouble();
  final double found = cast * conf;
  final int st = found >= 0.03 ? 0 : (unsure || cast >= 0.06 ? 2 : 1);
  return _LmRead(<double>[share(gr), share(gg), share(gb)], found, st);
}

Uint8List _lmApplyJob(List<Object> a) =>
    _lmApply(a[0] as _RlPx, (a[1] as List).cast<double>(), a[2] as double, a[3] as double);

Uint8List _lmApply(_RlPx src, List<double> g, double amount, double warmth) {
  final Uint8List px = src.rgba;
  final Uint8List out = Uint8List.fromList(px);
  final double w = warmth * 0.08;
  final double gr = (1 + (g[0] - 1) * amount) * (1 + w);
  final double gg = 1 + (g[1] - 1) * amount;
  final double gb = (1 + (g[2] - 1) * amount) * (1 - w);
  final int n = src.w * src.h;
  for (int i = 0; i < n; i++) {
    final int p = i * 4;
    double r = px[p] / 255.0 * gr, gv = px[p + 1] / 255.0 * gg, b = px[p + 2] / 255.0 * gb;
    final double m = math.max(r, math.max(gv, b));
    final double m0 = math.max(px[p], math.max(px[p + 1], px[p + 2])) / 255.0;
    if (m > m0 && m > 0.75) {
      final double k = math.min(1.0, m0 + (_rlRoll(m) - _rlRoll(m0))) / m;
      r *= k;
      gv *= k;
      b *= k;
    }
    out[p] = (r * 255).round().clamp(0, 255);
    out[p + 1] = (gv * 255).round().clamp(0, 255);
    out[p + 2] = (b * 255).round().clamp(0, 255);
  }
  return out;
}

class LightMatchScreen extends StatefulWidget {
  final Variant variant;
  const LightMatchScreen({super.key, required this.variant});

  @override
  State<LightMatchScreen> createState() => _LightMatchScreenState();
}

class _LightMatchScreenState extends State<LightMatchScreen> with Undoable<LightMatchScreen> {
  final GlobalKey _shot = GlobalKey();
  Uint8List? _bytes;
  double _aspect = 3 / 4;
  _RlPx? _prev;
  _LmRead _read = const _LmRead(<double>[1, 1, 1], 0, 2);
  double _amount = 1.0;
  double _warmth = 0;
  double _snapA = 1.0, _snapW = 0.0;
  bool get _dirtyVsSaved =>
      (_amount - _snapA).abs() > 0.001 || (_warmth - _snapW).abs() > 0.001;
  void _markSaved() {
    if (!mounted) return;
    setState(() {
        _snapA = _amount;
        _snapW = _warmth;
      });
  }
  Uint8List? _shown;
  bool _showBefore = false;
  Timer? _timer;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    savedTick.addListener(_markSaved);
    const String hook = String.fromEnvironment('P2_HARNESS');
    if (hook.isNotEmpty) {
      final Map<String, String> q = Uri.base.queryParameters;
      _amount = double.tryParse(q['lma'] ?? '') ?? _amount;
      _warmth = double.tryParse(q['lmw'] ?? '') ?? _warmth;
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
    if (!mounted) return;
    final _RlPx px = await _rlDecode(b, previewLongSide(context));
    if (!mounted) return;
    _shown = null; // the previous photo's result must not show on the new one
    _gen++; // and a render still running for it must not land
    _bytes = b;
    _prev = px;
    _aspect = px.w / px.h;
    _read = _lmAnalyse(px);
    _steps.clear();
    _showBefore = false;
    await _render();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 90), _render);
  }

  Future<void> _render() => timedPreview('lightmatch', _renderImpl);

  Future<void> _renderImpl() async {
    final _RlPx? p = _prev;
    if (p == null) return;
    final int gen = ++_gen;
    final Uint8List out = _lmApply(p, _read.gains, _amount, _warmth);
    final Uint8List png = await _rlEncode(out, p.w, p.h);
    if (!mounted || gen != _gen) return;
    setState(() => _shown = png);
  }

  Future<Uint8List?> _export() async {
    final Uint8List? b = _bytes;
    if (b == null) return null;
    try {
      final _RlPx full = await _rlDecode(b, 4096);
      final Uint8List out = await compute(_lmApplyJob, <Object>[full, List<double>.of(_read.gains), _amount, _warmth]);
      await noteSaveSize(b, math.max(full.w, full.h));
      return await _rlEncode(out, full.w, full.h);
    } catch (_) {
      return null;
    }
  }

  void _recordAll() {
    final double a = _amount, w = _warmth;
    record(() {
      _amount = a;
      _warmth = w;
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
      what: tr('This light match will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: tr('Light match'),
      subtitle: tr('removes an unwanted colour tint'),
      bottom: Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                if (!await askDiscardEdits(context, dirty: _dirtyVsSaved, what: tr('This light match will be lost.'))) return;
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
        if (_prev != null && _read.status == 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr('The colours in this photo already look balanced.'),
                style: labelStyle(t, size: 11, muted: true)),
          ),
        if (_prev != null && _read.status == 2)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr('Hard to tell what colour the light is in this photo, so only a little is corrected.'),
                style: labelStyle(t, size: 11, muted: true)),
          ),
        sliderRow(t, tr('Amount'), _amount, 0, 1, (double v) {
          setState(() {
            _amount = v;
            _showBefore = false;
          });
          _schedule();
        }, onStart: _recordAll),
        sliderRow(t, tr('Cooler or warmer'), _warmth, -1, 1, (double v) {
          setState(() {
            _warmth = v;
            _showBefore = false;
          });
          _schedule();
        }, onStart: _recordAll),
      ],
    );
  }
}
