/// Web and test builds have no photo permission to read: the picker is a file
/// input and always opens.
Future<bool> photosPermissionGranted() async => true;
