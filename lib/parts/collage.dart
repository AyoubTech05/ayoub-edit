import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../i18n.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image_picker/image_picker.dart';

import '../export.dart';
import '../models.dart';
import '../tools.dart';
import '../variants.dart';
import '../widgets.dart' show normalizeUpright, imageDimsOf;
import '../widgets.dart';

/* ------------------------------------------------------------------ */
/* Collage: layouts from the supplied collage file, photos you place   */
/* ------------------------------------------------------------------ */

/// Arabic for the strings this screen builds itself. The shared table in i18n.dart is not ours to edit;
/// [tr] still answers first for every string it knows.


String _ct(String en, [List<Object> args = const <Object>[]]) {
  String s = tr(en);
  for (int i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}

/// Every fixed string the Collage screen shows, for the language test.
const List<String> kCollageStrings = <String>[
  'Collage',
  'add photos, move and zoom',
  'Undo',
  'Saving',
  'Save collage',
  'Add photos',
  'Add more photos',
  'Change this photo',
  'Add to this space',
  'How many photos',
  'Layout',
  'Selected photo',
  'Zoom',
  'Show the whole photo',
  'Fill the space',
  'Take this photo out',
  'Look',
  'Space between photos',
  'Round corners',
  'Add a photo to the empty space first',
  'Add a photo to the {0} empty spaces first',
  'This collage will be lost.',
];

/// The longest side a photo is decoded to for a layout with [slots] cells. It follows the cells the layout
/// really has: fewer, bigger cells need more pixels (a 2-cell collage is saved with 2000 px across a cell),
/// six small ones share the memory.
int collageDecodeCap(int slots) => slots >= 6 ? 1800 : (slots >= 3 ? 2400 : 3000);

/// Filling a cell never asks to throw the collage away: nothing is lost (Undo brings every step back).
bool collageNeedsDiscardPrompt({required bool undoNotEmpty, required bool cellHasPhoto}) => false;

/// One photo cell of a layout, in canvas units (the layout canvas is 2000 x 2000).
class _Slot {
  final Rect rect;
  const _Slot(this.rect);
}

class _CollageLayout {
  final String id;
  final double w, h;
  final List<_Slot> slots;
  const _CollageLayout(this.id, this.w, this.h, this.slots);
}

/// What the user placed in a cell.
class _CellPhoto {
  ui.Image? img;
  double zoom = 1; // 1 = fills the cell; below 1 shows more of the photo
  Offset focal = const Offset(0.5, 0.5); // where the subject is, as a fraction of the photo
  Offset pan = Offset.zero; // extra shift by the user, canvas units

  _CellPhoto clone() {
    final _CellPhoto c = _CellPhoto();
    c.img = img;
    c.zoom = zoom;
    c.focal = focal;
    c.pan = pan;
    return c;
  }
}

/// Smallest zoom: the whole photo fits inside the cell.
double _minZoomFor(ui.Image img, Rect cell) {
  final double a = cell.width / img.width, b = cell.height / img.height;
  return math.min(a, b) / math.max(a, b);
}

/// Total shift of the photo inside its cell: centred on the subject, plus the user's pan, kept inside the cell.
Offset _cellOffset(ui.Image img, Rect cell, _CellPhoto c) {
  final double iw = img.width.toDouble(), ih = img.height.toDouble();
  final double s = math.max(cell.width / iw, cell.height / ih) * c.zoom;
  final double sw = iw * s, sh = ih * s;
  final double mx = math.max(0.0, (sw - cell.width) / 2);
  final double my = math.max(0.0, (sh - cell.height) / 2);
  final Offset auto = Offset(-(c.focal.dx - 0.5) * sw, -(c.focal.dy - 0.5) * sh);
  final Offset t = auto + c.pan;
  return Offset(t.dx.clamp(-mx, mx).toDouble(), t.dy.clamp(-my, my).toDouble());
}

class _Snapshot {
  final List<_CellPhoto> cells;
  final String layoutId;
  final double gap, round;
  final int bg;
  _Snapshot(this.cells, this.layoutId, this.gap, this.round, this.bg);
}

const List<Color> _kBackgrounds = <Color>[
  Color(0xFFFFFFFF),
  Color(0xFF111111),
  Color(0xFFF4EBDD),
  Color(0xFFFFD9E2),
  Color(0xFFD6E6F7),
];

class _CollagePainter extends CustomPainter {
  final _CollageLayout layout;
  final List<_CellPhoto> cells;
  final Color bg;
  final double gap; // canvas units
  final double round; // canvas units
  final int selected;
  final bool preview; // preview draws the add-photo hint and the selection ring
  final Color hint;
  final List<Object?> _sig;
  _CollagePainter(this.layout, this.cells, this.bg, this.gap, this.round, this.selected,
      {this.preview = false, this.hint = const Color(0xFF888888)})
      : _sig = <Object?>[for (final _CellPhoto c in cells) ...<Object?>[c.img, c.zoom, c.focal, c.pan]];

  @override
  void paint(Canvas canvas, Size size) {
    final double k = size.width / layout.w;
    canvas.save();
    canvas.scale(k);
    canvas.drawRect(Rect.fromLTWH(0, 0, layout.w, layout.h), Paint()..color = bg);
    for (int i = 0; i < layout.slots.length; i++) {
      final Rect cell = layout.slots[i].rect.deflate(gap);
      final RRect rr = RRect.fromRectAndRadius(cell, Radius.circular(round));
      final _CellPhoto c = cells[i];
      final ui.Image? img = c.img;
      if (img == null) {
        if (preview) {
          canvas.drawRRect(rr, Paint()..color = hint.withValues(alpha: 0.16));
          final double r = math.min(cell.width, cell.height) * 0.12;
          final Paint pl = Paint()
            ..color = hint
            ..strokeWidth = r * 0.22
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(cell.center - Offset(r, 0), cell.center + Offset(r, 0), pl);
          canvas.drawLine(cell.center - Offset(0, r), cell.center + Offset(0, r), pl);
        }
        continue;
      }
      canvas.save();
      canvas.clipRRect(rr, doAntiAlias: true);
      final double iw = img.width.toDouble(), ih = img.height.toDouble();
      final double s = math.max(cell.width / iw, cell.height / ih) * c.zoom;
      final double sw = iw * s, sh = ih * s;
      final Offset o = _cellOffset(img, cell, c);
      if (sw < cell.width - 0.5 || sh < cell.height - 0.5) {
        // the photo does not cover the cell: fill the rest with a blurred, enlarged copy of the same photo
        final double fs = math.max(cell.width / iw, cell.height / ih);
        final double sigma = math.min(cell.width, cell.height) * 0.045;
        canvas.saveLayer(cell.inflate(sigma * 3), Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp));
        canvas.drawImageRect(
          img,
          Rect.fromLTWH(0, 0, iw, ih),
          Rect.fromCenter(center: cell.center, width: iw * fs * 1.15, height: ih * fs * 1.15),
          Paint()..filterQuality = FilterQuality.medium,
        );
        canvas.restore();
        canvas.drawRect(cell, Paint()..color = const Color(0x22000000));
      }
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, iw, ih),
        Rect.fromCenter(center: cell.center + o, width: sw, height: sh),
        Paint()..filterQuality = preview ? FilterQuality.medium : FilterQuality.high,
      );
      canvas.restore();
    }
    if (preview && selected >= 0 && selected < layout.slots.length) {
      final Rect cell = layout.slots[selected].rect.deflate(gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(cell.deflate(5), Radius.circular(round)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10
          ..color = const Color(0xFFFFFFFF),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(cell.deflate(5), Radius.circular(round)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = const Color(0xFF3B82F6),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CollagePainter old) {
    if (old.layout != layout || old.bg != bg || old.gap != gap || old.round != round) return true;
    if (old.selected != selected || old.preview != preview || old.hint != hint) return true;
    if (old._sig.length != _sig.length) return true;
    for (int i = 0; i < _sig.length; i++) {
      if (_sig[i] != old._sig[i]) return true;
    }
    return false;
  }
}

/// Tiny drawing of a layout for the picker strip.
class _LayoutThumb extends CustomPainter {
  final _CollageLayout layout;
  final Color fill, back;
  _LayoutThumb(this.layout, this.fill, this.back);
  @override
  void paint(Canvas canvas, Size size) {
    final double k = size.width / layout.w;
    canvas.drawRect(Offset.zero & size, Paint()..color = back);
    for (final _Slot s in layout.slots) {
      final Rect r = Rect.fromLTRB(s.rect.left * k, s.rect.top * k, s.rect.right * k, s.rect.bottom * k).deflate(1.2);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(2)), Paint()..color = fill);
    }
  }

  @override
  bool shouldRepaint(_LayoutThumb old) => old.layout != layout || old.fill != fill;
}

/// Decodes a photo no bigger than [cap] on its long side (the collage saves at 2000 px, so more is wasted memory).
Future<ui.Image?> _collageDecode(Uint8List bytes, {int cap = 3000}) async {
  try {
    final ui.Size dims0 = await imageDimsOf(bytes);
    final int w = dims0.width.round(), h = dims0.height.round();
    final int big = math.max(w, h);
    if (big <= cap) {
      final ui.Codec c = await ui.instantiateImageCodec(bytes);
      return (await c.getNextFrame()).image;
    }
    final double sc = cap / big;
    final ui.Codec c = await ui.instantiateImageCodec(bytes,
        targetWidth: (w * sc).round(), targetHeight: (h * sc).round());
    return (await c.getNextFrame()).image;
  } catch (_) {
    return null;
  }
}

/// Finds the busiest part of the photo (edges and detail, a little biased to the middle) so the
/// default crop keeps the subject in view.
Future<Offset> _collageFocal(Uint8List bytes) async {
  try {
    final ui.Codec c = await ui.instantiateImageCodec(bytes, targetWidth: 64);
    final ui.Image im = (await c.getNextFrame()).image;
    final ByteData? bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
    final int w = im.width, h = im.height;
    im.dispose();
    if (bd == null || w < 3 || h < 3) return const Offset(0.5, 0.5);
    final List<double> lum = List<double>.generate(w * h, (int i) {
      return 0.299 * bd.getUint8(i * 4) + 0.587 * bd.getUint8(i * 4 + 1) + 0.114 * bd.getUint8(i * 4 + 2);
    });
    double sx = 0, sy = 0, sw = 0;
    for (int y = 1; y < h - 1; y++) {
      for (int x = 1; x < w - 1; x++) {
        final double gx = lum[y * w + x + 1] - lum[y * w + x - 1];
        final double gy = lum[(y + 1) * w + x] - lum[(y - 1) * w + x];
        final double dx = (x / w - 0.5), dy = (y / h - 0.5);
        final double bias = 1.0 - 0.6 * math.min(1.0, math.sqrt(dx * dx + dy * dy) * 1.6);
        final double wt = (gx * gx + gy * gy) * bias;
        sx += wt * x / w;
        sy += wt * y / h;
        sw += wt;
      }
    }
    if (sw <= 0) return const Offset(0.5, 0.5);
    return Offset((sx / sw).clamp(0.25, 0.75).toDouble(), (sy / sw).clamp(0.25, 0.75).toDouble());
  } catch (_) {
    return const Offset(0.5, 0.5);
  }
}

class CollageScreen extends StatefulWidget {
  /// Open on this template: the collage collection hands over the layout the
  /// user tapped, so the tap lands in the editor on that layout.
  final String? initialLayoutId;
  const CollageScreen({super.key, this.initialLayoutId});

  @override
  State<CollageScreen> createState() => _CollageScreenState();
}

class _CollageScreenState extends State<CollageScreen> {
  final GlobalKey _shot = GlobalKey();
  final List<_CollageLayout> _all = <_CollageLayout>[];
  final List<_CellPhoto> _cells = List<_CellPhoto>.generate(6, (_) => _CellPhoto());
  final List<_Snapshot> _undo = <_Snapshot>[];
  int _count = 4;
  String _layoutId = '';
  int _sel = 0;
  double _gap = 14;
  double _round = 0;
  int _bg = 0;
  bool _loading = true;
  bool _busy = false;

  // gesture state
  double _zoom0 = 1;
  int _gestureCell = -1;
  bool _moved = false;

  @override
  void initState() {
    super.initState();
    _loadLayouts();
  }

  Future<void> _loadLayouts() async {
    try {
      final String txt = await rootBundle.loadString('assets/data/photo_collage_templates.json');
      final dynamic data = jsonDecode(txt);
      for (final dynamic raw in asList(data)) {
        final CollageTemplate t = CollageTemplate.from(raw);
        final List<_Slot> slots = <_Slot>[];
        for (final Concept c in t.layout.concepts) {
          final ImageRef? im = c.image;
          if (!c.isReplaceable || im == null) continue;
          final double w = im.width * c.position.scale;
          final double h = im.height * c.position.scale;
          if (w <= 0 || h <= 0) continue;
          final Offset ctr = Offset(c.position.cx * t.layout.width, c.position.cy * t.layout.height);
          slots.add(_Slot(Rect.fromCenter(center: ctr, width: w, height: h)));
        }
        if (slots.length >= 2 && slots.length <= 6) {
          _all.add(_CollageLayout(t.id, t.layout.width, t.layout.height, slots));
        }
      }
    } catch (_) {}
    final String? want = widget.initialLayoutId;
    final _CollageLayout? match = want == null || want.isEmpty
        ? null
        : _all.where((_CollageLayout l) => l.id == want).firstOrNull;
    if (match != null) {
      _layoutId = match.id;
      _count = match.slots.length;
    } else {
      _pickLayoutFor(_count);
    }
    if (!mounted) return;
    if (mounted) setState(() => _loading = false);
  }

  /// Layouts for a photo count, the ones with the most square-like cells first (faces are not cut to strips).
  List<_CollageLayout> _forCount(int n) {
    double score(_CollageLayout l) {
      double sum = 0;
      for (final _Slot s in l.slots) {
        sum += math.log(math.max(s.rect.width, s.rect.height) / math.min(s.rect.width, s.rect.height));
      }
      return sum / l.slots.length;
    }

    final List<_CollageLayout> out = _all.where((_CollageLayout l) => l.slots.length == n).toList();
    out.sort((_CollageLayout a, _CollageLayout b) => score(a).compareTo(score(b)));
    return out;
  }

  void _pickLayoutFor(int n, {int index = 0}) {
    final List<_CollageLayout> l = _forCount(n);
    if (l.isEmpty) return;
    _layoutId = l[index.clamp(0, l.length - 1)].id;
    if (_sel >= n) _sel = 0;
  }

  _CollageLayout get _layout {
    for (final _CollageLayout l in _all) {
      if (l.id == _layoutId) return l;
    }
    return _all.isNotEmpty
        ? _all.first
        : _CollageLayout('', 2000, 2000, <_Slot>[
            const _Slot(Rect.fromLTWH(0, 0, 2000, 1000)),
            const _Slot(Rect.fromLTWH(0, 1000, 2000, 1000)),
          ]);
  }

  void _remember() {
    _undo.add(_Snapshot(_cells.map((_CellPhoto c) => c.clone()).toList(), _layoutId, _gap, _round, _bg));
    if (_undo.length > 30) _undo.removeAt(0);
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    final _Snapshot s = _undo.removeLast();
    setState(() {
      for (int i = 0; i < _cells.length; i++) {
        _cells[i] = s.cells[i];
      }
      _layoutId = s.layoutId;
      _count = _layout.slots.length;
      _gap = s.gap;
      _round = s.round;
      _bg = s.bg;
      if (_sel >= _count) _sel = 0;
    });
  }

  Future<void> _setPhoto(int i, Uint8List bytes) async {
    // fewer cells share the memory: 6 cells -> 1800 px, 3 to 5 -> 2400 px, 1 to 2 -> 3000 px
    final int cap = collageDecodeCap(_layout.slots.length);
    final ui.Image? img = await _collageDecode(bytes, cap: cap);
    final Offset f = await _collageFocal(bytes);
    if (img == null || !mounted) return;
    _remember();
    setState(() {
      _cells[i].img = img;
      _cells[i].zoom = 1;
      _cells[i].focal = f;
      _cells[i].pan = Offset.zero;
    });
  }

  Future<void> _pickInto(int i) async {
    if (!await askDiscardEdits(context,
        dirty: collageNeedsDiscardPrompt(undoNotEmpty: _undo.isNotEmpty, cellHasPhoto: _cells[i].img != null),
        what: 'This collage will be lost.')) {
      return;
    }
    final PhotoRef? p = await pickPhoto();
    if (p == null) return;
    final Uint8List? b = p.bytes;
    if (b != null) await _setPhoto(i, b);
  }

  /// One tap: choose several photos, they fill the empty cells first.
  Future<void> _addPhotos() async {
    final int n = _layout.slots.length;
    try {
      final List<XFile> files = await ImagePicker().pickMultiImage();
      if (files.isEmpty) return;
      _remember();
      int next = 0;
      for (final XFile f in files) {
        while (next < n && _cells[next].img != null) {
          next++;
        }
        if (next >= n) break;
        final int cap = collageDecodeCap(n);
        final Uint8List fb = await normalizeUpright(await f.readAsBytes(), maxSide: cap);
        final ui.Image? img = await _collageDecode(fb, cap: cap);
        if (img == null) continue;
        _cells[next].img = img;
        _cells[next].zoom = 1;
        _cells[next].focal = await _collageFocal(fb);
        _cells[next].pan = Offset.zero;
        next++;
      }
      if (!mounted) return;
      if (mounted) setState(() {});
    } catch (_) {}
  }

  /// Keeps the user's pan inside what the cell can show.
  void _normPan(_CellPhoto cp, Rect cell) {
    final ui.Image? img = cp.img;
    if (img == null) return;
    final double iw = img.width.toDouble(), ih = img.height.toDouble();
    final double s = math.max(cell.width / iw, cell.height / ih) * cp.zoom;
    final Offset auto = Offset(-(cp.focal.dx - 0.5) * iw * s, -(cp.focal.dy - 0.5) * ih * s);
    cp.pan = _cellOffset(img, cell, cp) - auto;
  }

  int _hit(Offset local, double side) {
    final _CollageLayout l = _layout;
    final double k = l.w / side;
    final Offset p = local * k;
    for (int i = l.slots.length - 1; i >= 0; i--) {
      if (l.slots[i].rect.deflate(_gap).contains(p)) return i;
    }
    return -1;
  }

  Future<Uint8List?> _export() async {
    final _CollageLayout l = _layout;
    for (int i = 0; i < l.slots.length; i++) {
      if (_cells[i].img == null) return null; // every space needs a photo
    }
    try {
      final ui.PictureRecorder rec = ui.PictureRecorder();
      final Canvas cv = Canvas(rec);
      _CollagePainter(l, _cells, _kBackgrounds[_bg], _gap, _round, -1).paint(cv, Size(l.w, l.h));
      final ui.Image out = await rec.endRecording().toImage(l.w.round(), l.h.round());
      final ByteData? png = await out.toByteData(format: ui.ImageByteFormat.png);
      return png?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveNow() async {
    if (_busy || ToolScaffold.saving.value) return;
    final int n = _layout.slots.length;
    final int empty = List<int>.generate(n, (int i) => i).where((int i) => _cells[i].img == null).length;
    if (empty > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(empty == 1 ? tr('Add a photo to the empty space first') : _ct('Add a photo to the {0} empty spaces first', <Object>[empty]))),
      );
      return;
    }
    setState(() => _busy = true);
    final Uint8List? b = await _export();
    bool ok = false;
    if (b != null) ok = await saveChecked(b, 'collage-${DateTime.now().millisecondsSinceEpoch}.png');
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(b == null ? tr('Could not save. Try again.') : (ok ? tr('Saved to your photos') : tr(kSaveFailMessage ?? 'That did not work on this photo')))),
    );
  }

  Widget _chip(VTheme t, String label, bool on, VoidCallback tap) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: cardDecoration(t, selected: on),
          child: Text(label, style: labelStyle(t, size: 14, muted: !on)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final VTheme t = currentTheme;
    final _CollageLayout l = _layout;
    final int n = l.slots.length;
    final List<_CollageLayout> opts = _forCount(n);
    final _CellPhoto selCell = _cells[_sel.clamp(0, n - 1)];
    final bool selHas = selCell.img != null;
    final Rect selRect = l.slots[_sel.clamp(0, n - 1)].rect.deflate(_gap);
    final double selMin = selHas ? _minZoomFor(selCell.img!, selRect) : 1.0;
    final int filled = List<int>.generate(n, (int i) => i).where((int i) => _cells[i].img != null).length;

    return ToolScaffold(
      dirty: _undo.isNotEmpty,
      what: tr('This collage will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: tr('Collage'),
      subtitle: tr('add photos, move and zoom'),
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
              child: Text(_busy ? tr('Saving') : tr('Save collage')),
            ),
          ),
        ],
      ),
      children: <Widget>[
        PinnedPreview(child: _loading ? const Center(child: CircularProgressIndicator()) : Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: AspectRatio(
                aspectRatio: l.w / l.h,
                child: LayoutBuilder(
                  builder: (BuildContext c, BoxConstraints bc) {
                    final double side = bc.maxWidth;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onScaleStart: (ScaleStartDetails d) {
                        _gestureCell = _hit(d.localFocalPoint, side);
                        _moved = false;
                        if (_gestureCell >= 0) {
                          _sel = _gestureCell;
                          _zoom0 = _cells[_gestureCell].zoom;
                          if (_cells[_gestureCell].img != null) _remember();
                          setState(() {});
                        }
                      },
                      onScaleUpdate: (ScaleUpdateDetails d) {
                        if (_gestureCell < 0) return;
                        final _CellPhoto cp = _cells[_gestureCell];
                        if (cp.img == null) return;
                        final double k = l.w / side;
                        if (d.focalPointDelta != Offset.zero || d.scale != 1) _moved = true;
                        setState(() {
                          final Rect cr = l.slots[_gestureCell].rect.deflate(_gap);
                          if (d.pointerCount > 1) {
                            cp.zoom = (_zoom0 * d.scale).clamp(_minZoomFor(cp.img!, cr), 4.0).toDouble();
                          }
                          cp.pan += d.focalPointDelta * k;
                          _normPan(cp, cr);
                        });
                      },
                      onScaleEnd: (ScaleEndDetails d) {
                        if (_gestureCell >= 0 && !_moved && _cells[_gestureCell].img != null && _undo.isNotEmpty) {
                          _undo.removeLast(); // a plain tap changed nothing
                        }
                      },
                      onTapUp: (TapUpDetails d) {
                        final int i = _hit(d.localPosition, side);
                        if (i < 0) return;
                        setState(() => _sel = i);
                        if (_cells[i].img == null) _pickInto(i);
                      },
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(t.radius > 12 ? 12 : t.radius),
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: _CollagePainter(l, _cells, _kBackgrounds[_bg], _gap, _round, _sel,
                                preview: true, hint: t.muted),
                            size: Size.infinite,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          )),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton(
                onPressed: _addPhotos,
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(filled == 0 ? tr('Add photos') : tr('Add more photos'))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => _pickInto(_sel),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(selHas ? tr('Change this photo') : tr('Add to this space'))),
              ),
            ),
          ],
        ),
        sectionTitle(t, tr('How many photos')),
        Row(
          children: <Widget>[
            for (int c = 2; c <= 6; c++)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: _chip(t, '$c', c == n, () {
                  if (c == n) return;
                  _remember();
                  setState(() {
                    _count = c;
                    _pickLayoutFor(c);
                  });
                }),
              ),
          ],
        ),
        sectionTitle(t, tr('Layout')),
        SizedBox(
          height: 66,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: opts.length,
            separatorBuilder: (BuildContext c, int i) => const SizedBox(width: 8),
            itemBuilder: (BuildContext c, int i) {
              final _CollageLayout o = opts[i];
              final bool on = o.id == l.id;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (on) return;
                  _remember();
                  setState(() => _layoutId = o.id);
                },
                child: Container(
                  width: 66,
                  height: 66,
                  padding: const EdgeInsets.all(4),
                  decoration: cardDecoration(t, selected: on),
                  child: CustomPaint(painter: _LayoutThumb(o, t.accent, t.surfaceAlt)),
                ),
              );
            },
          ),
        ),
        if (selHas) ...<Widget>[
          sectionTitle(t, tr('Selected photo')),
          sliderRow(t, tr('Zoom'), selCell.zoom.clamp(selMin, 3.0).toDouble(), selMin, 3,
              (double v) => setState(() {
                    selCell.zoom = v;
                    _normPan(selCell, selRect);
                  }),
              onStart: _remember),
          Row(
            children: <Widget>[
              Expanded(
                child: TextButton(
                  onPressed: () {
                    _remember();
                    setState(() {
                      final bool whole = selCell.zoom > selMin + 0.01;
                      selCell.zoom = whole ? selMin : 1;
                      selCell.pan = Offset.zero;
                    });
                  },
                  child: Text(selCell.zoom > selMin + 0.01 && selMin < 0.99 ? tr('Show the whole photo') : tr('Fill the space')),
                ),
              ),
              Expanded(
                child: TextButton(
                  onPressed: () {
                    _remember();
                    setState(() {
                      selCell.img = null;
                      selCell.zoom = 1;
                      selCell.pan = Offset.zero;
                    });
                  },
                  child: Text(tr('Take this photo out')),
                ),
              ),
            ],
          ),
        ],
        sectionTitle(t, tr('Look')),
        sliderRow(t, tr('Space between photos'), _gap, 0, 60, (double v) => setState(() => _gap = v),
            onStart: _remember),
        sliderRow(t, tr('Round corners'), _round, 0, 120, (double v) => setState(() => _round = v),
            onStart: _remember),
        Row(
          children: <Widget>[
            for (int i = 0; i < _kBackgrounds.length; i++)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _remember();
                  setState(() => _bg = i);
                },
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: _kBackgrounds[i],
                        shape: BoxShape.circle,
                        border: Border.all(color: _bg == i ? t.accent : t.border, width: _bg == i ? 3 : 1),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}
