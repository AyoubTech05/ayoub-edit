import 'parts/collage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:lottie/lottie.dart';

import 'datasets.dart';
import 'i18n.dart';
import 'home.dart';
import 'services.dart';
import 'quick_tools.dart';
import 'tflite_opts.dart';
import 'tools.dart';
import 'models.dart';
import 'screens.dart';
import 'variants.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLanguage();
  // One read of the GL renderer at startup: a software driver means no GPU
  // delegate, because it allocates host memory instead of using a GPU.
  try {
    final String? gl = await const MethodChannel('photoedit/flags')
        .invokeMethod<String>('glRenderer');
    TfLiteOpts.gpuAllowed = !TfLiteOpts.isSoftwareGl(gl);
    debugPrint('tflite: gl renderer ${gl ?? "unknown"}, '
        'gpu delegate ${TfLiteOpts.gpuAllowed ? "offered" : "refused"}');
  } catch (_) {}
  runApp(const ProtoApp());
  // A pick can be interrupted by Android killing the app while the system
  // picker is in front of it. Check once, after the first frame so a message
  // can actually be shown, and hand the photo on if the plugin kept one.
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    final PhotoRef? lost = await recoverLostPick();
    if (lost?.bytes != null) setDefaultPhoto(lost!.bytes!);
  });
}

class ProtoApp extends StatelessWidget {
  const ProtoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Lang>(
      valueListenable: appLang,
      builder: (BuildContext context, Lang lang, Widget? _) => Directionality(
        textDirection: appDirection,
        child: _app(lang),
      ),
    );
  }

  Widget _app(Lang lang) {
    return MaterialApp(
      // The product name, the same string as the label under the icon.
      title: 'Ayoub Edit',
      scaffoldMessengerKey: kAppMessenger,
      // MaterialApp builds its own Directionality from the platform locale, and
      // the emulator is en-US, so the Directionality above it never reached a
      // screen. This one sits directly above every route, so the layout follows
      // the app's language and not the phone's.
      builder: (BuildContext context, Widget? child) => Directionality(
        textDirection: appDirection,
        child: child ?? const SizedBox.shrink(),
      ),
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kBg,
        colorScheme: const ColorScheme.dark(
          primary: kAccent,
          onPrimary: Color(0xFF06231A),
          surface: kBg,
          onSurface: kText,
        ),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          insetPadding: EdgeInsets.fromLTRB(16, 0, 16, 128),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF111815),
          surfaceTintColor: Color(0xFF111815),
          elevation: 0,
          titleTextStyle: TextStyle(fontSize: 13, color: kAccent),
        ),
      ),
      // Not const, and keyed by the language: a const AppShell is the same
      // canonical widget on every rebuild, so Flutter short-circuits the
      // update and the home subtree keeps the strings and direction it built
      // the first time. The toggle then looks like it does nothing.
      home: AppShell(key: ValueKey<Lang>(lang)),
    );
  }
}

/* ------------------------------------------------------------------ */
/* shell: one project, five selectable design variants                 */
/* ------------------------------------------------------------------ */

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late Variant _variant;
  bool _editor = false;

  @override
  void initState() {
    super.initState();
    final Uri u = Uri.base;
    final int idx =
        (int.tryParse(u.queryParameters['theme'] ?? '1') ?? 1).clamp(1, kVariants.length);
    _variant = kVariants[idx - 1].variant;
    currentTheme = kVariants[idx - 1];
    _editor = u.queryParameters['screen'] == 'editor';
    final String? tool = u.queryParameters['tool'];
    if (tool != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final Widget? page = _toolScreen(tool);
        if (page != null) {
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => page));
        }
      });
    }
    // dev deep link: ?file=<json>&i=<index> opens that collection directly
    final String? file = u.queryParameters['file'];
    if (file != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        for (final Dataset d in DATASETS) {
          if (d.file == file) {
            final int? idx = int.tryParse(u.queryParameters['i'] ?? '');
            Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => FileScreen(d, openIndex: idx)));
            break;
          }
        }
      });
    }
  }

  Widget? _toolScreen(String tool) {
    switch (tool) {
      case 'services':
        return ServicesScreen(variant: _variant, onOpenDataset: _openDataset);
      case 'enhancer':
        return EnhancerScreen(variant: _variant);
      case 'polaroid':
        return PolaroidScreen(variant: _variant);
      case 'confetti':
        return ConfettiScreen(variant: _variant);
      case 'relight':
        return RelightScreen(variant: _variant);
      case 'lightmatch':
        return LightMatchScreen(variant: _variant);
      case 'selective':
        return SelectiveScreen(variant: _variant);
      case 'reshape':
        return ReshapeScreen();
      case 'hair':
        return PaintToolScreen(title: tr('Hair colour'), subtitle: tr('tap a colour, brush to touch up'));
      case 'sky':
        return AiSkyScreen(variant: _variant);
      case 'collage':
        return const CollageScreen();
      case 'passport':
        return PassportScreen(variant: _variant);
      case 'stickers':
        return StickersScreen(variant: _variant);
      case 'swap':
        return PaintToolScreen(title: tr('Colour swap'), subtitle: tr('paint something, pick a new colour'));
      case 'smooth':
        return PaintToolScreen(title: tr('Skin smooth'), subtitle: tr('paint the skin to soften it'), smooth: true);
      case 'split':
        return SplitViewScreen();
      case 'spot':
        return HealToolScreen(title: tr('Spot heal'));
      case 'lightboost':
        return ToneToolScreen(title: tr('Light boost'), subtitle: tr('lift a dark photo'));
      case 'blurbg':
        return SegToolScreen(variant: _variant, blur: true);
      case 'cutout':
        return SegToolScreen(variant: _variant);
      case 'crop':
        return CropScreen(variant: _variant);
      case 'text':
        return TextScreen(variant: _variant);
      case 'adjust':
        return AdjustmentsScreen(variant: _variant);
    }
    return null;
  }

  void _set(Variant v) => setState(() {
    _variant = v;
    currentTheme = kVariants.firstWhere((VTheme t) => t.variant == v);
  });

  void _openDataset(String file) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => DataScreen(initialFile: file)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget screen = _editor
        ? EditorScreen(
            key: ValueKey<String>('e-${_variant.name}'),
            variant: _variant,
            category: 'Analog')
        : HomeScreen(
            key: ValueKey<String>('h-${_variant.name}'),
            variant: _variant,
            onOpenDataset: _openDataset,
            onPickVariant: _set);
    return Stack(
      children: <Widget>[
        Positioned.fill(child: screen),
      ],
    );
  }
}

class _RoundBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _RoundBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0x66000000),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: Icon(icon, size: 15, color: Colors.white),
        ),
      ),
    );
  }
}

class _VariantPicker extends StatelessWidget {
  final Variant variant;
  final void Function(Variant) onPick;
  const _VariantPicker({required this.variant, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final int idx = kVariants.indexWhere((VTheme t) => t.variant == variant) + 1;
    return PopupMenuButton<Variant>(
      onSelected: onPick,
      itemBuilder: (BuildContext c) => <PopupMenuEntry<Variant>>[
        for (final VTheme t in kVariants)
          PopupMenuItem<Variant>(value: t.variant, child: Text(t.label)),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0x66000000),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text('$idx/${kVariants.length}',
            style: const TextStyle(fontSize: 11, color: Colors.white)),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* home: one row per JSON file                                         */
/* ------------------------------------------------------------------ */

final Map<String, Future<String>> _shapeCache = <String, Future<String>>{};

class DataScreen extends StatefulWidget {
  final String? initialFile;
  const DataScreen({super.key, this.initialFile});

  @override
  State<DataScreen> createState() => _DataScreenState();
}

class _DataScreenState extends State<DataScreen> {
  @override
  void initState() {
    super.initState();
    // dev deep link: ?file=<file name>&i=<index> opens a dataset directly
    final Uri u = Uri.base;
    final String? file = widget.initialFile;
    if (file == null) return;
    final int? idx = int.tryParse(u.queryParameters['i'] ?? '');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final Dataset d in DATASETS) {
        if (d.file == file) {
          Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => FileScreen(d, openIndex: idx)));
          break;
        }
      }
    });
  }

  Widget _row(VTheme t, Dataset d) {
    final Future<String> shape = _shapeCache[d.asset] ??= datasetShape(d);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => FileScreen(d)),
        ),
        borderRadius: BorderRadius.circular(t.radius),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: t.surface,
            border: Border.all(color: t.border),
            borderRadius: BorderRadius.circular(t.radius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(d.file,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600, color: t.text)),
              const SizedBox(height: 5),
              FutureBuilder<String>(
                future: shape,
                builder: (BuildContext c, AsyncSnapshot<String> s) =>
                    s.data == null
                        ? skeletonBox(t, width: 150, height: 9)
                        : Text(s.data!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: labelStyle(t, size: 10, muted: true)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = currentTheme;
    return themedShell(
      context,
      t,
      title: tr('Library'),
      subtitle: tr('everything in this build'),
      children: <Widget>[for (final Dataset d in DATASETS) _row(t, d)],
    );
  }
}

/* ------------------------------------------------------------------ */
/* dataset screen: grid or list, chips from the data's own categories   */
/* ------------------------------------------------------------------ */

class FileScreen extends StatefulWidget {
  final Dataset dataset;
  final int? openIndex;
  const FileScreen(this.dataset, {super.key, this.openIndex});

  @override
  State<FileScreen> createState() => _FileScreenState();
}

class _FileScreenState extends State<FileScreen> {
  List<ProtoItem>? _items;
  String? _error;
  String? _cat;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final dynamic json = await loadJson(widget.dataset.asset);
      final List<ProtoItem> items = (await widget.dataset.build(json))
          .where((ProtoItem it) =>
              !const <String>['aieffect', 'aiexpr', 'aihair', 'anime'].contains(it.kind) || effectOffered(it.cap))
          .toList();
      if (!mounted) return;
      setState(() => _items = items);
      final int? idx = widget.openIndex;
      if (idx != null && idx >= 0 && idx < items.length) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _open(items[idx]);
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  List<ProtoItem> _shown(List<ProtoItem> items) {
    final String q = _query.trim().toLowerCase();
    return items.where((ProtoItem it) {
      if (_cat != null) {
        final dynamic c = it.raw['category'];
        if (c != _cat) return false;
      }
      if (q.isNotEmpty &&
          !('${it.cap} ${it.sub}'.toLowerCase().contains(q))) {
        return false;
      }
      return true;
    }).toList();
  }

  /// Kinds that are reference material, not buttons: a layout drawing, a device
  /// mockup or a promo animation has nothing to open, so it must not look like a
  /// button either. No ripple, no press state, no chevron.
  static const Set<String> _referenceOnly = <String>{'categories', 'devices', 'banner'};

  VoidCallback? _tapFor(ProtoItem item) =>
      _referenceOnly.contains(item.kind) ? null : () => _open(item);

  void _open(ProtoItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
          builder: (_) => DetailScreen(dataset: widget.dataset, item: item)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = currentTheme;
    final List<ProtoItem> items = _items ?? const <ProtoItem>[];
    final List<String> cats = categoriesOf(items);
    final List<ProtoItem> shown = _shown(items);
    final BorderRadius chipRadius =
        BorderRadius.circular(t.variant == Variant.brutal ? 0 : 99);

    Widget body;
    if (_error != null) {
      body = Padding(
        padding: const EdgeInsets.all(14),
        child: Text(_error!, style: labelStyle(t, size: 11, muted: true)),
      );
    } else if (_items == null) {
      body = skeletonGrid(t);
    } else {
      body = Column(
        children: <Widget>[
          if (cats.length > 1)
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                children: <Widget>[
                  for (final String c in cats)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(c,
                            style: TextStyle(
                                fontSize: 10,
                                color: _cat == c ? t.bg : t.text)),
                        selected: _cat == c,
                        backgroundColor: t.surface,
                        selectedColor: t.accent,
                        side: BorderSide(color: _cat == c ? t.accent : t.border),
                        shape: RoundedRectangleBorder(borderRadius: chipRadius),
                        onSelected: (bool v) =>
                            setState(() => _cat = v ? c : null),
                      ),
                    ),
                ],
              ),
            ),
          if (widget.dataset.search)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
              child: themedField(t,
                  hint: 'Search',
                  onChanged: (String v) => setState(() => _query = v)),
            ),
          Expanded(
            child: shown.isEmpty
                ? emptyState(t,
                    icon: Icons.search_off,
                    title: tr('Nothing matches that filter'),
                    note: items.isEmpty
                        ? 'Nothing to show here'
                        : 'Clear the filter to see everything')
                : widget.dataset.listView
                    ? ListView.separated(
                        padding: const EdgeInsets.all(10),
                        itemCount: shown.length,
                        separatorBuilder: (BuildContext c, int i) =>
                            const SizedBox(height: 8),
                        itemBuilder: (BuildContext c, int i) => ListRow(
                          item: shown[i],
                          onTap: _tapFor(shown[i]),
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.all(10),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 0.70,
                        ),
                        itemCount: shown.length,
                        itemBuilder: (BuildContext c, int i) => TileCard(
                          item: shown[i],
                          onTap: _tapFor(shown[i]),
                        ),
                      ),
          ),
        ],
      );
    }

    return themedShell(
      context,
      t,
      title: collectionTitle(widget.dataset.file),
      subtitle: shown.length == items.length ? '${items.length} items' : '${shown.length} of ${items.length} items',
      body: body,
    );
  }
}

/* ------------------------------------------------------------------ */
/* detail: data-specific preview + every field of the record            */
/* ------------------------------------------------------------------ */

final Map<String, Future<String>> _sampleCache = <String, Future<String>>{};

class DetailScreen extends StatelessWidget {
  final Dataset dataset;
  final ProtoItem item;
  const DetailScreen({super.key, required this.dataset, required this.item});

  List<Widget> _extras() {
    final Map<String, dynamic> raw = item.raw;
    final List<Widget> out = <Widget>[];
    final String kind = item.kind;

    if (kind == 'filters') {
      final Future<String> sample =
          _sampleCache['photo'] ??= samplePhotoUrl();
      out.add(const SectionLabel('Preview on your photo'));
      out.add(FutureBuilder<String>(
        future: sample,
        builder: (BuildContext c, AsyncSnapshot<String> s) {
          if (s.data == null) {
            return const Text('...', style: kMonoMuted);
          }
          return LutDemo(lutUrl: asString(raw['lut_url']), sourceUrl: s.data!);
        },
      ));
    }

    if (kind == 'stickers') {
      out.add(const SectionLabel('Stickers'));
      out.add(StickerWall(
          asList(raw['stickers']).map((dynamic e) => asString(e)).toList()));
    }

    if (kind == 'aihair' || kind == 'anime' || kind == 'aiexpr') {
      final List<PresetPreview> previews =
          asList(raw['pro_preset_previews']).map(PresetPreview.from).toList();
      if (previews.isNotEmpty) {
        out.add(PreviewPairs(previews));
      }
    }

    if (kind == 'banner' && item.assetPath != null) {
      out.add(const SectionLabel('Preview'));
      out.add(Container(
        decoration: BoxDecoration(
          color: const Color(0xFF0A0F0D),
          border: Border.all(color: kLine),
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: Lottie.asset(
          item.assetPath!,
          fit: BoxFit.contain,
          errorBuilder: (BuildContext c, Object e, StackTrace? s) => const SizedBox.shrink(),
        ),
      ));
    }

    if (kind == 'collage' || kind == 'categories') {
      final Layout? layout = item.layout;
      if (layout != null) {
        out.add(const SectionLabel('Layout'));
        out.add(Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0A0F0D),
            border: Border.all(color: kLine),
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.all(8),
          child: LayoutView(layout, base: item.assetPath ?? '', loadImages: true),
        ));
      }
    }

    if (kind == 'devices') {
      final List<dynamic> slots = asList(asMap(raw['draft'])['slots']);
      for (int i = 0; i < slots.length; i++) {
        final Map<String, dynamic> st = asMap(asMap(slots[i])['style']);
        if (asString(st['thumbnail_url']).isNotEmpty) {
          out.add(NetworkImageBlock(asString(st['thumbnail_url'])));
        }
      }
    }

    if (kind == 'passport') {
      final String? thumb = item.imageUrl;
      if (thumb != null && thumb.isNotEmpty) {
        out.add(NetworkImageBlock(thumb));
      }
    }

    if (out.isEmpty && item.imageUrl != null && item.imageUrl!.isNotEmpty) {
      out.add(NetworkImageBlock(item.imageUrl!));
    }
    return out;
  }

  static const List<String> _effectKinds = <String>[
    'aieffect',
    'aiexpr',
    'aihair',
    'anime',
  ];

  @override
  Widget build(BuildContext context) {
    final VTheme t = currentTheme;
    if (_effectKinds.contains(item.kind)) {
      return EffectScreen(name: item.cap, anime: item.kind == 'anime');
    }
    // The style editor existed and was never called from the list: every style
    // tile opened a page of text with no action. It opens the look on the photo.
    if (item.kind == 'styles') {
      return AiStyleScreen(name: item.cap);
    }
    // A passport tile opens the passport editor on that document type.
    if (item.kind == 'passport') {
      return PassportScreen(variant: currentTheme.variant, doc: item.raw);
    }
    // A filter tile opens the editor with that filter already applied.
    if (item.kind == 'filters') {
      final String cat = asString(item.raw['category']);
      return EditorScreen(
        variant: currentTheme.variant,
        category: cat.isEmpty ? collectionTitle(dataset.file) : cat,
        initialFilter: item.cap,
        filterFile: dataset.asset,
      );
    }
    // A collage template opens the collage editor on that layout.
    if (item.kind == 'collage') {
      final String id = asString(item.raw['id']);
      return CollageScreen(initialLayoutId: id.isEmpty ? null : id);
    }
    // A sticker pack opens the sticker editor, which loads the same packs.
    if (item.kind == 'stickers') {
      return StickersScreen(variant: currentTheme.variant);
    }
    // The catch-all page: a preview of the record and nothing to press. It is
    // the shape every dead tap took, so it carries a key and a test fails if any
    // collection still lands here.
    return KeyedSubtree(
      key: const ValueKey<String>('detail-shell'),
      child: themedShell(
        context,
        t,
        title: collectionTitle(dataset.file),
        subtitle: item.cap,
        children: <Widget>[
          ..._extras(),
        ],
      ),
    );
  }
}
