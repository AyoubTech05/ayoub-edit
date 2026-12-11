import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';

import 'i18n.dart';

import 'datasets.dart';
import 'export.dart' show saveBytes, saveChecked, kSaveFailMessage;
import 'models.dart';
import 'variants.dart';
import 'tools.dart' show PhotoRef, defaultPhoto, pickPhoto, setDefaultPhoto, kPreviewHeightFraction;
import 'widgets.dart';

part 'parts/editor.dart';
part 'parts/filters.dart';

class CategoryTile {
  final String name;
  final String thumb;
  final int count;
  const CategoryTile(this.name, this.thumb, this.count);
}

Future<List<CategoryTile>> loadFilterCategories() async {
  final dynamic j = await loadJson('assets/data/filter_styles.json');
  final List<FilterItem> items = asList(j).map(FilterItem.from).toList();
  final List<CategoryTile> out = <CategoryTile>[];
  for (final FilterItem f in items) {
    final int i = out.indexWhere((CategoryTile c) => c.name == f.category);
    if (i < 0) {
      out.add(CategoryTile(f.category, f.thumbnailUrl, 1));
    } else {
      out[i] = CategoryTile(out[i].name, out[i].thumb, out[i].count + 1);
    }
  }
  return out;
}
