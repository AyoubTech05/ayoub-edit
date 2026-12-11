import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'models.dart';

/// One row/tile in a dataset screen. Built from a typed model, so the screen
/// code never touches raw JSON.
class ProtoItem {
  final String cap;
  final String sub;
  final String? imageUrl;
  final String? pathText;
  final Layout? layout;
  final Map<String, dynamic> raw;

  /// which detail extras to show: styles | filters | bgrel | bgabs | imglist |
  /// stickers | collage | categories | passport | devices | aieffect |
  /// aiexpr | aihair | anime | banner
  final String kind;
  final String? assetPath;

  const ProtoItem({
    required this.cap,
    required this.sub,
    required this.kind,
    required this.raw,
    this.imageUrl,
    this.pathText,
    this.layout,
    this.assetPath,
  });
}

class Dataset {
  final String file;
  final String asset;
  final bool listView;
  final bool search;
  final Future<List<ProtoItem>> Function(dynamic json) build;
  const Dataset({
    required this.file,
    required this.asset,
    required this.build,
    this.listView = false,
    this.search = false,
  });
}

/// Verified base for relative paths (HTTP 200): backgrounds.json [].path,
/// categories thumbnail_path and concepts[].image.path all resolve under it.
const String kTemplatesBase = 'https://assets.snapedit.app/magiccut/templates/';

Future<dynamic> loadJson(String asset) async =>
    jsonDecode(await rootBundle.loadString(asset));

String _cat(Map<String, dynamic> raw) {
  final c = raw['category'];
  return c is String ? c : '';
}

String _shape(dynamic j) {
  if (j is List) return 'array[${j.length}]';
  if (j is Map) {
    for (final k in j.keys) {
      if (j[k] is List) return '.$k[${(j[k] as List).length}]';
    }
    return 'object{${j.keys.join(',')}}';
  }
  return j.runtimeType.toString();
}

Future<String> datasetShape(Dataset d) async => _shape(await loadJson(d.asset));


/// "back_to_school" -> "Back to school", "summer-2024.png" -> "Summer 2024".
String prettyLabel(String raw) {
  String t = raw.replaceAll(RegExp(r'\.\w{2,4}$'), '');
  t = t.replaceAll(RegExp(r'[_\-]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.isEmpty) return t;
  return t[0].toUpperCase() + t.substring(1);
}

/// Clean, human title for a collection screen.
const Map<String, String> _kTitles = <String, String>{
  'ai_effect_template_v13_1.json': 'AI effects',
  'ai_expression_list.json': 'Expressions',
  'ai_hair_styles_v1.json': 'Hair styles',
  'anime_styles_6mar25.json': 'Anime styles',
  'backdrops_v2.json': 'Backdrops',
  'backgrounds.json': 'Backgrounds',
  'backgrounds (1).json': 'Skies',
  'camera_devices_v4.json': 'Camera looks',
  'categories.json': 'Layouts',
  'categories (1).json': 'Layouts',
  'categories (2).json': 'Layouts',
  'clothes.json': 'Outfits',
  'filter_styles.json': 'Filters',
  'photo_filters_b.json': 'Filters',
  'styles.json': 'Art styles',
  '20230831-lottie-banner-fairyai.json': 'Banner',
  '20230831-lottie-banner-remove-objects.json': 'Banner',
  'passport.json': 'Passport photos',
  'photo_collage_templates.json': 'Collage layouts',
  'stickers.json': 'Stickers',
};

String collectionTitle(String file) => _kTitles[file] ?? prettyName(file);

/// Plain display name for a data file: "photo_collage_templates.json" -> "Photo collage templates".
String prettyName(String file) {
  String t = file.replaceAll('.json', '').replaceAll('_', ' ');
  t = t.replaceAll(RegExp(r'\s*\(\d+\)'), '').trim();
  if (t.isEmpty) return t;
  return t[0].toUpperCase() + t.substring(1);
}

/* ------------------------------------------------------------------ */

/// Collections that need a real AI model are not listed until they work.
/// Hidden from the collections list.
/// - ai_expression_list, ai_hair_styles: their model paths are not wired yet.
/// - backdrops_v2, backgrounds (1), backgrounds, clothes: these are backgrounds
///   to composite behind a person cutout, and there is no flow from a tap that
///   produces that cutout and composites it. Showing them means showing a tile
///   that opens a page with nothing to do, so they are hidden until the flow
///   exists rather than left as decoration.
const Set<String> _kHiddenFiles = <String>{
  'ai_expression_list.json',
  'ai_hair_styles_v1.json',
  'backdrops_v2.json',
  'backgrounds (1).json',
  'backgrounds.json',
  'clothes.json',
};
final List<Dataset> DATASETS = _ALL_DATASETS.where((Dataset d) => !_kHiddenFiles.contains(d.file)).toList();
final List<Dataset> _ALL_DATASETS = <Dataset>[
  Dataset(
    file: 'ai_effect_template_v13_1.json',
    asset: 'assets/data/ai_effect_template_v13_1.json',
    build: (j) async => asList(j).map(AiEffect.from).map((AiEffect e) {
      return ProtoItem(
        cap: e.name,
        sub: e.category,
        imageUrl: e.thumbnailUrl,
        raw: e.raw,
        kind: 'aieffect',
      );
    }).toList(),
  ),
  Dataset(
    file: 'ai_expression_list.json',
    asset: 'assets/data/ai_expression_list.json',
    build: (j) async => asList(j).map(AiExpression.from).map((AiExpression e) {
      return ProtoItem(
        cap: e.name,
        sub: 'Face look',
        imageUrl: e.thumbnail,
        raw: e.raw,
        kind: 'aiexpr',
      );
    }).toList(),
  ),
  Dataset(
    file: 'ai_hair_styles_v1.json',
    asset: 'assets/data/ai_hair_styles_v1.json',
    build: (j) async {
      return asList(asMap(j)['styles']).map(AiHairStyle.from).map((AiHairStyle h) {
        return ProtoItem(
          cap: h.name,
          sub: 'Hairstyle',
          imageUrl: h.thumbnailUrl,
          raw: h.raw,
          kind: 'aihair',
        );
      }).toList();
    },
  ),
  Dataset(
    file: 'anime_styles_6mar25.json',
    asset: 'assets/data/anime_styles_6mar25.json',
    build: (j) async => asList(j).map(AnimeStyle.from).map((AnimeStyle a) {
      return ProtoItem(
        cap: a.name,
        sub: a.category,
        imageUrl: a.thumbnailUrl,
        raw: a.raw,
        kind: 'anime',
      );
    }).toList(),
  ),
  Dataset(
    file: 'backdrops_v2.json',
    asset: 'assets/data/backdrops_v2.json',
    build: (j) async => asList(j).map(UrlPair.from).map((UrlPair p) {
      return ProtoItem(
        cap: prettyLabel(p.path.split('/').last),
        sub: '',
        imageUrl: p.thumbnailUrl,
        raw: p.raw,
        kind: 'imglist',
      );
    }).toList(),
  ),
  Dataset(
    file: 'backgrounds (1).json',
    asset: 'assets/data/backgrounds-1.json',
    build: (j) async {
      return asList(asMap(j)['backgrounds']).map(SkyItem.from).map((SkyItem s) {
        return ProtoItem(
          cap: s.name,
          sub: prettyLabel(s.category),
          imageUrl: s.thumbnailUrl,
          raw: s.raw,
          kind: 'bgabs',
        );
      }).toList();
    },
  ),
  Dataset(
    file: 'backgrounds.json',
    asset: 'assets/data/backgrounds.json',
    build: (j) async =>
        asList(j).map(BackgroundItem.from).map((BackgroundItem b) {
      return ProtoItem(
        cap: prettyLabel(b.category),
        sub: '',
        imageUrl: kTemplatesBase + b.path,

        pathText: b.path,
        raw: b.raw,
        kind: 'bgrel',
      );
    }).toList(),
  ),
  Dataset(
    file: 'camera_devices_v4.json',
    asset: 'assets/data/camera_devices_v4.json',
    listView: true,
    build: (j) async =>
        asList(j).map(CameraDevice.from).map((CameraDevice d) {
      String? lut;
      for (final s in d.slots) {
        final style = asMap(s['style']);
        final url = asString(style['thumbnail_url']);
        if (url.isNotEmpty) {
          lut = url;
          break;
        }
      }
      return ProtoItem(
        cap: d.name,
        sub: '${d.slotCount} photo${d.slotCount == 1 ? '' : 's'}',
        imageUrl: lut,
        raw: d.raw,
        kind: 'devices',
      );
    }).toList(),
  ),
  Dataset(
    file: 'categories.json',
    asset: 'assets/data/categories.json',
    build: (j) async => asList(asMap(j)['data']).map(CategoryItem.from).map(
        (CategoryItem c) => ProtoItem(
              cap: prettyLabel(c.id),
              sub: '',
              imageUrl: kTemplatesBase + c.thumbnailPath,
              layout: c.layout,
              raw: c.raw,
              kind: 'categories',
            )).toList(),
  ),
  Dataset(
    file: 'categories (1).json',
    asset: 'assets/data/categories-1.json',
    build: (j) async => asList(asMap(j)['data']).map(CategoryItem.from).map(
        (CategoryItem c) => ProtoItem(
              cap: prettyLabel(c.id),
              sub: '',
              imageUrl: kTemplatesBase + c.thumbnailPath,
              layout: c.layout,
              raw: c.raw,
              kind: 'categories',
            )).toList(),
  ),
  Dataset(
    file: 'categories (2).json',
    asset: 'assets/data/categories-2.json',
    build: (j) async => asList(asMap(j)['data']).map(CategoryItem.from).map(
        (CategoryItem c) => ProtoItem(
              cap: prettyLabel(c.id),
              sub: '',
              imageUrl: kTemplatesBase + c.thumbnailPath,
              layout: c.layout,
              raw: c.raw,
              kind: 'categories',
            )).toList(),
  ),
  Dataset(
    file: 'clothes.json',
    asset: 'assets/data/clothes.json',
    build: (j) async => asList(j).map(UrlPair.from).map((UrlPair p) {
      return ProtoItem(
        cap: prettyLabel(p.path.split('/').last),
        sub: '',
        imageUrl: p.thumbnailUrl,
        raw: p.raw,
        kind: 'imglist',
      );
    }).toList(),
  ),
  Dataset(
    file: 'filter_styles.json',
    asset: 'assets/data/filter_styles.json',
    build: (j) async => asList(j).map(FilterItem.from).map((FilterItem f) {
      return ProtoItem(
        cap: f.name,
        sub: f.category,
        imageUrl: f.thumbnailUrl,
        raw: f.raw,
        kind: 'filters',
      );
    }).toList(),
  ),
  Dataset(
    file: 'passport.json',
    asset: 'assets/data/passport.json',
    listView: true,
    search: true,
    build: (j) async => asList(j).map(PassportDoc.from).map((PassportDoc p) {
      return ProtoItem(
        cap: p.country,
        sub: '${p.documentType} · ${p.dimension}',
        imageUrl: p.thumbnail,
        raw: p.raw,
        kind: 'passport',
      );
    }).toList(),
  ),
  Dataset(
    file: 'photo_collage_templates.json',
    asset: 'assets/data/photo_collage_templates.json',
    build: (j) async {
      int n = 0;
      return asList(j).map(CollageTemplate.from).map((CollageTemplate t) {
        n++;
        final int slots = t.layout.concepts.length;
        return ProtoItem(
          cap: 'Layout $n',
          sub: '$slots photo${slots == 1 ? '' : 's'}',
          layout: t.layout,
          assetPath: kTemplatesBase,
          raw: t.raw,
          kind: 'collage',
        );
      }).toList();
    },
  ),
  Dataset(
    file: 'photo_filters_b.json',
    asset: 'assets/data/photo_filters_b.json',
    build: (j) async => asList(j).map(FilterItem.from).map((FilterItem f) {
      return ProtoItem(
        cap: f.name,
        sub: f.category,
        imageUrl: f.thumbnailUrl,
        raw: f.raw,
        kind: 'filters',
      );
    }).toList(),
  ),
  Dataset(
    file: 'stickers.json',
    asset: 'assets/data/stickers.json',
    build: (j) async {
      return asList(asMap(j)['sticker_group']).map(StickerGroup.from).map(
          (StickerGroup g) => ProtoItem(
                cap: prettyLabel(g.id),
                sub: '${g.stickers.length} stickers',
                imageUrl: g.iconUrl,
                raw: g.raw,
                kind: 'stickers',
              )).toList();
    },
  ),
  Dataset(
    file: 'styles.json',
    asset: 'assets/data/styles.json',
    build: (j) async {
      return asList(asMap(j)['styles'])
          .map(RestyleItem.from)
          .where((RestyleItem s) => !aiStyleDroppedNames.contains(s.name))
          .map(
          (RestyleItem s) => ProtoItem(
                cap: s.name,
                sub: '',
                imageUrl: s.thumbnailUrl,
                raw: s.raw,
                kind: 'styles',
              )).toList();
    },
  ),
  Dataset(
    file: '20230831-lottie-banner-fairyai.json',
    asset: 'assets/data/banner-fairyai.json',
    listView: true,
    build: (j) async {
      final b = BannerInfo.from(j);
      return <ProtoItem>[
        ProtoItem(
          cap: b.name,
          sub: '',
          raw: b.raw,
          kind: 'banner',
          assetPath: 'assets/data/banner-fairyai.json',
        )
      ];
    },
  ),
  Dataset(
    file: '20230831-lottie-banner-remove-objects.json',
    asset: 'assets/data/banner-remove-objects.json',
    listView: true,
    build: (j) async {
      final b = BannerInfo.from(j);
      return <ProtoItem>[
        ProtoItem(
          cap: b.name,
          sub: '',
          raw: b.raw,
          kind: 'banner',
          assetPath: 'assets/data/banner-remove-objects.json',
        )
      ];
    },
  ),
];

/// Category values present in a dataset (used for the filter chips).
List<String> categoriesOf(List<ProtoItem> items) {
  final out = <String>[];
  for (final i in items) {
    final c = _cat(i.raw);
    if (c.isNotEmpty && !out.contains(c)) out.add(c);
  }
  return out;
}

/// Source photo used to demo a LUT: backgrounds (1).json -> canvas_url[0].
Future<String> samplePhotoUrl() async {
  final j = await loadJson('assets/data/backgrounds-1.json');
  final list = asList(asMap(j)['backgrounds']);
  if (list.isEmpty) return '';
  return asString(asMap(list.first)['canvas_url']);
}
