part of '../quick_tools.dart';

/* ------------------------------------------------------------------ */
/* Paint: colour a painted area, or smooth it                          */
/* ------------------------------------------------------------------ */


Uint8List _boxBlur(Uint8List src, int w, int h, int r) {
  final Uint8List tmp = Uint8List.fromList(src);
  final Uint8List out = Uint8List.fromList(src);
  final int div = r * 2 + 1;
  for (int y = 0; y < h; y++) {
    int sr = 0, sg = 0, sb = 0;
    for (int x = -r; x <= r; x++) {
      final int q = (y * w + x.clamp(0, w - 1)) * 4;
      sr += src[q]; sg += src[q + 1]; sb += src[q + 2];
    }
    for (int x = 0; x < w; x++) {
      final int p = (y * w + x) * 4;
      tmp[p] = sr ~/ div; tmp[p + 1] = sg ~/ div; tmp[p + 2] = sb ~/ div;
      final int a0 = (y * w + (x - r).clamp(0, w - 1)) * 4;
      final int a1 = (y * w + (x + r + 1).clamp(0, w - 1)) * 4;
      sr += src[a1] - src[a0]; sg += src[a1 + 1] - src[a0 + 1]; sb += src[a1 + 2] - src[a0 + 2];
    }
  }
  for (int x = 0; x < w; x++) {
    int sr = 0, sg = 0, sb = 0;
    for (int y = -r; y <= r; y++) {
      final int q = (y.clamp(0, h - 1) * w + x) * 4;
      sr += tmp[q]; sg += tmp[q + 1]; sb += tmp[q + 2];
    }
    for (int y = 0; y < h; y++) {
      final int p = (y * w + x) * 4;
      out[p] = sr ~/ div; out[p + 1] = sg ~/ div; out[p + 2] = sb ~/ div;
      final int a0 = ((y - r).clamp(0, h - 1) * w + x) * 4;
      final int a1 = ((y + r + 1).clamp(0, h - 1) * w + x) * 4;
      sr += tmp[a1] - tmp[a0]; sg += tmp[a1 + 1] - tmp[a0 + 1]; sb += tmp[a1 + 2] - tmp[a0 + 2];
    }
  }
  return out;
}

class PaintToolScreen extends StatefulWidget {
  final String title;
  final String subtitle;
  final bool smooth;
  const PaintToolScreen({
    super.key,
    required this.title,
    required this.subtitle,
    this.smooth = false,
  });

  @override
  State<PaintToolScreen> createState() => _PaintToolScreenState();
}

class _PaintToolScreenState extends State<PaintToolScreen> {
  final List<List<List<Offset>>> _applied = <List<List<Offset>>>[];
  // The same strokes as photo fractions (0..1 of the image) with the identity of
  // the photo they were painted on. A stroke from another photo is dropped, never
  // mapped: strokes used to survive a photo change and reappear on the next photo.
  final List<List<List<Offset>>> _appliedFrac = <List<List<Offset>>>[];
  final List<Size> _appliedBoxAt = <Size>[];
  final List<double> _appliedRadFrac = <double>[];
  final List<String> _appliedStamp = <String>[];
  String _photoStamp = '';
  static const List<Color> _hairSwatches = <Color>[
    Color(0xFF2B1B12),
    Color(0xFF6B3E22),
    Color(0xFFB0723A),
    Color(0xFFD9B26A),
    Color(0xFF7A1F2B),
    Color(0xFF2C3E6B),
    Color(0xFF3C6B4A),
    Color(0xFF8A8F98),
  ];

  static const List<Color> _anySwatches = <Color>[
    Color(0xFFD62828),
    Color(0xFFF77F00),
    Color(0xFFFCBF49),
    Color(0xFF2A9D4B),
    Color(0xFF1B9AAA),
    Color(0xFF2E5BFF),
    Color(0xFF7B3FE4),
    Color(0xFFE85D9E),
  ];
  List<Color> get _swatches => widget.title == tr('Colour swap') ? _anySwatches : _hairSwatches;

  final GlobalKey _shot = GlobalKey();
  late PhotoRef _photo = const PhotoRef.empty();
  final List<List<Offset>> _strokes = <List<Offset>>[];
  final List<List<Offset>> _frac = <List<Offset>>[];
  final List<Size> _strokeBoxAt = <Size>[];
  final List<double> _strokeRadFrac = <double>[];
  final List<String> _strokeStamp = <String>[];
  double _brush = 40;
  double _strength = 0.6;
  int _colour = 1;
  bool _busy = false;
  Uint8List? _resultPng;
  bool _showOrig = false;
  Size _box = Size.zero;
  Segmenter? _seg;
  HairSeg? _hairSeg;
  // Hair colour: the model's hair mask for the whole photo, computed once and
  // reused for every colour tap, so a tap does not wait for the model again.
  Float32List? _hairAuto;
  int _hairAutoW = 0, _hairAutoH = 0;
  Uint8List? _hairAutoFor;
  // The mask is worked out while the screen settles, so the first colour tap is
  // as fast as the tenth. A tap that lands before it is ready is remembered.
  bool _hairPrep = false;
  int? _hairPendingTap;
  bool _usingHair = false;
  int _pw = 0, _ph = 0;
  // preview box takes the photo's own shape, not a fixed 3:4
  double _aspect = 3 / 4;

  /// Hair colour must stay on hair. The stroke only says where to look; the
  /// person mask and a colour/luma match to the painted hair decide what gets
  /// recoloured.
  bool get _hairMode =>
      widget.title == tr('Hair colour') || widget.title == 'Hair colour';

  @override
  void initState() {
    super.initState();
    _colour = (int.tryParse(Uri.base.queryParameters['sw'] ?? '') ?? _colour).clamp(0, 7);
    // Smoothing at full strength airbrushes skin. Start lower and let the slider push it.
    if (widget.smooth) _strength = 0.42;
    defaultPhoto().then((PhotoRef p) {
      if (mounted) {
        setState(() {
          _photo = p;
          _resetFor(p);
        });
      }
      _readAspect(p);
      _prepareHair();
    });
    Segmenter.load().then((Segmenter? s) {
      if (mounted && s != null) setState(() => _seg = s);
    });
    // the hair model is used by hair colour, and by colour swap to keep hair
    // strands that fall over the object from being recoloured with it
    HairSeg.load().then((HairSeg? h) {
      if (mounted && h != null) {
        setState(() => _hairSeg = h);
        _prepareHair();
      }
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
    });
  }

  /// Identity of the photo a stroke belongs to.
  String _stampOf(PhotoRef p) =>
      p.url ?? 'bytes:${p.bytes?.length ?? 0}';

  /// Every stroke list is emptied and re-stamped for a new photo, including the
  /// applied ones: a stroke from another photo must never reach the save.
  void _resetFor(PhotoRef p) {
    _hairAuto = null;
    _hairAutoW = 0;
    _hairAutoH = 0;
    _hairAutoFor = null;
    _hairPendingTap = null;
    _photoStamp = _stampOf(p);
    _strokes.clear();
    _frac.clear();
    _strokeBoxAt.clear();
    _strokeRadFrac.clear();
    _strokeStamp.clear();
    _applied.clear();
    _appliedFrac.clear();
    _appliedBoxAt.clear();
    _appliedRadFrac.clear();
    _appliedStamp.clear();
  }

  /// Preview point -> photo fraction, through the displayed rect.
  Offset _toFrac(Offset p) {
    final double bx = _box.width, by = _box.height;
    if (bx <= 0 || by <= 0) return Offset.zero;
    final double arW = _aspect <= 0 ? 1.0 : _aspect, arH = 1.0;
    final double fit = math.min(bx / arW, by / arH);
    final double offX = (bx - arW * fit) / 2, offY = (by - arH * fit) / 2;
    return Offset((p.dx - offX) / (arW * fit), (p.dy - offY) / (arH * fit));
  }

  /// Brush radius as a fraction of the image short side, so the brush keeps its
  /// on-screen size at any save resolution.
  double _radFracNow() {
    final double bx = _box.width, by = _box.height;
    if (bx <= 0 || by <= 0) return 0;
    final double arW = _aspect <= 0 ? 1.0 : _aspect, arH = 1.0;
    final double fit = math.min(bx / arW, by / arH);
    final double shortDisp = math.min(arW, arH) * fit;
    if (shortDisp <= 0) return 0;
    return (_brush / 2) / shortDisp;
  }

  /// A stroke starts its own list: every stroke keeps its own points, its box and
  /// its photo stamp, and all strokes on this photo are unioned at save.
  void _begin(Offset p) {
    setState(() {
      _strokes.add(<Offset>[p]);
      _frac.add(<Offset>[_toFrac(p)]);
      _strokeBoxAt.add(_box);
      _strokeRadFrac.add(_radFracNow());
      _strokeStamp.add(_photoStamp);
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
    });
  }

  /// Size the preview to the photo itself so the picture fills the box.
  void _readAspect(PhotoRef p) {
    photoAspect(p).then((double? a) {
      if (mounted && a != null && a > 0) setState(() => _aspect = a);
    });
  }

  /// Bilinear read of a low-resolution confidence map. Nearest-neighbour reads
  /// of the 1024-wide mask were what made the recolour look like an 8 px mosaic.
  static double _bilinear(Float32List m, int mw, int mh, double fx, double fy) {
    final double gx = (fx * (mw - 1)).clamp(0.0, (mw - 1).toDouble());
    final double gy = (fy * (mh - 1)).clamp(0.0, (mh - 1).toDouble());
    final int x0 = gx.floor(), y0 = gy.floor();
    final int x1 = (x0 + 1).clamp(0, mw - 1), y1 = (y0 + 1).clamp(0, mh - 1);
    final double tx = gx - x0, ty = gy - y0;
    final double a = m[y0 * mw + x0], b = m[y0 * mw + x1];
    final double c = m[y1 * mw + x0], d = m[y1 * mw + x1];
    return (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty;
  }

  /// Person confidence for the whole photo, computed at 1024 on the long side
  /// and sampled back up where it is needed.
  ///
  /// With [box], only that box is masked, in one pass of the model at its own
  /// 256 grid, and the result is placed back into a full-frame mask that is 0
  /// outside the box. The model sees 256x256 whatever it is given, so over a
  /// small box each cell covers a fraction of a pixel instead of four pixels:
  /// the hairline is defined where the stroke is instead of on a grid stretched
  /// over the whole photo. Nothing outside the box is ever recoloured, so zeros
  /// there cost nothing.
  Future<Float32List?> _personMask(Uint8List px, int w, int h, {Rect? box}) async {
    final Segmenter? seg = _seg;
    final HairSeg? hs = _hairSeg;
    if (seg == null && hs == null) return null;
    if (box != null && hs != null) {
      final int bx0 = box.left.floor().clamp(0, w - 1);
      final int by0 = box.top.floor().clamp(0, h - 1);
      final int bx1 = box.right.ceil().clamp(bx0 + 1, w);
      final int by1 = box.bottom.ceil().clamp(by0 + 1, h);
      final int bw = bx1 - bx0, bh = by1 - by0;
      if (bw >= 32 && bh >= 32 && (bw < w || bh < h)) {
        final Uint8List crop = Uint8List(bw * bh * 4);
        for (int y = 0; y < bh; y++) {
          final int src = ((by0 + y) * w + bx0) * 4;
          crop.setRange(y * bw * 4, (y + 1) * bw * 4, px, src);
        }
        try {
          final Float32List m = await hs.mask(crop, bw, bh);
          // The tile lands in a frame-sized mask capped at 1024 on the long
          // side, exactly the size the whole-frame mask has today, so this
          // costs no extra memory at 12 MP. The detail comes from the tile
          // itself: the box gets the model's 256 cells instead of the ~38 it
          // gets when 256 cells are spread over the whole frame.
          final int long = w > h ? w : h;
          final double msc = long > 1024 ? 1024 / long : 1.0;
          final int mw = math.max(1, (w * msc).round());
          final int mh = math.max(1, (h * msc).round());
          final int mx0 = (bx0 * msc).floor().clamp(0, mw - 1);
          final int my0 = (by0 * msc).floor().clamp(0, mh - 1);
          final int mx1 = (bx1 * msc).ceil().clamp(mx0 + 1, mw);
          final int my1 = (by1 * msc).ceil().clamp(my0 + 1, mh);
          final int rw = mx1 - mx0, rh = my1 - my0;
          final Float32List outMask = Float32List(mw * mh);
          for (int y = 0; y < rh; y++) {
            final int sy = (y * bh ~/ rh).clamp(0, bh - 1);
            final int dst = (my0 + y) * mw + mx0;
            for (int x = 0; x < rw; x++) {
              outMask[dst + x] = m[(sy * bw + (x * bw ~/ rw).clamp(0, bw - 1))];
            }
          }
          _usingHair = true;
          _pw = mw;
          _ph = mh;
          debugPrint('hair mask: one tile ${bw}x$bh at $bx0,$by0 into '
              '${mw}x$mh (${(mw * mh * 4 / 1048576).toStringAsFixed(1)} MB)');
          return outMask;
        } catch (e) {
          debugPrint('hair tile failed, falling back to the whole frame: $e');
        }
      }
    }
    final int long = w > h ? w : h;
    final double sc = long > 1024 ? 1024 / long : 1.0;
    final int mw = math.max(1, (w * sc).round()), mh = math.max(1, (h * sc).round());
    final Uint8List small = Uint8List(mw * mh * 4);
    for (int y = 0; y < mh; y++) {
      final int sy = (y * h) ~/ mh;
      for (int x = 0; x < mw; x++) {
        final int sx = (x * w) ~/ mw;
        final int si = (sy * w + sx) * 4, di = (y * mw + x) * 4;
        small[di] = px[si];
        small[di + 1] = px[si + 1];
        small[di + 2] = px[si + 2];
        small[di + 3] = 255;
      }
    }
    try {
      final Float32List m =
          hs != null ? await hs.mask(small, mw, mh) : await seg!.mask(small, mw, mh);
      _usingHair = hs != null;
      _pw = mw;
      _ph = mh;
      return m;
    } catch (e) {
      debugPrint('hair mask failed: $e');
      return null;
    }
  }

  /// Replays every recorded stroke on the original pixels at [maxSide].
  Future<Uint8List?> _fillPng(List<List<Offset>> strokes, int maxSide,
      {String tag = 'save',
      List<Size>? boxes,
      List<double>? radFracs,
      List<String>? stamps}) async {
    // hair mode can colour without a stroke: its region is the model's hair mask
    final bool autoHairOnly = _hairMode && strokes.isEmpty && _hairSeg != null;
    if (_photo.isEmpty || (strokes.isEmpty && !autoHairOnly)) return null;
    try {
      final Uint8List bytes = _photo.bytes ?? await fetchBytes(_photo.url!);
      final ui.Size dims0 = await imageDimsOf(bytes);
      final int w0 = dims0.width.round(), h0 = dims0.height.round();
      final int longSide = w0 > h0 ? w0 : h0;
      final double sc = longSide > maxSide ? maxSide / longSide : 1.0;
      final int w = (w0 * sc).round(), h = (h0 * sc).round();
      debugPrint('$tag-size source ${w0}x$h0 -> $w x $h (maxSide $maxSide)');
      final ui.Codec codec = await ui.instantiateImageCodec(bytes, targetWidth: w, targetHeight: h);
      final ui.FrameInfo fi = await codec.getNextFrame();
      final ByteData? bd = await fi.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bd == null) throw StateError('decode failed');
      final Uint8List px = Uint8List.fromList(bd.buffer.asUint8List());

      // Strokes arrive as photo fractions, so the mapping needs no box and no
      // offset and cannot drift when the preview re-lays out.
      final double shortSide = (w < h ? w : h).toDouble();
      final Path path = Path();
      int kept = 0, dropped = 0, foreign = 0;
      double allMinX = w.toDouble(), allMinY = h.toDouble(), allMaxX = 0, allMaxY = 0;
      for (int si = 0; si < strokes.length; si++) {
        final List<Offset> stroke = strokes[si];
        final String stamp = (stamps != null && si < stamps.length) ? stamps[si] : '';
        final Size box = (boxes != null && si < boxes.length) ? boxes[si] : Size.zero;
        if (stamp.isNotEmpty && _photoStamp.isNotEmpty && stamp != _photoStamp) {
          foreign++;
          debugPrint('$tag stroke ${si + 1}/${strokes.length}: dropped, painted on another '
              'photo ($stamp vs $_photoStamp)');
          continue;
        }
        final double rf = (radFracs != null && si < radFracs.length && radFracs[si] > 0)
            ? radFracs[si]
            : 0.05;
        final double rad = rf * shortSide;
        double minX = w.toDouble(), minY = h.toDouble(), maxX = 0, maxY = 0;
        int sKept = 0, sDropped = 0;
        for (final Offset o in stroke) {
          // only a single out-of-frame point is dropped; the rest of the stroke stays
          if (o.dx < -0.02 || o.dx > 1.02 || o.dy < -0.02 || o.dy > 1.02) {
            sDropped++;
            continue;
          }
          final double cx = (o.dx * w).clamp(0.0, w.toDouble());
          final double cy = (o.dy * h).clamp(0.0, h.toDouble());
          if (cx < minX) minX = cx;
          if (cy < minY) minY = cy;
          if (cx > maxX) maxX = cx;
          if (cy > maxY) maxY = cy;
          if (cx < allMinX) allMinX = cx;
          if (cy < allMinY) allMinY = cy;
          if (cx > allMaxX) allMaxX = cx;
          if (cy > allMaxY) allMaxY = cy;
          sKept++;
          path.addOval(Rect.fromCircle(center: Offset(cx, cy), radius: rad));
        }
        kept += sKept;
        dropped += sDropped;
        debugPrint('$tag stroke ${si + 1}/${strokes.length}: $sKept points'
            '${sDropped > 0 ? ' ($sDropped dropped)' : ''}, '
            'box ${box.width.toStringAsFixed(0)}x${box.height.toStringAsFixed(0)}, '
            'stamp $stamp, radius ${rad.toStringAsFixed(0)} px, '
            'bbox ${minX.toStringAsFixed(0)},${minY.toStringAsFixed(0)}-'
            '${maxX.toStringAsFixed(0)},${maxY.toStringAsFixed(0)}');
      }
      debugPrint('$tag photo $_photoStamp ${w}x$h: ${strokes.length} strokes, '
          '$kept points kept, $dropped points dropped, $foreign foreign dropped, '
          'bbox ${allMinX.toStringAsFixed(0)},${allMinY.toStringAsFixed(0)}-'
          '${allMaxX.toStringAsFixed(0)},${allMaxY.toStringAsFixed(0)}');
      final ui.PictureRecorder mr = ui.PictureRecorder();
      final Canvas mc = Canvas(mr);
      mc.drawPath(path, Paint()..color = const Color(0xFFFFFFFF));
      final ui.Image maskImg = await mr.endRecording().toImage(w, h);
      final ByteData? mb = await maskImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (mb == null) throw StateError('mask failed');
      final Uint8List mask = mb.buffer.asUint8List();

      // the brush is one size for the whole screen, so the widest recorded
      // radius is the one the mask and the recolour use
      double rfUsed = 0.05;
      if (radFracs != null) {
        for (final double v in radFracs) {
          if (v > rfUsed) rfUsed = v;
        }
      }
      final double brushPxNow = 2 * rfUsed * shortSide;

      // Feather a few pixels only. Half a brush (up to 30 px) spread the colour
      // far past the stroke, which produced the visible glow. The cap is a fraction of
      // the photo, not a fixed 4 px: a fixed cap made the 1280-wide preview's
      // edge three times softer than the same edge in the saved photo.
      final int fr = (brushPxNow * 0.075)
          .round()
          .clamp(1, math.max(1, (shortSide * 0.0013).round()));
      final Uint8List alpha = Uint8List(w * h);
      for (int i = 0; i < w * h; i++) {
        alpha[i] = mask[i * 4 + 3];
      }
      final Uint8List tmp = Uint8List(w * h);
      final int div = fr * 2 + 1;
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
      for (int x = 0; x < w; x++) {
        int sum = 0;
        for (int y = -fr; y <= fr; y++) {
          sum += tmp[y.clamp(0, h - 1) * w + x];
        }
        for (int y = 0; y < h; y++) {
          alpha[y * w + x] = sum ~/ div;
          sum -= tmp[(y - fr).clamp(0, h - 1) * w + x];
          sum += tmp[(y + fr + 1).clamp(0, h - 1) * w + x];
        }
      }

      final Uint8List out = Uint8List.fromList(px);
      // Hair lying over the painted skin must not be smoothed into it, and the
      // skin's own texture has to survive: the mask protects the strands, a
      // lower ceiling keeps the pores.
      final Float32List? hairMask = (widget.smooth || _hairSeg != null)
          ? await _personMask(px, w, h)
          : null;
      if (widget.smooth) {
        // The blur has to be measured against the photo, not against a fixed
        // number of pixels: at full save size a radius of ten barely moves a
        // pore, which is why the effect came out at a third of a level.
        final int longSide = w > h ? w : h;
        final int br =
            (longSide / 250.0 * (0.45 + _strength * 0.75)).round().clamp(6, 56);
        final Uint8List b1 = _boxBlur(px, w, h, br);
        final Uint8List blurred = _boxBlur(b1, w, h, br);
        final double s2 = (_strength * 1.25).clamp(0.0, 0.85);
        final Uint8List lum = Uint8List(w * h);
        for (int i = 0; i < w * h; i++) {
          final int p = i * 4;
          lum[i] = ((px[p] * 299 + px[p + 1] * 587 + px[p + 2] * 114) ~/ 1000).clamp(0, 255);
        }
        for (int i = 0; i < w * h; i++) {
          if (alpha[i] < 4) continue;
          final int x = i % w, y = i ~/ w;
          final int l = lum[y * w + (x > 0 ? x - 1 : 0)];
          final int r = lum[y * w + (x < w - 1 ? x + 1 : w - 1)];
          final int u = lum[(y > 0 ? y - 1 : 0) * w + x];
          final int dn = lum[(y < h - 1 ? y + 1 : h - 1) * w + x];
          final int grad = (r - l).abs() + (dn - u).abs();
          final double g2 = grad / 42.0;
          final double keep = 1.0 / (1.0 + g2 * g2);
          double hairK = 1.0;
          if (hairMask != null && _pw > 0) {
            double hm = ((_bilinear(hairMask, _pw, _ph, x / w, y / h) - 0.30) / 0.40).clamp(0.0, 1.0);
            hm = hm * hm * (3 - 2 * hm);
            hairK = 1.0 - hm;
          }
          final int a = ((alpha[i] / 255) * s2 * keep * hairK * 255).round().clamp(0, 255);
          if (a == 0) continue;
          final int p = i * 4;
          out[p] = ((blurred[p] * a) + (px[p] * (255 - a))) ~/ 255;
          out[p + 1] = ((blurred[p + 1] * a) + (px[p + 1] * (255 - a))) ~/ 255;
          out[p + 2] = ((blurred[p + 2] * a) + (px[p + 2] * (255 - a))) ~/ 255;
        }
      } else {
        // Colour swap: the stroke says where to look, the object it sits on is
        // what changes. recolour.dart grows the region along colour and edges,
        // refines the edge with a guided filter, leaves hair alone and moves
        // only hue and chroma so folds and highlights survive.
        final Color c = _swatches[_colour];
        // Color.r/g/b are 0..1 in this SDK: the recolour maths works in 0..255,
        // so passing them raw made the swatch a near-zero chroma and the water
        // came out neutral grey.
        final double swR = (c.r * 255).clamp(0, 255);
        final double swG = (c.g * 255).clamp(0, 255);
        final double swB = (c.b * 255).clamp(0, 255);
        // hair colour masks only what the stroke covers: one tile over the
        // stroke box, at the model's own resolution, instead of a 256 grid
        // stretched over the whole photo.
        Rect? hairBox;
        if (_hairMode) {
          double minX = 1, minY = 1, maxX = 0, maxY = 0;
          for (final List<Offset> s in strokes) {
            for (final Offset o in s) {
              if (o.dx < minX) minX = o.dx;
              if (o.dy < minY) minY = o.dy;
              if (o.dx > maxX) maxX = o.dx;
              if (o.dy > maxY) maxY = o.dy;
            }
          }
          if (maxX > minX || maxY > minY) {
            final double pad = 2 * rfUsed + 0.02;
            hairBox = Rect.fromLTRB(
                ((minX - pad).clamp(0.0, 1.0)) * w,
                ((minY - pad).clamp(0.0, 1.0)) * h,
                ((maxX + pad).clamp(0.0, 1.0)) * w,
                ((maxY + pad).clamp(0.0, 1.0)) * h);
          }
        }
        // No strokes in hair mode: the model's own hair mask is the region, so
        // a colour tap colours the hair without any brushing.
        final bool autoHair = _hairMode && strokes.isEmpty;
        Float32List? hair;
        if (_hairSeg != null) {
          if (autoHair) {
            final Uint8List? src = _photo.bytes;
            if (_hairAuto == null || !identical(_hairAutoFor, src)) {
              hair = await _personMask(px, w, h);
              _hairAuto = hair;
              _hairAutoW = _pw;
              _hairAutoH = _ph;
              _hairAutoFor = src;
              debugPrint('hair auto: mask ${_pw}x$_ph cached');
            } else {
              hair = _hairAuto;
              _pw = _hairAutoW;
              _ph = _hairAutoH;
            }
          } else {
            hair = await _personMask(px, w, h, box: hairBox);
          }
        }
        final Uint8List strokeMask = Uint8List(w * h);
        if (autoHair && hair != null && _pw > 0 && _ph > 0) {
          // the mask is the stroke: same resolution rules as the mask itself
          for (int y = 0; y < h; y++) {
            final int my = (y * _ph ~/ h).clamp(0, _ph - 1);
            for (int x = 0; x < w; x++) {
              final int mx = (x * _pw ~/ w).clamp(0, _pw - 1);
              if (hair[my * _pw + mx] > 0.5) strokeMask[y * w + x] = 1;
            }
          }
        } else {
          for (int i = 0; i < w * h; i++) {
            strokeMask[i] = alpha[i] > 127 ? 1 : 0;
          }
        }
        final int brushPx = brushPxNow.round().clamp(4, 4000);
        final RecolourResult rr = recolourMasked(
            px, w, h, strokeMask, brushPx, swR, swG, swB, _strength,
            hair: hair, hw: _pw, hh: _ph, hairIsTarget: _hairMode,
            useSimilarity: false,
            // hair goes from black to platinum; colour swap keeps its shading
            moveLuma: _hairMode);
        debugPrint('recolour: ${_hairMode ? 'hair' : 'swap'} mode, '
            '${rr.regionPx} px region, hair mask ${hair != null}, '
            'mask size ${_pw}x$_ph');
        out.setAll(0, rr.px);
      }

      final Completer<ui.Image> cc = Completer<ui.Image>();
      ui.decodeImageFromPixels(out, w, h, ui.PixelFormat.rgba8888, cc.complete);
      final ui.Image img = await cc.future;
      final ByteData? png = await img.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('encode failed');
      return png.buffer.asUint8List();
    } catch (e) {
      kLastFillError = '$e'; debugPrint('fill failed: $e');
      return null;
    }
  }

  /// Works out the hair mask for the photo on screen before anyone taps, so
  /// the first colour lands immediately.
  Future<void> _prepareHair() async {
    if (!_hairMode || _hairPrep || _hairAuto != null) return;
    if (_photo.isEmpty || _hairSeg == null) return;
    setState(() => _hairPrep = true);
    try {
      final Uint8List bytes = _photo.bytes ?? await fetchBytes(_photo.url!);
      final ui.Image full = await decodeImage(bytes);
      final int longSide = full.width > full.height ? full.width : full.height;
      final double sc = longSide > 720 ? 720 / longSide : 1.0;
      final ui.Image pv = sc < 1.0 ? await scaleImage(full, (full.width * sc).round()) : full;
      final Uint8List px = await rawRgba(pv);
      final Float32List? m = await _personMask(px, pv.width, pv.height);
      if (m != null) {
        _hairAuto = m;
        _hairAutoW = _pw;
        _hairAutoH = _ph;
        _hairAutoFor = _photo.bytes;
        debugPrint('hair auto: mask ready ${_hairAutoW}x$_hairAutoH');
      }
    } catch (e) {
      debugPrint('hair auto: preparation failed $e');
    }
    if (!mounted) return;
    setState(() => _hairPrep = false);
    final int? tap = _hairPendingTap;
    _hairPendingTap = null;
    if (tap != null) {
      setState(() => _colour = tap);
      _run();
    }
  }

  Future<void> _run() async {
    // hair mode colours on its own mask, so it does not need a stroke
    final bool autoHair = _hairMode && _strokes.isEmpty && _hairSeg != null;
    if (_busy || _photo.isEmpty || (_strokes.isEmpty && !autoHair)) return;
    setState(() => _busy = true);
    final Uint8List? out = await _fillPng(_frac, 1280,
        tag: 'preview', boxes: _strokeBoxAt, radFracs: _strokeRadFrac, stamps: _strokeStamp);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (out != null) {
        _resultPng = out;
        _showOrig = false;
        _applied.add(<List<Offset>>[for (final List<Offset> s in _strokes) List<Offset>.from(s)]);
        _appliedFrac.add(<List<Offset>>[for (final List<Offset> s in _frac) List<Offset>.from(s)]);
        _appliedBoxAt.addAll(_strokeBoxAt);
        _appliedRadFrac.addAll(_strokeRadFrac);
        _appliedStamp.addAll(_strokeStamp);
        _strokes.clear();
        _frac.clear();
        _strokeBoxAt.clear();
        _strokeRadFrac.clear();
        _strokeStamp.clear();
      } else {
        final bool dbg = Uri.base.queryParameters['dbg'] == '1';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: Duration(seconds: dbg ? 25 : 4),
            content: Text(dbg ? 'failed: $kLastFillError' : tr('That did not work on this photo')),
          ),
        );
      }
    });
  }

  /// Start over means the photo is back to untouched: the pending strokes, the
  /// strokes already applied, the result buffer and every per-stroke record all
  /// go. Clearing only the white overlay left the applied strokes in the saved
  /// file: the screen said the work was gone and the save still had it.
  void _clearAll() {
    setState(() {
      _strokes.clear();
      _frac.clear();
      _strokeBoxAt.clear();
      _strokeRadFrac.clear();
      _strokeStamp.clear();
      _applied.clear();
      _appliedFrac.clear();
      _appliedBoxAt.clear();
      _appliedRadFrac.clear();
      _appliedStamp.clear();
      _resultPng = null;
      _showOrig = false;
    });
    debugPrint('paint reset: 0 strokes, 0 applied runs, result buffer cleared');
  }

  /// Save path: every stroke applied to the original pixels.
  Future<Uint8List?> _export() async {
    final List<List<Offset>> all = <List<Offset>>[
      for (final List<List<Offset>> run in _appliedFrac) ...run,
      for (final List<Offset> s in _frac) s,
    ];
    // Nothing painted: the saved photo is the original file, at its own size.
    if (all.isEmpty) {
      if (_photo.bytes != null) return _photo.bytes;
      if (_photo.url != null) return await fetchBytes(_photo.url!);
    }
    // The saved photo keeps the photo's own resolution: the first attempt is
    // uncapped, and the smaller sizes exist only for the case where the full
    // size genuinely runs out of memory.
    for (final int side in <int>[1 << 30, 2400, 1280, 900]) {
      final Uint8List? b = await _fillPng(all, side,
          boxes: <Size>[..._appliedBoxAt, ..._strokeBoxAt],
          radFracs: <double>[..._appliedRadFrac, ..._strokeRadFrac],
          stamps: <String>[..._appliedStamp, ..._strokeStamp]);
      if (b != null) {
        await noteSaveSize(_photo.bytes, side);
        return b;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = currentTheme;
    return ToolScaffold(
      dirty: _applied.isNotEmpty || _strokes.isNotEmpty,
      what: tr('These strokes will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: widget.title,
      subtitle: widget.subtitle,
      bottom: Column(
        children: <Widget>[
          SizedBox(
            width: double.infinity,
            // same rule as Remove spot: no second run while a save is reading
            child: ValueListenableBuilder<bool>(
              valueListenable: ToolScaffold.saving,
              builder: (BuildContext c, bool saving, Widget? _) => FilledButton(
                onPressed: (saving || _busy || _photo.isEmpty || _strokes.isEmpty)
                    ? null
                    : _run,
                child: Text(_busy ? tr('Working...') : (widget.smooth ? tr('Smooth it') : tr('Colour it'))),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: _clearAll,
                  child: Text(tr('Start over')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    if (!await askDiscardEdits(context, dirty: _applied.isNotEmpty || _strokes.isNotEmpty, what: 'These strokes will be lost.')) return;
                    final PhotoRef? p = await pickPhoto();
                    if (p != null && mounted) {
                      setState(() => _photo = p);
                      _clearAll();
                      _resetFor(p);
                      _readAspect(p);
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
          aspectRatio: _aspect,
          child: Stack(fit: StackFit.expand, children: <Widget>[
ClipRRect(
            borderRadius: BorderRadius.circular(t.radius),
            child: ClipRect(
              child: LayoutBuilder(builder: (BuildContext c, BoxConstraints cs) {
                _box = Size(cs.maxWidth, cs.maxHeight);
                return ZoomPaintCanvas(
                  onStrokeStart: _begin,
                  onStrokePoint: _add,
                  onStrokeCancel: _cancelStroke,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      if (_resultPng != null && !_showOrig)
                        Image.memory(_resultPng!, fit: BoxFit.contain, gaplessPlayback: true)
                      else
                        _photo.build(fit: BoxFit.contain, theme: t),
                      if (_resultPng == null)
                        CustomPaint(
                          painter: _HealPainter(_strokes, _brush, Colors.white.withValues(alpha: 0.22)),
                        ),
                    ],
                  ),
                );
              }),
            ),
          ),
            if (_resultPng != null)
              CompareChip(theme: t, showingOriginal: _showOrig, onHold: (bool v) => setState(() => _showOrig = v)),
          ]),
        ),
        const SizedBox(height: 6),
        if (_hairMode && _hairPrep)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: <Widget>[
              const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 8),
              Text(tr('Finding the hair...'), style: labelStyle(t, size: 11, muted: true)),
            ]),
          ),
        if (!widget.smooth) ...<Widget>[
          Row(
            children: <Widget>[
              for (int i = 0; i < _swatches.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (_hairMode && _hairAuto == null && _hairPrep) {
                        // the mask is nearly there: remember the tap and apply
                        // it the moment it lands, instead of working twice
                        setState(() => _colour = i);
                        _hairPendingTap = i;
                        return;
                      }
                      setState(() => _colour = i);
                      if (_hairMode) _run();
                    },
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: _swatches[i],
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _colour == i ? t.accent : t.border,
                          width: _colour == i ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
        ],
        sliderRow(t, tr('Brush size'), _brush, 8, 90, (double v) => setState(() => _brush = v)),
        sliderRow(t, widget.smooth ? tr('Amount') : tr('Strength'), _strength, 0, 1, (double v) => setState(() => _strength = v)),
        const SizedBox(height: 12),
      ],
    );
  }
}

