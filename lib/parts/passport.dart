part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* Passport photo: pick a document, place the face on a guide, save     */
/* the photo at the right size and a print sheet.                       */
/* Document data comes from the supplied passport JSON only.            */
/* ------------------------------------------------------------------ */

/// Arabic for the strings the part files (Polaroid, Confetti, Passport photo) show. The shared
/// table in i18n.dart is not ours to edit, so what it lacks lives here; [tr] still answers first
/// for every string it knows.


/// English in, current language out, with {0} {1} filled in order.
String _pt(String en, [List<Object> args = const <Object>[]]) {
  String s = tr(en);
  for (int i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}

/// Every fixed string the Passport photo screen shows, for the language test.
const List<String> kPassportStrings = <String>[
  'The top of the head is cut off. Use a photo with the whole head in it.',
  'There is not enough space above the head in this photo. Use one with more room above it.',
  'There is a lot of space above the head. Zoom in a little.',
  'There is a lot of space above the head.',
  'The head position looks right',
  'This photo is small for this size. The print may look soft.',
  'This photo is small for this size. It may look soft.',
  'This photo does not fit on that paper. Pick a bigger one.',
  'Move the photo down so the whole head shows',
  'Move the photo down a little so there is space above the head',
  'Move the photo up a little, there is too much space above the head',
  'Move the photo sideways to put the head in the middle',
  'Move the photo so the head sits inside the oval and the eyes are on the line.',
  'Country',
  'Document',
  'Search',
  'Plain',
  'Glossy or matte',
  'Save print sheet',
  'Save photo',
  'Change photo',
  'Plain background',
  'What this photo needs',
  'Print sheet',
];

/// The requirement lines for one document row, in the current language.
List<String> passportRequirementLines(Map<String, dynamic> row) => _PSpec.from(row).requirements;

/// The size line for one document row, in the current language.
String passportSizeText(Map<String, dynamic> row) => _PSpec.from(row).sizeText;

/// Centre of the crop window (as fractions of the photo) that puts the top of the head [headTop] and the
/// head centre [headCx] (photo pixels) on the guide: the head top [topFrac] of the window height below the
/// window's top edge, the head in the middle sideways. The window never leaves the photo.
(double, double) passportAutoFrame(double iw, double ih, double aspect, double headTop, double headCx, double topFrac,
    {double zoom = 1}) {
  final Rect r0 = _cropSource(iw, ih, aspect, zoom, 0.5, 0.5);
  final double wantTop = headTop - topFrac * r0.height;
  final Rect r = _cropSource(iw, ih, aspect, zoom, headCx / iw, (wantTop + r0.height / 2) / ih);
  return (r.center.dx / iw, r.center.dy / ih);
}

double? _ppNum(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse('$v'.trim());
}

String _ppFmt(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

Color _ppHex(String? code, Color fallback) {
  if (code == null) return fallback;
  String s = code.trim().replaceAll('#', '');
  if (s.length == 3) s = s.split('').map((String c) => '$c$c').join();
  if (s.length != 6) return fallback;
  final int? v = int.tryParse(s, radix: 16);
  return v == null ? fallback : Color(0xFF000000 | v);
}

class _PSpec {
  final Map<String, dynamic> raw;
  final String country, type;
  final double w, h;
  final bool px;
  final int dpi;
  final Color bg;
  final String bgName;
  final double? headMin, headMax, topMin, eyeMin, eyeMax;
  final String finish;
  final bool online;
  final String note;

  _PSpec._(this.raw, this.country, this.type, this.w, this.h, this.px, this.dpi, this.bg, this.bgName,
      this.headMin, this.headMax, this.topMin, this.eyeMin, this.eyeMax, this.finish, this.online, this.note);

  factory _PSpec.from(Map<String, dynamic> m) {
    final dynamic jd = m['json_data'];
    final Map<String, dynamic> j = jd is Map<String, dynamic> ? jd : <String, dynamic>{};
    final double? jdpi = _ppNum(j['dpi']);
    final String bgName = '${m['background'] ?? ''}'.trim();
    String fin = '${m['print_finish'] ?? ''}'.trim();
    if (fin.toLowerCase() == 'glossy/matte') fin = 'Glossy or matte';
    String note = '';
    final dynamic cm = j['comments'];
    if (cm is List && cm.isNotEmpty) {
      final String first = '${cm.first}';
      final String low = first.toLowerCase();
      final bool techy = low.contains('http') || low.contains('www') || low.contains('.com') ||
          low.contains('.gov') || low.contains('.org') || low.contains('@') || low.contains('json') ||
          low.contains('(*)') || low.contains('pixel') || low.contains('dpi');
      if (first.length <= 220 && !techy) note = first;
    }
    Color fallbackBg = Colors.white;
    return _PSpec._(
      m,
      '${m['country'] ?? ''}',
      '${m['document_type'] ?? ''}',
      _ppNum(m['width']) ?? 35,
      _ppNum(m['height']) ?? 45,
      '${m['unit']}' == 'pixel',
      (jdpi != null && jdpi >= 200 && jdpi <= 600) ? jdpi.round() : 300,
      _ppHex('${m['background_color_code'] ?? ''}', fallbackBg),
      bgName.isEmpty ? 'Plain' : bgName[0].toUpperCase() + bgName.substring(1).toLowerCase(),
      _ppNum(m['head_height_min']),
      _ppNum(m['head_height_max']),
      _ppNum(m['head_top_position_min']),
      _ppNum(m['eye_position_min']),
      _ppNum(m['eye_position_max']),
      fin,
      '${m['purpose']}' == 'online',
      note,
    );
  }

  String get unitWord => _pt(px ? 'pixels' : 'mm');
  String get sizeText => _pt('{0} x {1} {2}', <Object>[_ppFmt(w), _ppFmt(h), unitWord]);
  String get title => type;

  /// Size of the saved photo in pixels.
  int get outW => px ? w.round() : (w / 25.4 * dpi).round();
  int get outH => px ? h.round() : (h / 25.4 * dpi).round();

  /// Head height as a fraction of the photo height (target used for the guide).
  double get headFrac {
    final double? mn = headMin;
    if (mn == null || mn <= 0) return 0.70;
    final double target = headMax != null ? (mn + headMax!) / 2 : mn * 1.08;
    return (target / h).clamp(0.3, 0.88).toDouble();
  }

  double get topFrac {
    final double? t = topMin;
    final double byData = t == null ? 0.0 : (t / h);
    final double room = 1 - headFrac;
    // Keep the head in the upper part of the photo. Never ask for more room than the photo has.
    final double want = byData > 0 ? byData * 1.4 : room * 0.35;
    return want.clamp(0.02, math.max(0.02, room * 0.7)).toDouble();
  }

  List<String> get requirements {
    final List<String> r = <String>[];
    final String u = unitWord;
    r.add(_pt('Size: {0}', <Object>[sizeText]));
    r.add(_pt('Background: {0}', <Object>[_pt(bgName)]));
    final double? mn = headMin;
    if (mn != null) {
      if (headMax != null) {
        r.add(_pt('Head: {0} to {1} {2}, chin to top of hair', <Object>[_ppFmt(mn), _ppFmt(headMax!), u]));
      } else {
        r.add(_pt('Head: at least {0} {1}, chin to top of hair', <Object>[_ppFmt(mn), u]));
      }
    }
    if (topMin != null) r.add(_pt('Space above the head: at least {0} {1}', <Object>[_ppFmt(topMin!), u]));
    if (eyeMin != null) {
      if (eyeMax != null) {
        r.add(_pt('Eyes: {0} to {1} {2} up from the bottom edge', <Object>[_ppFmt(eyeMin!), _ppFmt(eyeMax!), u]));
      } else {
        r.add(_pt('Eyes: at least {0} {1} up from the bottom edge', <Object>[_ppFmt(eyeMin!), u]));
      }
    }
    if (!online && finish.isNotEmpty) r.add(_pt('Print: {0}', <Object>[_pt(finish)]));
    if (online) r.add(tr('For online forms, not for printing'));
    return r;
  }
}

class _PSheet {
  final String name;
  final double wMm, hMm;
  const _PSheet(this.name, this.wMm, this.hMm);
}

const List<_PSheet> _kSheets = <_PSheet>[
  _PSheet('10 x 15 cm', 100, 150),
  _PSheet('13 x 18 cm', 130, 180),
  _PSheet('A4', 210, 297),
];

class _PLayout {
  final bool landscape;
  final int cols, rows;
  const _PLayout(this.landscape, this.cols, this.rows);
  int get count => cols * rows;
}

const double _kMarginMm = 4;
const double _kGapMm = 2;

_PLayout _layoutFor(_PSpec s, _PSheet sh) {
  _PLayout best = const _PLayout(false, 0, 0);
  for (final bool land in <bool>[false, true]) {
    final double sw = land ? sh.hMm : sh.wMm;
    final double shh = land ? sh.wMm : sh.hMm;
    final int cols = ((sw - 2 * _kMarginMm + _kGapMm) / (s.w + _kGapMm)).floor();
    final int rows = ((shh - 2 * _kMarginMm + _kGapMm) / (s.h + _kGapMm)).floor();
    if (cols > 0 && rows > 0 && cols * rows > best.count) best = _PLayout(land, cols, rows);
  }
  return best;
}

class _PState {
  final double zoom, fx, fy;
  final bool plain;
  final _PSpec? spec;
  const _PState(this.zoom, this.fx, this.fy, this.plain, this.spec);
}

class _GuidePainter extends CustomPainter {
  final _PSpec spec;
  const _GuidePainter(this.spec);

  @override
  void paint(Canvas canvas, Size size) {
    final double hf = spec.headFrac;
    final double top = spec.topFrac * size.height;
    final double headH = hf * size.height;
    final double headW = headH * 0.74;
    final Rect oval = Rect.fromLTWH((size.width - headW) / 2, top, headW, headH);
    final Paint halo = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = const Color(0x55000000);
    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..color = const Color(0xFFFFFFFF);
    canvas.drawOval(oval, halo);
    canvas.drawOval(oval, line);
    // eye line: from the data when it has one, otherwise at the usual place in a head
    double eyeY;
    if (spec.eyeMin != null) {
      final double lo = spec.eyeMin! / spec.h;
      final double hi = spec.eyeMax == null ? lo : spec.eyeMax! / spec.h;
      final double mid = (lo + hi) / 2;
      eyeY = size.height * (1 - mid);
      if (spec.eyeMax != null) {
        final Rect band = Rect.fromLTRB(0, size.height * (1 - hi), size.width, size.height * (1 - lo));
        canvas.drawRect(band, Paint()..color = const Color(0x22FFFFFF));
      }
    } else {
      eyeY = top + headH * 0.42;
    }
    final Paint eye = Paint()
      ..strokeWidth = 1.2
      ..color = const Color(0xCCFFFFFF);
    canvas.drawLine(Offset(size.width * 0.12, eyeY), Offset(size.width * 0.88, eyeY), halo..strokeWidth = 2.6);
    canvas.drawLine(Offset(size.width * 0.12, eyeY), Offset(size.width * 0.88, eyeY), eye);
    // centre mark
    canvas.drawLine(Offset(size.width / 2, size.height * 0.02), Offset(size.width / 2, size.height * 0.07), eye);
    canvas.drawLine(Offset(size.width / 2, size.height * 0.93), Offset(size.width / 2, size.height * 0.98), eye);
  }

  @override
  bool shouldRepaint(_GuidePainter o) => o.spec != spec;
}

class PassportScreen extends StatefulWidget {
  final Variant variant;

  /// Optional: open straight on one row of the passport list.
  final Map<String, dynamic>? doc;
  const PassportScreen({super.key, required this.variant, this.doc});

  @override
  State<PassportScreen> createState() => _PassportScreenState();
}

class _PassportScreenState extends State<PassportScreen> {
  final GlobalKey _shot = GlobalKey();
  PhotoRef _photo = const PhotoRef.empty();
  ui.Image? _img;
  ui.Image? _cut;
  Segmenter? _seg;
  bool _plain = false;
  bool _busyPlain = false;
  bool _plainFailed = false;
  List<_PSpec> _all = <_PSpec>[];
  _PSpec? _spec;
  double _zoom = 1, _fx = 0.5, _fy = 0.42;
  double _startZoom = 1;
  bool _before = false;
  bool _saving = false;
  int _sheet = 0;
  Size _frame = const Size(300, 400);
  final List<_PState> _undo = <_PState>[];

  @override
  void initState() {
    super.initState();
    _load();
    defaultPhoto().then(_setPhoto);
    Segmenter.load().then((Segmenter? s) {
      if (!mounted) return;
      setState(() => _seg = s);
      _findHead();
    });
  }

  Future<void> _load() async {
    final dynamic j = await loadJson('assets/data/passport.json');
    final List<_PSpec> all = <_PSpec>[];
    if (j is List) {
      for (final dynamic e in j) {
        if (e is Map<String, dynamic>) all.add(_PSpec.from(e));
      }
    }
    _PSpec? pick;
    final Map<String, dynamic>? d = widget.doc;
    if (d != null) pick = _PSpec.from(d);
    final String? qc = Uri.base.queryParameters['pcountry'];
    final int qi = int.tryParse(Uri.base.queryParameters['pdoc'] ?? '') ?? 0;
    if (pick == null && qc != null) {
      final List<_PSpec> m = all.where((_PSpec s) => s.country == qc).toList();
      if (m.isNotEmpty) pick = m[qi.clamp(0, m.length - 1)];
    }
    pick ??= _firstOf(all, 'Egypt', 'Passport') ?? (all.isEmpty ? null : all.first);
    if (!mounted) return;
    setState(() {
      _all = all;
      _spec = pick;
      _home();
      if (_undo.isEmpty) _homeOnHead();
    });
  }

  _PSpec? _firstOf(List<_PSpec> all, String country, String type) {
    for (final _PSpec s in all) {
      if (s.country == country && s.type == type) return s;
    }
    return null;
  }

  Future<void> _setPhoto(PhotoRef p) async {
    final ui.Image? i = await _loadPhotoImage(p);
    if (!mounted) return;
    setState(() {
      _photo = p;
      _img = i;
      _cut = null;
      _plain = false;
      _plainFailed = false;
      _headTop = null;
      _headCx = null;
      _home();
      _undo.clear();
    });
    _findHead();
  }

  /// Where the head is in the photo (source pixels), from the person mask. Only when the model is available.
  double? _headTop, _headCx;

  Future<void> _findHead() async {
    final ui.Image? i = _img;
    final Segmenter? seg = _seg;
    if (i == null || seg == null) return;
    try {
      const int side = 320;
      final double k = math.min(1.0, side / math.max(i.width, i.height));
      final int mw = math.max(8, (i.width * k).round());
      final int mh = math.max(8, (i.height * k).round());
      final ui.PictureRecorder r = ui.PictureRecorder();
      Canvas(r).drawImageRect(i, Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble()),
          Rect.fromLTWH(0, 0, mw.toDouble(), mh.toDouble()), Paint()..filterQuality = FilterQuality.medium);
      final ui.Image small = await r.endRecording().toImage(mw, mh);
      final Float32List m = await seg.mask(await rawRgba(small), mw, mh);
      int top = -1;
      for (int y = 0; y < mh && top < 0; y++) {
        int n = 0;
        for (int x = 0; x < mw; x++) {
          if (m[y * mw + x] > 0.5) n++;
        }
        if (n >= math.max(3, mw ~/ 40)) top = y;
      }
      if (top < 0) return;
      double sx = 0;
      int cnt = 0;
      final int bandEnd = math.min(mh, top + math.max(4, (mh * 0.15).round()));
      for (int y = top; y < bandEnd; y++) {
        for (int x = 0; x < mw; x++) {
          if (m[y * mw + x] > 0.5) {
            sx += x;
            cnt++;
          }
        }
      }
      if (!mounted || !identical(_img, i) || cnt == 0) return;
      setState(() {
        _headTop = top / k;
        _headCx = (sx / cnt) / k;
        // Untouched photo: start with the head on the guide instead of the middle of the photo.
        if (!_changed && _undo.isEmpty) _homeOnHead();
      });
    } catch (_) {}
  }

  /// Plain-words hint about where the head sits. Null when the app cannot find the head.
  (String, bool)? _headHint(Rect src, _PSpec s) {
    final double? ht = _headTop, hx = _headCx;
    final ui.Image? im = _img;
    if (ht == null || hx == null || im == null) return null;
    final double gap = (ht - src.top) / src.height;
    final double want = s.topFrac;
    // only ask for a move the photo can actually make
    final bool canDown = src.top > 1.0;
    final bool canUp = src.bottom < im.height - 1.0;
    if (ht < src.top) {
      return canDown
          ? ('Move the photo down so the whole head shows', false)
          : ('The top of the head is cut off. Use a photo with the whole head in it.', false);
    }
    if (gap < want * 0.9) {
      return canDown
          ? ('Move the photo down a little so there is space above the head', false)
          : ('There is not enough space above the head in this photo. Use one with more room above it.', false);
    }
    if (gap > want * 1.6) {
      if (canUp) return ('Move the photo up a little, there is too much space above the head', false);
      return _zoom < 2.9
          ? ('There is a lot of space above the head. Zoom in a little.', false)
          : ('There is a lot of space above the head.', false);
    }
    if ((hx - src.center.dx).abs() / src.width > 0.12) return ('Move the photo sideways to put the head in the middle', false);
    return ('The head position looks right', true);
  }

  /// Starting position: photo fills the frame, head in the upper part.
  void _home() {
    _zoom = 1;
    _fx = 0.5;
    _fy = 0.42;
    final ui.Image? i = _img;
    if (i != null) {
      final Rect r = _cropSource(i.width.toDouble(), i.height.toDouble(), _aspect, 1, _fx, _fy);
      _fx = r.center.dx / i.width;
      _fy = r.center.dy / i.height;
    }
    _homeX = _fx;
    _homeY = _fy;
  }

  /// Starting position with the head on the guide, when the head is known. Call inside setState.
  void _homeOnHead() {
    final ui.Image? i = _img;
    final _PSpec? sp = _spec;
    final double? ht = _headTop, hx = _headCx;
    if (i == null || sp == null || ht == null || hx == null) return;
    final (double, double) f = passportAutoFrame(i.width.toDouble(), i.height.toDouble(), _aspect, ht, hx, sp.topFrac);
    _zoom = 1;
    _fx = f.$1;
    _fy = f.$2;
    _homeX = _fx;
    _homeY = _fy;
  }

  /// Recompute the starting position for the current document without moving the photo.
  void _homeFor() {
    final double z = _zoom, x = _fx, y = _fy;
    _home();
    _zoom = z;
    _fx = x;
    _fy = y;
  }

  double _homeX = 0.5, _homeY = 0.42;

  double get _aspect => _spec == null ? 0.78 : _spec!.outW / _spec!.outH;

  ui.Image? get _active => (_plain && _cut != null) ? _cut : _img;

  Rect _srcFor(ui.Image i) =>
      _cropSource(i.width.toDouble(), i.height.toDouble(), _aspect, _zoom, _fx, _fy);

  void _push() {
    _undo.add(_PState(_zoom, _fx, _fy, _plain, _spec));
    if (_undo.length > 60) _undo.removeAt(0);
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    final _PState s = _undo.removeLast();
    setState(() {
      _zoom = s.zoom;
      _fx = s.fx;
      _fy = s.fy;
      _plain = s.plain && _cut != null;
      if (s.spec != null) _spec = s.spec;
      _homeFor();
    });
  }

  bool get _changed => _zoom != 1 || (_fx - _homeX).abs() > 1e-6 || (_fy - _homeY).abs() > 1e-6 || _plain;

  void _reset() {
    if (!_changed) return;
    setState(() {
      _push();
      _home();
      _plain = false;
    });
  }

  /// Keep the window inside the photo so the saved picture never has an empty strip.
  void _keepInside() {
    final ui.Image? i = _img;
    if (i == null) return;
    final Rect r = _srcFor(i);
    _fx = r.center.dx / i.width;
    _fy = r.center.dy / i.height;
  }

  void _pan(Offset d) {
    final ui.Image? i = _img;
    if (i == null) return;
    final Rect s = _srcFor(i);
    setState(() {
      _fx = (_fx - d.dx * (s.width / _frame.width) / i.width).clamp(0.0, 1.0).toDouble();
      _fy = (_fy - d.dy * (s.height / _frame.height) / i.height).clamp(0.0, 1.0).toDouble();
      _keepInside();
    });
  }

  /// Person-only photo: the person from the photo on a transparent background.
  Future<ui.Image?> _makeCut() async {
    final ui.Image? i = _img;
    final Segmenter? seg = _seg;
    if (i == null || seg == null) return null;
    try {
      const int side = 640;
      final double k = math.min(1.0, side / math.max(i.width, i.height));
      final int mw = math.max(8, (i.width * k).round());
      final int mh = math.max(8, (i.height * k).round());
      final ui.PictureRecorder r1 = ui.PictureRecorder();
      Canvas(r1).drawImageRect(
          i, Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble()), Rect.fromLTWH(0, 0, mw.toDouble(), mh.toDouble()),
          Paint()..filterQuality = FilterQuality.medium);
      final ui.Image small = await r1.endRecording().toImage(mw, mh);
      final Uint8List rgba = await rawRgba(small);
      final Float32List m = await seg.mask(rgba, mw, mh);
      final Uint8List a = Uint8List(mw * mh * 4);
      for (int p = 0; p < mw * mh; p++) {
        // tighten the soft edge a little, the blur below feathers it again
        final double v = ((m[p] - 0.35) / 0.3).clamp(0.0, 1.0).toDouble();
        final int o = p * 4;
        a[o] = 255;
        a[o + 1] = 255;
        a[o + 2] = 255;
        a[o + 3] = (v * 255).round();
      }
      final ui.Image maskImg = await imageFromPixels(a, mw, mh);
      final ui.PictureRecorder r2 = ui.PictureRecorder();
      final Canvas c = Canvas(r2);
      final Rect full = Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble());
      c.saveLayer(full, Paint());
      c.drawImage(i, Offset.zero, Paint());
      c.drawImageRect(maskImg, Rect.fromLTWH(0, 0, mw.toDouble(), mh.toDouble()), full,
          Paint()
            ..blendMode = BlendMode.dstIn
            ..filterQuality = FilterQuality.high
            ..imageFilter = ui.ImageFilter.blur(sigmaX: 1.2 / k, sigmaY: 1.2 / k, tileMode: TileMode.clamp));
      c.restore();
      return await r2.endRecording().toImage(i.width, i.height);
    } catch (_) {
      return null;
    }
  }

  Future<void> _togglePlain() async {
    if (_busyPlain || _img == null) return;
    if (_plain) {
      setState(() {
        _push();
        _plain = false;
      });
      return;
    }
    if (_cut == null) {
      setState(() => _busyPlain = true);
      final ui.Image? c = await _makeCut();
      if (!mounted) return;
      setState(() {
        _busyPlain = false;
        _cut = c;
        _plainFailed = c == null;
      });
      if (c == null) return;
    }
    setState(() {
      _push();
      _plain = true;
    });
  }

  Future<Uint8List?> _exportPhoto() async {
    final ui.Image? i = _active;
    final _PSpec? s = _spec;
    if (i == null || s == null) return null;
    return _cropPng(i, _srcFor(i), s.outW, s.outH, bg: s.bg);
  }

  /// The sheet is white paper with grey lines, so the plain content check would pass an empty one.
  /// Look only inside the photo tiles (not the cut lines): a tile that is really empty is flat white.
  /// Needs about 2% of the sampled tile pixels to be non-white, so a mostly white photo still passes.
  Future<bool> _sheetHasPhoto(ui.Image im, List<Rect> tiles) async {
    if (tiles.isEmpty) return false;
    const int n = 24;
    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas c = Canvas(rec);
    for (int t = 0; t < tiles.length; t++) {
      final Rect r = tiles[t].deflate(6).intersect(Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()));
      if (r.isEmpty) continue;
      c.drawImageRect(im, r, Rect.fromLTWH(t * n.toDouble(), 0, n.toDouble(), n.toDouble()),
          Paint()..filterQuality = FilterQuality.low);
    }
    final ui.Image tiny = await rec.endRecording().toImage(n * tiles.length, n);
    final ByteData? bd = await tiny.toByteData(format: ui.ImageByteFormat.rawRgba);
    tiny.dispose();
    if (bd == null) return false;
    int ink = 0;
    for (int i = 0; i < bd.lengthInBytes; i += 4) {
      if (bd.getUint8(i) < 245 || bd.getUint8(i + 1) < 245 || bd.getUint8(i + 2) < 245) ink++;
    }
    return ink >= (n * n * tiles.length) * 0.02;
  }

  Future<Uint8List?> _exportSheet() async {
    final ui.Image? i = _active;
    final _PSpec? s = _spec;
    if (i == null || s == null) return null;
    if (s.px) return _exportPhoto();
    final _PLayout lay = _layoutFor(s, _kSheets[_sheet]);
    if (lay.count == 0) return null;
    final _PSheet sh = _kSheets[_sheet];
    final double mmPx = s.dpi / 25.4;
    final double swMm = lay.landscape ? sh.hMm : sh.wMm;
    final double shMm = lay.landscape ? sh.wMm : sh.hMm;
    final int sw = (swMm * mmPx).round();
    final int shp = (shMm * mmPx).round();
    if (sw > 9000 || shp > 9000) return null;
    _lastScaled = false;
    // same 20 MP limit as the single photo (A4 at 600 dpi is about 35 MP)
    double k = 1;
    if (sw * shp > _kMaxOutPixels) {
      k = math.sqrt(_kMaxOutPixels / (sw * shp));
      _lastScaled = true;
    }
    final int ow = math.max(1, (sw * k).floor());
    final int oh = math.max(1, (shp * k).floor());
    final double blockW = lay.cols * s.w + (lay.cols - 1) * _kGapMm;
    final double blockH = lay.rows * s.h + (lay.rows - 1) * _kGapMm;
    final double x0 = (swMm - blockW) / 2;
    final double y0 = (shMm - blockH) / 2;
    final Rect src = _srcFor(i);
    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas c = Canvas(rec);
    if (k != 1) c.scale(ow / sw, oh / shp);
    c.drawRect(Rect.fromLTWH(0, 0, sw.toDouble(), shp.toDouble()), Paint()..color = Colors.white);
    final List<Rect> tileRects = <Rect>[];
    final Paint edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(3.0, s.dpi / 100)
      ..color = const Color(0xFF6E6E6E);
    for (int r = 0; r < lay.rows; r++) {
      for (int q = 0; q < lay.cols; q++) {
        final double lx = (x0 + q * (s.w + _kGapMm)) * mmPx;
        final double ty = (y0 + r * (s.h + _kGapMm)) * mmPx;
        final Rect dst = Rect.fromLTWH(lx.roundToDouble(), ty.roundToDouble(), (s.w * mmPx).roundToDouble(), (s.h * mmPx).roundToDouble());
        _paintCrop(c, i, src, dst, bg: s.bg);
        c.drawRect(dst.inflate(edge.strokeWidth / 2), edge);
        tileRects.add(Rect.fromLTWH(dst.left * k, dst.top * k, dst.width * k, dst.height * k));
      }
    }
    final ui.Image out = await rec.endRecording().toImage(ow, oh);
    // a blank sheet is never saved (white paper with lines would still pass, see the photo check below)
    if (!await _hasContent(out) || !await _sheetHasPhoto(out, tileRects)) {
      out.dispose();
      return null;
    }
    final ByteData? bd = await out.toByteData(format: ui.ImageByteFormat.png);
    out.dispose();
    return bd?.buffer.asUint8List();
  }

  Future<void> _run(Future<Uint8List?> Function() f, String prefix) async {
    if (_saving || ToolScaffold.saving.value) return;
    setState(() => _saving = true);
    await _saveResult(context, f, prefix);
    if (!mounted) return;
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _pickCountry(VTheme t) async {
    final List<String> countries = <String>{for (final _PSpec s in _all) s.country}.toList()..sort();
    final String? c = await _sheetPicker<String>(
      t,
      tr('Country'),
      countries,
      (String s) => s,
      (String s, String q) => s.toLowerCase().contains(q),
      current: _spec?.country,
    );
    if (c == null || !mounted) return;
    final List<_PSpec> m = _all.where((_PSpec s) => s.country == c).toList();
    if (m.isEmpty) return;
    _PSpec pick = m.first;
    for (final _PSpec s in m) {
      if (s.type == 'Passport') {
        pick = s;
        break;
      }
    }
    _chooseDoc(pick);
  }

  Future<void> _pickDoc(VTheme t) async {
    final _PSpec? cur = _spec;
    if (cur == null) return;
    final List<_PSpec> m = _all.where((_PSpec s) => s.country == cur.country).toList();
    final _PSpec? d = await _sheetPicker<_PSpec>(
      t,
      tr('Document'),
      m,
      (_PSpec s) => '${s.type}  ·  ${s.sizeText}',
      (_PSpec s, String q) => s.type.toLowerCase().contains(q) || s.sizeText.contains(q),
      current: cur,
      searchable: false,
    );
    if (d != null && mounted) _chooseDoc(d);
  }

  void _chooseDoc(_PSpec s) {
    setState(() {
      _push();
      _spec = s;
      _home();
      _homeOnHead();
      final int n = _layoutFor(s, _kSheets[_sheet]).count;
      if (n == 0) {
        for (int k = 0; k < _kSheets.length; k++) {
          if (_layoutFor(s, _kSheets[k]).count > 0) {
            _sheet = k;
            break;
          }
        }
      }
    });
  }

  Future<T?> _sheetPicker<T>(VTheme t, String title, List<T> items, String Function(T) label,
      bool Function(T, String) match,
      {T? current, bool searchable = true}) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: t.surface,
      builder: (BuildContext ctx) {
        String q = '';
        return StatefulBuilder(builder: (BuildContext ctx, StateSetter set) {
          final List<T> shown = items.where((T e) => q.isEmpty || match(e, q)).toList();
          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.7,
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Align(alignment: AlignmentDirectional.centerStart, child: Text(title, style: headingStyle(t, size: 15))),
                ),
                if (searchable)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextField(
                      style: TextStyle(color: t.text, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: tr('Search'),
                        hintStyle: TextStyle(color: t.muted),
                        prefixIcon: Icon(Icons.search, color: t.muted, size: 18),
                        isDense: true,
                      ),
                      onChanged: (String v) => set(() => q = v.trim().toLowerCase()),
                    ),
                  ),
                Expanded(
                  child: ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (BuildContext c, int k) {
                      final T e = shown[k];
                      final bool sel = e == current;
                      return ListTile(
                        title: Text(label(e), style: TextStyle(color: sel ? t.accent : t.text, fontSize: 14)),
                        trailing: sel ? Icon(Icons.check, size: 16, color: t.accent) : null,
                        onTap: () => Navigator.of(ctx).pop(e),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    final _PSpec? s = _spec;
    final ui.Image? img = _active;
    final double previewH = MediaQuery.of(context).size.height * kPreviewHeightFraction;
    final bool ready = s != null && _img != null;

    // honest size check: how many real photo pixels end up in the result
    String? soft;
    if (ready && img != null) {
      final Rect r = _srcFor(img);
      final Rect vis = r.intersect(Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()));
      if (vis.width > 0 && r.width < s.outW * 0.7 && !s.px) {
        soft = 'This photo is small for this size. The print may look soft.';
      } else if (vis.width > 0 && r.width < s.outW * 0.7) {
        soft = 'This photo is small for this size. It may look soft.';
      }
    }

    final _PLayout lay = (s == null || s.px) ? const _PLayout(false, 0, 0) : _layoutFor(s, _kSheets[_sheet]);
    final bool canSheet = s != null && !s.px && lay.count > 0;

    return ToolScaffold(
      dirty: _changed,
      what: tr('This crop will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: canSheet ? _exportSheet : _exportPhoto,
      title: tr('Passport photo'),
      subtitle: tr('pick a document, line up your face'),
      bottom: Row(
        children: <Widget>[
          Expanded(
            flex: 2,
            child: FilledButton(
              onPressed: !ready || _saving ? null : () => _run(canSheet ? _exportSheet : _exportPhoto, canSheet ? 'photoedit-passport-sheet' : 'photoedit-passport'),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(canSheet ? tr('Save print sheet') : tr('Save photo'))),
            ),
          ),
          if (canSheet) ...<Widget>[
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                onPressed: !ready || _saving ? null : () => _run(_exportPhoto, 'photoedit-passport'),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Save photo'))),
              ),
            ),
          ],
        ],
      ),
      children: <Widget>[
        PinnedPreview(child: Column(children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: _pickerButton(t, tr('Country'), s?.country ?? '...', () => _pickCountry(t))),
            const SizedBox(width: 10),
            Expanded(child: _pickerButton(t, tr('Document'), s?.title ?? '...', () => _pickDoc(t))),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(child: Stack(fit: StackFit.expand, children: <Widget>[
(s == null || _img == null)
              ? ClipRRect(borderRadius: BorderRadius.circular(t.radius), child: _photo.build(theme: t))
              : LayoutBuilder(builder: (BuildContext c, BoxConstraints cons) {
                  final double aspect = _before ? _img!.width / _img!.height : _aspect;
                  double fw = cons.maxWidth;
                  double fh = fw / aspect;
                  if (fh > cons.maxHeight) {
                    fh = cons.maxHeight;
                    fw = fh * aspect;
                  }
                  _frame = Size(fw, fh);
                  final Rect src = _before
                      ? Rect.fromLTWH(0, 0, _img!.width.toDouble(), _img!.height.toDouble())
                      : _srcFor(img!);
                  return Center(
                    child: SizedBox(
                      width: fw,
                      height: fh,
                      child: Listener(
                        onPointerSignal: (dynamic e) {
                          if (e.runtimeType.toString() == 'PointerScrollEvent' && !_before) {
                            setState(() {
                              _push();
                              _zoom = (_zoom * (e.scrollDelta.dy < 0 ? 1.08 : 1 / 1.08)).clamp(1.0, 3.0).toDouble();
                              _keepInside();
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
                              setState(() { _zoom = (_startZoom * d.scale).clamp(1.0, 3.0).toDouble(); _keepInside(); });
                            }
                            _pan(d.focalPointDelta);
                          },
                          child: ClipRect(
                            child: Stack(
                              fit: StackFit.expand,
                              children: <Widget>[
                                CustomPaint(
                                  painter: _FramePainter(_before ? _img : img, src, _before ? null : s.bg, false, const Color(0x00000000)),
                                ),
                                if (!_before) CustomPaint(painter: _GuidePainter(s)),
                                if (_busyPlain)
                                  const Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2))),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
          if (_img != null) CompareChip(theme: t, showingOriginal: _before, onHold: (bool v) => setState(() => _before = v)),
        ])),
        ])),
        const SizedBox(height: 8),
        Builder(builder: (BuildContext c) {
          final (String, bool)? hint = (s != null && img != null) ? _headHint(_srcFor(img), s) : null;
          if (hint == null) {
            return Text(
              tr('Move the photo so the head sits inside the oval and the eyes are on the line.'),
              style: labelStyle(t, size: 12, muted: true),
            );
          }
          return Row(
            children: <Widget>[
              Icon(hint.$2 ? Icons.check_circle : Icons.info_outline, size: 15, color: hint.$2 ? t.accent : t.text),
              const SizedBox(width: 6),
              Expanded(child: Text(_pt(hint.$1), style: labelStyle(t, size: 12))),
            ],
          );
        }),
        if (soft != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(_pt(soft), style: labelStyle(t, size: 12)),
          ),
        const SizedBox(height: 6),
        sliderRow(t, tr('Zoom'), _zoom, 1, 3, (double v) => setState(() { _zoom = v; _keepInside(); }), onStart: () => setState(_push)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            _SmallAction(t: t, icon: Icons.undo, label: tr('Undo'), onTap: _undo.isEmpty ? null : _doUndo),
            _SmallAction(t: t, icon: Icons.restart_alt, label: tr('Reset'), onTap: _changed ? _reset : null),
            _SmallAction(
              t: t,
              icon: Icons.photo_library_outlined,
              label: tr('Change photo'),
              onTap: () async {
                if (!await askDiscardEdits(context, dirty: _changed, what: 'This crop will be lost.')) return;
                final PhotoRef? p = await pickPhoto();
                if (p != null && mounted) await _setPhoto(p);
              },
            ),
            if (_seg != null)
              _SmallAction(
                t: t,
                icon: Icons.wallpaper,
                label: tr('Plain background'),
                on: _plain,
                onTap: _busyPlain ? null : _togglePlain,
              ),
          ],
        ),
        if (_plainFailed)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(tr('Could not find the person in this photo.'), style: labelStyle(t, size: 12)),
          ),
        if (s != null) ...<Widget>[
          sectionTitle(t, tr('What this photo needs')),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: cardDecoration(t),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (final String r in s.requirements)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(r, style: labelStyle(t, size: 12)),
                  ),
                if (s.note.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(s.note, style: labelStyle(t, size: 12, muted: true)),
                ],
              ],
            ),
          ),
        ],
        if (s != null && !s.px) ...<Widget>[
          sectionTitle(t, tr('Print sheet')),
          Row(
            children: <Widget>[
              for (int k = 0; k < _kSheets.length; k++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(end: k == _kSheets.length - 1 ? 0 : 8),
                    child: _sheetChip(t, k, s),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (lay.count > 0 && img != null)
            Center(child: _sheetPreview(t, s, lay, img)),
          const SizedBox(height: 6),
          Text(
            lay.count == 0
                ? _pt('This photo does not fit on that paper. Pick a bigger one.')
                : _pt('{0} photos on one {1} sheet, ready to print at full size.', <Object>[lay.count, _pt(_kSheets[_sheet].name)]),
            style: labelStyle(t, size: 12, muted: true),
          ),
        ],
      ],
    );
  }

  Widget _sheetPreview(VTheme t, _PSpec s, _PLayout lay, ui.Image img) {
    final _PSheet sh = _kSheets[_sheet];
    final double sw = lay.landscape ? sh.hMm : sh.wMm;
    final double shh = lay.landscape ? sh.wMm : sh.hMm;
    const double maxW = 240, maxH = 170;
    final double k = math.min(maxW / sw, maxH / shh);
    return Container(
      width: sw * k,
      height: shh * k,
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: t.border)),
      child: CustomPaint(painter: _SheetPainter(s, lay, sw, shh, img, _srcFor(img))),
    );
  }

  Widget _sheetChip(VTheme t, int k, _PSpec s) {
    final bool fits = _layoutFor(s, _kSheets[k]).count > 0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: fits ? () => setState(() => _sheet = k) : null,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: cardDecoration(t, selected: _sheet == k),
        child: Text(_pt(_kSheets[k].name), style: labelStyle(t, size: 12, muted: !fits || _sheet != k)),
      ),
    );
  }

  Widget _pickerButton(VTheme t, String label, String value, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: cardDecoration(t),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(label, style: labelStyle(t, size: 12, muted: true)),
                  Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: labelStyle(t, size: 13)),
                ],
              ),
            ),
            Icon(Icons.expand_more, size: 18, color: t.muted),
          ],
        ),
      ),
    );
  }
}

/// Same crop as [_paintCrop] but for the small tiles of the sheet preview. A sheet can hold 30 tiles,
/// each a 100x shrink of the photo, drawn on every frame of a drag: mipmapped (medium) quality looks the
/// same at that size and costs a fraction of the high-quality resample. The saved sheet still uses _paintCrop.
void _ppPaintTile(Canvas c, ui.Image img, Rect src, Rect dst, Color bg) {
  c.drawRect(dst, Paint()..color = bg);
  final Rect vis = src.intersect(Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()));
  if (vis.width <= 0 || vis.height <= 0) return;
  final double sx = dst.width / src.width, sy = dst.height / src.height;
  final Rect d = Rect.fromLTRB(
    dst.left + (vis.left - src.left) * sx,
    dst.top + (vis.top - src.top) * sy,
    dst.left + (vis.right - src.left) * sx,
    dst.top + (vis.bottom - src.top) * sy,
  );
  c.drawImageRect(img, vis, d, Paint()
    ..filterQuality = FilterQuality.medium
    ..isAntiAlias = true);
}

class _SheetPainter extends CustomPainter {
  final _PSpec spec;
  final _PLayout lay;
  final double swMm, shMm;
  final ui.Image img;
  final Rect src;
  const _SheetPainter(this.spec, this.lay, this.swMm, this.shMm, this.img, this.src);

  @override
  void paint(Canvas canvas, Size size) {
    final double k = size.width / swMm;
    final double blockW = lay.cols * spec.w + (lay.cols - 1) * _kGapMm;
    final double blockH = lay.rows * spec.h + (lay.rows - 1) * _kGapMm;
    final double x0 = (swMm - blockW) / 2;
    final double y0 = (shMm - blockH) / 2;
    for (int r = 0; r < lay.rows; r++) {
      for (int q = 0; q < lay.cols; q++) {
        final Rect dst = Rect.fromLTWH((x0 + q * (spec.w + _kGapMm)) * k, (y0 + r * (spec.h + _kGapMm)) * k, spec.w * k, spec.h * k);
        _ppPaintTile(canvas, img, src, dst, spec.bg);
        canvas.drawRect(dst, Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0xFF6E6E6E)
          ..strokeWidth = 0.6);
      }
    }
  }

  @override
  bool shouldRepaint(_SheetPainter o) => o.src != src || o.img != img || o.spec != spec || o.lay.count != lay.count;
}

/// English in, current language out, for the strings of the part files. Same answer the screens show.
String partsText(String en, [List<Object> args = const <Object>[]]) => _pt(en, args);
