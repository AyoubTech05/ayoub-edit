part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* AI Sky: swap the sky of a photo for one of the supplied skies.       */
/* The sky area is found on the device (no model, no upload): it is the */
/* smooth region that starts at the top edge and stops at strong edges  */
/* such as roofs, trees and the horizon.                                */
/* ------------------------------------------------------------------ */

/// Returns sky confidence (0..1) at the size of [im], plus the covered fraction via [outCover].
Float32List p8FindSky(P8Img im, List<double> outCover, [Float32List? person]) {
  final int w = im.w, h = im.h, n = w * h;
  // Smoothed colour planes.
  final List<Float32List> c = <Float32List>[];
  for (int k = 0; k < 3; k++) {
    final Float32List pl = Float32List(n);
    for (int i = 0; i < n; i++) {
      pl[i] = im.rgba[i * 4 + k].toDouble();
    }
    p8BoxBlur(pl, w, h, 1, 2);
    c.add(pl);
  }
  final Float32List g = Float32List(n);
  for (int y = 1; y < h - 1; y++) {
    for (int x = 1; x < w - 1; x++) {
      final int i = y * w + x;
      double m = 0;
      for (int k = 0; k < 3; k++) {
        final double dx = (c[k][i + 1] - c[k][i - 1]).abs();
        final double dy = (c[k][i + w] - c[k][i - w]).abs();
        final double d = dx > dy ? dx : dy;
        if (d > m) m = d;
      }
      g[i] = m;
    }
  }
  // People are never sky (a bright forehead or hair against a blown-out sky looks like sky otherwise).
  final Float32List? pm = person;
  if (pm != null) p8BoxBlur(pm, w, h, math.max(1, (math.max(w, h) * 0.006).round()), 1);
  // The strictness scales with picture size so 480 px and 3000 px behave alike.
  final double stepMax = 9.0;
  final double gradMax = 16.0;
  final Uint8List sky = Uint8List(n);
  final Int32List q = Int32List(n);
  int qh = 0, qt = 0;
  final int seedRows = math.max(2, (h * 0.012).round());
  for (int y = 0; y < seedRows; y++) {
    for (int x = 0; x < w; x++) {
      final int i = y * w + x;
      if (g[i] < gradMax * 0.6 && sky[i] == 0 && (pm == null || pm[i] < 0.2)) {
        sky[i] = 1;
        q[qt++] = i;
      }
    }
  }
  int count = qt;
  // Sky never turns much darker than the sky at the top edge: trees, water and people do.
  double l0 = 0;
  for (int k = 0; k < qt; k++) {
    final int i = q[k];
    l0 += 0.299 * c[0][i] + 0.587 * c[1][i] + 0.114 * c[2][i];
  }
  l0 = qt > 0 ? l0 / qt : 0;
  while (qh < qt) {
    final int i = q[qh++];
    final int x = i % w, y = i ~/ w;
    for (int d = 0; d < 4; d++) {
      int nx = x, ny = y;
      if (d == 0) nx = x - 1;
      if (d == 1) nx = x + 1;
      if (d == 2) ny = y - 1;
      if (d == 3) ny = y + 1;
      if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
      final int j = ny * w + nx;
      if (sky[j] != 0) continue;
      if (pm != null && pm[j] > 0.2) continue;
      final double lj = 0.299 * c[0][j] + 0.587 * c[1][j] + 0.114 * c[2][j];
      if (lj < l0 * 0.5) continue;
      final double gm = (0.08 * lj + 3).clamp(5.0, gradMax);
      if (g[j] > gm) continue;
      final double sm = (0.035 * lj + 2).clamp(3.0, stepMax);
      double st = 0;
      for (int k = 0; k < 3; k++) {
        final double dd = (c[k][j] - c[k][i]).abs();
        if (dd > st) st = dd;
      }
      if (st > sm) continue;
      sky[j] = 1;
      q[qt++] = j;
      count++;
    }
  }
  outCover.add(count / n);
  final Float32List m = Float32List(n);
  for (int i = 0; i < n; i++) {
    m[i] = sky[i].toDouble();
  }
  // Fill tiny holes (birds, specks) then soften the edge a little.
  final Float32List inv = Float32List(n);
  for (int i = 0; i < n; i++) {
    inv[i] = 1.0 - m[i];
  }
  p8BoxBlur(inv, w, h, 2, 1);
  for (int i = 0; i < n; i++) {
    if (m[i] < 0.5 && inv[i] < 0.12) m[i] = 1;
  }
  p8BoxBlur(m, w, h, 1, 2);
  return m;
}

/// Sample [s] to cover a [tw] x [th] frame (centre crop), bilinear.
Uint8List p8SampleCover(P8Img s, int tw, int th) {
  final double sc = math.max(tw / s.w, th / s.h);
  final double ox = (s.w - tw / sc) / 2, oy = (s.h - th / sc) / 2;
  final Uint8List o = Uint8List(tw * th * 4);
  for (int y = 0; y < th; y++) {
    final double fy = (oy + (y + 0.5) / sc - 0.5).clamp(0.0, s.h - 1.0);
    final int y0 = fy.floor();
    final int y1 = y0 + 1 > s.h - 1 ? s.h - 1 : y0 + 1;
    final double ty = fy - y0;
    for (int x = 0; x < tw; x++) {
      final double fx = (ox + (x + 0.5) / sc - 0.5).clamp(0.0, s.w - 1.0);
      final int x0 = fx.floor();
      final int x1 = x0 + 1 > s.w - 1 ? s.w - 1 : x0 + 1;
      final double tx = fx - x0;
      for (int k = 0; k < 3; k++) {
        final double a = s.rgba[(y0 * s.w + x0) * 4 + k] * (1 - tx) + s.rgba[(y0 * s.w + x1) * 4 + k] * tx;
        final double b = s.rgba[(y1 * s.w + x0) * 4 + k] * (1 - tx) + s.rgba[(y1 * s.w + x1) * 4 + k] * tx;
        o[(y * tw + x) * 4 + k] = (a * (1 - ty) + b * ty).round();
      }
      o[(y * tw + x) * 4 + 3] = 255;
    }
  }
  return o;
}

Uint8List p8RenderSky(P8Img im, Float32List raw, int rw, int rh, P8Img skyImg,
    {required double strength, required double soft, required double match}) {
  final int w = im.w, h = im.h, n = w * h;
  final int long = w > h ? w : h;
  final Float32List m = p8ResizeMask(raw, rw, rh, w, h);
  p8BoxBlur(m, w, h, math.max(1, (long * 0.0015).round()), 2);
  // Colour of the old sky, spread under the whole sky area.
  final Float32List core = Float32List(n);
  for (int i = 0; i < n; i++) {
    core[i] = m[i] > 0.97 ? 1.0 : 0.0;
  }
  final List<Float32List> est = p8SpreadColour(im.rgba, w, h, core, math.max(3, (long * 0.04).round()), 2);
  double mr = 0, mg = 0, mb = 0, mc = 0;
  for (int i = 0; i < n; i += 5) {
    if (core[i] > 0.5) {
      mr += im.rgba[i * 4];
      mg += im.rgba[i * 4 + 1];
      mb += im.rgba[i * 4 + 2];
      mc += 1;
    }
  }
  if (mc < 1) mc = 1;
  mr /= mc;
  mg /= mc;
  mb /= mc;
  // Haze next to the horizon is brighter than what stands on the ground: let the sky reach it.
  final Float32List zone = Float32List.fromList(m);
  p8BoxBlur(zone, w, h, math.max(2, (long * 0.008).round()), 2);
  final double estL = 0.299 * mr + 0.587 * mg + 0.114 * mb + 1;
  // Pixels at the edge that do not look like sky (branches, roofs) lose their sky share.
  final Float32List a = Float32List(n);
  for (int i = 0; i < n; i++) {
    double v = m[i];
    final double lum = 0.299 * im.rgba[i * 4] + 0.587 * im.rgba[i * 4 + 1] + 0.114 * im.rgba[i * 4 + 2];
    final double bright = p8Smooth(0.6, 0.9, lum / estL);
    if (v < 0.99 && zone[i] > 0.01) {
      double dd0 = 0;
      for (int k = 0; k < 3; k++) {
        final double q0 = est[k][i] >= 0 ? (im.rgba[i * 4 + k] - est[k][i]).abs() : 255.0;
        if (q0 > dd0) dd0 = q0;
      }
      final double near = 1.0 - p8Smooth(15, 38, dd0);
      final double grow = math.max(near, bright * (1.0 - p8Smooth(45, 80, dd0)));
      v = math.max(v, grow * p8Smooth(0.01, 0.15, zone[i]));
    }
    if (v > 0.01 && v < 0.99 && est[0][i] >= 0) {
      double d = 0;
      for (int k = 0; k < 3; k++) {
        final double dd = (im.rgba[i * 4 + k] - est[k][i]).abs();
        if (dd > d) d = dd;
      }
      v *= 1.0 - p8Smooth(28, 90, d) * (1.0 - bright);
    }
    a[i] = v;
  }
  p8BoxBlur(a, w, h, math.max(1, (long * (0.001 + 0.007 * soft)).round()), 2);
  final Uint8List ns = p8SampleCover(skyImg, w, h);
  double nr = 0, ng = 0, nb = 0, nc = 0;
  for (int i = 0; i < n; i += 5) {
    if (core[i] > 0.5) {
      nr += ns[i * 4];
      ng += ns[i * 4 + 1];
      nb += ns[i * 4 + 2];
      nc += 1;
    }
  }
  if (nc < 1) {
    for (int i = 0; i < n; i += 5) {
      nr += ns[i * 4];
      ng += ns[i * 4 + 1];
      nb += ns[i * 4 + 2];
      nc += 1;
    }
  }
  nr /= nc;
  ng /= nc;
  nb /= nc;
  final double oL = 0.299 * mr + 0.587 * mg + 0.114 * mb + 1;
  final double nL = 0.299 * nr + 0.587 * ng + 0.114 * nb + 1;
  // "Match light": pull the new sky's brightness toward the photo and tint the ground a little.
  final double skyGain = 1.0 + (math.min(1.5, math.max(0.55, oL / nL)) - 1.0) * match * 0.7;
  final List<double> tint = <double>[1, 1, 1];
  final List<double> oc = <double>[mr, mg, mb], nn = <double>[nr, ng, nb];
  for (int k = 0; k < 3; k++) {
    final double t = ((nn[k] / nL) / ((oc[k] + 1) / oL)).clamp(0.85, 1.18);
    tint[k] = 1.0 + (t - 1.0) * match * 0.5;
  }
  final Uint8List out = Uint8List(n * 4);
  for (int i = 0; i < n; i++) {
    final double al = (a[i] * strength).clamp(0.0, 1.0);
    final double solid = p8Smooth(0.9, 1.0, al);
    for (int k = 0; k < 3; k++) {
      final double orig = im.rgba[i * 4 + k].toDouble();
      final double sk = (ns[i * 4 + k] * skyGain).clamp(0.0, 255.0);
      final double e = est[k][i] >= 0 ? est[k][i] : oc[k];
      final double fg = (orig * (1 - al * 0.0) * (1 + (tint[k] - 1) * (1 - al)) + al * (sk - e))
          .clamp(0.0, 255.0);
      out[i * 4 + k] = (sk * solid + fg * (1 - solid)).round().clamp(0, 255);
    }
    out[i * 4 + 3] = 255;
  }
  return out;
}

List<dynamic> p8SkyFindJob(List<dynamic> a) {
  final List<double> cov = <double>[];
  final int w = a[1] as int, h = a[2] as int;
  Float32List? person;
  if (a.length > 3 && a[3] != null) {
    person = p8ResizeMask(a[3] as Float32List, a[4] as int, a[5] as int, w, h);
  }
  final Float32List m = p8FindSky(P8Img(w, h, a[0] as Uint8List), cov, person);
  return <dynamic>[m, cov.isEmpty ? 0.0 : cov.first];
}

Uint8List p8SkyJob(List<dynamic> a) {
  return p8RenderSky(P8Img(a[1] as int, a[2] as int, a[0] as Uint8List), a[3] as Float32List, a[4] as int,
      a[5] as int, P8Img(a[8] as int, a[9] as int, a[7] as Uint8List),
      strength: a[10] as double, soft: a[11] as double, match: a[12] as double);
}

class _SkyItem {
  final String category;
  final String thumb;
  final String canvas;
  const _SkyItem(this.category, this.thumb, this.canvas);
}

class AiSkyScreen extends StatefulWidget {
  final Variant variant;
  const AiSkyScreen({super.key, required this.variant});

  @override
  State<AiSkyScreen> createState() => _AiSkyScreenState();
}

class _AiSkyScreenState extends State<AiSkyScreen> {
  int get _previewSide => previewLongSide(context, fallback: 720);
  final GlobalKey _shot = GlobalKey();
  Uint8List? _bytes;
  /// Long side of the photo the user brought in. An applied sky replaces the
  /// working copy with a smaller one, and the save message must still compare
  /// against the photo the user started with, not against that copy.
  int _srcLong = 0;
  final List<Uint8List> _history = <Uint8List>[];
  P8Img? _prev;
  Float32List? _raw;
  int _rawW = 0, _rawH = 0;
  bool _noSky = false;
  Segmenter? _seg;

  final List<_SkyItem> _items = <_SkyItem>[];
  List<String> _cats = <String>[];
  String _cat = '';
  int _pick = -1;
  final Map<String, Uint8List> _skyBytes = <String, Uint8List>{};
  P8Img? _skyPrev;
  Uint8List? _skyRaw;
  double _strength = 1.0, _soft = 0.5, _match = 0.5;

  ui.Image? _shown;
  bool _showBefore = false;
  bool _busy = false;
  bool _rendering = false;
  bool _dirty = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadSkies();
    defaultPhoto().then((PhotoRef p) async {
      final Uint8List? b = p.bytes ?? (p.url != null ? await fetchBytes(p.url!) : null);
      if (b != null && mounted) await _setPhoto(b, reset: true);
    });
  }

  @override
  void dispose() {
    _shown?.dispose();
    super.dispose();
  }

  Future<void> _loadSkies() async {
    try {
      final dynamic j = await loadJson('assets/data/backgrounds-1.json');
      final List<String> cats = <String>[];
      for (final dynamic e in (j is Map && j['backgrounds'] is List ? j['backgrounds'] as List<dynamic> : const <dynamic>[])) {
        if (e is! Map) continue;
        final Map<dynamic, dynamic> m = e;
        if (m['is_pro'] == true) continue;
        final String cat = ('${m['category'] ?? ''}');
        final String thumb = ('${m['thumbnail_url'] ?? ''}');
        final String canvas = ('${m['canvas_url'] ?? ''}');
        if (cat.isEmpty || thumb.isEmpty || canvas.isEmpty) continue;
        _items.add(_SkyItem(cat, thumb, canvas));
        if (!cats.contains(cat)) cats.add(cat);
      }
      if (mounted) {
        setState(() {
          _cats = cats;
          _cat = cats.isEmpty ? '' : cats.first;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadError = tr('Skies could not be loaded.'));
    }
  }

  Future<void> _setPhoto(Uint8List b, {bool reset = false}) async {
    final ui.Size bd = await imageDimsOf(b);
    final int bLong = math.max(bd.width, bd.height).round();
    final P8Img small = await p8Decode(b, _previewSide);
    final P8Img det = await p8Decode(b, 480);
    final (Float32List, int, int)? pr = await _person(b);
    final List<dynamic> found =
        await compute<List<dynamic>, List<dynamic>>(p8SkyFindJob, <dynamic>[det.rgba, det.w, det.h, pr?.$1, pr?.$2, pr?.$3]);
    final Float32List mask = found[0] as Float32List;
    final double cover = found[1] as double;
    if (!mounted) return;
    setState(() {
      _bytes = b;
      if (reset || _srcLong == 0) _srcLong = bLong;
      _prev = small;
      _raw = mask;
      _rawW = det.w;
      _rawH = det.h;
      _noSky = cover < 0.03;
      if (reset) {
        _history.clear();
        _pick = -1;
        _shown?.dispose();
        _shown = null;
      }
    });
    if (_pick >= 0) _render();
  }

  /// Where people are (so they never turn into sky). Null when no detector is available.
  Future<(Float32List, int, int)?> _person(Uint8List b) async {
    try {
      _seg ??= await Segmenter.load();
      final Segmenter? sg = _seg;
      if (sg == null) return null;
      const bool harness = bool.fromEnvironment('SEG_STUB');
      final String? hook = harness ? Uri.base.queryParameters['mask'] : null;
      if (hook != null && hook.isNotEmpty) {
        final P8Img mi = await p8Decode(await fetchBytes(hook), 4096);
        final Float32List m = Float32List(mi.w * mi.h);
        for (int i = 0; i < m.length; i++) {
          m[i] = mi.rgba[i * 4] / 255.0;
        }
        return (m, mi.w, mi.h);
      }
      final P8Img d = await p8Decode(b, 1024);
      return (await sg.mask(d.rgba, d.w, d.h), d.w, d.h);
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _skyFor(_SkyItem it) async {
    final Uint8List? c = _skyBytes[it.canvas];
    if (c != null) return c;
    try {
      final Uint8List b = await fetchBytes(it.canvas);
      _skyBytes[it.canvas] = b;
      return b;
    } catch (_) {
      return null;
    }
  }

  Future<void> _choose(int idx) async {
    if (_busy || _prev == null) return;
    if (_noSky) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('There is no clear sky in this photo'))));
      return;
    }
    setState(() {
      _busy = true;
      _loadError = null;
    });
    final Uint8List? sb = await _skyFor(_items[idx]);
    if (!mounted) return;
    if (sb == null) {
      setState(() {
        _busy = false;
        _loadError = 'That sky could not be loaded. Check your connection and try again.';
      });
      return;
    }
    _skyPrev = await p8Decode(sb, _previewSide);
    _skyRaw = sb;
    setState(() {
      _pick = idx;
      _showBefore = false;
    });
    await _render();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _render() => timedPreview('sky', _renderImpl);

  Future<void> _renderImpl() async {
    if (_rendering) {
      _dirty = true;
      return;
    }
    final P8Img? im = _prev;
    final P8Img? sky = _skyPrev;
    final Float32List? raw = _raw;
    if (im == null || sky == null || raw == null) return;
    _rendering = true;
    try {
      do {
        _dirty = false;
        final Uint8List px = await compute<List<dynamic>, Uint8List>(p8SkyJob, <dynamic>[
          im.rgba, im.w, im.h, raw, _rawW, _rawH, 0, sky.rgba, sky.w, sky.h, _strength, _soft, _match
        ]);
        final ui.Image img = await p8ToUi(px, im.w, im.h);
        if (!mounted) {
          img.dispose();
        } else {
          setState(() {
            _shown?.dispose();
            _shown = img;
          });
        }
      } while (_dirty && mounted);
    } finally {
      _rendering = false;
    }
  }

  Future<Uint8List?> _exportPng() async {
    if (_bytes == null || _raw == null || _skyRaw == null || _noSky) return null;
    // Full size first; smaller sizes only if the phone cannot hold it, and the
    // user is told when that happens.
    for (final int side in saveSteps(await pickCappedFirst())) {
      try {
        final P8Img full = await p8Decode(_bytes!, side);
        final P8Img sky = await p8Decode(_skyRaw!, side);
        final Uint8List px = await compute<List<dynamic>, Uint8List>(p8SkyJob, <dynamic>[
          full.rgba, full.w, full.h, _raw!, _rawW, _rawH, 0, sky.rgba, sky.w, sky.h, _strength, _soft, _match
        ]);
        final Uint8List? png = await p8ToPng(px, full.w, full.h);
        if (png != null) {
          await noteSaveSize(_bytes, math.max(full.w, full.h), srcLong: _srcLong);
          debugPrint('speed sky-save-size ${full.w}x${full.h} (side $side, source $_srcLong)');
          return png;
        }
      } catch (e) {
        debugPrint('sky save at side $side failed: $e');
      }
    }
    return null;
  }

  /// Make the current sky part of the photo, so another change builds on it. Undo goes back.
  Future<void> _apply() async {
    if (_busy || _pick < 0) return;
    setState(() => _busy = true);
    final Uint8List? png = await _exportPng();
    if (!mounted) return;
    if (png == null) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('That did not work on this photo'))));
      return;
    }
    _history.add(_bytes!);
    await _setPhoto(png, reset: false);
    if (!mounted) return;
    setState(() {
      _pick = -1;
      _shown?.dispose();
      _shown = null;
      _busy = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Sky applied'))));
  }

  Future<void> _undo() async {
    if (_busy) return;
    if (_pick >= 0) {
      setState(() {
        _pick = -1;
        _showBefore = false;
        _shown?.dispose();
        _shown = null;
      });
      return;
    }
    if (_history.isEmpty) return;
    setState(() => _busy = true);
    final Uint8List b = _history.removeLast();
    await _setPhoto(b);
    if (!mounted) return;
    if (mounted) setState(() => _busy = false);
  }

  Widget _stage(VTheme t) {
    final P8Img? im = _prev;
    if (im == null || _bytes == null) {
      return PinnedPreview(child: Center(child: AspectRatio(aspectRatio: 3 / 4, child: const PhotoRef.empty().build(theme: t))));
    }
    final bool res = _pick >= 0 && _shown != null;
    final Widget orig = compareOriginal(_bytes!, previewLongSide(context, fallback: 720));
    return PinnedPreview(
      child: Center(
        child: AspectRatio(
          aspectRatio: im.w / im.h,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.radius),
            child: res
                ? CompareView(theme: t, original: orig, edited: RawImage(image: _shown, fit: BoxFit.contain))
                : orig,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    final List<int> shown = <int>[
      for (int i = 0; i < _items.length; i++)
        if (_items[i].category == _cat) i
    ];
    final bool hasEdit = _pick >= 0;
    return ToolScaffold(
      dirty: _pick >= 0,
      what: tr('This sky will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _exportPng,
      title: tr('AI Sky'),
      subtitle: tr('swap the sky in your photo'),
      bottom: Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(
              onPressed: (hasEdit || _history.isNotEmpty) && !_busy ? _undo : null,
              child: Text(tr('Undo')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              onPressed: hasEdit && !_busy ? _apply : null,
              child: Text(_busy ? tr('Working...') : tr('Apply')),
            ),
          ),
        ],
      ),
      children: <Widget>[
        _stage(t),
        if (_noSky)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr('There is no clear sky in this photo. Pick another photo.'),
                style: TextStyle(color: t.muted, fontSize: 12)),
          ),
        if (_loadError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_loadError!, style: TextStyle(color: t.muted, fontSize: 12)),
          ),
        const SizedBox(height: 10),
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: <Widget>[
              for (final String c in _cats)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(c),
                    selected: c == _cat,
                    onSelected: (bool _) => setState(() => _cat = c),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 64,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: <Widget>[
              for (final int i in shown)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => _choose(i),
                    child: Container(
                      width: 84,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: i == _pick ? t.accent : t.border, width: i == _pick ? 2 : 1),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.network(_items[i].thumb,
                            fit: BoxFit.cover,
                            errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                                ColoredBox(color: t.surfaceAlt)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (hasEdit) ...<Widget>[
          sliderRow(t, tr('Sky strength'), _strength, 0.2, 1.0, (double v) {
            setState(() => _strength = v);
            _render();
          }),
          sliderRow(t, tr('Soft horizon'), _soft, 0.0, 1.0, (double v) {
            setState(() => _soft = v);
            _render();
          }),
          sliderRow(t, tr('Match the light'), _match, 0.0, 1.0, (double v) {
            setState(() => _match = v);
            _render();
          }),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () async {
              if (!await askDiscardEdits(context, dirty: _pick >= 0, what: 'This sky will be lost.')) return;
              final PhotoRef? p = await pickPhoto();
              if (p?.bytes != null && mounted) await _setPhoto(p!.bytes!, reset: true);
            },
            child: Text(tr('Pick photo')),
          ),
        ),
      ],
    );
  }
}
