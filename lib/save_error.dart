/// A save that did not happen, with the English sentence the screen should show.
/// The message is translated where it is displayed, so a failure is never silent.
class SaveFailed implements Exception {
  final String message;
  const SaveFailed(this.message);
  @override
  String toString() => 'SaveFailed: $message';
}
