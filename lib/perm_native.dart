import 'package:gal/gal.dart';

/// True when the app may read the user's photos. Used to tell a picker the user
/// closed apart from a picker the app was never allowed to open.
Future<bool> photosPermissionGranted() async {
  try {
    return await Gal.hasPermission();
  } catch (_) {
    return true;
  }
}
