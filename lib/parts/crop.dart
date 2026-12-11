part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* Crop: aspect presets, zoom and move, saved from the real pixels      */
/* Shared helpers below are also used by the passport maker.            */
/* ------------------------------------------------------------------ */

/// The part of the photo (in photo pixels) that ends up in the result.
/// [fx], [fy] are the centre of the window as a fraction of the photo.
Rect _cropSource(double iw, double ih, double aspect, double zoom, double fx, double fy,
    {bool allowOutside = false}) {
  final double bw = math.min(iw, ih * aspect);
  final double bh = bw / aspect;
  final double w = bw / zoom;
  final double h = bh / zoom;
  double cx = fx * iw;
  double cy = fy * ih;
  if (allowOutside) {
    cx = cx.clamp(0.0, iw).toDouble();
    cy = cy.clamp(0.0, ih).toDouble();
  } else {
    cx = cx.clamp(w / 2, math.max(w / 2, iw - w / 2)).toDouble();
    cy = cy.clamp(h / 2, math.max(h / 2, ih - h / 2)).toDouble();
  }
  return Rect.fromCenter(center: Offset(cx, cy), width: w, height: h);
}

/// Draws [src] (photo pixels) of [img] into [dst]. Anything outside the photo shows [bg].
/// Preview and Save both go through this one function, so they always match.
void _paintCrop(Canvas c, ui.Image img, Rect src, Rect dst, {Color? bg}) {
  if (bg != null) c.drawRect(dst, Paint()..color = bg);
  final Rect all = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
  final Rect vis = src.intersect(all);
  if (vis.width <= 0 || vis.height <= 0) return;
  final double sx = dst.width / src.width;
  final double sy = dst.height / src.height;
  final Rect d = Rect.fromLTRB(
    dst.left + (vis.left - src.left) * sx,
    dst.top + (vis.top - src.top) * sy,
    dst.left + (vis.right - src.left) * sx,
    dst.top + (vis.bottom - src.top) * sy,
  );
  c.drawImageRect(img, vis, d, Paint()
    ..filterQuality = FilterQuality.high
    ..isAntiAlias = true);
}

/// Biggest picture the app renders in one go. Above this the GPU can hand back an empty picture
/// (seen with an 8000 x 6000 photo), so the result is scaled down evenly to fit.
const int _kMaxOutPixels = 20000000;

/// Set by the last render: true when the result had to be scaled down to the limit above.
bool _lastScaled = false;

/// True when the picture has real content. A blank (fully transparent) render is never saved.
Future<bool> _hasContent(ui.Image im) async {
  final ui.PictureRecorder rec = ui.PictureRecorder();
  Canvas(rec).drawImageRect(im, Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()),
      const Rect.fromLTWH(0, 0, 16, 16), Paint()..filterQuality = FilterQuality.medium);
  final ui.Image tiny = await rec.endRecording().toImage(16, 16);
  final ByteData? bd = await tiny.toByteData(format: ui.ImageByteFormat.rawRgba);
  tiny.dispose();
  if (bd == null) return false;
  // Content = some pixel that is not transparent and not pure black. This catches the empty
  // (transparent) render seen with huge photos and an opaque all-black render. It cannot tell a
  // wrong-but-real-looking picture from a right one.
  for (int i = 0; i < bd.lengthInBytes; i += 4) {
    if (bd.getUint8(i + 3) > 0 && (bd.getUint8(i) | bd.getUint8(i + 1) | bd.getUint8(i + 2)) > 2) return true;
  }
  return false;
}

Future<Uint8List?> _cropPng(ui.Image img, Rect src, int w, int h, {Color? bg}) async {
  _lastScaled = false;
  if (w < 1 || h < 1) return null;
  if (w * h > _kMaxOutPixels) {
    _lastScaled = true;
    final double k = math.sqrt(_kMaxOutPixels / (w * h));
    w = math.max(1, (w * k).floor());
    h = math.max(1, (h * k).floor());
  }
  final ui.PictureRecorder rec = ui.PictureRecorder();
  final Canvas c = Canvas(rec);
  _paintCrop(c, img, src, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), bg: bg);
  final ui.Image out = await rec.endRecording().toImage(w, h);
  if (!await _hasContent(out)) {
    out.dispose();
    return null;
  }
  final ByteData? bd = await out.toByteData(format: ui.ImageByteFormat.png);
  out.dispose();
  return bd?.buffer.asUint8List();
}

Future<ui.Image?> _loadPhotoImage(PhotoRef p) async {
  try {
    final Uint8List bytes = p.bytes ?? await fetchBytes(p.url!);
    return await decodeImage(bytes);
  } catch (_) {
    return null;
  }
}

Future<void> _saveResult(BuildContext context, Future<Uint8List?> Function() make, String prefix) async {
  final Uint8List? b = await make();
  if (!context.mounted) return;
  if (b == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(kSaveFailMessage ?? 'That did not work on this photo'))),
    );
    return;
  }
  final bool saved = await saveChecked(b, '$prefix-${DateTime.now().millisecondsSinceEpoch}.png');
  if (!context.mounted) return;
  if (!saved) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(kSaveFailMessage ?? 'That did not work on this photo'))),
    );
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      duration: Uri.base.queryParameters['autosave'] == '1' ? const Duration(hours: 1) : const Duration(seconds: 3),
      content: Text(_lastScaled ? tr('Saved at a smaller size to fit') : tr('Saved to your photos')),
    ),
  );
}

class _FramePainter extends CustomPainter {
  final ui.Image? img;
  final Rect src;
  final Color? bg;
  final bool grid;
  final Color lineColor;
  const _FramePainter(this.img, this.src, this.bg, this.grid, this.lineColor);

  @override
  void paint(Canvas canvas, Size size) {
    final Rect dst = Offset.zero & size;
    final ui.Image? i = img;
    if (i != null) _paintCrop(canvas, i, src, dst, bg: bg);
    if (grid) {
      final Paint p = Paint()
        ..color = lineColor
        ..strokeWidth = 1;
      for (int k = 1; k < 3; k++) {
        canvas.drawLine(Offset(size.width * k / 3, 0), Offset(size.width * k / 3, size.height), p);
        canvas.drawLine(Offset(0, size.height * k / 3), Offset(size.width, size.height * k / 3), p);
      }
    }
  }

  @override
  bool shouldRepaint(_FramePainter o) =>
      o.img != img || o.src != src || o.bg != bg || o.grid != grid;
}

class _SmallAction extends StatelessWidget {
  final VTheme t;
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool on;
  const _SmallAction({required this.t, required this.icon, required this.label, this.onTap, this.on = false});

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: cardDecoration(t, selected: on),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 16, color: enabled ? t.text : t.muted),
            const SizedBox(width: 6),
            Text(label, style: labelStyle(t, size: 12, muted: !enabled)),
          ],
        ),
      ),
    );
  }
}

class _CropState {
  final int aspect;
  final double zoom, fx, fy;
  const _CropState(this.aspect, this.zoom, this.fx, this.fy);
}

class CropScreen extends StatefulWidget {
  final Variant variant;
  const CropScreen({super.key, required this.variant});

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  final GlobalKey _shot = GlobalKey();
  PhotoRef _photo = const PhotoRef.empty();
  ui.Image? _img;
  int _aspect = 0;
  double _zoom = 1;
  double _fx = 0.5, _fy = 0.5;
  bool _before = false;
  bool _saving = false;
  final List<_CropState> _undo = <_CropState>[];
  Size _frame = const Size(300, 300);
  double _startZoom = 1;

  static final List<String> _labels = <String>[tr('Original'), tr('Square'), '4:5', '3:4', '16:9', '9:16'];
  static const List<double> _ratios = <double>[0, 1, 0.8, 0.75, 16 / 9, 9 / 16];

  @override
  void initState() {
    super.initState();
    defaultPhoto().then(_setPhoto);
  }

  Future<void> _setPhoto(PhotoRef p) async {
    final ui.Image? i = await _loadPhotoImage(p);
    if (!mounted) return;
    setState(() {
      _photo = p;
      _img = i;
      _aspect = 0;
      _zoom = 1;
      _fx = 0.5;
      _fy = 0.5;
      _undo.clear();
    });
  }

  double get _aspectValue {
    final ui.Image? i = _img;
    if (_aspect == 0) return i == null ? 1 : i.width / i.height;
    return _ratios[_aspect];
  }

  Rect get _src {
    final ui.Image? i = _img;
    if (i == null) return const Rect.fromLTWH(0, 0, 1, 1);
    return _cropSource(i.width.toDouble(), i.height.toDouble(), _aspectValue, _zoom, _fx, _fy);
  }

  void _push() {
    _undo.add(_CropState(_aspect, _zoom, _fx, _fy));
    if (_undo.length > 60) _undo.removeAt(0);
  }

  bool get _changed => _aspect != 0 || _zoom != 1 || _fx != 0.5 || _fy != 0.5;

  void _normalise() {
    final ui.Image? i = _img;
    if (i == null) return;
    final Rect s = _src;
    _fx = s.center.dx / i.width;
    _fy = s.center.dy / i.height;
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    final _CropState s = _undo.removeLast();
    setState(() {
      _aspect = s.aspect;
      _zoom = s.zoom;
      _fx = s.fx;
      _fy = s.fy;
    });
  }

  void _reset() {
    if (!_changed) return;
    setState(() {
      _push();
      _aspect = 0;
      _zoom = 1;
      _fx = 0.5;
      _fy = 0.5;
    });
  }

  void _pan(Offset deltaPx) {
    final Rect s = _src;
    setState(() {
      _fx -= deltaPx.dx * (s.width / _frame.width) / _img!.width;
      _fy -= deltaPx.dy * (s.height / _frame.height) / _img!.height;
      _normalise();
    });
  }

  Future<Uint8List?> _export() async {
    final ui.Image? i = _img;
    if (i == null) return null;
    final Rect s = _src;
    // the true pixels of the chosen window, no resampling beyond rounding the edges
    final Rect r = Rect.fromLTRB(s.left.roundToDouble(), s.top.roundToDouble(), s.right.roundToDouble(), s.bottom.roundToDouble());
    return _cropPng(i, r, r.width.round(), r.height.round());
  }

  Future<void> _saveNow() async {
    if (_saving) return;
    setState(() => _saving = true);
    await _saveResult(context, _export, 'photoedit-crop');
    if (!mounted) return;
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    final double previewH = MediaQuery.of(context).size.height * kPreviewHeightFraction;
    final ui.Image? img = _img;
    final bool showWhole = _before && img != null;
    final Rect src = showWhole
        ? Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble())
        : _src;
    final double aspect = showWhole ? img.width / img.height : _aspectValue;

    return ToolScaffold(
      dirty: _changed,
      what: tr('This crop will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: tr('Crop'),
      subtitle: tr('pick a shape, zoom and move'),
      bottom: Row(
        children: <Widget>[
          Expanded(
            child: FilledButton(
              onPressed: img == null || _saving ? null : _saveNow,
              child: Text(tr('Save')),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(
            onPressed: () async {
              if (!await askDiscardEdits(context, dirty: _changed, what: tr('This crop will be lost.'))) return;
              final PhotoRef? p = await pickPhoto();
              if (p != null && mounted) await _setPhoto(p);
            },
            child: Text(tr('Pick photo')),
          ),
        ],
      ),
      children: <Widget>[
        PinnedPreview(child: Stack(fit: StackFit.expand, children: <Widget>[
SizedBox(
          height: previewH,
          child: img == null
              ? ClipRRect(borderRadius: BorderRadius.circular(t.radius), child: _photo.build(theme: t))
              : LayoutBuilder(builder: (BuildContext c, BoxConstraints cons) {
                  double fw = cons.maxWidth;
                  double fh = fw / aspect;
                  if (fh > previewH) {
                    fh = previewH;
                    fw = fh * aspect;
                  }
                  _frame = Size(fw, fh);
                  return Center(
                    child: SizedBox(
                      width: fw,
                      height: fh,
                      child: Listener(
                        onPointerSignal: (dynamic e) {
                          if (e.runtimeType.toString() == 'PointerScrollEvent' && !_before) {
                            setState(() {
                              _push();
                              _zoom = (_zoom * (e.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1)).clamp(1.0, 4.0).toDouble();
                              _normalise();
                            });
                          }
                        },
                        child: GestureDetector(
                          onScaleStart: (ScaleStartDetails d) {
                            if (_before) return;
                            _push();
                            _startZoom = _zoom;
                          },
                          onScaleUpdate: (ScaleUpdateDetails d) {
                            if (_before) return;
                            if (d.scale != 1) {
                              setState(() {
                                _zoom = (_startZoom * d.scale).clamp(1.0, 4.0).toDouble();
                                _normalise();
                              });
                            }
                            _pan(d.focalPointDelta);
                          },
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(t.radius),
                            child: CustomPaint(
                              size: Size(fw, fh),
                              painter: _FramePainter(img, src, null, !_before, const Color(0x66FFFFFF)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
        ),
          if (img != null) CompareChip(theme: t, showingOriginal: _before, onHold: (bool v) => setState(() => _before = v)),
        ])),
        const SizedBox(height: 10),
        LayoutBuilder(builder: (BuildContext c, BoxConstraints cons) {
          final double cw = (cons.maxWidth - 16) / 3;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (int i = 0; i < _labels.length; i++)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() {
                    if (_aspect == i) return;
                    _push();
                    _aspect = i;
                    _zoom = 1;
                    _fx = 0.5;
                    _fy = 0.5;
                  }),
                  child: Container(
                    width: cw,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: cardDecoration(t, selected: _aspect == i),
                    child: Text(_labels[i], style: labelStyle(t, size: 11, muted: _aspect != i)),
                  ),
                ),
            ],
          );
        }),
        const SizedBox(height: 6),
        sliderRow(t, tr('Zoom'), _zoom, 1, 4, (double v) {
          setState(() {
            _zoom = v;
            _normalise();
          });
        }, onStart: () => setState(_push)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            _SmallAction(t: t, icon: Icons.undo, label: tr('Undo'), onTap: _undo.isEmpty ? null : _doUndo),
            _SmallAction(t: t, icon: Icons.restart_alt, label: tr('Reset'), onTap: _changed ? _reset : null),
          ],
        ),
        const SizedBox(height: 4),
        Text(tr('Drag the photo to move it. Pinch to zoom.'), style: labelStyle(t, size: 11, muted: true)),
        if (img != null && !showWhole && math.max(src.width, src.height) < 800)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(tr('This part of the photo is small. The saved photo will be small and may look soft.'),
                style: labelStyle(t, size: 11)),
          ),
      ],
    );
  }
}
