/// The tip-jar store boundary.
///
/// Store builds export the `in_app_purchase` plugin unchanged. The F-Droid
/// recipe replaces this file with `fdroid/lib/core/purchase_platform.dart`,
/// which exposes the same slice of the API without the plugin, so the tip jar
/// compiles but can never reach a store.
library;

export 'package:in_app_purchase/in_app_purchase.dart';
