/// The store-review boundary.
///
/// Store builds export the `in_app_review` plugin unchanged. The F-Droid
/// recipe replaces this file with `fdroid/lib/core/review_platform.dart`,
/// which exposes the same API without the plugin, so review prompts become a
/// silent no-op.
library;

export 'package:in_app_review/in_app_review.dart';
