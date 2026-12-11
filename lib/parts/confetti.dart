part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* Confetti: a still confetti overlay, saved at the photo's own size   */
/* ------------------------------------------------------------------ */

class _ConfettiSettings {
  final double amount; // 0..1
  final double size; // 0..1
  final int seed;
  final bool burst;
  final Offset center; // fraction of the photo
  final bool keepFace;
  const _ConfettiSettings(this.amount, this.size, this.seed, this.burst, this.center, [this.keepFace = true]);
}

const List<Color> _kConfettiColors = <Color>[
  Color(0xFFFF5C8A),
  Color(0xFFFFD166),
  Color(0xFF6EE7B7),
  Color(0xFF7CC4FF),
  Color(0xFFFF9F68),
  Color(0xFFB794F6),
  Color(0xFFFFFFFF),
];

/// Every fixed string the Confetti screen shows, for the language test.
const List<String> kConfettiStrings = <String>[
  'Confetti',
  'sprinkle confetti on your photo',
  'Pick photo',
  'Shuffle',
  'Where',
  'All over',
  'Burst, tap the photo',
  'Faces',
  'Keep the face clear',
  'Tap to move the clear spot',
  'Clear spot size',
  'How much',
  'Piece size',
  'Pick a photo first',
  'Could not open this photo. Try another one.',
  'These confetti edits will be lost.',
];

/// True when what is on screen differs from what was last saved (or opened). Each list holds every
/// setting that shows up in the saved picture: amount, size, shuffle, where, clear spot and its size.
bool confettiIsDirty(List<Object?> now, List<Object?> saved) {
  if (now.length != saved.length) return true;
  for (int i = 0; i < now.length; i++) {
    if (now[i] != saved[i]) return true;
  }
  return false;
}

/// The saved confetti photo as PNG bytes: the photo at its own size (4096 on the long side at most) with
/// the pieces on top. Null when the render fails.
Future<Uint8List?> confettiRender(ui.Image im,
    {required double amount,
    required double size,
    required int seed,
    required bool burst,
    required Offset center,
    required bool keepFace,
    Rect? clear}) async {
  final _ConfettiSettings settings = _ConfettiSettings(amount, size, seed, burst, center, keepFace);
  try {
    final int big = math.max(im.width, im.height);
    final double sc = big > 4096 ? 4096 / big : 1.0;
    final int ow = (im.width * sc).round(), oh = (im.height * sc).round();
    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas cv = Canvas(rec);
    _ConfettiPainter(im, settings, face: clear).paint(cv, Size(ow.toDouble(), oh.toDouble()));
    final ui.Image out = await rec.endRecording().toImage(ow, oh);
    return await _p6Png(out);
  } catch (_) {
    return null;
  }
}

/// Draws the photo and then the same fixed pieces every time: the preview and the saved file match.
class _ConfettiPainter extends CustomPainter {
  final ui.Image? img;
  final _ConfettiSettings s;
  final bool showPhoto;
  final Rect? face; // fraction of the photo, null when no face was found
  final bool preview; // the screen: cheaper resampling while the finger moves. The saved file never uses it.
  _ConfettiPainter(this.img, this.s, {this.showPhoto = true, this.face, this.preview = false});

  @override
  void paint(Canvas canvas, Size size) {
    final ui.Image? im = img;
    if (im != null) {
      canvas.drawImageRect(
        im,
        Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()),
        Offset.zero & size,
        Paint()
          ..filterQuality = (size.width - im.width).abs() < 1
              ? FilterQuality.none
              : (preview ? FilterQuality.medium : FilterQuality.high),
      );
    }
    if (!showPhoto) return;
    final double u = math.min(size.width, size.height);
    final int count = (30 + s.amount * 330).round();
    final double sz = 0.6 + s.size * 1.2;
    final math.Random r = math.Random(s.seed);
    for (int i = 0; i < count; i++) {
      double x, y;
      if (s.burst) {
        final double ang = r.nextDouble() * math.pi * 2;
        final double rad = math.pow(r.nextDouble(), 0.8) * 0.42 * u;
        x = s.center.dx * size.width + math.cos(ang) * rad * 1.25;
        y = s.center.dy * size.height + math.sin(ang) * rad;
      } else {
        x = r.nextDouble() * size.width;
        y = r.nextDouble() * size.height;
      }
      final double rot = r.nextDouble() * math.pi * 2;
      final int shape = r.nextInt(3);
      final Color col = _kConfettiColors[r.nextInt(_kConfettiColors.length)];
      final double a = 0.88 + r.nextDouble() * 0.12;
      final double fe = r.nextDouble();
      if (s.keepFace && face != null) {
        final double d = _faceDist(face!, x, y, size, 0.5 * (0.033 * u * sz) + 0.01 * u);
        // inside the oval: never. Just outside: fewer pieces, fading out to full density (soft edge).
        if (d <= 1.0 || (d < 1.8 && fe < (1.8 - d) / 0.8)) continue;
      }
      final Paint p = Paint()..color = col.withValues(alpha: a);
      final Paint edge = Paint()..color = const Color(0x22000000);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot);
      if (shape == 0) {
        final Rect rc = Rect.fromCenter(center: Offset.zero, width: 0.020 * u * sz, height: 0.033 * u * sz);
        canvas.drawRect(rc.shift(Offset(0, 0.002 * u)), edge);
        canvas.drawRect(rc, p);
      } else if (shape == 1) {
        canvas.drawCircle(Offset(0, 0.002 * u), 0.011 * u * sz, edge);
        canvas.drawCircle(Offset.zero, 0.011 * u * sz, p);
      } else {
        final RRect rc = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: 0.008 * u * sz, height: 0.07 * u * sz),
          Radius.circular(0.004 * u * sz),
        );
        canvas.drawRRect(rc, p);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) =>
      old.img != img ||
      old.showPhoto != showPhoto ||
      old.face != face ||
      old.preview != preview ||
      old.s.amount != s.amount ||
      old.s.size != s.size ||
      old.s.seed != s.seed ||
      old.s.burst != s.burst ||
      old.s.center != s.center ||
      old.s.keepFace != s.keepFace;
}

/// Distance from the clear spot centre in oval units (1 = the edge, grown by [pad] pixels for the piece reach).
double _faceDist(Rect f, double x, double y, Size size, double pad) {
  final double cx = f.center.dx * size.width, cy = f.center.dy * size.height;
  final double a = f.width / 2 * size.width + pad, b = f.height / 2 * size.height + pad;
  final double dx = (x - cx) / a, dy = (y - cy) / b;
  return math.sqrt(dx * dx + dy * dy);
}

/// Finds the head area from the person mask: the top part of the person. Null when there is no person or no mask.
Future<Rect?> _p6FindFace(ui.Image im) async {
  try {
    final Segmenter? seg = await Segmenter.load();
    if (seg == null) return null;
    const int gw = 256;
    final int gh = math.max(16, (gw * im.height / im.width).round());
    final ui.PictureRecorder rec = ui.PictureRecorder();
    Canvas(rec).drawImageRect(im, Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()),
        Rect.fromLTWH(0, 0, gw.toDouble(), gh.toDouble()), Paint()..filterQuality = FilterQuality.medium);
    final ui.Image sm = await rec.endRecording().toImage(gw, gh);
    final ByteData? bd = await sm.toByteData(format: ui.ImageByteFormat.rawRgba);
    sm.dispose();
    if (bd == null) return null;
    final Float32List m = await seg.mask(bd.buffer.asUint8List(), gw, gh);
    int y0 = gh, y1 = -1;
    for (int y = 0; y < gh; y++) {
      for (int x = 0; x < gw; x++) {
        if (m[y * gw + x] > 0.5) {
          y0 = math.min(y0, y);
          y1 = math.max(y1, y);
          break;
        }
      }
    }
    if (y1 < 0 || (y1 - y0) < gh * 0.15) return null;
    final int hy1 = y0 + ((y1 - y0) * 0.42).round();
    int x0 = gw, x1 = -1;
    for (int y = y0; y <= hy1; y++) {
      for (int x = 0; x < gw; x++) {
        if (m[y * gw + x] > 0.5) {
          x0 = math.min(x0, x);
          x1 = math.max(x1, x);
        }
      }
    }
    if (x1 < 0) return null;
    final Rect r = Rect.fromLTRB(x0 / gw, y0 / gh, (x1 + 1) / gw, (hy1 + 1) / gh);
    return Rect.fromCenter(center: r.center, width: math.min(r.width, 0.46), height: math.min(r.height, 0.34));
  } catch (_) {
    return null;
  }
}

class ConfettiScreen extends StatefulWidget {
  final Variant variant;
  const ConfettiScreen({super.key, required this.variant});

  @override
  State<ConfettiScreen> createState() => _ConfettiScreenState();
}

class _ConfettiScreenState extends State<ConfettiScreen> {
  final GlobalKey _shot = GlobalKey();
  ui.Image? _img;
  Rect? _face;
  bool _keepFace = true;
  bool _moveSpot = false;
  double _spotSize = 1;
  double _amount = 0.5;
  double _size = 0.5;
  int _seed = 7;
  bool _burst = false;
  Offset _center = const Offset(0.5, 0.35);
  bool _showBefore = false;
  bool _busy = false;
  final List<_ConfettiSettings> _undo = <_ConfettiSettings>[];
  List<Object?> _savedSig = const <Object?>[];

  List<Object?> get _sig =>
      <Object?>[_amount, _size, _seed, _burst, _center, _keepFace, _spotSize, _face];

  /// What is on screen now counts as saved (a fresh photo, or the file was just written).
  void _markSaved() {
    if (!mounted) return;
    setState(() => _savedSig = _sig);
  }

  @override
  void dispose() {
    savedTick.removeListener(_markSaved);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    savedTick.addListener(_markSaved);
    () async {
      final PhotoRef p = await defaultPhoto();
      final ui.Image? i = await _p6Decode(p);
      final Rect? f = i == null ? null : await _p6FindFace(i);
      if (!mounted) return;
      if (mounted) {
        setState(() {
          _img = i;
          _face = f;
        });
        _markSaved();
      }
    }();
  }

  Rect? get _clearRect {
    final Rect? f = _face;
    if (f == null) return null;
    return Rect.fromCenter(center: f.center, width: f.width * _spotSize, height: f.height * _spotSize);
  }

  _ConfettiSettings get _now => _ConfettiSettings(_amount, _size, _seed, _burst, _center, _keepFace);

  void _remember() {
    _undo.add(_now);
    if (_undo.length > 30) _undo.removeAt(0);
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    final _ConfettiSettings s = _undo.removeLast();
    setState(() {
      _amount = s.amount;
      _size = s.size;
      _seed = s.seed;
      _burst = s.burst;
      _center = s.center;
      _keepFace = s.keepFace;
    });
  }

  Future<Uint8List?> _export() async {
    final ui.Image? im = _img;
    if (im == null) return null;
    return confettiRender(im,
        amount: _amount, size: _size, seed: _seed, burst: _burst, center: _center, keepFace: _keepFace, clear: _clearRect);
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
    if (b != null) ok = await saveChecked(b, 'confetti-${DateTime.now().millisecondsSinceEpoch}.png');
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(b == null ? tr('Could not save. Try again.') : (ok ? tr('Saved to your photos') : tr(kSaveFailMessage ?? 'That did not work on this photo')))));
  }

  void _place(Offset local, Size box) {
    if (_moveSpot) {
      final Rect f = _face ?? const Rect.fromLTWH(0.31, 0.2, 0.38, 0.38);
      final Offset c = Offset((local.dx / box.width).clamp(0.0, 1.0), (local.dy / box.height).clamp(0.0, 1.0));
      setState(() => _face = Rect.fromCenter(center: c, width: f.width, height: f.height));
      return;
    }
    if (!_burst) return;
    setState(() => _center = Offset((local.dx / box.width).clamp(0.0, 1.0), (local.dy / box.height).clamp(0.0, 1.0)));
  }

  Widget _mode(VTheme t, String label, bool on, VoidCallback tap) => Expanded(
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: tap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              alignment: Alignment.center,
              decoration: cardDecoration(t, selected: on),
              child: Text(tr(label), textAlign: TextAlign.center, maxLines: 2, style: labelStyle(t, size: 12, muted: !on)),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    final ui.Image? im = _img;
    final double ar = im == null ? 3 / 4 : im.width / im.height;
    return ToolScaffold(
      dirty: confettiIsDirty(_sig, _savedSig),
      what: tr('These confetti edits will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: tr('Confetti'),
      subtitle: tr('sprinkle confetti on your photo'),
      bottom: Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(onPressed: _undo.isEmpty ? null : _undoLast, child: Text(tr('Undo'))),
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
            constraints: const BoxConstraints(maxWidth: 440),
            child: AspectRatio(
              aspectRatio: ar,
              child: LayoutBuilder(
                builder: (BuildContext c, BoxConstraints bc) {
                  final Size box = Size(bc.maxWidth, bc.maxHeight);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (TapDownDetails d) {
                      if (_burst && !_moveSpot) _remember();
                      _place(d.localPosition, box);
                    },
                    onPanStart: (DragStartDetails d) {
                      if (_burst && !_moveSpot) _remember();
                      _place(d.localPosition, box);
                    },
                    onPanUpdate: (DragUpdateDetails d) => _place(d.localPosition, box),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(t.radius > 12 ? 12 : t.radius),
                      child: CustomPaint(
                        painter: _ConfettiPainter(im, _now, showPhoto: !_showBefore, face: _clearRect, preview: true),
                        size: Size.infinite,
                      ),
                    ),
                  );
                },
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
                  if (!await askDiscardEdits(context, dirty: confettiIsDirty(_sig, _savedSig), what: 'These confetti edits will be lost.')) return;
                  final PhotoRef? p = await pickPhoto();
                  if (p == null) return;
                  final ui.Image? i = await _p6Decode(p);
                  if (i == null) {
                    if (mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(_pt('Could not open this photo. Try another one.'))));
                    }
                    return;
                  }
                  final Rect? f = await _p6FindFace(i);
                  if (!mounted) return;
                  setState(() {
                    _img = i;
                    _face = f;
                    _spotSize = 1;
                    _undo.clear();
                  });
                },
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Pick photo'))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  _remember();
                  setState(() => _seed = _seed + 1);
                },
                child: Text(tr('Shuffle')),
              ),
            ),
          ],
        ),
        sectionTitle(t, tr('Where')),
        Row(
          children: <Widget>[
            _mode(t, 'All over', !_burst, () {
              _remember();
              setState(() => _burst = false);
            }),
            _mode(t, 'Burst, tap the photo', _burst, () {
              _remember();
              setState(() => _burst = true);
            }),
          ],
        ),
        sectionTitle(t, tr('Faces')),
        Row(
          children: <Widget>[
            _mode(t, 'Keep the face clear', _keepFace, () {
              _remember();
              setState(() => _keepFace = !_keepFace);
            }),
            _mode(t, 'Tap to move the clear spot', _moveSpot, () => setState(() => _moveSpot = !_moveSpot)),
          ],
        ),
        sliderRow(t, tr('Clear spot size'), _spotSize, 0.6, 1.4, (double v) => setState(() => _spotSize = v)),
        sliderRow(t, tr('How much'), _amount, 0, 1, (double v) => setState(() => _amount = v), onStart: _remember),
        sliderRow(t, tr('Piece size'), _size, 0, 1, (double v) => setState(() => _size = v), onStart: _remember),
      ],
    );
  }
}
