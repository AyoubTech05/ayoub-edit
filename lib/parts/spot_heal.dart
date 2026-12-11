part of '../quick_tools.dart';

/* ------------------------------------------------------------------ */
/* Spot heal: paint over something and it is filled from nearby pixels */
/* ------------------------------------------------------------------ */

/// What one heal produced: the saved image, and the same image before the
/// fill so the screen can show a before/after.
class HealOut {
  final Uint8List png;
  final Uint8List? before;
  const HealOut(this.png, this.before);
}

/// The photo's rectangle inside a preview box of [b]: the picture is drawn
/// whole (contain), so the box and the photo's own shape give it exactly.
Rect photoRectIn(Size b, double aspect) {
  double dw = b.width, dh = dw / aspect;
  if (dh > b.height) {
    dh = b.height;
    dw = dh * aspect;
  }
  return Rect.fromLTWH((b.width - dw) / 2, (b.height - dh) / 2, dw, dh);
}

/// The whole heal exactly as the screen runs it: decode at [maxSide], build the
/// mask from the stroke fractions, fill, encode. The screen and the harness
/// call this same function, so a test can never drift from the device path.
Future<HealOut?> healPngBytes(
  Uint8List bytes, {
  required Size box,
  required double aspect,
  required double brush,
  required double hard,
  required List<List<Offset>> strokes,
  required int maxSide,
  bool limitArea = false,
  // the before/after image is only for the on-screen preview; encoding it at
  // full save size cost 2.7 s of the 12 MP save for nothing
  bool wantBefore = true,
}) async {
    final Stopwatch sw = Stopwatch()..start();
  final ui.Size dims0 = await imageDimsOf(bytes);
  final int w0 = dims0.width.round(), h0 = dims0.height.round();
    final int longSide = w0 > h0 ? w0 : h0;
    final double sc = longSide > maxSide ? maxSide / longSide : 1.0;
    final int w = (w0 * sc).round(), h = (h0 * sc).round();
    final ui.Codec codec = await ui.instantiateImageCodec(bytes, targetWidth: w, targetHeight: h);
    final ui.FrameInfo fi = await codec.getNextFrame();
    final ui.Image decoded = fi.image;
    final ByteData? bd = await decoded.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) throw StateError('decode failed');
    final Uint8List px = Uint8List.fromList(bd.buffer.asUint8List());
    debugPrint('heal timing: decode+pixels ${sw.elapsedMilliseconds} ms');
  final ByteData? beforePng =
      wantBefore ? await decoded.toByteData(format: ui.ImageByteFormat.png) : null;
  debugPrint('heal timing: before-png ${sw.elapsedMilliseconds} ms');

    // Strokes are fractions of the photo's rectangle, so the mask is built
    // the same way at every working size and for every stroke.
    final Rect r0 = photoRectIn(box, aspect);
    final double shownW = r0.width == 0 ? w.toDouble() : r0.width;
    final double rad = (brush * (w / shownW)) / 2;

    final Path path = Path();
    for (final List<Offset> s in strokes) {
      for (final Offset o in s) {
        path.addOval(Rect.fromCircle(center: Offset(o.dx * w, o.dy * h), radius: rad));
      }
    }
    final ui.PictureRecorder mr = ui.PictureRecorder();
    final Canvas mc = Canvas(mr);
    mc.drawPath(path, Paint()..color = const Color(0xFFFFFFFF));
    final ui.Image maskImg = await mr.endRecording().toImage(w, h);
    final ByteData? mb = await maskImg.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (mb == null) throw StateError('mask failed');
    final Uint8List mask = mb.buffer.asUint8List();

    int x0 = w, y0 = h, x1 = -1, y1 = -1;
    int painted = 0;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        if (mask[(y * w + x) * 4 + 3] > 100) {
          painted++;
          if (x < x0) x0 = x;
          if (x > x1) x1 = x;
          if (y < y0) y0 = y;
          if (y > y1) y1 = y;
        }
      }
    }
    debugPrint('heal source ${w0}x$h0 working ${w}x$h box ${box.width.toStringAsFixed(1)}x'
      '${box.height.toStringAsFixed(1)} aspect ${aspect.toStringAsFixed(3)} '
      'rad ${rad.toStringAsFixed(1)} painted $painted '
      'maskBox $x0,$y0-$x1,$y1');
  if (x1 < 0) throw StateError('nothing painted');
    // a large share of the photo cannot be filled in believably: refuse
    if (limitArea && painted > w * h * 0.08) {
      kLastFillError = 'toobig';
      return null;
    }

    final Uint8List? filledImg = spotFill(
      px,
      w,
      h,
      mask,
      strokeRad: rad.round(),
      // the softness ramp follows the brush: a fixed pixel cap would stop
      // scaling with the photo, so it is capped at the brush radius itself
      feather: ((1 - hard) * rad * 1.2).round().clamp(0, rad.round()),
      limitArea: limitArea,
    );
    debugPrint('heal timing: mask ${sw.elapsedMilliseconds} ms');
  debugPrint(kLastFillLog);
    if (filledImg == null) return null;
    final Uint8List out = filledImg;

    final Completer<ui.Image> cc = Completer<ui.Image>();
    ui.decodeImageFromPixels(out, w, h, ui.PixelFormat.rgba8888, cc.complete);
    final ui.Image img = await cc.future;
    final ByteData? png = await img.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw StateError('encode failed');
    final Uint8List pngBytes = png.buffer.asUint8List();
    return HealOut(pngBytes, beforePng == null ? null : beforePng.buffer.asUint8List());
}

class HealToolScreen extends StatefulWidget {
  final String title;
  final String subtitle;
  const HealToolScreen({
    super.key,
    required this.title,
    this.subtitle = '',
  });

  @override
  State<HealToolScreen> createState() => _HealToolScreenState();
}

class _HealToolScreenState extends State<HealToolScreen> {
  final GlobalKey _shot = GlobalKey();

  late PhotoRef _photo = const PhotoRef.empty();
  final List<List<Offset>> _strokes = <List<Offset>>[];
  double _brush = 42;
  bool _brushSet = false;
  bool _brushTouched = false;
  double _hard = 0.55;
  bool _busy = false;
  bool _showBefore = false;
  Uint8List? _resultPng;
  Uint8List? _beforePng;
  Size _box = Size.zero;
  // the brush is in preview points, so the range follows the photo on screen
  double get _brushMin => _box.width == 0 ? 8 : math.min(_box.width, _box.height) * 0.04;
  double get _brushMax => _box.width == 0 ? 90 : math.min(_box.width, _box.height) * 0.40;
  // preview box takes the photo's own shape, not a fixed 4:5
  double _aspect = 4 / 5;
  final List<Uint8List> _undo = <Uint8List>[];
  final List<List<List<Offset>>> _applied = <List<List<Offset>>>[];

  @override
  void initState() {
    super.initState();
    defaultPhoto().then((PhotoRef p) {
      if (mounted) setState(() => _photo = p);
      _readAspect(p);
    });
  }

  /// Size the preview to the photo itself. A fixed box leaves the picture
  /// letterboxed and the tool row away from it.
  void _readAspect(PhotoRef p) {
    photoAspect(p).then((double? a) {
      if (mounted && a != null && a > 0) setState(() => _aspect = a);
    });
  }

  /// A second finger landed: the stroke it interrupted is dropped whole.
  void _cancelStroke() {
    setState(() {
      if (_strokes.isNotEmpty) _strokes.removeLast();
    });
  }

  /// The photo's rectangle inside the preview box: the image is drawn whole
  /// (contain), so the box and the photo's own shape give it exactly.
  Rect _photoRect(Size b) => photoRectIn(b, _aspect);

  /// Strokes are kept as a fraction of the photo's own rectangle, taken at the
  /// moment of painting. A later fill, at any working size, maps them through
  /// the same rectangle, so a second stroke can never land away from its paint.
  void _add(Offset p) {
    final Rect r = _photoRect(_box);
    if (r.width <= 0 || r.height <= 0) return;
    final Offset n = Offset((p.dx - r.left) / r.width, (p.dy - r.top) / r.height);
    setState(() {
      if (_strokes.isEmpty) _strokes.add(<Offset>[]);
      _strokes.last.add(n);
    });
  }

  /// Back to the untouched photo: pending strokes, applied runs, the result
  /// buffer, the before-image and the undo stack all go. Clearing only the
  /// on-screen result left the applied runs in the saved file, so the screen
  /// said the work was gone and the save still had it.
  void _clearAll() {
    setState(() {
      _strokes.clear();
      _applied.clear();
      _resultPng = null;
      _beforePng = null;
      _undo.clear();
      _showBefore = false;
    });
    debugPrint('heal reset: 0 strokes, 0 applied runs, result buffer cleared');
  }

  void _undoLast() {
    if (_undo.isEmpty) {
      _clearAll();
      return;
    }
    setState(() {
      _resultPng = _undo.removeLast();
      _strokes.clear();
    });
  }

  /// Re-applies every stroke recorded so far to the original pixels at [maxSide].
  Future<Uint8List?> _fillPng(List<List<Offset>> strokes, int maxSide, {bool limitArea = false, bool wantBefore = true}) async {
    if (_photo.isEmpty || strokes.isEmpty) return null;
    try {
      final Uint8List bytes = _photo.bytes ?? await fetchBytes(_photo.url!);
      final HealOut? out = await healPngBytes(bytes,
          box: _box,
          aspect: _aspect,
          brush: _brush,
          hard: _hard,
          strokes: strokes,
          maxSide: maxSide,
          limitArea: limitArea,
          wantBefore: wantBefore);
      if (out == null) return null;
      if (out.before != null && _beforePng == null) _beforePng = out.before;
      return out.png;
    } catch (e) {
      kLastFillError = '$e';
      debugPrint('fill failed: $e');
      return null;
    }
  }

  Future<void> _run() async {
    // Every way out of this handler names itself in the log. A tap that does
    // nothing used to leave no line at all, so a swallowed touch and a refusal
    // looked the same from the outside.
    debugPrint('heal tap: busy $_busy, photo ${_photo.isEmpty ? 'none' : 'ok'}, '
        'strokes ${_strokes.length}, box ${_box.width.toStringAsFixed(0)}x'
        '${_box.height.toStringAsFixed(0)}, brush ${_brush.toStringAsFixed(0)}');
    if (_busy) {
      debugPrint('heal tap: refused, a heal is already running');
      return;
    }
    if (_photo.isEmpty) {
      debugPrint('heal tap: refused, no photo');
      return;
    }
    if (_strokes.isEmpty) {
      debugPrint('heal tap: refused, no stroke painted');
      return;
    }
    setState(() => _busy = true);
    // The preview refused any stroke over 8 percent of the frame while the save
    // had no such limit, so a spot the preview refused saved fine. One rule now:
    // the preview pass has no area limit either.
    final Stopwatch sw = Stopwatch()..start();
    final Uint8List? out = await _fillPng(_strokes, 1280);
    debugPrint('heal tap: preview ${out == null ? 'failed' : 'ready'} after '
        '${sw.elapsedMilliseconds} ms'
        '${out == null ? ' ($kLastFillError)' : ' (${out.length ~/ 1024} KB)'}');
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (out != null) {
        if (_resultPng != null) _undo.add(_resultPng!);
        _resultPng = out;
        _applied.add(<List<Offset>>[for (final List<Offset> s in _strokes) List<Offset>.from(s)]);
        _strokes.clear();
      } else {
        final bool dbg = Uri.base.queryParameters['dbg'] == '1';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: Duration(seconds: dbg ? 25 : 4),
            content: Text(kLastFillError == 'toobig'
                ? 'That area is too big to remove cleanly. Paint a smaller spot.'
                : (dbg ? 'failed: $kLastFillError' : 'That did not work on this photo')),
          ),
        );
      }
    });
  }

  /// Save path: the whole edit, on the original pixels.
  Future<Uint8List?> _export() async {
    final List<List<Offset>> all = <List<Offset>>[
      for (final List<List<Offset>> run in _applied) ...run,
      for (final List<Offset> s in _strokes) s,
    ];
    // Nothing painted: the saved photo is the original file, at its own size.
    if (all.isEmpty) {
      if (_photo.bytes != null) return _photo.bytes;
      if (_photo.url != null) return await fetchBytes(_photo.url!);
    }
    // saved at the photo's own size; the smaller sizes are memory fallbacks
    for (final int side in <int>[1 << 30, 2400, 1280, 900]) {
      final Uint8List? b = await _fillPng(all, side, wantBefore: false);
      debugPrint('heal save: side $side '
          'strokes ${all.length} -> '
          '${b == null ? 'failed' : '${b.length} bytes'}');
      if (b != null) {
        debugPrint('heal save: saved size from ${_photo.bytes?.length ?? 0} source bytes');
        await noteSaveSize(_photo.bytes, side);
        return b;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = currentTheme;
    final Uint8List? shown = _showBefore ? _beforePng : _resultPng;
    return ToolScaffold(
      dirty: _strokes.isNotEmpty || _applied.isNotEmpty,
      what: tr('These touch-ups will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: widget.title,
      subtitle: widget.subtitle,
      bottom: Column(
        children: <Widget>[
          SizedBox(
            width: double.infinity,
            // a tap during a save would start a second heal on the buffer the
            // save is reading, so this button is disabled exactly like Save
            child: ValueListenableBuilder<bool>(
              valueListenable: ToolScaffold.saving,
              builder: (BuildContext c, bool saving, Widget? _) => FilledButton(
                onPressed: (saving || _busy || _photo.isEmpty || _strokes.isEmpty)
                    ? null
                    : _run,
                child: Text(_busy ? tr('Working...') : tr('Remove spot')),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(
              onPressed: (_resultPng == null && _strokes.isEmpty) ? null : _undoLast,
              child: Text(tr('Undo')),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                if (!await askDiscardEdits(context, dirty: _strokes.isNotEmpty || _applied.isNotEmpty, what: tr('These touch-ups will be lost.'))) return;
                final PhotoRef? p = await pickPhoto();
                if (p != null && mounted) {
                  setState(() => _photo = p);
                  // strokes already applied to the previous photo must not be
                  // replayed onto this one
                  _clearAll();
                  _readAspect(p);
                }
              },
              child: Text(tr('New photo')),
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
                if (!_brushSet && cs.maxWidth > 0 && cs.maxHeight > 0) {
                  _brushSet = true;
                  final double short = math.min(cs.maxWidth, cs.maxHeight);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_brushTouched) {
                      // 4% of the short side is a blemish-sized brush; the
                      // old 12% painted a third of a face in one dab.
                      setState(() => _brush = math.max(short * 0.08, 12));
                    }
                  });
                }
                return ZoomPaintCanvas(
                  onStrokeStart: _add,
                  onStrokePoint: _add,
                  onStrokeCancel: _cancelStroke,
                  child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        if (shown != null)
                          Image.memory(shown, fit: BoxFit.contain, gaplessPlayback: true)
                        else
                          _photo.build(fit: BoxFit.contain, theme: t),
                        if (!_showBefore)
                          CustomPaint(
                            painter: _HealPainter(_strokes, _brush, Colors.white.withValues(alpha: 0.22),
                                rect: _photoRect(_box)),
                          ),
                      ],
                  ),
                );
              }),
            ),
          ),
            if (_resultPng != null)
              CompareChip(theme: t, showingOriginal: _showBefore, onHold: (bool v) => setState(() => _showBefore = v)),
          ]),
        ),
        sliderRow(
          t,
          tr('Brush size'),
          _brush,
          _brushMin,
          _brushMax,
          (double v) => setState(() {
            _brushTouched = true;
            _brush = v;
          }),
        ),
        sliderRow(t, tr('Edge softness'), _hard, 0, 1, (double v) => setState(() => _hard = v)),
        const SizedBox(height: 8),
        Text(tr('Paint over the whole object, not part of it.'), style: labelStyle(t, size: 10, muted: true)),
      ],
    );
  }
}

class _HealPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final double width;
  final Color color;
  final Rect rect;
  _HealPainter(this.strokes, this.width, this.color, {this.rect = Rect.zero});

  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    for (final List<Offset> s in strokes) {
      for (final Offset o in s) {
        // heal strokes are fractions of the photo's rect; the paint brush keeps
        // raw box coordinates, which is what its own mapping expects
        final Offset c = rect.width <= 0
            ? o
            : Offset(rect.left + o.dx * rect.width, rect.top + o.dy * rect.height);
        canvas.drawOval(Rect.fromCircle(center: c, radius: width / 2), p);
      }
    }
  }

  @override
  bool shouldRepaint(_HealPainter old) => true;
}
