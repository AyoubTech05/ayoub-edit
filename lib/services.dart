import 'parts/collage.dart';
import 'package:flutter/material.dart';

import 'i18n.dart';

import 'datasets.dart';
import 'features.dart';
import 'main.dart' show FileScreen;
import 'screens.dart';
import 'quick_tools.dart';
import 'tools.dart';
import 'variants.dart';

class Service {
  /// The English name, never translated. Taps and switches branch on this, so a
  /// translated label can never fail to match. [label] is what the user reads.
  final String key;
  final IconData icon;
  final FeatureStatus status;
  const Service(this.key, this.icon, this.status);
  String get label => tr(key);
}

class ServiceSection {
  /// The English name, translated when it is read, so the list follows a
  /// language switch instead of freezing the language it was built in.
  final String key;
  final List<Service> items;
  const ServiceSection(this.key, this.items);
  String get title => tr(key);
}

final List<ServiceSection> kServiceSections = <ServiceSection>[
  ServiceSection('Fix and light', <Service>[
    Service('Enhancer', Icons.hd_outlined, FeatureStatus.works),
    Service('Light boost', Icons.brightness_high_outlined, FeatureStatus.works),
    Service('Flash fill', Icons.flash_on_outlined, FeatureStatus.works),
    Service('Backlight Fix', Icons.brightness_6_outlined, FeatureStatus.works),
    Service('Photo restore', Icons.history_outlined, FeatureStatus.works),
    Service('Relight', Icons.flare_outlined, FeatureStatus.works),
    Service('Light Match', Icons.wb_sunny_outlined, FeatureStatus.works),
    Service('Adjust', Icons.tune_outlined, FeatureStatus.works),
  ]),
  ServiceSection('Portrait', <Service>[
    Service('Spot heal', Icons.healing_outlined, FeatureStatus.works),
    Service('Skin smooth', Icons.face_outlined, FeatureStatus.works),
    Service('Hair colour', Icons.face_retouching_natural_outlined, FeatureStatus.works),
    Service('Colour swap', Icons.palette_outlined, FeatureStatus.works),
    Service('Reshape', Icons.aspect_ratio_outlined, FeatureStatus.works),
    Service('Selective Edit', Icons.brush_outlined, FeatureStatus.works),
  ]),
  ServiceSection('Background', <Service>[
    Service('Cutout Background', Icons.content_cut_outlined, FeatureStatus.works),
    Service('Blur BG', Icons.blur_on_outlined, FeatureStatus.works),
    Service('AI Sky', Icons.cloud_outlined, FeatureStatus.works),
  ]),
  ServiceSection('Looks and design', <Service>[
    Service('Filters', Icons.filter_vintage_outlined, FeatureStatus.works),
    Service('AI Effect', Icons.auto_awesome_outlined, FeatureStatus.works),
    Service('AI Art', Icons.brush_outlined, FeatureStatus.works),
    Service('Crop', Icons.crop_outlined, FeatureStatus.works),
    Service('Text', Icons.text_fields_outlined, FeatureStatus.works),
    Service('Stickers', Icons.emoji_emotions_outlined, FeatureStatus.works),
    Service('Collage', Icons.grid_view_outlined, FeatureStatus.works),
    Service('Passport Maker', Icons.badge_outlined, FeatureStatus.works),
    Service('Polaroid', Icons.filter_frames_outlined, FeatureStatus.works),
    Service('Confetti', Icons.celebration_outlined, FeatureStatus.works),
    Service('Split view', Icons.camera_outlined, FeatureStatus.works),
  ]),
];

/// Opens a browse screen for one collection directly (no file list in between).
void openCollection(BuildContext context, String file) {
  for (final Dataset d in DATASETS) {
    if (d.file == file) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => FileScreen(d)));
      return;
    }
  }
}

class ServicesScreen extends StatefulWidget {
  final Variant variant;
  final void Function(String file) onOpenDataset;
  const ServicesScreen({super.key, required this.variant, required this.onOpenDataset});

  @override
  State<ServicesScreen> createState() => _ServicesScreenState();
}

class _ServicesScreenState extends State<ServicesScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  String _selectedCat = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(BuildContext context, Widget page) {
    if (page is CollageScreen) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    } else {
      openWithPhoto(context, page);
    }
  }

  void _tap(BuildContext context, Service s) {
    final Variant variant = widget.variant;
    switch (s.key) {
      case 'Enhancer':
        _open(context, EnhancerScreen(variant: variant));
        break;
      case 'Confetti':
        _open(context, ConfettiScreen(variant: variant));
        break;
      case 'Polaroid':
        _open(context, PolaroidScreen(variant: variant));
        break;
      case 'Light Match':
        _open(context, LightMatchScreen(variant: variant));
        break;
      case 'Relight':
        _open(context, RelightScreen(variant: variant));
        break;
      case 'Backlight Fix':
        _open(context,
            ToneToolScreen(title: tr('Backlight Fix'), subtitle: tr('bring light back to a dark subject'), mode: ToneMode.backlight));
        break;
      case 'Selective Edit':
        _open(context, SelectiveScreen(variant: variant));
        break;
      case 'Spot heal':
        _open(context, HealToolScreen(title: tr('Spot heal'), subtitle: tr('paint over a spot to remove it')));
        break;
      case 'Reshape':
        _open(context, const ReshapeScreen());
        break;
      case 'Hair colour':
        _open(context,
            PaintToolScreen(title: tr('Hair colour'), subtitle: tr('tap a colour, brush to touch up')));
        break;
      case 'Colour swap':
        _open(context,
            PaintToolScreen(title: tr('Colour swap'), subtitle: tr('recolour anything you paint')));
        break;
      case 'Skin smooth':
        _open(context,
            PaintToolScreen(title: tr('Skin smooth'), subtitle: tr('paint the skin to soften it'), smooth: true));
        break;
      case 'Split view':
        _open(context, const SplitViewScreen());
        break;
      case 'Light boost':
        _open(context,
            ToneToolScreen(title: tr('Light boost'), subtitle: tr('lift a dark photo')));
        break;
      case 'Flash fill':
        _open(context,
            ToneToolScreen(title: tr('Flash fill'), subtitle: tr('add light to the subject'), mode: ToneMode.flashFill));
        break;
      case 'Photo restore':
        _open(context,
            ToneToolScreen(title: tr('Photo restore'), subtitle: tr('faded photos back to life'), mode: ToneMode.restore));
        break;
      case 'Crop':
        _open(context, CropScreen(variant: variant));
        break;
      case 'Text':
        _open(context, TextScreen(variant: variant));
        break;
      case 'Adjust':
        _open(context, AdjustmentsScreen(variant: variant));
        break;
      case 'Filters':
        _open(context, EditorScreen(variant: variant, category: tr('Analog')));
        break;
      case 'Cutout Background':
        _open(context, SegToolScreen(variant: variant));
        break;
      case 'Blur BG':
        _open(context, SegToolScreen(variant: variant, blur: true));
        break;
      case 'Collage':
        _open(context, const CollageScreen());
        break;
      case 'Stickers':
        _open(context, StickersScreen(variant: variant));
        break;
      case 'Passport Maker':
        _open(context, PassportScreen(variant: variant));
        break;
      case 'AI Effect':
        openCollection(context, 'ai_effect_template_v13_1.json');
        break;
      case 'AI Sky':
        _open(context, AiSkyScreen(variant: variant));
        break;
      case 'AI Art':
        openCollection(context, 'styles.json');
        break;
      default:
        Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final Variant variant = widget.variant;
    final VTheme t = themeFor(variant);
    final String q = _query.trim().toLowerCase();
    final List<ServiceSection> byCat = _selectedCat.isEmpty
        ? kServiceSections
        : kServiceSections.where((ServiceSection s) => s.key == _selectedCat).toList();
    final List<ServiceSection> filtered = q.isEmpty
        ? byCat
        : <ServiceSection>[
            for (final ServiceSection s in byCat)
              if (s.items.any((Service item) =>
                  item.key.toLowerCase().contains(q) ||
                  item.label.toLowerCase().contains(q)))
                ServiceSection(
                  s.key,
                  s.items
                      .where((Service item) =>
                          item.key.toLowerCase().contains(q) ||
                          item.label.toLowerCase().contains(q))
                      .toList(),
                ),
          ];
    final Widget body = SafeArea(
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 12, 4),
            child: Row(
              children: <Widget>[
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(Icons.close, color: t.text, size: 20),
                ),
                Expanded(child: Text(tr('All services'), style: headingStyle(t, size: 16))),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
            child: TextField(
              controller: _search,
              onChanged: (String v) => setState(() => _query = v),
              style: TextStyle(fontSize: 14, color: t.text),
              decoration: InputDecoration(
                hintText: tr('Search tools...'),
                hintStyle: TextStyle(fontSize: 13, color: t.muted),
                prefixIcon: Icon(Icons.search, size: 19, color: t.muted),
                suffixIcon: q.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear, size: 18, color: t.muted),
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: t.surface,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(t.radius),
                  borderSide: BorderSide(color: t.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(t.radius),
                  borderSide: BorderSide(color: t.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(t.radius),
                  borderSide: BorderSide(color: t.accent, width: 1.5),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: <Widget>[
                _catChip(t, '', tr('All')),
                for (final ServiceSection s in kServiceSections) ...<Widget>[
                  const SizedBox(width: 8),
                  _catChip(t, s.key, tr(s.title)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        tr('No tools match your search'),
                        style: labelStyle(t, size: 14, muted: true),
                      ),
                    ),
                  )
                : ListView(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
              children: <Widget>[
                for (final ServiceSection s in filtered) ...<Widget>[
                  sectionTitle(t, tr(s.title)),
                  LayoutBuilder(
                    builder: (BuildContext c, BoxConstraints cons) {
                      const double gap = 8;
                      final double w = (cons.maxWidth - gap * 2) / 3;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: <Widget>[
                          for (final Service item in s.items)
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _tap(context, item),
                              child: Container(
                                width: w,
                                height: 92,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                decoration: cardDecoration(t),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: (item.status == FeatureStatus.needsModel ? t.muted : t.accent)
                                            .withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 10),
                                      ),
                                      child: Icon(item.icon,
                                          size: 20,
                                          color: item.status == FeatureStatus.needsModel ? t.muted : t.accent),
                                    ),
                                    const Spacer(),
                                    Text(
                                      tr(item.label),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: labelStyle(t, size: 13),
                                    ),
                                    if (item.status != FeatureStatus.works) ...<Widget>[
                                      const SizedBox(height: 3),
                                      statusChip(t, item.status),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () async {
                final PhotoRef? p = await pickPhoto();
                if (p == null || !context.mounted) return;
                if (p.bytes != null) setDefaultPhoto(p.bytes!);
                Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => AdjustmentsScreen(variant: variant, photo: p),
                ));
              },
              child: Container(
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: t.accent,
                  borderRadius: BorderRadius.circular(t.radius),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(Icons.add_circle_outline,
                        size: 17, color: t.variant == Variant.brutal ? Colors.black : t.bg),
                    const SizedBox(width: 8),
                    Text(tr('Pick a photo'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: t.variant == Variant.brutal ? Colors.black : t.bg,
                        )),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: t.bg,
      body: t.glass ? Container(decoration: kGlassBackdrop, child: body) : body,
    );
  }

  Widget _catChip(VTheme t, String key, String label) {
    final bool on = _selectedCat == key;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _selectedCat = key),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? t.accent : t.surface,
          borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 99),
          border: Border.all(color: on ? t.accent : t.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: on ? FontWeight.w700 : FontWeight.w500,
            color: on ? (t.variant == Variant.brutal ? Colors.black : t.bg) : t.text,
          ),
        ),
      ),
    );
  }
}
