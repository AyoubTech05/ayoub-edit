import 'parts/collage.dart' show CollageScreen;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import 'brand_banner.dart';
import 'datasets.dart';
import 'i18n.dart';
import 'features.dart';
import 'quick_tools.dart';
import 'models.dart';
import 'screens.dart';
import 'services.dart';
import 'tools.dart';
import 'variants.dart';

/// One card in a horizontal rail.
class RailCard {
  final String label;
  final String sub;
  final String? image;
  final IconData icon;
  final VoidCallback onTap;
  const RailCard({
    required this.label,
    required this.sub,
    required this.image,
    required this.icon,
    required this.onTap,
  });
}

class HomeScreen extends StatefulWidget {
  final Variant variant;
  final void Function(String file) onOpenDataset;
  final void Function(Variant variant)? onPickVariant;
  const HomeScreen({
    super.key,
    required this.variant,
    required this.onOpenDataset,
    this.onPickVariant,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  List<Map<String, dynamic>> _photos = const <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _effects = const <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _hair = const <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _packs = const <Map<String, dynamic>>[];

  late final AnimationController _enterCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 780),
  )..forward();

  @override
  void dispose() {
    _enterCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final List<Map<String, dynamic>> photos = <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> effects = <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> hair = <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> packs = <Map<String, dynamic>>[];

    try {
      final dynamic j = await loadJson('assets/data/backgrounds.json');
      const List<String> preferred = <String>[
        'nature',
        'landscape',
        'colorful',
        'seasons',
        'sky',
        'studio',
        'pastel',
        'wood',
        'texture-pattern',
        'street-wall',
        'workspace',
        'light',
        'gradient',
        'podium-3d',
        'shadow',
        'black-white',
      ];
      final List<Map<String, dynamic>> pool = <Map<String, dynamic>>[];
      for (final dynamic e in asList(j)) {
        final Map<String, dynamic> m = asMap(e);
        if (m['required_pro'] == true) continue;
        final String path = asString(m['path']);
        if (path.isEmpty) continue;
        pool.add(m);
      }
      pool.sort((Map<String, dynamic> a, Map<String, dynamic> b) {
        final int ia = preferred.indexOf(asString(a['category']));
        final int ib = preferred.indexOf(asString(b['category']));
        return (ia < 0 ? 99 : ia).compareTo(ib < 0 ? 99 : ib);
      });
      for (final Map<String, dynamic> m in pool) {
        photos.add(<String, dynamic>{
          'label': prettyLabel(asString(m['category'])),
          'image': kTemplatesBase + asString(m['path']),
        });
        if (photos.length >= 10) break;
      }
    } catch (_) {}

    try {
      final dynamic j = await loadJson('assets/data/ai_effect_template_v13_1.json');
      for (final dynamic e in asList(j)) {
        final Map<String, dynamic> m = asMap(e);
        final String thumb = asString(m['thumbnail_url']);
        effects.add(<String, dynamic>{
          'label': asString(m['name']),
          'sub': asString(m['category']),
          'image': thumb,
          'premium': m['is_premium'] == true,
        });
        if (effects.length >= 12) break;
      }
    } catch (_) {}

    try {
      final dynamic j = await loadJson('assets/data/ai_hair_styles_v1.json');
      for (final dynamic e in asList(asMap(j)['styles'])) {
        final Map<String, dynamic> m = asMap(e);
        hair.add(<String, dynamic>{
          'label': asString(m['name']),
          'image': asString(m['thumbnail_url']),
        });
      }
    } catch (_) {}

    try {
      final dynamic j = await loadJson('assets/data/stickers.json');
      for (final dynamic e in asList(asMap(j)['sticker_group'])) {
        final Map<String, dynamic> m = asMap(e);
        packs.add(<String, dynamic>{
          'label': prettyLabel(asString(m['id'])),
          'image': asString(m['icon_url']),
        });
        if (packs.length >= 10) break;
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _photos = photos;
      _effects = effects;
      _hair = hair;
      _packs = packs;
    });
  }

  void _open(Widget page) {
    if (page is ServicesScreen || page is CollageScreen) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    } else {
      openWithPhoto(context, page);
    }
  }

  void _openServices() {
    _open(ServicesScreen(variant: widget.variant, onOpenDataset: widget.onOpenDataset));
  }

  void _openFeature(FeatureSpec f) {
    final Variant v = widget.variant;
    switch (f.key) {
      case 'Enhancer':
        _open(EnhancerScreen(variant: v));
        break;
      case 'Confetti':
        _open(ConfettiScreen(variant: v));
        break;
      case 'Polaroid':
        _open(PolaroidScreen(variant: v));
        break;
      case 'Cutout Background':
        _open(SegToolScreen(variant: v));
        break;
      case 'Blur BG':
        _open(SegToolScreen(variant: v, blur: true));
        break;
      case 'Relight':
        _open(RelightScreen(variant: v));
        break;
      case 'Light Match':
        _open(LightMatchScreen(variant: v));
        break;
      case 'Split view':
        _open(SplitViewScreen());
        break;
      case 'Spot heal':
        _open(HealToolScreen(title: tr('Spot heal'), subtitle: tr('paint over a spot to remove it')));
        break;
      case 'Skin smooth':
        _open(PaintToolScreen(title: tr('Skin smooth'), subtitle: tr('paint the skin to soften it'), smooth: true));
        break;
      case 'All tools':
        _openServices();
        break;
      default:
        _openServices();
    }
  }

  Widget _stagger(int index, Widget child) {
    final double start = (index * 0.08).clamp(0.0, 0.55);
    final double end = (start + 0.45).clamp(0.0, 1.0);
    final Animation<double> anim = CurvedAnimation(
      parent: _enterCtrl,
      curve: Interval(start, end, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: anim,
      builder: (BuildContext c, Widget? w) => Opacity(
        opacity: anim.value,
        child: Transform.translate(
          offset: Offset(0, 18 * (1 - anim.value)),
          child: w,
        ),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    final Widget body = SafeArea(
      child: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 26),
        children: <Widget>[
          _stagger(0, _header(t)),
          const SizedBox(height: 10),
          _stagger(1, AyoubBanner(theme: t, onOpen: () => _openStudioSheet(t))),
          const SizedBox(height: 12),
          _stagger(2, _banner(t)),
          const SizedBox(height: 12),
          _stagger(3, _quickPills(t)),
          const SizedBox(height: 14),
          _stagger(4, _bigRow(t)),
          const SizedBox(height: 14),
          _stagger(5, _grid(t)),
          _stagger(6, _rail(t, tr('Spotlight'), _spotlightCards())),
          _rail(t, tr('Photo looks'), _effectCards()),
          _rail(t, tr('Creative editing'), _creativeCards()),
          _rail(t, tr('Sticker packs'), _packCards()),
          _rail(t, tr('Portrait touch-ups'), _millionsCards()),
          const SizedBox(height: 18),
          _actions(t),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: t.bg,
      body: t.glass ? Container(decoration: kGlassBackdrop, child: body) : body,
    );
  }

  Widget _quickPills(VTheme t) {
    final List<(String, IconData, VoidCallback)> pills = <(String, IconData, VoidCallback)>[
      (tr('Filters'), Icons.filter_vintage_outlined, () => _open(EditorScreen(variant: widget.variant, category: 'Analog'))),
      (tr('Cutout Background'), Icons.content_cut_outlined, () => _open(SegToolScreen(variant: widget.variant))),
      (tr('AI Sky'), Icons.cloud_outlined, () => _open(AiSkyScreen(variant: widget.variant))),
      (tr('Collage'), Icons.grid_view_outlined, () => _open(const CollageScreen())),
    ];
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: pills.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (BuildContext c, int i) {
          final (String label, IconData icon, VoidCallback onTap) = pills[i];
          return _PressableScale(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 99),
                border: Border.all(color: t.border, width: t.borderWidth == 0 ? 1 : t.borderWidth),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(icon, size: 15, color: t.accent),
                  const SizedBox(width: 6),
                  Text(label, style: labelStyle(t, size: 12)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _header(VTheme t) {
    return Row(
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _openServices,
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.surface,
              shape: BoxShape.circle,
              border: Border.all(color: t.border, width: t.borderWidth == 0 ? 1 : t.borderWidth),
            ),
            child: Icon(Icons.menu, size: 20, color: t.text),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(tr('Ayoub Edit'), style: headingStyle(t, size: 15))),
        if (widget.onPickVariant != null) ...<Widget>[
          _themePill(t),
          const SizedBox(width: 8),
        ],
        _langPill(t),
      ],
    );
  }

  Widget _themePill(VTheme t) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openStudioSheet(t),
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: t.border, width: t.borderWidth == 0 ? 1 : t.borderWidth),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: t.accent,
                shape: BoxShape.circle,
                border: Border.all(color: t.text.withValues(alpha: 0.35), width: 1),
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.palette_outlined, size: 16, color: t.text),
          ],
        ),
      ),
    );
  }

  void _openStudioSheet(VTheme t) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(t.variant == Variant.brutal ? 0 : 20)),
      ),
      builder: (BuildContext sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(kBrandName, style: headingStyle(t, size: 18)),
                        const SizedBox(height: 2),
                        Text(
                          '${tr(kBrandSubtitle)} · 27+ ${tr('Tools available')}',
                          style: labelStyle(t, size: 12, muted: true),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(sheetCtx).pop(),
                    icon: Icon(Icons.close, color: t.muted, size: 20),
                  ),
                ],
              ),
              if (widget.onPickVariant != null) ...<Widget>[
                const SizedBox(height: 14),
                Text(tr('Design theme'), style: labelStyle(t, size: 12, muted: true)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final VTheme v in kVariants)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          widget.onPickVariant!(v.variant);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: v.variant == t.variant ? t.accent.withValues(alpha: 0.16) : t.surfaceAlt,
                            borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 12),
                            border: Border.all(
                              color: v.variant == t.variant ? t.accent : t.border,
                              width: v.variant == t.variant ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: v.accent,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: v.bg, width: 1.5),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                tr(v.label),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: v.variant == t.variant ? FontWeight.w700 : FontWeight.w500,
                                  color: t.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Text(tr('Quick launch'), style: labelStyle(t, size: 12, muted: true)),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        _open(EditorScreen(variant: widget.variant, category: 'Analog'));
                      },
                      icon: Icon(Icons.filter_vintage_outlined, size: 16, color: t.accent),
                      label: Text(tr('Filters'), style: TextStyle(color: t.text)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        _open(AdjustmentsScreen(variant: widget.variant));
                      },
                      icon: Icon(Icons.tune_outlined, size: 16, color: t.accent),
                      label: Text(tr('Adjust'), style: TextStyle(color: t.text)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        _openServices();
                      },
                      icon: Icon(Icons.apps, size: 16, color: t.accent),
                      label: Text(tr('All tools'), style: TextStyle(color: t.text)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _langPill(VTheme t) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setLanguage(isArabic ? Lang.en : Lang.ar),
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: t.border, width: t.borderWidth == 0 ? 1 : t.borderWidth),
        ),
        child: Text(isArabic ? 'إنجليزي' : 'عربي',
            style: TextStyle(fontSize: 14, color: t.text, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _banner(VTheme t) {
    final String img = _photos.isEmpty ? '' : asString(_photos.first['image']);
    return ClipRRect(
      borderRadius: BorderRadius.circular(t.radius),
      child: SizedBox(
        height: 210,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (img.isNotEmpty)
              Image.network(img,
                  fit: BoxFit.cover,
                  cacheWidth: 1100,
                  errorBuilder: (BuildContext c, Object e, StackTrace? s) => ColoredBox(color: t.surfaceAlt)),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                  colors: <Color>[
                    Colors.black.withValues(alpha: 0.62),
                    Colors.black.withValues(alpha: 0.15),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  Text(
                    tr('Brush up\nany photo'),
                    style: TextStyle(
                      fontSize: 26,
                      height: 1.05,
                      fontWeight: t.variant == Variant.brutal ? FontWeight.w900 : FontWeight.w700,
                      color: Colors.white,
                      fontStyle: t.serifish ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr('Filters, frames and clean-up tools for your photos.'),
                    style: TextStyle(fontSize: 13, color: Colors.white.withValues(alpha: 0.85), height: 1.35),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _open(EditorScreen(variant: widget.variant, category: 'Analog')),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
                          decoration: BoxDecoration(
                            color: t.accent,
                            borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 99),
                          ),
                          child: Text(
                            tr('Try it'),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: t.variant == Variant.brutal ? Colors.black : t.bg,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _open(AdjustmentsScreen(variant: widget.variant)),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 99),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
                          ),
                          child: Text(
                            tr('Adjust'),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bigRow(VTheme t) {
    return Row(
      children: <Widget>[
        for (int i = 0; i < kBigFeatures.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: _bigTile(t, kBigFeatures[i])),
        ],
      ],
    );
  }

  Widget _bigTile(VTheme t, FeatureSpec f) {
    final Color ic = f.status == FeatureStatus.needsModel ? t.muted : t.accent;
    return _PressableScale(
      onTap: () => _openFeature(f),
      child: Container(
        height: 120,
        padding: const EdgeInsets.all(13),
        decoration: cardDecoration(t),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: ic.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 12),
                    border: Border.all(color: ic.withValues(alpha: 0.28)),
                  ),
                  child: Icon(f.icon, size: 22, color: ic),
                ),
                const Spacer(),
                Icon(Icons.arrow_outward_rounded, size: 15, color: t.muted),
              ],
            ),
            const Spacer(),
            Text(tr(f.label), maxLines: 2, overflow: TextOverflow.ellipsis, style: labelStyle(t, size: 14)),
            const SizedBox(height: 4),
            if (f.status != FeatureStatus.works) statusChip(t, f.status),
          ],
        ),
      ),
    );
  }

  Widget _grid(VTheme t) {
    // Three to a row, then "All tools" as one full-width button: seven tiles in
    // four columns left 77 dp cards and a ragged last row. Cards are 104 dp tall
    // with 14 sp labels, so a thumb hits them and Arabic fits on two lines.
    final List<FeatureSpec> tiles =
        kSmallFeatures.where((FeatureSpec f) => f.key != 'All tools').toList();
    final List<FeatureSpec> rest =
        kSmallFeatures.where((FeatureSpec f) => f.key == 'All tools').toList();
    Widget tile(FeatureSpec f) {
      final Color ic = f.status == FeatureStatus.needsModel ? t.muted : t.accent;
      return _PressableScale(
          onTap: () => _openFeature(f),
          child: Container(
            constraints: const BoxConstraints(minHeight: 106),
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
            decoration: cardDecoration(t),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: ic.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 10),
                  ),
                  child: Icon(f.icon, size: 20, color: ic),
                ),
                const SizedBox(height: 12),
                Text(tr(f.label), maxLines: 2, overflow: TextOverflow.ellipsis, style: labelStyle(t, size: 13.5)),
                if (f.status != FeatureStatus.works) ...<Widget>[
                  const SizedBox(height: 4),
                  statusChip(t, f.status),
                ],
              ],
            ),
          ),
        );
    }
    Widget wide(FeatureSpec f) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openFeature(f),
          child: Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: cardDecoration(t),
            child: Row(
              children: <Widget>[
                Icon(f.icon, size: 24, color: t.accent),
                const SizedBox(width: 12),
                Expanded(child: Text(tr(f.label), maxLines: 1, overflow: TextOverflow.ellipsis, style: labelStyle(t, size: 15))),
                Icon(Icons.chevron_right, size: 22, color: t.muted),
              ],
            ),
          ),
        );
    return Column(
      children: <Widget>[
        for (int r = 0; r < tiles.length; r += 3) ...<Widget>[
          if (r > 0) const SizedBox(height: 8),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (int k = 0; k < 3; k++) ...<Widget>[
                  if (k > 0) const SizedBox(width: 8),
                  Expanded(child: r + k < tiles.length ? tile(tiles[r + k]) : const SizedBox.shrink()),
                ],
              ],
            ),
          ),
        ],
        for (final FeatureSpec f in rest) ...<Widget>[
          const SizedBox(height: 8),
          wide(f),
        ],
      ],
    );
  }

  /* ---------------- rails ---------------- */

  List<RailCard> _spotlightCards() => <RailCard>[
        for (final Map<String, dynamic> m in _photos)
          RailCard(
            label: asString(m['label']),
            sub: 'Photo',
            image: asString(m['image']),
            icon: Icons.photo_outlined,
            onTap: () => _open(AdjustmentsScreen(
              variant: widget.variant,
              photo: PhotoRef.url(asString(m['image'])),
            )),
          ),
      ];

  List<RailCard> _effectCards() => <RailCard>[
        for (final Map<String, dynamic> m in _effects)
          if (effectOffered(asString(m['label'])))
          RailCard(
            label: effectText(asString(m['label'])),
            sub: 'Look',
            image: asString(m['image']),
            icon: Icons.auto_awesome,
            onTap: () => _open(EffectScreen(name: asString(m['label']))),
          ),
      ];

  List<RailCard> _creativeCards() => <RailCard>[
        RailCard(
          label: tr('Text'),
          sub: 'Words on your photo',
          image: null,
          icon: Icons.text_fields,
          onTap: () => _open(TextScreen(variant: widget.variant)),
        ),
        RailCard(
          label: tr('Stickers'),
          sub: 'Place on your photo',
          image: _packs.isEmpty ? null : asString(_packs.first['image']),
          icon: Icons.emoji_emotions_outlined,
          onTap: () => _open(StickersScreen(variant: widget.variant)),
        ),
      ];

  List<RailCard> _packCards() => <RailCard>[
        for (final Map<String, dynamic> m in _packs)
          RailCard(
            label: asString(m['label']),
            sub: 'Sticker pack',
            image: asString(m['image']),
            icon: Icons.emoji_emotions_outlined,
            onTap: () => _open(StickersScreen(variant: widget.variant)),
          ),
      ];

  List<RailCard> _millionsCards() => <RailCard>[
        RailCard(
          label: tr('Hair colour'),
          sub: 'Paint the hair',
          image: null,
          icon: Icons.face_retouching_natural,
          onTap: () => _open(PaintToolScreen(title: tr('Hair colour'), subtitle: tr('paint the hair, pick a colour'))),
        ),
        RailCard(
          label: tr('Colour swap'),
          sub: 'Recolour anything',
          image: null,
          icon: Icons.palette_outlined,
          onTap: () => _open(PaintToolScreen(title: tr('Colour swap'), subtitle: tr('recolour anything you paint'))),
        ),
        RailCard(
          label: tr('Reshape'),
          sub: 'Change the width',
          image: null,
          icon: Icons.aspect_ratio_outlined,
          onTap: () => _open(ReshapeScreen()),
        ),
      ];

  Widget _rail(VTheme t, String title, List<RailCard> cards) {
    if (cards.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 10),
          child: Text(title, style: headingStyle(t, size: 18)),
        ),
        SizedBox(
          height: 172,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: cards.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (BuildContext c, int i) => _railCard(t, cards[i]),
          ),
        ),
      ],
    );
  }

  Widget _railCard(VTheme t, RailCard card) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: card.onTap,
      child: SizedBox(
        width: 118,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(t.radius),
                child: card.image == null
                    ? Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          Container(
                            decoration: BoxDecoration(
                              color: t.surfaceAlt,
                              border: Border.all(color: t.border, width: 1),
                            ),
                            child: Center(
                              child: Icon(card.icon, size: 26, color: t.muted),
                            ),
                          ),
                          Align(
                            alignment: AlignmentDirectional.bottomStart,
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              color: Colors.black.withValues(alpha: 0.55),
                              child: Text(
                                tr(card.label),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          Image.network(
                            card.image!,
                            fit: BoxFit.cover,
                            cacheWidth: 400,
                            errorBuilder: (BuildContext c, Object e, StackTrace? s) => Container(
                              color: t.surfaceAlt,
                              child: Center(child: Icon(card.icon, size: 26, color: t.muted)),
                            ),
                          ),
                          Align(
                            alignment: AlignmentDirectional.bottomStart,
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              color: Colors.black.withValues(alpha: 0.55),
                              child: Text(
                                tr(card.label),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 5),
            Text(tr(card.sub), maxLines: 1, overflow: TextOverflow.ellipsis, style: labelStyle(t, size: 12, muted: true)),
          ],
        ),
      ),
    );
  }

  Widget _actions(VTheme t) {
    return Row(
      children: <Widget>[
        Expanded(
          flex: 3,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              final PhotoRef? p = await pickPhoto();
              if (p == null || !mounted) return;
              if (p.bytes != null) setDefaultPhoto(p.bytes!);
              _open(AdjustmentsScreen(variant: widget.variant, photo: p));
            },
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: t.accent,
                borderRadius: BorderRadius.circular(t.radius),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(Icons.add_circle_outline, size: 17, color: t.variant == Variant.brutal ? Colors.black : t.bg),
                  const SizedBox(width: 8),
                  // The label has to give way, not the button: at phone width
                  // this row overflowed its box by 24 px at 411 dp and 49 px at
                  // 360 dp, which is a clipped primary button.
                  Flexible(
                    child: Text(
                      tr('Pick a photo'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: t.variant == Variant.brutal ? Colors.black : t.bg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 3,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              PhotoRef? p = await pickPhoto(source: ImageSource.camera);
              // A cancelled camera used to open a second picker the user never
              // asked for. Only a camera that could not be launched at all
              // falls back to the gallery.
              if (p == null && kLastPickCase == PickCase.pluginError) {
                p = await pickPhoto();
              }
              if (p == null || !mounted) return;
              if (p.bytes != null) setDefaultPhoto(p.bytes!);
              _open(AdjustmentsScreen(variant: widget.variant, photo: p));
            },
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(t.radius),
                border: Border.all(color: t.border, width: t.borderWidth == 0 ? 1 : t.borderWidth),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(Icons.photo_camera_outlined, size: 17, color: t.text),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(tr('Camera'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.text)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Tactile press-scale wrapper for cards, pills, and action tiles.
class _PressableScale extends StatefulWidget {
  final VoidCallback onTap;
  final Widget child;
  const _PressableScale({required this.onTap, required this.child});

  @override
  State<_PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<_PressableScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
