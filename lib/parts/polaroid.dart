part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* Polaroid: frames drawn in code, saved at the photo's own resolution */
/* ------------------------------------------------------------------ */

/// Decodes a photo at full size (capped so a huge picture cannot run out of memory).
Future<ui.Image?> _p6Decode(PhotoRef p, {int cap = 4096}) async {
  try {
    final Uint8List bytes = p.bytes ?? await fetchBytes(p.url!);
    final ui.Size dims0 = await imageDimsOf(bytes);
    final int w = dims0.width.round(), h = dims0.height.round();
    final int big = math.max(w, h);
    if (big <= cap) {
      final ui.Codec c = await ui.instantiateImageCodec(bytes);
      return (await c.getNextFrame()).image;
    }
    final double sc = cap / big;
    final ui.Codec c =
        await ui.instantiateImageCodec(bytes, targetWidth: (w * sc).round(), targetHeight: (h * sc).round());
    return (await c.getNextFrame()).image;
  } catch (_) {
    return null;
  }
}

Future<Uint8List?> _p6Png(ui.Image img) async {
  final ByteData? d = await img.toByteData(format: ui.ImageByteFormat.png);
  return d?.buffer.asUint8List();
}

/// Frame geometry in units where the square photo is 1000 wide.
class _PolaroidGeom {
  final double border, bottom, paperW, paperH, tilt;
  final double w, h; // whole canvas
  _PolaroidGeom._(this.border, this.bottom, this.paperW, this.paperH, this.tilt, this.w, this.h);

  factory _PolaroidGeom(int style, double tilt) {
    final double b = style == 1 ? 95 : 52;
    final double bot = style == 1 ? 330 : 250;
    final double pw = 1000 + 2 * b;
    final double ph = b + 1000 + bot;
    final double c = math.cos(tilt).abs(), s = math.sin(tilt).abs();
    final double bw = pw * c + ph * s;
    final double bh = pw * s + ph * c;
    final double m = 110;
    return _PolaroidGeom._(b, bot, pw, ph, tilt, bw + 2 * m, bh + 2 * m);
  }
}

/// Biggest zoom: the pinch, the slider and the crop all stop here.
const double kPolaroidMaxZoom = 4.0;

/// The square of the photo that shows inside the frame. Preview and saved file both use this.
Rect _polaroidSrc(double iw, double ih, Offset focus, double zoom) {
  final double side = math.min(iw, ih) / zoom.clamp(1.0, kPolaroidMaxZoom);
  final double l = (focus.dx * iw - side / 2).clamp(0.0, iw - side);
  final double t = (focus.dy * ih - side / 2).clamp(0.0, ih - side);
  return Rect.fromLTWH(l, t, side, side);
}

/// The nearest focus the window can really sit at. A focus outside this range looks the same on screen
/// (the window is held against the edge) but eats the drag: the finger has to travel back through the
/// dead stretch before the photo moves again.
Offset polaroidClampFocus(double iw, double ih, Offset focus, double zoom) {
  final double side = math.min(iw, ih) / zoom.clamp(1.0, kPolaroidMaxZoom);
  final double hx = side / 2 / iw, hy = side / 2 / ih;
  return Offset(focus.dx.clamp(hx, 1 - hx).toDouble(), focus.dy.clamp(hy, 1 - hy).toDouble());
}

/// The caption, laid out on one line that never leaves the 1000-unit paper width: it shrinks to a floor
/// of 28 and then ends in an ellipsis. Arabic is laid out right to left and upright (slanted Arabic letters break).
TextPainter polaroidCaptionPainter(String caption, int style) {
  final String text = caption.trim();
  final bool ar = RegExp(r'[\u0600-\u06FF]').hasMatch(text);
  final bool dark = style == 2;
  final Color ink = dark ? const Color(0xFFF5F0E6) : const Color(0xFF23201B);
  TextPainter make(double fs) => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
              fontSize: fs, color: ink, fontStyle: ar ? FontStyle.normal : FontStyle.italic, fontWeight: FontWeight.w500),
        ),
        textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
        maxLines: 1,
        ellipsis: '\u2026',
        textAlign: TextAlign.center,
      );
  double fs = style == 1 ? 96 : 84;
  for (;;) {
    final TextPainter probe = make(fs)..layout();
    if (probe.width <= 1000 || fs <= 28) break;
    fs -= 4;
  }
  return make(fs)..layout(maxWidth: 1000);
}

/// Output pixels per frame unit. The photo square is saved with the pixels it really shows (a zoomed-in
/// crop is not stretched past what it holds), never less than 600 or more than 4096 wide, and the whole
/// picture stays inside the app's 20 MP render limit.
double polaroidExportScale(double frameW, double frameH, double shownSidePx) {
  final double want = shownSidePx.clamp(600.0, 4096.0).toDouble() / 1000;
  final double cap = math.sqrt(_kMaxOutPixels / (frameW * frameH));
  return math.min(want, cap);
}

/// The saved polaroid as PNG bytes: the frame drawn around the square of [im] that shows, at the pixels
/// that square really holds. Null when the render fails.
Future<Uint8List?> polaroidRender(ui.Image im, int style, double tilt, String caption, Offset focus, double zoom) async {
  try {
    final _PolaroidGeom g = _PolaroidGeom(style, tilt);
    final Rect shown = _polaroidSrc(im.width.toDouble(), im.height.toDouble(), focus, zoom);
    final double k = polaroidExportScale(g.w, g.h, shown.width);
    final int ow = (g.w * k).round(), oh = (g.h * k).round();
    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas cv = Canvas(rec);
    _PolaroidPainter(im, style, tilt, caption, const Color(0xFFEFECE6), focus, zoom, true)
        .paint(cv, Size(ow.toDouble(), oh.toDouble()));
    final ui.Image out = await rec.endRecording().toImage(ow, oh);
    return await _p6Png(out);
  } catch (_) {
    return null;
  }
}

/// True when the screen holds a change that is not in the saved file: frame, tilt, caption, crop or zoom.
bool polaroidIsDirty({
  required int style,
  required double tilt,
  required String caption,
  required Offset focus,
  required double zoom,
  required int savedStyle,
  required double savedTilt,
  required String savedCaption,
  required Offset savedFocus,
  required double savedZoom,
}) =>
    style != savedStyle ||
    (tilt - savedTilt).abs() > 0.001 ||
    caption != savedCaption ||
    (focus - savedFocus).distance > 0.001 ||
    (zoom - savedZoom).abs() > 0.001;

class _PolaroidPainter extends CustomPainter {
  final ui.Image? img;
  final int style;
  final double tilt;
  final String caption;
  final Color backdrop;
  final Offset focus; // centre of the visible square, as a fraction of the photo
  final double zoom; // 1 = the biggest square
  final bool hq; // the saved file: full-quality resampling
  _PolaroidPainter(this.img, this.style, this.tilt, this.caption, this.backdrop,
      [this.focus = const Offset(0.5, 0.5), this.zoom = 1, this.hq = false]);

  @override
  void paint(Canvas canvas, Size size) {
    final _PolaroidGeom g = _PolaroidGeom(style, tilt);
    final double k = size.width / g.w;
    canvas.save();
    canvas.scale(k);
    canvas.drawRect(Rect.fromLTWH(0, 0, g.w, g.h), Paint()..color = backdrop);
    canvas.translate(g.w / 2, g.h / 2);
    canvas.rotate(tilt);
    final Rect paper = Rect.fromCenter(center: Offset.zero, width: g.paperW, height: g.paperH);
    final bool dark = style == 2;
    // soft shadow under the paper
    canvas.drawRect(
      paper.shift(const Offset(0, 28)),
      Paint()
        ..color = const Color(0x40000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 34),
    );
    canvas.drawRect(paper, Paint()..color = dark ? const Color(0xFF111111) : const Color(0xFFFFFDF7));
    final Rect photo = Rect.fromLTWH(paper.left + g.border, paper.top + g.border, 1000, 1000);
    final ui.Image? im = img;
    if (im != null) {
      final double iw = im.width.toDouble(), ih = im.height.toDouble();
      final Rect src = _polaroidSrc(iw, ih, focus, zoom);
      canvas.drawImageRect(im, src, photo, Paint()..filterQuality = hq ? FilterQuality.high : FilterQuality.medium);
    } else {
      canvas.drawRect(photo, Paint()..color = const Color(0xFFDDDDDD));
    }
    if (dark) {
      canvas.drawRect(
        photo.inflate(3),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = const Color(0xFF4A4A4A),
      );
    }
    if (caption.trim().isNotEmpty) {
      final TextPainter tp = polaroidCaptionPainter(caption, style);
      final double cy = photo.bottom + (paper.bottom - photo.bottom) / 2;
      tp.paint(canvas, Offset(-tp.width / 2, cy - tp.height / 2));
    }
    if (style == 3) {
      canvas.save();
      canvas.translate(photo.left + 300, photo.top - 8);
      canvas.rotate(-0.12);
      canvas.drawRect(
        const Rect.fromLTWH(-190, -45, 380, 90),
        Paint()..color = const Color(0xCCF2E3A0),
      );
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PolaroidPainter old) =>
      old.img != img ||
      old.style != style ||
      old.tilt != tilt ||
      old.caption != caption ||
      old.backdrop != backdrop ||
      old.focus != focus ||
      old.zoom != zoom ||
      old.hq != hq;
}

/// A button you press and hold: [onHold] is true while a finger is down, and the button looks pressed.
class _HoldButton extends StatelessWidget {
  final VTheme t;
  final String label;
  final bool held;
  final ValueChanged<bool> onHold;
  const _HoldButton({required this.t, required this.label, required this.held, required this.onHold});

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => onHold(true),
      onPointerUp: (_) => onHold(false),
      onPointerCancel: (_) => onHold(false),
      child: Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: held ? t.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: held ? t.accent : t.border),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: TextStyle(fontSize: 14, color: held ? (t.bg.computeLuminance() < 0.5 ? Colors.black : Colors.white) : t.text),
          ),
        ),
      ),
    );
  }
}

class PolaroidScreen extends StatefulWidget {
  final Variant variant;
  const PolaroidScreen({super.key, required this.variant});

  @override
  State<PolaroidScreen> createState() => _PolaroidScreenState();
}

class _PolaroidScreenState extends State<PolaroidScreen> {
  final GlobalKey _shot = GlobalKey();
  ui.Image? _img;
  int _style = 0;
  int _snapStyle = 0;
  double _snapTilt = -0.03, _snapZoom = 1;
  String _snapCaption = _pt('summer 2026');
  Offset _snapFocus = const Offset(0.5, 0.5);
  bool get _dirtyVsSaved => polaroidIsDirty(
        style: _style,
        tilt: _tilt,
        caption: _caption.text,
        focus: _focus,
        zoom: _zoom,
        savedStyle: _snapStyle,
        savedTilt: _snapTilt,
        savedCaption: _snapCaption,
        savedFocus: _snapFocus,
        savedZoom: _snapZoom,
      );
  void _markSaved() {
    if (!mounted) return;
    setState(() {
        _snapStyle = _style;
        _snapTilt = _tilt;
        _snapZoom = _zoom;
        _snapCaption = _caption.text;
        _snapFocus = _focus;
      });
  }
  double _tilt = -0.03;
  bool _showBefore = false;
  bool _busy = false;
  Offset _focus = const Offset(0.5, 0.5);
  double _zoom = 1;
  Offset _panAcc = Offset.zero;
  Offset _dragFocus = const Offset(0.5, 0.5);
  double _dragZoom = 1;
  final TextEditingController _caption = TextEditingController(text: _pt('summer 2026'));
  final List<(int, double, String, Offset, double)> _undo = <(int, double, String, Offset, double)>[];
  String _lastCaption = _pt('summer 2026');
  Timer? _typingTimer;

  static const List<String> _names = <String>['Classic', 'Thick', 'Black', 'Tape'];
  static const Color _backdrop = Color(0xFFEFECE6);

  @override
  void initState() {
    super.initState();
    savedTick.addListener(_markSaved);
    () async {
      final PhotoRef p = await defaultPhoto();
      final ui.Image? i = await _p6Decode(p);
      if (!mounted) return;
      if (mounted) setState(() => _img = i);
    }();
  }

  @override
  void dispose() {
    savedTick.removeListener(_markSaved);
    _typingTimer?.cancel();
    _caption.dispose();
    super.dispose();
  }

  void _remember() {
    _lastCaption = _caption.text;
    _undo.add((_style, _tilt, _caption.text, _focus, _zoom));
    if (_undo.length > 30) _undo.removeAt(0);
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    final (int, double, String, Offset, double) s = _undo.removeLast();
    setState(() {
      _style = s.$1;
      _focus = s.$4;
      _zoom = s.$5;
      _tilt = s.$2;
      _caption.text = s.$3;
      _lastCaption = s.$3;
    });
    _typingTimer?.cancel();
    _typingTimer = null;
  }

  Future<Uint8List?> _export() async {
    final ui.Image? im = _img;
    if (im == null) return null;
    return polaroidRender(im, _style, _tilt, _caption.text, _focus, _zoom);
  }

  Future<void> _saveNow() async {
    if (_busy || ToolScaffold.saving.value) return;
    if (_img == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Pick a photo first'))));
      return;
    }
    setState(() => _busy = true);
    await WidgetsBinding.instance.endOfFrame; // let the spinner show before the heavy work starts
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final Uint8List? b = await _export();
    bool ok = false;
    if (b != null) ok = await saveChecked(b, 'polaroid-${DateTime.now().millisecondsSinceEpoch}.png');
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(b == null ? tr('Could not save. Try again.') : (ok ? tr('Saved to your photos') : tr(kSaveFailMessage ?? 'That did not work on this photo')))));
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    final _PolaroidGeom g = _PolaroidGeom(_style, _tilt);
    final ui.Image? im = _img;
    return ToolScaffold(
      dirty: _dirtyVsSaved,
      what: tr('This polaroid will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: tr('Polaroid'),
      subtitle: tr('frame, tilt and caption'),
      bottom: Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(
              onPressed: _undo.isEmpty ? null : _undoLast,
              child: Text(tr('Undo')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: FilledButton(
              onPressed: _busy ? null : _saveNow,
              child: _busy
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5)),
                        SizedBox(width: 10),
                        Text(tr('Saving')),
                      ],
                    )
                  : Text(tr('Save')),
            ),
          ),
        ],
      ),
      children: <Widget>[
        PinnedPreview(child: Stack(fit: StackFit.expand, children: <Widget>[
Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: AspectRatio(
              aspectRatio: _showBefore && im != null ? im.width / im.height : g.w / g.h,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: _showBefore && im != null
                    ? RawImage(image: im, fit: BoxFit.contain)
                    : LayoutBuilder(
                        builder: (BuildContext c, BoxConstraints bc) => GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onScaleStart: (ScaleStartDetails d) {
                            _remember();
                            _dragFocus = _focus;
                            _dragZoom = _zoom;
                          },
                          onScaleUpdate: (ScaleUpdateDetails d) {
                            final ui.Image? m = _img;
                            if (m == null) return;
                            final double z = (_dragZoom * d.scale).clamp(1.0, kPolaroidMaxZoom).toDouble();
                            final Rect r0 = _polaroidSrc(m.width.toDouble(), m.height.toDouble(), _dragFocus, z);
                            // screen movement -> photo units (undo the tilt) -> photo pixels
                            final double k = bc.maxWidth / g.w;
                            final double cs = math.cos(-_tilt), sn = math.sin(-_tilt);
                            final Offset u = Offset(d.focalPointDelta.dx, d.focalPointDelta.dy);
                            _panAcc += u;
                            final Offset pu = Offset(_panAcc.dx * cs - _panAcc.dy * sn, _panAcc.dx * sn + _panAcc.dy * cs) / k;
                            final double px = r0.width / 1000;
                            setState(() {
                              _zoom = z;
                              _focus = polaroidClampFocus(
                                m.width.toDouble(),
                                m.height.toDouble(),
                                Offset(_dragFocus.dx - pu.dx * px / m.width, _dragFocus.dy - pu.dy * px / m.height),
                                z,
                              );
                            });
                          },
                          onScaleEnd: (_) => _panAcc = Offset.zero,
                          child: CustomPaint(
                            painter: _PolaroidPainter(im, _style, _tilt, _caption.text, _backdrop, _focus, _zoom),
                            size: Size.infinite,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
          CompareChip(theme: t, showingOriginal: _showBefore, onHold: (bool v) => setState(() => _showBefore = v)),
        ])),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  if (!await askDiscardEdits(context, dirty: _dirtyVsSaved, what: 'This polaroid will be lost.')) return;
                  final PhotoRef? p = await pickPhoto();
                  if (p == null) return;
                  final ui.Image? i = await _p6Decode(p);
                  if (!mounted) return;
                  if (i != null && mounted) {
                    // a new photo starts from the middle at 1x; the old crop would point at the wrong place
                    setState(() {
                      _img = i;
                      _focus = const Offset(0.5, 0.5);
                      _zoom = 1;
                      _undo.clear();
                    });
                    _markSaved();
                  }
                },
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Pick photo'))),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(tr('Drag the photo to choose what shows in the frame.'), style: labelStyle(t, size: 12, muted: true)),
        sectionTitle(t, tr('Frame')),
        Row(
          children: <Widget>[
            for (int i = 0; i < _names.length; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (_style == i) return;
                      _remember();
                      setState(() => _style = i);
                    },
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: cardDecoration(t, selected: _style == i),
                      child: Text(tr(_names[i]), style: labelStyle(t, size: 12, muted: _style != i)),
                    ),
                  ),
                ),
              ),
          ],
        ),
        sectionTitle(t, tr('Caption')),
        themedField(t, controller: _caption, onChanged: (String v) {
          // one undo step per burst of typing
          if (_typingTimer == null) {
            _undo.add((_style, _tilt, _lastCaption, _focus, _zoom));
            if (_undo.length > 30) _undo.removeAt(0);
          }
          _typingTimer?.cancel();
          _typingTimer = Timer(const Duration(milliseconds: 1200), () {
            _typingTimer = null;
            _lastCaption = _caption.text;
          });
          setState(() {});
        }),
        sliderRow(t, tr('Zoom'), _zoom, 1, kPolaroidMaxZoom, (double v) {
          setState(() {
            _zoom = v;
            final ui.Image? m = _img;
            if (m != null) _focus = polaroidClampFocus(m.width.toDouble(), m.height.toDouble(), _focus, v);
          });
        }, onStart: _remember),
        sliderRow(t, tr('Tilt'), _tilt, -0.12, 0.12, (double v) => setState(() => _tilt = v), onStart: _remember),
      ],
    );
  }
}
