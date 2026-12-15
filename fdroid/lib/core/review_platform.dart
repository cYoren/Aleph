/// F-Droid build stand-in for `package:in_app_review`.
///
/// The F-Droid recipe copies this file over `lib/core/review_platform.dart`
/// and removes the plugin from `pubspec.yaml`. A store review has nowhere to
/// go, so it is never available and never requested.
library;

class InAppReview {
  InAppReview._();

  static final InAppReview instance = InAppReview._();

  Future<bool> isAvailable() async => false;

  Future<void> requestReview() async {}
}
