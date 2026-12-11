import 'package:flutter/material.dart';
import 'i18n.dart';

/// What a feature can honestly do in this build.
enum FeatureStatus {
  works, // fully implemented, runs in the web build
  deviceOnly, // implemented but needs a device runtime (camera, TFLite)
  needsModel, // unused
  browse, // shows the real collection, no compositing yet
}

class FeatureSpec {
  /// The English name, never translated. Taps and switches branch on this, so a
  /// translated label can never fail to match. [label] is what the user reads.
  final String key;
  final IconData icon;
  final FeatureStatus status;
  const FeatureSpec(this.key, this.icon, this.status);
  String get label => tr(key);
}

/// The large tiles at the top of the home screen.
final List<FeatureSpec> kBigFeatures = <FeatureSpec>[
  FeatureSpec('Spot heal', Icons.auto_fix_high_outlined, FeatureStatus.works),
  FeatureSpec('Enhancer', Icons.hd_outlined, FeatureStatus.works),
];

/// The small grid under the big tiles.
final List<FeatureSpec> kSmallFeatures = <FeatureSpec>[
  FeatureSpec('Confetti', Icons.celebration_outlined, FeatureStatus.works),
  FeatureSpec('Polaroid', Icons.filter_frames_outlined, FeatureStatus.works),
  FeatureSpec('Split view', Icons.camera_outlined, FeatureStatus.works),
  FeatureSpec('Skin smooth', Icons.cleaning_services_outlined, FeatureStatus.works),
  FeatureSpec('Light Match', Icons.wb_sunny_outlined, FeatureStatus.works),
  FeatureSpec('Relight', Icons.flare_outlined, FeatureStatus.works),
  FeatureSpec('All tools', Icons.apps, FeatureStatus.works),
];
