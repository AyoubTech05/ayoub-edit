part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* Text overlay                                                        */
/* ------------------------------------------------------------------ */

class _TextFont {
  final String name;
  final String? family;
  final FontWeight weight;
  final FontStyle style;
  final double spacing;
  const _TextFont(this.name, this.family, {this.weight = FontWeight.w700, this.style = FontStyle.normal, this.spacing = 0});
}

const List<_TextFont> _kTextFonts = <_TextFont>[
  _TextFont('Clean', null),
  _TextFont('Poster', 'BebasNeue', weight: FontWeight.w400, spacing: 1.5),
  _TextFont('Script', 'Pacifico', weight: FontWeight.w400),
  _TextFont('Classic', 'Playfair', weight: FontWeight.w700),
  _TextFont('Typewriter', 'CourierPrime', weight: FontWeight.w700),
];

const List<Color> _kTextColors = <Color>[
  Color(0xFFFFFFFF),
  Color(0xFF000000),
  Color(0xFFFFD166),
  Color(0xFFFF5C8A),
  Color(0xFF6EE7B7),
  Color(0xFF7CC4FF),
];

class _TextState {
  final String text;
  final int font;
  final int color;
  final double size; // fraction of photo width
  final double x; // centre, fraction of photo width
  final double y; // centre, fraction of photo height
  final double rot; // radians
  const _TextState(this.text, this.font, this.color, this.size, this.x, this.y, this.rot);
}

class TextScreen extends StatefulWidget {
  final Variant variant;
  const TextScreen({super.key, required this.variant});

  @override
  State<TextScreen> createState() => _TextScreenState();
}

class _TextScreenState extends State<TextScreen> {
  late PhotoRef _photo = const PhotoRef.empty();
  final TextEditingController _c = TextEditingController();
  double _ratio = 3 / 4;
  int _font = 0;
  int _color = 0;
  double _size = 0.09;
  double _x = 0.5;
  double _y = 0.5;
  double _rot = 0;
  double _baseSize = 0.09, _baseRot = 0;
  bool _active = false;
  bool _before = false;
  final List<_TextState> _undo = <_TextState>[];
  double _dragStartX = 0, _dragStartY = 0;
  final FocusNode _fn = FocusNode();
  bool _selectedOnce = false;
  String _prevText = '';
  Timer? _typingTimer;
  bool _typing = false;

  _TextState get _now => _TextState(_c.text, _font, _color, _size, _x, _y, _rot);

  void _apply(_TextState s) {
    _c.text = s.text;
    _prevText = s.text;
    _typing = false;
    _font = s.font;
    _color = s.color;
    _size = s.size;
    _x = s.x;
    _y = s.y;
    _rot = s.rot;
  }

  void _push() {
    _undo.add(_now);
    if (_undo.length > 40) _undo.removeAt(0);
  }

  Future<void> _load(PhotoRef p) async {
    double r = 3 / 4;
    try {
      final Uint8List b = p.bytes ?? await fetchBytes(p.url!);
      final ui.Image im = await decodeImage(b);
      r = im.width / im.height;
      im.dispose();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _photo = p;
        _ratio = r;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    defaultPhoto().then(_load);
    _fn.addListener(() {
      if (_fn.hasFocus && !_selectedOnce) {
        _selectedOnce = true;
        Future<void>.delayed(const Duration(milliseconds: 60), () {
          if (mounted) _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length);
        });
      }
    });
  }

  @override
  void dispose() {
    _typingTimer?.cancel();
    _fn.dispose();
    _c.dispose();
    super.dispose();
  }

  bool get _dark => _kTextColors[_color].computeLuminance() < 0.25;

  TextStyle _style(double fontSize, {bool outline = false}) {
    final _TextFont f = _kTextFonts[_font];
    return TextStyle(
      fontSize: fontSize,
      fontFamily: f.family,
      fontWeight: f.weight,
      fontStyle: f.style,
      letterSpacing: f.spacing * fontSize / 30,
      height: 1.15,
      color: outline ? null : _kTextColors[_color],
      foreground: outline
          ? (Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = fontSize * 0.07
            ..strokeJoin = StrokeJoin.round
            ..color = const Color(0xE6FFFFFF))
          : null,
      shadows: (outline || _dark)
          ? null
          : <Shadow>[
              Shadow(color: const Color(0xB3000000), blurRadius: fontSize * 0.10, offset: Offset(0, fontSize * 0.04)),
              Shadow(color: const Color(0x66000000), blurRadius: fontSize * 0.24),
            ],
    );
  }

  TextPainter _layoutText(double w, double fs, {bool outline = false, String? override}) => TextPainter(
        text: TextSpan(text: override ?? _c.text, style: _style(fs, outline: outline)),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: w * 0.92);

  /// Same drawing for preview-size and full-size: everything is a fraction of the photo.
  void _paintText(Canvas cv, double w, double h, {bool hint = false}) {
    final bool empty = _c.text.trim().isEmpty;
    if (empty && !hint) return;
    final String? ov = empty ? 'Your text' : null;
    final double fs = _size * w;
    final TextPainter tp = _layoutText(w, fs, override: ov);
    if (empty) {
      // faint on-screen hint only; never part of a saved photo
      cv.saveLayer(null, Paint()..color = const Color(0x66FFFFFF));
    }
    cv.save();
    cv.translate(_x * w, _y * h);
    cv.rotate(_rot);
    final Offset o = Offset(-tp.width / 2, -tp.height / 2);
    if (_dark) _layoutText(w, fs, outline: true, override: ov).paint(cv, o);
    tp.paint(cv, o);
    cv.restore();
    if (empty) cv.restore();
  }

  /// True when a touch (px inside the preview) lands on the words.
  bool _hitText(Offset p, double w, double h) {
    if (_c.text.trim().isEmpty) return false;
    final TextPainter tp = _layoutText(w, _size * w);
    final Offset d = p - Offset(_x * w, _y * h);
    final double c = math.cos(-_rot), sn = math.sin(-_rot);
    final Offset l = Offset(d.dx * c - d.dy * sn, d.dx * sn + d.dy * c);
    return Rect.fromCenter(center: Offset.zero, width: tp.width, height: tp.height).inflate(14).contains(l);
  }

  Future<Uint8List?> _export() async {
    if (_photo.isEmpty) return null;
    if (_c.text.trim().isEmpty) {
      kSaveFailMessage = 'Type your words first';
      return null;
    }
    try {
      final Uint8List bytes = _photo.bytes ?? await fetchBytes(_photo.url!);
      final ui.Image src = await decodeImage(bytes);
      final int w = src.width, h = src.height;
      final ui.PictureRecorder rec = ui.PictureRecorder();
      final Canvas cv = Canvas(rec);
      cv.drawImage(src, Offset.zero, Paint()..filterQuality = FilterQuality.high);
      _paintText(cv, w.toDouble(), h.toDouble());
      final ui.Image out = await rec.endRecording().toImage(w, h);
      final ByteData? png = await out.toByteData(format: ui.ImageByteFormat.png);
      return png?.buffer.asUint8List();
    } catch (e) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    return ToolScaffold(
      dirty: _active,
      what: tr('This text will be lost.'),
      theme: t,
      shotKey: GlobalKey(),
      onExport: _export,
      title: tr('Text'),
      subtitle: tr('add words to your photo'),
      bottom: Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(
              onPressed: _undo.isEmpty ? null : () => setState(() => _apply(_undo.removeLast())),
              child: Text(tr('Undo')),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                if (!await askDiscardEdits(context, dirty: _active, what: 'This text will be lost.')) return;
                final PhotoRef? p = await pickPhoto();
                if (p != null && mounted) await _load(p);
              },
              child: Text(tr('Photo')),
            ),
          ),
        ],
      ),
      children: <Widget>[
        PinnedPreview(child: Stack(fit: StackFit.expand, children: <Widget>[
Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 380),
            child: AspectRatio(
              aspectRatio: _ratio,
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints bc) {
                  final double w = bc.maxWidth, h = bc.maxHeight;
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(t.radius),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onScaleStart: (ScaleStartDetails d) {
                        _active = _hitText(d.localFocalPoint, w, h);
                        if (_active) {
                          _push();
                          _baseSize = _size;
                          _baseRot = _rot;
                        }
                      },
                      onScaleUpdate: (ScaleUpdateDetails d) {
                        if (!_active) return;
                        setState(() {
                          _x = (_x + d.focalPointDelta.dx / w).clamp(0.0, 1.0);
                          _y = (_y + d.focalPointDelta.dy / h).clamp(0.0, 1.0);
                          if (d.pointerCount > 1) {
                            _size = (_baseSize * d.scale).clamp(0.03, 0.3);
                            _rot = _baseRot + d.rotation;
                          }
                        });
                      },
                      onScaleEnd: (_) {
                        if (_active && _undo.isNotEmpty) {
                          final _TextState last = _undo.last;
                          if (last.x == _x && last.y == _y && last.size == _size && last.rot == _rot && last.text == _c.text) {
                            _undo.removeLast();
                          }
                        }
                        _active = false;
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          _photo.build(fit: BoxFit.fill, theme: t),
                          if (!_before)
                            CustomPaint(painter: _TextPainterBox((Canvas cv, Size s) => _paintText(cv, s.width, s.height, hint: true))),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
          CompareChip(theme: t, showingOriginal: _before, onHold: (bool v) => setState(() => _before = v)),
        ])),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(tr('Type your words, drag to place. Pinch to resize and turn.'), style: labelStyle(t, size: 12, muted: true)),
        ),
        sectionTitle(t, tr('Words')),
        TextField(
          controller: _c,
          focusNode: _fn,
          minLines: 1,
          maxLines: 3,
          onTap: () {},
          onChanged: (_) {
            if (!_typing) {
              _typing = true;
              _undo.add(_TextState(_prevText, _font, _color, _size, _x, _y, _rot));
              if (_undo.length > 40) _undo.removeAt(0);
            }
            _typingTimer?.cancel();
            _typingTimer = Timer(const Duration(milliseconds: 700), () {
              _typing = false;
              _prevText = _c.text;
            });
            setState(() {});
          },
          onSubmitted: (_) {},
          style: TextStyle(fontSize: 13, color: t.text),
          decoration: InputDecoration(
            hintText: tr('Your text'),
            isDense: true,
            filled: true,
            fillColor: t.surface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 10)),
          ),
        ),
        sectionTitle(t, tr('Style')),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: <Widget>[
              for (int i = 0; i < _kTextFonts.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => setState(() {
                      _push();
                      _font = i;
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: cardDecoration(t, selected: _font == i),
                      child: Text(
                        tr(_kTextFonts[i].name),
                        style: TextStyle(
                          fontSize: 15,
                          fontFamily: _kTextFonts[i].family,
                          fontWeight: _kTextFonts[i].weight,
                          color: t.variant == Variant.brutal && _font == i ? Colors.white : t.text,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        sectionTitle(t, tr('Colour')),
        Row(
          children: <Widget>[
            for (int i = 0; i < _kTextColors.length; i++)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _push();
                  _color = i;
                }),
                child: Container(
                  margin: const EdgeInsets.only(right: 10),
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: _kTextColors[i],
                    shape: BoxShape.circle,
                    border: Border.all(color: _color == i ? t.accent : t.border, width: _color == i ? 3 : 1),
                  ),
                ),
              ),
          ],
        ),
        sectionTitle(t, tr('Size')),
        sliderRow(t, '', _size, 0.03, 0.3, (double v) => setState(() => _size = v), onStart: _push),
      ],
    );
  }
}

class _TextPainterBox extends CustomPainter {
  final void Function(Canvas, Size) fn;
  _TextPainterBox(this.fn);
  @override
  void paint(Canvas canvas, Size size) => fn(canvas, size);
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
