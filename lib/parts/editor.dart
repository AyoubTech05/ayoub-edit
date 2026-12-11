part of '../screens.dart';

/// Lets the app hand the editor the real screen for each toolbar tool.
/// Return null for a tool that has no screen.
typedef EditorToolPage = Widget? Function(String tool, Variant variant);
/// Looks that failed review on all three test photos (grey, flat wash). The
/// strip skips them; the filter list itself is never edited.

const Set<String> kHiddenFilterIds = <String>{'digital_08'};

EditorToolPage? kEditorToolPage;

/// Called with the photo picked or opened in the editor right before a tool
/// opens, so the tool starts on the same photo. The app sets this to a
/// function that stores it as the default photo.
void Function(Uint8List bytes)? kEditorPhotoSink;

class EditorScreen extends StatefulWidget {
  final Variant variant;
  final String category;
  /// Open with this filter already applied: the filters collection hands over
  /// the tile the user tapped, so a tap applies that filter.
  final String? initialFilter;
  /// Which filter file the list comes from (the two collections ship different
  /// ones). Defaults to the main filter set.
  final String filterFile;
  const EditorScreen({
    super.key,
    required this.variant,
    required this.category,
    this.initialFilter,
    this.filterFile = 'assets/data/filter_styles.json',
  });

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  List<FilterItem> _allFilters = const <FilterItem>[];
  List<String> _categories = const <String>[];
  late String _activeCategory = widget.category;
  List<FilterItem> _filters = const <FilterItem>[];
  // 0 = Original, i + 1 = _filters[i]
  int _selected = 0;
  double _strength = 1.0;
  final List<(int, double)> _undo = <(int, double)>[];

  PhotoRef _photo = const PhotoRef.empty();
  ui.Image? _full;
  ui.Image? _preview;
  ui.Image? _result;
  final Map<int, ui.Image> _thumbs = <int, ui.Image>{};
  bool _busy = true;
  bool _failed = false;
  bool _comparing = false;
  bool _saving = false;
  // True while a finger is on the strength slider, or after an edit that was
  // never saved. Both stop a stray back gesture from throwing the edit away.
  bool _dragging = false;
  bool _leaving = false;
  int _token = 0;
  Uint8List? _previewPx;
  // The grade depends only on the photo and the chosen style, so it is worked
  // out once per style, off the UI thread, instead of on every slider step.
  FilterGrade? _grade;
  int _gradeFor = -1;
  // Working copy the finger drags against; a full pass runs when it lifts.
  ui.Image? _dragPreview;
  Uint8List? _dragPx;
  bool _dragPass = false;
  bool _disposed = false;
  late final PreviewPump _pump = PreviewPump(_paint);

  @override
  void dispose() {
    _disposed = true;
    _pump.dispose();
    super.dispose();
  }

  /// A pass can finish after the screen is gone (the user left mid-drag), so
  /// every rebuild it asks for goes through here. This is what stops the editor
  /// dying with "setState called after dispose".
  void _safeSetState(VoidCallback fn) {
    if (!mounted || _disposed) return;
    setState(fn);
  }
  // Bright photos keep their light: the slider stops at the designed look.
  double _maxStrength = 1.15;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Uint8List> _photoBytes() async =>
      _photo.bytes ?? await fetchBytes(_photo.url!);

  Future<void> _load([PhotoRef? picked]) async {
    final dynamic j = await loadJson(widget.filterFile);
    final List<FilterItem> all = asList(j)
        .map(FilterItem.from)
        .where((FilterItem f) => !kHiddenFilterIds.contains(f.id))
        .toList();
    final List<String> cats = <String>[
      for (final FilterItem f in all)
        if (f.category.isNotEmpty) f.category,
    ].toSet().toList();
    final List<FilterItem> mine =
        all.where((FilterItem f) => f.category == _activeCategory).toList();
    final List<FilterItem> list = mine.isEmpty ? all : mine;
    final PhotoRef photo = picked ?? await defaultPhoto();
    // A pass for the previous photo may still be running; its result must not
    // land on this one.
    _token++;
    try {
      _photo = photo;
      final ui.Image full = await decodeImage(await _photoBytes());
      final ui.Image preview = await scaleToLongSide(full, kFilterPreviewSide);
      if (!mounted) return;
      setState(() {
        _allFilters = all;
        _categories = cats;
        _filters = list;
        _full = full;
        _preview = preview;
        _previewPx = null;
        _grade = null;
        _gradeFor = -1;
        _dragPreview = null;
        _dragPx = null;
        _maxStrength = 1.15;
        _result = null;
        _thumbs.clear();
        _selected = _initialIndex(list);
        _strength = 1.0;
        // The look the user arrived with is not saved yet, so leaving asks.
        _savedLook = (0, 1.0);
        _undo.clear();
        _busy = false;
        _failed = false;
      });
      // A style the user arrived with (a tapped tile) must be drawn, not only
      // named in the chip.
      if (_selected > 0) _kick();
      _buildThumbs();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _filters = list;
        _busy = false;
        _failed = true;
        // Nothing of the previous photo may stay on screen or be saved as if
        // it were the picked one.
        _full = null;
        _preview = null;
        _result = null;
        _previewPx = null;
        _dragPreview = null;
        _dragPx = null;
        _thumbs.clear();
        _selected = 0;
        _undo.clear();
        _savedLook = null;
      });
    }
  }

  /// 0 = Original, i + 1 = the tile that was tapped in the filters collection.
  int _initialIndex(List<FilterItem> list) {
    final String? want = widget.initialFilter;
    if (want == null || want.isEmpty) return 0;
    final int i = list.indexWhere((FilterItem f) => f.name == want);
    return i >= 0 ? i + 1 : 0;
  }

  Future<void> _buildThumbs() async {
    final ui.Image? full = _full;
    if (full == null) return;
    final ui.Image small = await scaleToLongSide(full, kFilterThumbSide);
    final Uint8List px = await rawRgba(small);
    final List<FilterItem> list = _filters;
    for (int i = 0; i < list.length; i++) {
      if (!mounted || _full != full) return;
      final Uint8List? table = await loadFilterTable(list[i].lutUrl);
      if (table == null) continue;
      final Uint8List out = await applyFilterPixels(px, table, 1.0,
          grade: photoGrade(px, table));
      final ui.Image img = await imageFromPixels(out, small.width, small.height);
      if (!mounted || _full != full) return;
      setState(() => _thumbs[i + 1] = img);
    }
  }

  /// Asks for a render. While the finger is down the request is a drag pass and
  /// a newer request replaces the pending one instead of queueing behind it.
  void _kick({bool drag = false}) {
    _dragPass = drag;
    _pump.kick();
  }

  Future<void> _paint() async {
    if (!mounted || _disposed) return;
    final int token = ++_token;
    final bool drag = _dragPass;
    final ui.Image? prev = _preview;
    if (prev == null) return;
    if (_selected == 0) {
      _safeSetState(() {
        _result = null;
        _busy = false;
      });
      return;
    }
    if (!drag) _safeSetState(() => _busy = true);
    final Uint8List? table = await loadFilterTable(_filters[_selected - 1].lutUrl);
    if (!mounted || _disposed || token != _token) return;
    if (table == null) {
      _safeSetState(() {
        _busy = false;
        _result = null;
      });
      _say(tr('That filter could not load. Check your connection and try again.'));
      return;
    }
    final Uint8List pvPx = _previewPx ??= await rawRgba(prev);
    if (_maxStrength > 1.0 && _brightMean(pvPx) > 0.55) {
      _maxStrength = 1.0;
      if (_strength > 1.0) _strength = 1.0;
    }
    // grade: once per photo and style, on another isolate
    if (_gradeFor != _selected || _grade == null) {
      final List<double> g = await compute<List<dynamic>, List<double>>(
          filterGradeJob, <dynamic>[pvPx, table]);
      if (!mounted || _disposed || token != _token) return;
      _grade = FilterGrade(g[0], g[1], <double>[g[2], g[3], g[4]], g[5], g[6]);
      _gradeFor = _selected;
    }
    final FilterGrade gm = _grade ?? FilterGrade.none;
    // working copy: small while the finger is down, the real preview otherwise
    Uint8List src;
    int w, h;
    if (drag) {
      final ui.Image dp = _dragPreview ??= await scaleToLongSide(prev, kFilterDragSide);
      src = _dragPx ??= await rawRgba(dp);
      w = dp.width;
      h = dp.height;
    } else {
      src = pvPx;
      w = prev.width;
      h = prev.height;
    }
    final Uint8List o = await compute<List<dynamic>, Uint8List>(filterPixelsJob, <dynamic>[
      src, table, _strength, gm.blackPoint, gm.gamma, gm.gains[0], gm.gains[1], gm.gains[2], gm.shadowFloor, gm.minChroma
    ]);
    if (!mounted || _disposed || token != _token) return;
    final ui.Image img = await imageFromPixels(o, w, h);
    if (!mounted || _disposed || token != _token) {
      img.dispose();
      return;
    }
    final ui.Image? old = _result;
    _safeSetState(() {
      _result = img;
      _busy = false;
    });
    // free the previous frame once it can no longer be on screen
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  double _brightMean(Uint8List px) {
    double a = 0;
    int n = 0;
    for (int i = 0; i + 3 < px.length; i += 28) {
      a += 0.2126 * px[i] + 0.7152 * px[i + 1] + 0.0722 * px[i + 2];
      n++;
    }
    return n == 0 ? 0 : a / n / 255;
  }

  void _choose(int i) {
    if (i == _selected) return;
    _undo.add((_selected, _strength));
    if (_undo.length > 40) _undo.removeAt(0);
    _gradeFor = -1;
    setState(() {
      _selected = i;
      _strength = 1.0;
    });
    _kick();
  }

  void _undoStep() {
    if (_undo.isEmpty) return;
    final (int, double) s = _undo.removeLast();
    _gradeFor = -1;
    setState(() {
      _selected = s.$1;
      _strength = s.$2;
    });
    _kick();
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(duration: const Duration(seconds: 3), content: Text(text)));
  }

  Future<void> _pick() async {
    if (!await askDiscardEdits(context, dirty: _dirty, what: tr('This edit will be lost.'))) return;
    final PhotoRef? p = await pickPhoto();
    if (p != null && mounted) {
      setState(() => _busy = true);
      await _load(p);
    }
  }

  /// Full-resolution save: runs the same filter on every original pixel.
  Future<void> _save() async {
    if (_saving || _full == null) return;
    setState(() => _saving = true);
    try {
      final ui.Image full = _full!;
      ui.Image outImg = full;
      if (_selected > 0) {
        final Uint8List? table = await loadFilterTable(_filters[_selected - 1].lutUrl);
        if (table == null) {
          _say(tr('That filter could not load. Check your connection and try again.'));
          return;
        }
        final Uint8List pv = _previewPx ??= await rawRgba(_preview!);
        outImg = await filterImage(full, table, _strength,
            grade: (_gradeFor == _selected && _grade != null) ? _grade! : photoGrade(pv, table));
      }
      final Uint8List? png = await encodePngBytes(outImg);
      if (png == null) {
        _say(tr('That did not work. Try another photo.'));
        return;
      }
      final String saved = await saveBytes(png, 'photoedit-${DateTime.now().millisecondsSinceEpoch}.png');
      if (saved.isEmpty) {
        _say(tr(kSaveFailMessage ?? 'Could not save the photo. Try again.'));
        return;
      }
      _savedLook = (_selected, _strength);
      _say(tr('Saved'));
    } catch (_) {
      _say(tr('That did not work. Try another photo.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openTool(String tool) async {
    final Widget? page = kEditorToolPage?.call(tool, widget.variant);
    if (page == null) return;
    // A photo that came from a URL must reach the tool too, or the tool opens
    // on a different default photo.
    Uint8List? b = _photo.bytes;
    if (b == null && _photo.url != null) {
      try {
        b = await fetchBytes(_photo.url!);
      } catch (_) {}
      if (!mounted) return;
    }
    if (b != null) kEditorPhotoSink?.call(b);
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  String get _currentName =>
      _selected == 0 ? tr('Original') : _filters[_selected - 1].name;

  // The look that was last saved, so leaving after a save does not nag.
  (int, double)? _savedLook;
  bool get _dirty => _selected > 0 && _savedLook != (_selected, _strength);

  Future<void> _confirmLeave() async {
    final VTheme t = themeFor(widget.variant);
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        backgroundColor: t.surface,
        title: Text(tr('Leave without saving?'), style: headingStyle(t, size: 16)),
        content: Text(tr('This edit will be lost.'), style: labelStyle(t, size: 13)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(tr('Keep editing'), style: TextStyle(color: t.accent)),
          ),
          TextButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(tr('Leave'), style: TextStyle(color: t.accent)),
          ),
        ],
      ),
    );
    if (go == true && mounted) {
      setState(() => _leaving = true);
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    final Widget body = Column(
      children: <Widget>[
        _topBar(t),
        // The photo takes whatever the controls leave, so a short phone or a
        // large font never overflows and a tall one gets a bigger photo.
        Expanded(child: _photoArea(t)),
        _strengthRow(t),
        if (_categories.length > 1) _categoryBar(t),
        _strip(t),
        _toolBar(t),
      ],
    );
    return PopScope(
      // A swipe that starts near a screen edge is Android's back gesture, and a
      // back mid-drag used to take the photo and every edit with it, silently.
      canPop: _leaving || !(_dragging || _dirty),
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (didPop) return;
        _confirmLeave();
      },
      child: Scaffold(
        backgroundColor: t.bg,
        body: SafeArea(
          child: t.glass
              ? Container(decoration: kGlassBackdrop, child: body)
              : body,
        ),
      ),
    );
  }

  Widget _topBar(VTheme t) {
    final bool canUndo = _undo.isNotEmpty;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 8, 0),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: tr('Back'),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(Icons.arrow_back, color: t.text, size: 20),
          ),
          Expanded(
            child: Text(tr(_activeCategory).toUpperCase(),
                style: headingStyle(t, size: 14)),
          ),
          IconButton(
            tooltip: tr('Undo'),
            onPressed: canUndo ? _undoStep : null,
            icon: Icon(Icons.undo, size: 20, color: canUndo ? t.text : t.muted),
          ),
          IconButton(
            tooltip: tr('Pick photo'),
            onPressed: _pick,
            icon: Icon(Icons.photo_library_outlined, size: 20, color: t.text),
          ),
          TextButton.icon(
            onPressed: _saving || _full == null ? null : _save,
            icon: _saving
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: t.accent))
                : Icon(Icons.download_outlined, size: 16, color: t.accent),
            label: Text(tr('Save'), style: TextStyle(fontSize: 13, color: t.accent)),
          ),
        ],
      ),
    );
  }

  Widget _photoArea(VTheme t) {
    final ui.Image? shown = _comparing ? _preview : (_result ?? _preview);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
          t.variant == Variant.editorial ? 18 : 12,
          t.variant == Variant.lightMinimal ? 12 : 6,
          t.variant == Variant.editorial ? 18 : 12,
          8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(t.radius),
        child: Container(
          color: const Color(0xFF0A0F0D),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (shown != null)
                RawImage(image: shown, fit: BoxFit.contain)
              else if (_failed)
                Center(
                    child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr('This photo could not be opened. Try another one.'),
                      textAlign: TextAlign.center,
                      style: labelStyle(t, size: 12, muted: true)),
                ))
              else
                const Center(
                    child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))),
              PositionedDirectional(
                start: 10,
                top: 10,
                child: _chip(t, _comparing ? tr('Original') : _currentName),
              ),
              if (_busy && shown != null)
                const PositionedDirectional(
                  end: 12,
                  top: 12,
                  child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                ),
              PositionedDirectional(
                end: 10,
                bottom: 10,
                child: Listener(
                  onPointerDown: (_) => setState(() => _comparing = true),
                  onPointerUp: (_) => setState(() => _comparing = false),
                  onPointerCancel: (_) => setState(() => _comparing = false),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: _comparing ? t.accent : const Color(0x99000000),
                      borderRadius: BorderRadius.circular(
                          t.variant == Variant.brutal ? 0 : 20),
                    ),
                    child: Text(tr('Hold to compare'),
                        style: TextStyle(
                            fontSize: 12,
                            color: _comparing ? Colors.black : Colors.white)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(VTheme t, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: t.variant == Variant.brutal ? Colors.black : const Color(0x99000000),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(text, style: const TextStyle(fontSize: 11, color: Colors.white)),
      );

  Widget _strengthRow(VTheme t) {
    return Opacity(
      opacity: _selected == 0 ? 0 : 1,
      child: IgnorePointer(
        ignoring: _selected == 0,
        child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: <Widget>[
          Text(tr('Strength'), style: labelStyle(t, size: 12)),
          Expanded(
            child: SliderTheme(
              data: SliderThemeData(
                activeTrackColor: t.accent,
                inactiveTrackColor: t.border,
                thumbColor: t.accent,
                overlayShape: SliderComponentShape.noOverlay,
                trackHeight: 2,
              ),
              child: DragSlider(
                value: _strength,
                min: 0,
                max: _maxStrength,
                onStart: () {
                  _undo.add((_selected, _strength));
                  if (_undo.length > 40) _undo.removeAt(0);
                  setState(() => _dragging = true);
                },
                onChanged: (double v) {
                  setState(() => _strength = v);
                  _kick(drag: true);
                },
                onEnd: () {
                  setState(() => _dragging = false);
                  _kick();
                },
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 38,
            child: Text(
              '${(_strength * 100).round()}%',
              textAlign: TextAlign.end,
              style: labelStyle(t, size: 11, muted: true),
            ),
          ),
        ],
      ),
    ))); 
  }

  Widget _stripTile(VTheme t, int idx, String name) {
    final bool on = idx == _selected;
    final ui.Image? th = idx == 0 ? _preview : _thumbs[idx];
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Down, not tap: a tap that arrives while the strength slider is still
      // moving loses the gesture arena, and the style silently never applied.
      onTapDown: (TapDownDetails _) => _choose(idx),
      child: Column(
        children: <Widget>[
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 12),
              border: Border.all(
                color: on ? t.accent : (t.borderWidth == 0 ? Colors.transparent : t.border),
                width: t.variant == Variant.brutal ? 3 : 2,
              ),
            ),
            padding: const EdgeInsets.all(2),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 9),
              child: th == null
                  ? ColoredBox(color: t.surfaceAlt)
                  : RawImage(image: th, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: 5),
          SizedBox(
            width: 66,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: on ? t.accent : t.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _switchCategory(String cat) {
    if (cat == _activeCategory) return;
    final List<FilterItem> mine =
        _allFilters.where((FilterItem f) => f.category == cat).toList();
    if (mine.isEmpty) return;
    setState(() {
      _activeCategory = cat;
      _filters = mine;
      _selected = 0;
      _result = null;
      _grade = null;
      _gradeFor = -1;
      _thumbs.clear();
    });
    _buildThumbs();
  }

  Widget _categoryBar(VTheme t) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 6),
      child: SizedBox(
        height: 28,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: t.variant == Variant.editorial ? 18 : 12),
          itemCount: _categories.length,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (BuildContext c, int i) {
            final String cat = _categories[i];
            final bool on = cat == _activeCategory;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _switchCategory(cat),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(horizontal: 11),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: on ? t.accent.withValues(alpha: 0.18) : Colors.transparent,
                  borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 99),
                  border: Border.all(color: on ? t.accent : t.border),
                ),
                child: Text(
                  tr(cat),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    color: on ? t.accent : t.muted,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _strip(VTheme t) {
    return SizedBox(
      height: 102,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: t.variant == Variant.editorial ? 18 : 12),
        itemCount: _filters.length + 1,
        separatorBuilder: (BuildContext c, int i) => SizedBox(width: t.gridSpacing),
        itemBuilder: (BuildContext c, int i) =>
            _stripTile(t, i, i == 0 ? tr('Original') : _filters[i - 1].name),
      ),
    );
  }

  static const List<(String, String, IconData)> _tools = <(String, String, IconData)>[
    ('filter', 'Filter', Icons.tune),
    ('stickers', 'Stickers', Icons.emoji_emotions_outlined),
    ('collage', 'Collage', Icons.grid_view),
    ('passport', 'Passport', Icons.badge_outlined),
    ('styles', 'Styles', Icons.palette_outlined),
    ('effect', 'Effect', Icons.auto_fix_high),
  ];

  /// A tool with no screen is hidden, never shown as a dead button.
  bool _hasScreen(int i) =>
      i == 0 || kEditorToolPage?.call(_tools[i].$1, widget.variant) != null;

  Widget _toolItem(VTheme t, int i,
      {required Color on, required Color off, bool caps = false, double size = 11}) {
    final (String, String, IconData) tool = _tools[i];
    final Color c = i == 0 ? on : off;
    return Expanded(
      child: InkWell(
        onTap: i == 0 ? null : () => _openTool(tool.$1),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(tool.$3, size: 19, color: c),
              const SizedBox(height: 3),
              Text(caps ? tr(tool.$2).toUpperCase() : tr(tool.$2),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: size,
                      color: c,
                      fontWeight: t.variant == Variant.brutal ? FontWeight.w900 : FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toolBar(VTheme t) {
    Widget row(Color on, Color off, {bool caps = false}) => Row(
          children: <Widget>[
            for (int i = 0; i < _tools.length; i++)
              if (_hasScreen(i)) _toolItem(t, i, on: on, off: off, caps: caps, size: caps ? 10 : 11),
          ],
        );
    if (t.variant == Variant.darkPro) {
      return Container(
        decoration: const BoxDecoration(
          color: Color(0xFF141416),
          border: Border(top: BorderSide(color: Color(0xFF232326))),
        ),
        child: row(t.accent, const Color(0xFF8A8A8E), caps: true),
      );
    }
    if (t.variant == Variant.lightMinimal) {
      return Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: t.border))),
        child: row(t.accent, const Color(0xFF111111)),
      );
    }
    if (t.variant == Variant.glass) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(40),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0x26FFFFFF),
                borderRadius: BorderRadius.circular(40),
                border: Border.all(color: t.border),
              ),
              child: row(Colors.white, Colors.white70),
            ),
          ),
        ),
      );
    }
    if (t.variant == Variant.brutal) {
      return Container(
        color: Colors.black,
        child: row(const Color(0xFFFFE94A), Colors.white, caps: true),
      );
    }
    return Container(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: t.border))),
      child: row(t.accent, t.muted),
    );
  }
}
