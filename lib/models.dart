// Typed models for the supplied JSON files.
// Every field is read defensively: a missing or null key falls back to a
// default instead of throwing, and the untouched record is kept in `raw`.

Map<String, dynamic> asMap(dynamic v) =>
    v is Map<String, dynamic> ? v : <String, dynamic>{};
List<dynamic> asList(dynamic v) => v is List ? v : const <dynamic>[];
String asString(dynamic v, [String fallback = '']) =>
    v == null ? fallback : (v is String ? v : v.toString());
String? asStringOrNull(dynamic v) =>
    v == null ? null : (v is String ? v : v.toString());
double asDouble(dynamic v, [double fallback = 0]) => v is num
    ? v.toDouble()
    : (v is String ? (double.tryParse(v) ?? fallback) : fallback);
bool asBool(dynamic v) => v == true;
int? asIntOrNull(dynamic v) => v is num ? v.toInt() : null;

/* ------------------------------------------------------------------ */
/* shared composition geometry                                         */
/* ------------------------------------------------------------------ */

class ImageRef {
  final String path;
  final double width;
  final double height;
  const ImageRef(this.path, this.width, this.height);
  factory ImageRef.from(dynamic v) {
    final m = asMap(v);
    return ImageRef(
        asString(m['path']), asDouble(m['width']), asDouble(m['height']));
  }
}

class BoxPosition {
  final double cx, cy, scale, rotation;
  const BoxPosition(this.cx, this.cy, this.scale, this.rotation);
  factory BoxPosition.from(dynamic v) {
    final m = asMap(v);
    final c = asMap(m['center']);
    return BoxPosition(asDouble(c['x'], 0.5), asDouble(c['y'], 0.5),
        asDouble(m['scale'], 1), asDouble(m['rotation']));
  }
}

class Concept {
  final String label;
  final bool isReplaceable;
  final ImageRef? image;
  final BoxPosition position;
  final Map<String, dynamic> raw;
  const Concept({
    required this.label,
    required this.isReplaceable,
    required this.image,
    required this.position,
    required this.raw,
  });
  factory Concept.from(dynamic v) {
    final m = asMap(v);
    return Concept(
      label: asString(m['label']),
      isReplaceable: asBool(m['is_replaceable']),
      image: m['image'] == null ? null : ImageRef.from(m['image']),
      position: BoxPosition.from(m['position']),
      raw: m,
    );
  }
}

class Layout {
  final double width, height;
  final String backgroundColor;
  final List<Concept> concepts;
  const Layout({
    required this.width,
    required this.height,
    required this.backgroundColor,
    required this.concepts,
  });
  factory Layout.from(Map<String, dynamic> item) {
    final ar = asMap(item['aspect_ratio']);
    final bg = asMap(item['background']);
    return Layout(
      width: asDouble(ar['width'], 1),
      height: asDouble(ar['height'], 1),
      backgroundColor: asString(bg['background_color'], '#000000'),
      concepts: asList(item['concepts']).map(Concept.from).toList(),
    );
  }
}

/* ------------------------------------------------------------------ */
/* styles.json                                                         */
/* ------------------------------------------------------------------ */

class RestyleItem {
  final String name, styleId, thumbnailUrl;
  final Map<String, dynamic> raw;
  const RestyleItem({
    required this.name,
    required this.styleId,
    required this.thumbnailUrl,
    required this.raw,
  });
  factory RestyleItem.from(dynamic v) {
    final m = asMap(v);
    return RestyleItem(
      name: asString(m['name']),
      styleId: asString(m['style_id']),
      thumbnailUrl: asString(m['thumbnail_url']),
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* filter_styles.json / photo_filters_b.json                     */
/* ------------------------------------------------------------------ */

class FilterItem {
  final String category, id, name, thumbnailUrl, lutUrl;
  final bool premium;
  final Map<String, dynamic> raw;
  const FilterItem({
    required this.category,
    required this.id,
    required this.name,
    required this.premium,
    required this.thumbnailUrl,
    required this.lutUrl,
    required this.raw,
  });
  factory FilterItem.from(dynamic v) {
    final m = asMap(v);
    return FilterItem(
      category: asString(m['category']),
      id: asString(m['id']),
      name: asString(m['name']),
      premium: asBool(m['premium']),
      thumbnailUrl: asString(m['thumbnail_url']),
      lutUrl: asString(m['lut_url']),
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* backgrounds.json  (relative paths, no host in the data)             */
/* ------------------------------------------------------------------ */

class BackgroundItem {
  final String id, category, path;
  final double width, height;
  final bool requiredPro;
  final String? color;
  final String? name;
  final Map<String, dynamic> raw;
  const BackgroundItem({
    required this.id,
    required this.category,
    required this.path,
    required this.width,
    required this.height,
    required this.requiredPro,
    required this.color,
    required this.name,
    required this.raw,
  });
  factory BackgroundItem.from(dynamic v) {
    final m = asMap(v);
    return BackgroundItem(
      id: asString(m['id']),
      category: asString(m['category']),
      path: asString(m['path']),
      width: asDouble(m['width']),
      height: asDouble(m['height']),
      requiredPro: asBool(m['required_pro']),
      color: asStringOrNull(m['color']),
      name: asStringOrNull(m['name']),
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* backgrounds (1).json                                                */
/* ------------------------------------------------------------------ */

class SkyItem {
  final String name, category, thumbnailUrl, canvasUrl, url;
  final bool isPro;
  final Map<String, dynamic> raw;
  const SkyItem({
    required this.name,
    required this.category,
    required this.thumbnailUrl,
    required this.canvasUrl,
    required this.url,
    required this.isPro,
    required this.raw,
  });
  factory SkyItem.from(dynamic v) {
    final m = asMap(v);
    return SkyItem(
      name: asString(m['name']),
      category: asString(m['category']),
      thumbnailUrl: asString(m['thumbnail_url']),
      canvasUrl: asString(m['canvas_url']),
      url: asString(m['url']),
      isPro: asBool(m['is_pro']),
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* backdrops_v2.json / clothes.json                                    */
/* ------------------------------------------------------------------ */

class UrlPair {
  final String thumbnailUrl, path;
  final Map<String, dynamic> raw;
  const UrlPair({
    required this.thumbnailUrl,
    required this.path,
    required this.raw,
  });
  factory UrlPair.from(dynamic v) {
    final m = asMap(v);
    return UrlPair(
      thumbnailUrl: asString(m['thumbnail_url']),
      path: asString(m['path']),
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* stickers.json                                                       */
/* ------------------------------------------------------------------ */

class StickerGroup {
  final String id, iconUrl;
  final List<String> stickers;
  final Map<String, dynamic> raw;
  const StickerGroup({
    required this.id,
    required this.iconUrl,
    required this.stickers,
    required this.raw,
  });
  factory StickerGroup.from(dynamic v) {
    final m = asMap(v);
    return StickerGroup(
      id: asString(m['id']),
      iconUrl: asString(m['icon_url']),
      stickers: asList(m['stickers']).map((e) => asString(e)).toList(),
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* photo_collage_templates.json / categories*.json                     */
/* ------------------------------------------------------------------ */

class CollageTemplate {
  final String id, category, thumbnailPath;
  final bool requiredPro;
  final Layout layout;
  final List<Map<String, String>> layoutThumbs;
  final Map<String, dynamic> raw;
  const CollageTemplate({
    required this.id,
    required this.category,
    required this.thumbnailPath,
    required this.requiredPro,
    required this.layout,
    required this.layoutThumbs,
    required this.raw,
  });
  factory CollageTemplate.from(dynamic v) {
    final m = asMap(v);
    final thumbs = <Map<String, String>>[];
    for (final t in asList(m['layout_thumbnail'])) {
      final tm = asMap(t);
      thumbs.add(tm.map((k, val) => MapEntry(k, asString(val))));
    }
    return CollageTemplate(
      id: asString(m['id']),
      category: asString(m['category']),
      thumbnailPath: asString(m['thumbnail_path']),
      requiredPro: asBool(m['required_pro']),
      layout: Layout.from(m),
      layoutThumbs: thumbs,
      raw: m,
    );
  }
}

class CategoryItem {
  final String id, thumbnailPath, status;
  final bool requiredPro, isFeatured, isCompositional, hasGif;
  final Layout layout;
  final Map<String, dynamic> raw;
  const CategoryItem({
    required this.id,
    required this.thumbnailPath,
    required this.status,
    required this.requiredPro,
    required this.isFeatured,
    required this.isCompositional,
    required this.hasGif,
    required this.layout,
    required this.raw,
  });
  factory CategoryItem.from(dynamic v) {
    final m = asMap(v);
    return CategoryItem(
      id: asString(m['id']),
      thumbnailPath: asString(m['thumbnail_path']),
      status: asString(m['status']),
      requiredPro: asBool(m['required_pro']),
      isFeatured: asBool(m['is_featured']),
      isCompositional: asBool(m['is_compositional']),
      hasGif: asBool(m['has_gif']),
      layout: Layout.from(m),
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* passport.json                                                       */
/* ------------------------------------------------------------------ */

class PassportDoc {
  final int? id;
  final String country, documentType, dimension, unit, background, printFinish;
  final double width, height;
  final int? dpi;
  final double? headHeightPctMin, headHeightPctMax, eyePositionMin;
  final String? thumbnail;
  final List<String> links;
  final Map<String, dynamic> jsonData;
  final Map<String, dynamic> raw;
  const PassportDoc({
    required this.id,
    required this.country,
    required this.documentType,
    required this.dimension,
    required this.unit,
    required this.background,
    required this.printFinish,
    required this.width,
    required this.height,
    required this.dpi,
    required this.headHeightPctMin,
    required this.headHeightPctMax,
    required this.eyePositionMin,
    required this.thumbnail,
    required this.links,
    required this.jsonData,
    required this.raw,
  });
  factory PassportDoc.from(dynamic v) {
    final m = asMap(v);
    final jd = asMap(m['json_data']);
    return PassportDoc(
      id: asIntOrNull(m['id']),
      country: asString(m['country']),
      documentType: asString(m['document_type']),
      dimension: asString(m['dimension']),
      unit: asString(m['unit']),
      background: asString(m['background']),
      printFinish: asString(m['print_finish']).trim(),
      width: asDouble(m['width']),
      height: asDouble(m['height']),
      dpi: asIntOrNull(m['dpi']),
      headHeightPctMin: m['head_height_percentage_min'] == null
          ? null
          : asDouble(m['head_height_percentage_min']),
      headHeightPctMax: m['head_height_percentage_max'] == null
          ? null
          : asDouble(m['head_height_percentage_max']),
      eyePositionMin: m['eye_position_min'] == null
          ? null
          : asDouble(m['eye_position_min']),
      thumbnail: asStringOrNull(m['thumbnail']),
      links: asList(jd['links']).map((e) => asString(e)).toList(),
      jsonData: jd,
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* camera_devices_v4.json                                              */
/* ------------------------------------------------------------------ */

class CameraDevice {
  final String id, name, updatedAt;
  final int slotCount;
  final List<Map<String, dynamic>> slots;
  final Map<String, dynamic> raw;
  const CameraDevice({
    required this.id,
    required this.name,
    required this.updatedAt,
    required this.slotCount,
    required this.slots,
    required this.raw,
  });
  factory CameraDevice.from(dynamic v) {
    final m = asMap(v);
    final draft = asMap(m['draft']);
    return CameraDevice(
      id: asString(m['id']),
      name: asString(m['name']),
      updatedAt: asString(m['updatedAt']),
      slotCount: asIntOrNull(m['slotCount']) ?? 0,
      slots: asList(draft['slots']).map((e) => asMap(e)).toList(),
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* ai_effect_template_v13_1.json                                       */
/* ------------------------------------------------------------------ */

class AiEffect {
  final String id, name, category, thumbnailUrl, prompt, loraName;
  final bool isPremium, runFast;
  final double loraStrength, guidanceScale;
  final int? inferenceSteps;
  final Map<String, dynamic> raw;
  const AiEffect({
    required this.id,
    required this.name,
    required this.category,
    required this.thumbnailUrl,
    required this.prompt,
    required this.loraName,
    required this.isPremium,
    required this.runFast,
    required this.loraStrength,
    required this.guidanceScale,
    required this.inferenceSteps,
    required this.raw,
  });
  factory AiEffect.from(dynamic v) {
    final m = asMap(v);
    return AiEffect(
      id: asString(m['id']),
      name: asString(m['name']),
      category: asString(m['category']),
      thumbnailUrl: asString(m['thumbnail_url']),
      prompt: asString(m['prompt']),
      loraName: asString(m['lora_name']),
      isPremium: asBool(m['is_premium']),
      runFast: asBool(m['run_fast']),
      loraStrength: asDouble(m['lora_strength']),
      guidanceScale: asDouble(m['guidance_scale']),
      inferenceSteps: asIntOrNull(m['inference_steps']),
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* before/after previews (hair, anime)                                 */
/* ------------------------------------------------------------------ */

class PresetPreview {
  final String imageUrl, resultUrl;
  const PresetPreview(this.imageUrl, this.resultUrl);
  factory PresetPreview.from(dynamic v) {
    final m = asMap(v);
    return PresetPreview(asString(m['image_url']), asString(m['result_url']));
  }
}

/* ------------------------------------------------------------------ */
/* ai_expression_list.json                                             */
/* ------------------------------------------------------------------ */

class AiExpression {
  final String id, name, imageName, thumbnail;
  final bool isPremium;
  final List<PresetPreview> previews;
  final Map<String, dynamic> raw;
  const AiExpression({
    required this.id,
    required this.name,
    required this.imageName,
    required this.thumbnail,
    required this.isPremium,
    required this.previews,
    required this.raw,
  });
  factory AiExpression.from(dynamic v) {
    final m = asMap(v);
    return AiExpression(
      id: asString(m['id']),
      name: asString(m['name']),
      imageName: asString(m['image_name']),
      thumbnail: asString(m['thumbnail']),
      isPremium: asBool(m['is_premium']),
      previews:
          asList(m['pro_preset_previews']).map(PresetPreview.from).toList(),
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* ai_hair_styles_v1.json                                              */
/* ------------------------------------------------------------------ */

class AiHairStyle {
  final String name, styleId, thumbnailUrl;
  final bool premium;
  final List<PresetPreview> previews;
  final Map<String, dynamic> raw;
  const AiHairStyle({
    required this.name,
    required this.styleId,
    required this.thumbnailUrl,
    required this.premium,
    required this.previews,
    required this.raw,
  });
  factory AiHairStyle.from(dynamic v) {
    final m = asMap(v);
    return AiHairStyle(
      name: asString(m['name']),
      styleId: asString(m['style_id']),
      thumbnailUrl: asString(m['thumbnail_url']),
      premium: asBool(m['premium']),
      previews:
          asList(m['pro_preset_previews']).map(PresetPreview.from).toList(),
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* anime_styles_6mar25.json                                            */
/* ------------------------------------------------------------------ */

class AnimeStyle {
  final String id, name, category, thumbnailUrl;
  final bool premium, hasV2;
  final List<PresetPreview> previews;
  final Map<String, dynamic> raw;
  const AnimeStyle({
    required this.id,
    required this.name,
    required this.category,
    required this.thumbnailUrl,
    required this.premium,
    required this.hasV2,
    required this.previews,
    required this.raw,
  });
  factory AnimeStyle.from(dynamic v) {
    final m = asMap(v);
    return AnimeStyle(
      id: asString(m['id']),
      name: asString(m['name']),
      category: asString(m['category']),
      thumbnailUrl: asString(m['thumbnail_url']),
      premium: asBool(m['premium']),
      hasV2: asBool(m['has_v2']),
      previews:
          asList(m['pro_preset_previews']).map(PresetPreview.from).toList(),
      raw: m,
    );
  }
}

/* ------------------------------------------------------------------ */
/* lottie banners                                                      */
/* ------------------------------------------------------------------ */

class BannerInfo {
  final String name;
  final double width, height, frameRate;
  final int inPoint, outPoint, layerCount, assetCount;
  final Map<String, dynamic> raw;
  const BannerInfo({
    required this.name,
    required this.width,
    required this.height,
    required this.frameRate,
    required this.inPoint,
    required this.outPoint,
    required this.layerCount,
    required this.assetCount,
    required this.raw,
  });
  factory BannerInfo.from(dynamic v) {
    final m = asMap(v);
    return BannerInfo(
      name: asString(m['nm']),
      width: asDouble(m['w']),
      height: asDouble(m['h']),
      frameRate: asDouble(m['fr']),
      inPoint: asIntOrNull(m['ip']) ?? 0,
      outPoint: asIntOrNull(m['op']) ?? 0,
      layerCount: asList(m['layers']).length,
      assetCount: asList(m['assets']).length,
      raw: m,
    );
  }
}


/// Looks that came out too close to another look (mean difference under about
/// 10 of 255 on the same photo). They must not be listed at all: a tile that
/// only says the look is gone is a dead tap.
const Set<String> aiStyleDroppedNames = <String>{
  'LaMuse',
  'Feathers',
  'Hosoda',
  'Shinkai',
  "Rain's Rustle",
  'Paprika',
  'BW Manga 2',
};
