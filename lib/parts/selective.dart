part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* Selective edit: paint a region, only that region is adjusted        */
/* ------------------------------------------------------------------ */

class SelectiveScreen extends StatefulWidget {
  final Variant variant;
  const SelectiveScreen({super.key, required this.variant});

  @override
  State<SelectiveScreen> createState() => _SelectiveScreenState();
}

class _SelectiveScreenState extends State<SelectiveScreen> {
  final GlobalKey _shot = GlobalKey();
  late PhotoRef _photo = const PhotoRef.empty();
  ui.Image? _img;
  // Every stroke keeps its own points as photo fractions (what the render and the
  // save use), its own radius fraction, the box it was painted in, and the
  // identity of the photo it was painted on. A stroke from another photo is
  // dropped, never mapped.
  final List<List<Offset>> _strokes = <List<Offset>>[];
  final List<List<Offset>> _frac = <List<Offset>>[];
  final List<Size> _strokeBoxAt = <Size>[];
  final List<double> _strokeRadFrac = <double>[];
  final List<String> _strokeStamp = <String>[];
  String _photoStamp = '';
  // The preview is the save's own maths at preview size. _live covers the moment
  // a finger or a slider is moving, when the fast shader stands in for it.
  ui.Image? _exact;
  int _exactToken = 0;
  bool _live = false;
  // One render at a time, with the decoded preview pixels kept: a slider drag or
  // a fast swipe used to queue a backlog of renders, each re-decoding the photo,
  // which is why the exact preview could arrive seconds late.
  bool _rendering = false;
  bool _dirty = false;
  Uint8List? _prevPx;
  int _prevW = 0, _prevH = 0;
  String _prevKey = '';
  double _amount = 0.4; // -1 darker .. +1 lighter
  double _soft = 0.6;
  double _brush = 46;
  Size _box = Size.zero;
  // preview box takes the photo's own shape, not a fixed 3:4
  double _aspect = 3 / 4;

  double get _gain => 1 + _amount * 0.7;

  String _stampOf(PhotoRef p) => selectivePhotoStamp(p);

  /// A new photo starts clean: no stroke from the last photo can reach a save.
  void _resetFor(PhotoRef p) {
    _photoStamp = _stampOf(p);
    _strokes.clear();
    _frac.clear();
    _strokeBoxAt.clear();
    _strokeRadFrac.clear();
    _strokeStamp.clear();
    _exact?.dispose();
    _exact = null;
    _exactToken++;
    _live = false;
    _prevPx = null;
    _prevKey = '';
  }

  @override
  void dispose() {
    _img?.dispose();
    _exact?.dispose();
    super.dispose();
  }

  Future<void> _load(PhotoRef p) async {
    try {
      final Uint8List bytes = p.bytes ?? await fetchBytes(p.url!);
      final ui.Codec c = await ui.instantiateImageCodec(bytes, targetWidth: 1200);
      final ui.Image im = (await c.getNextFrame()).image;
      if (mounted) {
        setState(() {
          if (_img != im) _img?.dispose();
          _img = im;
          if (im.height > 0) _aspect = im.width / im.height;
        });
      }
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _amount = double.tryParse(Uri.base.queryParameters['amt'] ?? '') ?? _amount;
    defaultPhoto().then((PhotoRef p) {
      if (!mounted) return;
      setState(() {
        _photo = p;
        _resetFor(p);
      });
      _load(p);
    });
  }

  /// The displayed photo rect inside the box, as a fraction of the box.
  double get _fitScale {
    final double bx = _box.width, by = _box.height;
    if (bx <= 0 || by <= 0) return 0;
    final double arW = _aspect <= 0 ? 1.0 : _aspect;
    return math.min(bx / arW, by / 1.0);
  }

  /// Preview point -> photo fraction, through the displayed rect.
  Offset _toFrac(Offset p) {
    final double fit = _fitScale;
    if (fit <= 0) return Offset.zero;
    final double arW = _aspect <= 0 ? 1.0 : _aspect;
    final double offX = (_box.width - arW * fit) / 2;
    final double offY = (_box.height - fit) / 2;
    return Offset((p.dx - offX) / (arW * fit), (p.dy - offY) / fit);
  }

  /// Brush radius as a fraction of the photo short side, so the brush keeps its
  /// on-screen size at any render size.
  double _radFracNow() {
    final double fit = _fitScale;
    if (fit <= 0) return 0;
    final double shortDisp = math.min(_aspect <= 0 ? 1.0 : _aspect, 1.0) * fit;
    if (shortDisp <= 0) return 0;
    return (_brush / 2) / shortDisp;
  }

  void _begin(Offset p) {
    setState(() {
      _strokes.add(<Offset>[p]);
      _frac.add(<Offset>[_toFrac(p)]);
      _strokeBoxAt.add(_box);
      _strokeRadFrac.add(_radFracNow());
      _strokeStamp.add(_photoStamp);
      _live = true;
    });
  }

  void _add(Offset p) {
    setState(() {
      if (_strokes.isEmpty) {
        _strokes.add(<Offset>[p]);
        _frac.add(<Offset>[_toFrac(p)]);
        _strokeBoxAt.add(_box);
        _strokeRadFrac.add(_radFracNow());
        _strokeStamp.add(_photoStamp);
      } else {
        _strokes.last.add(p);
        _frac.last.add(_toFrac(p));
      }
      _live = true;
    });
  }

  /// A second finger landed: drop the stroke it interrupted.
  void _cancelStroke() {
    setState(() {
      if (_strokes.isNotEmpty) _strokes.removeLast();
      if (_frac.isNotEmpty) _frac.removeLast();
      if (_strokeBoxAt.isNotEmpty) _strokeBoxAt.removeLast();
      if (_strokeRadFrac.isNotEmpty) _strokeRadFrac.removeLast();
      if (_strokeStamp.isNotEmpty) _strokeStamp.removeLast();
      _live = false;
    });
    _renderExact();
  }

  /// The finger lifted: replace the fast shader with the save's own maths.
  void _endStroke() {
    _renderExact();
  }

  /// A slider moved: the shader follows the finger. The exact preview is rendered
  /// once, when the slider is let go, so a drag cannot queue a backlog of renders.
  void _sliderChanged() {
    setState(() => _live = true);
  }

  int _previewWidth() {
    int pw = (_box.width * 2).round();
    if (pw > 1200) pw = 1200;
    if (pw < 240) pw = 240;
    final int decoded = _img?.width ?? pw;
    return pw < decoded ? pw : decoded;
  }

  /// The preview: featherAlpha + selectiveApply, the two functions the save uses,
  /// at preview size. The result is cut to the mask so the rest of the photo keeps
  /// its full display resolution.
  Future<void> _renderExact() async {
    if (_rendering) {
      _dirty = true;
      return;
    }
    _rendering = true;
    try {
      do {
        _dirty = false;
        await _renderOnce();
      } while (_dirty);
    } finally {
      _rendering = false;
    }
  }

  Future<void> _renderOnce() => timedPreview('selective', _renderOnceImpl);

  Future<void> _renderOnceImpl() async {
    final int token = ++_exactToken;
    if (_photo.isEmpty || _frac.isEmpty) {
      if (mounted) setState(() { _exact = null; _live = false; });
      return;
    }
    try {
      final int pw = _previewWidth();
      final String key = '$_photoStamp|$pw';
      if (_prevPx == null || _prevKey != key) {
        final Uint8List bytes = _photo.bytes ?? await fetchBytes(_photo.url!);
        final ui.Codec codec = await ui.instantiateImageCodec(bytes, targetWidth: pw);
        final ui.Image im = (await codec.getNextFrame()).image;
        final ByteData? bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (bd == null) return;
        _prevPx = Uint8List.fromList(bd.buffer.asUint8List());
        _prevW = im.width;
        _prevH = im.height;
        _prevKey = key;
      }
      final Uint8List px = _prevPx!;
      final int w = _prevW, h = _prevH;
      final double shortSide = (w < h ? w : h).toDouble();
      // the save's own filter decides which strokes and points count, so the
      // preview can never show a mask the save would draw differently
      final SelectiveKept kept =
          selectiveKeptStrokes(_frac, _strokeRadFrac, _strokeStamp, _photoStamp);
      if (kept.rfUsed <= 0) {
        if (!mounted) return;
        if (mounted) setState(() { _exact?.dispose(); _exact = null; _live = false; });
        return;
      }
      final ui.PictureRecorder mr = ui.PictureRecorder();
      final Canvas mc = Canvas(mr);
      final Path path = selectiveMaskPath(kept, w, h);
      mc.drawPath(path, Paint()..color = const Color(0xFFFFFFFF));
      final ui.Image maskImg = await mr.endRecording().toImage(w, h);
      final ByteData? mb = await maskImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (mb == null) return;
      final double brushPx = 2 * kept.rfUsed * shortSide;
      final Uint8List alpha =
          featherAlpha(mb.buffer.asUint8List(), w, h, selectiveFeather(_soft, brushPx));
      final Uint8List out = selectiveApply(px, alpha, _gain, _amount);
      // The buffer handed to decodeImageFromPixels is premultiplied. Leaving the
      // photo's own colour under alpha 0 added that colour to the whole frame
      // when the image was drawn over the photo, which is the lift the device
      // saw outside the mask. Colour and alpha both have to go to zero.
      for (int i = 0; i < w * h; i++) {
        if (alpha[i] > 0) {
          out[i * 4 + 3] = 255;
        } else {
          final int q = i * 4;
          out[q] = 0;
          out[q + 1] = 0;
          out[q + 2] = 0;
          out[q + 3] = 0;
        }
      }
      final Completer<ui.Image> cc = Completer<ui.Image>();
      ui.decodeImageFromPixels(out, w, h, ui.PixelFormat.rgba8888, cc.complete);
      final ui.Image prev = await cc.future;
      if (token != _exactToken || !mounted) {
        prev.dispose();
        return;
      }
      setState(() {
        _exact?.dispose();
        _exact = prev;
        _live = false;
      });
    } catch (e) {
      debugPrint('selective preview failed: $e');
    }
  }

  /// Save: the same two functions on the original pixels, at the photo's own size.
  Future<Uint8List?> _export() async {
    if (_photo.isEmpty || _frac.isEmpty) return null;
    try {
      final Uint8List bytes = _photo.bytes ?? await fetchBytes(_photo.url!);
      final ui.Size dims0 = await imageDimsOf(bytes);
      final int w0 = dims0.width.round(), h0 = dims0.height.round();
      // save at the photo's own resolution; no cap on a non-upscaling tool
      final int w = w0, h = h0;
      debugPrint('selective-size source ${w0}x$h0 -> $w x $h (no cap)');
      final ui.Codec codec = await ui.instantiateImageCodec(bytes, targetWidth: w, targetHeight: h);
      final ui.Image decoded = (await codec.getNextFrame()).image;
      final ByteData? bd = await decoded.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bd == null) return null;
      final Uint8List px = Uint8List.fromList(bd.buffer.asUint8List());
      final double shortSide = (w < h ? w : h).toDouble();

      // the preview's own filter: whatever counted on screen counts here
      final SelectiveKept k =
          selectiveKeptStrokes(_frac, _strokeRadFrac, _strokeStamp, _photoStamp);
      if (k.rfUsed <= 0) return null;
      final Path path = selectiveMaskPath(k, w, h);
      double allMinX = w.toDouble(), allMinY = h.toDouble(), allMaxX = 0, allMaxY = 0;
      for (final List<Offset> s in k.strokes) {
        for (final Offset o in s) {
          final double cx = (o.dx * w).clamp(0.0, w.toDouble());
          final double cy = (o.dy * h).clamp(0.0, h.toDouble());
          if (cx < allMinX) allMinX = cx;
          if (cy < allMinY) allMinY = cy;
          if (cx > allMaxX) allMaxX = cx;
          if (cy > allMaxY) allMaxY = cy;
        }
      }
      final ui.PictureRecorder mr = ui.PictureRecorder();
      final Canvas mc = Canvas(mr);
      mc.drawPath(path, Paint()..color = const Color(0xFFFFFFFF));
      final ui.Image maskImg = await mr.endRecording().toImage(w, h);
      final ByteData? mb = await maskImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (mb == null) return null;
      final double brushPx = 2 * k.rfUsed * shortSide;
      final int fr = selectiveFeather(_soft, brushPx);
      final Uint8List alpha = featherAlpha(mb.buffer.asUint8List(), w, h, fr);
      final Uint8List out = selectiveApply(px, alpha, _gain, _amount);
      int changed = 0;
      for (int i = 0; i < w * h; i++) {
        if (alpha[i] == 0) continue;
        final int q = i * 4;
        if (out[q] != px[q] || out[q + 1] != px[q + 1] || out[q + 2] != px[q + 2]) changed++;
      }
      debugPrint('selective mask: soft ${_soft.toStringAsFixed(2)} '
          'brush ${_brush.toStringAsFixed(0)} box px -> ${brushPx.toStringAsFixed(0)} px saved, '
          'feather $fr px, ramp ${2 * fr} px per side '
          '(${(2 * fr / brushPx).toStringAsFixed(2)} x brush), '
          'amount ${_amount >= 0 ? '+' : ''}${_amount.toStringAsFixed(2)} '
          'gain ${_gain.toStringAsFixed(2)}, changed $changed px');
      debugPrint('selective photo $_photoStamp ${w}x$h: ${_frac.length} strokes, '
          '${k.keptPts} kept, ${k.droppedPts} dropped, ${k.foreign} foreign, union bbox '
          '${allMinX.toStringAsFixed(0)},${allMinY.toStringAsFixed(0)}-'
          '${allMaxX.toStringAsFixed(0)},${allMaxY.toStringAsFixed(0)}');

      final Completer<ui.Image> cc = Completer<ui.Image>();
      ui.decodeImageFromPixels(out, w, h, ui.PixelFormat.rgba8888, cc.complete);
      final ui.Image img = await cc.future;
      final ByteData? png = await img.toByteData(format: ui.ImageByteFormat.png);
      return png?.buffer.asUint8List();
    } catch (e) {
      debugPrint('selective save failed: $e');
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    return ToolScaffold(
      dirty: _strokes.isNotEmpty,
      what: tr('These changes will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: tr('Selective edit'),
      subtitle: tr('lighten or darken just one part'),
      bottom: Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(
              onPressed: () {
                setState(() {
                  _strokes.clear();
                  _frac.clear();
                  _strokeBoxAt.clear();
                  _strokeRadFrac.clear();
                  _strokeStamp.clear();
                  _exact?.dispose();
                  _exact = null;
                  _exactToken++;
                  _live = false;
                });
              },
              child: Text(tr('Clear mask')),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                if (!await askDiscardEdits(context, dirty: _strokes.isNotEmpty, what: tr('These changes will be lost.'))) return;
                final PhotoRef? p = await pickPhoto();
                if (p != null && mounted) {
                  setState(() {
                    _photo = p;
                    _img?.dispose();
                    _img = null;
                    _resetFor(p);
                  });
                  _load(p);
                }
              },
              child: Text(tr('Pick photo')),
            ),
          ),
        ],
      ),
      children: <Widget>[
        ShotAspect(
          shotKey: _shot,
          aspectRatio: _aspect,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.radius),
            child: LayoutBuilder(builder: (BuildContext c, BoxConstraints cs) {
              _box = Size(cs.maxWidth, cs.maxHeight);
              return ZoomPaintCanvas(
                onStrokeStart: _begin,
                onStrokePoint: _add,
                onStrokeCancel: _cancelStroke,
                onStrokeEnd: _endStroke,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    _photo.build(fit: BoxFit.contain),
                    // the exact preview: the save's own pixels, cut to the mask
                    if (_exact != null && !_live)
                      Positioned.fill(
                        child: RawImage(
                          image: _exact,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.medium,
                        ),
                      ),
                    // while a finger or a slider is moving: the fast shader
                    if (_img != null && _live)
                      CustomPaint(
                        painter: _SelectivePainter(_img!, _strokes, _strokeRadFrac,
                            _aspect, _brush, _soft, _gain,
                            _amount > 0 ? _amount * 0.30 * 255 * 0.6 : 0.0),
                      ),
                  ],
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 8),
        Text(tr('Drag on the photo to paint the part you want to change.'), style: labelStyle(t, size: 11, muted: true)),
        const SizedBox(height: 4),
        sliderRow(t, tr('Darker / lighter'), _amount, -1, 1, (double v) {
          setState(() => _amount = v);
          _sliderChanged();
        }, onEnd: _endStroke),
        sliderRow(t, tr('Edge softness'), _soft, 0.1, 1, (double v) {
          setState(() => _soft = v);
          _sliderChanged();
        }, onEnd: _endStroke),
        sliderRow(t, tr('Brush size'), _brush, 12, 90, (double v) {
          setState(() => _brush = v);
          _sliderChanged();
        }, onEnd: _endStroke),
      ],
    );
  }
}

/// Identity of the photo the strokes and the preview cache belong to. A url is
/// its own identity; picked bytes are identified by length plus a cheap content
/// hash, because two photos with the same byte length (burst shots, re-exports)
/// used to collide: strokes from the old photo survived onto the new one and
/// the new photo was shown the old photo's preview.
String selectivePhotoStamp(PhotoRef p) {
  final String? u = p.url;
  if (u != null) return u;
  final Uint8List? b = p.bytes;
  if (b == null) return 'bytes:0';
  int h = b.length;
  final int step = b.length > 16 ? b.length ~/ 16 : 1;
  for (int i = 0; i < b.length; i += step) {
    h = (h * 31 + b[i]) & 0x3FFFFFFF;
  }
  return 'bytes:${b.length}:$h';
}

/// The strokes both the selective preview and the save keep: a stroke painted
/// on another photo is dropped whole, and a single out-of-frame point is
/// dropped without losing the rest of its stroke. One filter, used by both
/// paths, so the preview and the save can never disagree about which points
/// count.
class SelectiveKept {
  final List<List<Offset>> strokes;
  final List<double> radFrac;
  final double rfUsed;
  final int keptPts, droppedPts, foreign;
  const SelectiveKept(this.strokes, this.radFrac, this.rfUsed, this.keptPts,
      this.droppedPts, this.foreign);
}

SelectiveKept selectiveKeptStrokes(
  List<List<Offset>> frac,
  List<double> radFrac,
  List<String> stamps,
  String photoStamp,
) {
  final List<List<Offset>> strokes = <List<Offset>>[];
  final List<double> rads = <double>[];
  double rfUsed = 0;
  int keptPts = 0, droppedPts = 0, foreign = 0;
  for (int si = 0; si < frac.length; si++) {
    final String stamp = si < stamps.length ? stamps[si] : '';
    if (stamp.isNotEmpty && photoStamp.isNotEmpty && stamp != photoStamp) {
      foreign++;
      continue;
    }
    final double rf = (si < radFrac.length && radFrac[si] > 0) ? radFrac[si] : 0.05;
    final List<Offset> kept = <Offset>[];
    for (final Offset o in frac[si]) {
      // only a single out-of-frame point is dropped; the rest of the stroke stays
      if (o.dx < -0.02 || o.dx > 1.02 || o.dy < -0.02 || o.dy > 1.02) {
        droppedPts++;
        continue;
      }
      kept.add(o);
    }
    if (kept.isEmpty) continue;
    strokes.add(kept);
    rads.add(rf);
    keptPts += kept.length;
    if (rf > rfUsed) rfUsed = rf;
  }
  return SelectiveKept(strokes, rads, rfUsed, keptPts, droppedPts, foreign);
}

/// The mask path for the kept strokes at render size w x h: centres clamped
/// into the frame, each stroke at the radius it was painted with. The preview
/// and the save both draw exactly this.
Path selectiveMaskPath(SelectiveKept k, int w, int h) {
  final double shortSide = (w < h ? w : h).toDouble();
  final Path path = Path();
  for (int si = 0; si < k.strokes.length; si++) {
    final double rad = k.radFrac[si] * shortSide;
    for (final Offset o in k.strokes[si]) {
      final double cx = (o.dx * w).clamp(0.0, w.toDouble());
      final double cy = (o.dy * h).clamp(0.0, h.toDouble());
      path.addOval(Rect.fromCircle(center: Offset(cx, cy), radius: rad));
    }
  }
  return path;
}

/// Feather radius for the selective mask, in saved pixels: a quarter of the
/// brush at full softness, so the whole slider is live. The alpha ramp is twice
/// this per side, which is half the brush at the top of the slider.
int selectiveFeather(double soft, double brushPx) =>
    math.max(1, (soft * brushPx * 0.25).round());

/// Feather for the selective mask: two box-blur passes over the alpha channel.
/// [fr] is in saved pixels and is derived from the brush, so the soft edge keeps
/// the same visual width on a small preview and a full-size save.
Uint8List featherAlpha(Uint8List mask, int w, int h, int fr) {
  Uint8List alpha = Uint8List(w * h);
  for (int i = 0; i < w * h; i++) {
    alpha[i] = mask[i * 4 + 3];
  }
  final int div = fr * 2 + 1;
  for (int pass = 0; pass < 2; pass++) {
    final Uint8List tmp = Uint8List(w * h);
    for (int y = 0; y < h; y++) {
      int sum = 0;
      for (int x = -fr; x <= fr; x++) {
        sum += alpha[y * w + x.clamp(0, w - 1)];
      }
      for (int x = 0; x < w; x++) {
        tmp[y * w + x] = sum ~/ div;
        sum -= alpha[y * w + (x - fr).clamp(0, w - 1)];
        sum += alpha[y * w + (x + fr + 1).clamp(0, w - 1)];
      }
    }
    final Uint8List o2 = Uint8List(w * h);
    for (int x = 0; x < w; x++) {
      int sum = 0;
      for (int y = -fr; y <= fr; y++) {
        sum += tmp[y.clamp(0, h - 1) * w + x];
      }
      for (int y = 0; y < h; y++) {
        o2[y * w + x] = sum ~/ div;
        sum -= tmp[(y - fr).clamp(0, h - 1) * w + x];
        sum += tmp[(y + fr + 1).clamp(0, h - 1) * w + x];
      }
    }
    alpha = o2;
  }
  return alpha;
}

/// Applies the selective adjustment to [px] through [alpha] (0..255) and
/// returns a new buffer. Pixels with no mask coverage are left untouched, so
/// nothing outside the painted region can change.
Uint8List selectiveApply(Uint8List px, Uint8List alpha, double gain, double amount) {
  final Uint8List out = Uint8List.fromList(px);
  final int n = alpha.length;
  for (int i = 0; i < n; i++) {
    final int a = alpha[i];
    if (a == 0) continue;
    final int q = i * 4;
    for (int c = 0; c < 3; c++) {
      final double c0 = px[q + c] / 255;
      double v = (c0 * gain + (amount > 0 ? amount * 0.30 * (1 - c0) * (1 - c0) : 0)) * 255;
      if (v > 235) v = 235 + (v - 235) * 0.35; // soft shoulder
      final int nv = v.round().clamp(0, 255);
      out[q + c] = (nv * a + px[q + c] * (255 - a)) ~/ 255;
    }
  }
  return out;
}

/// The fast stand-in used while a finger or a slider is moving. It is close to
/// the save but not identical; the moment the finger or slider stops, the exact
/// preview above replaces it, so what the user settles on is the saved maths.
class _SelectivePainter extends CustomPainter {
  final ui.Image img;
  final List<List<Offset>> strokes;
  final List<double> radFracs;
  final double aspect;
  final double brush, soft, gain, bias;
  _SelectivePainter(this.img, this.strokes, this.radFracs, this.aspect, this.brush,
      this.soft, this.gain, this.bias);

  @override
  void paint(Canvas canvas, Size size) {
    if (strokes.isEmpty) return;
    final Size src = Size(img.width.toDouble(), img.height.toDouble());
    final FittedSizes fs = applyBoxFit(BoxFit.contain, src, size);
    final Rect dst = Alignment.center.inscribe(fs.destination, Offset.zero & size);
    final double arW = aspect <= 0 ? 1.0 : aspect;
    final double fit = math.min(size.width / arW, size.height);
    final double shortDisp = math.min(arW, 1.0) * fit;
    final List<double> rads = <double>[
      for (int i = 0; i < strokes.length; i++)
        (i < radFracs.length && radFracs[i] > 0) ? radFracs[i] * shortDisp : brush / 2,
    ];
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawImageRect(
      img,
      Offset.zero & src,
      dst,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.matrix(<double>[
          gain, 0, 0, 0, bias,
          0, gain, 0, 0, bias,
          0, 0, gain, 0, bias,
          0, 0, 0, 1, 0,
        ]),
    );
    canvas.saveLayer(Offset.zero & size, Paint()..blendMode = BlendMode.dstIn);
    canvas.drawPath(
      _strokePathRadii(strokes, rads),
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, (soft * brush * 0.35).clamp(1.0, 40.0)),
    );
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SelectivePainter old) => true;
}

/// One path from every stroke, each at its own radius, so a stroke keeps the
/// brush it was painted with.
Path _strokePathRadii(List<List<Offset>> strokes, List<double> radiusPx) {
  final Path p = Path();
  for (int si = 0; si < strokes.length; si++) {
    final List<Offset> s = strokes[si];
    if (s.isEmpty) continue;
    final double r = (si < radiusPx.length && radiusPx[si] > 0) ? radiusPx[si] : 12;
    if (s.length == 1) {
      p.addOval(Rect.fromCircle(center: s.first, radius: r));
      continue;
    }
    for (int i = 1; i < s.length; i++) {
      final Offset a = s[i - 1];
      final Offset b = s[i];
      final double d = (b - a).distance;
      final int n = (d / (r * 0.5)).ceil().clamp(1, 240);
      for (int k = 0; k <= n; k++) {
        p.addOval(Rect.fromCircle(center: Offset.lerp(a, b, k / n)!, radius: r));
      }
    }
  }
  return p;
}
