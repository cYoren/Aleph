import 'package:flutter/widgets.dart';

/// The rectangle iPadOS anchors the share popover to.
///
/// share_plus forwards [ShareParams.sharePositionOrigin] to the iOS share
/// sheet's popover and to the macOS popover. iPadOS shows the sheet as a
/// popover, and when the origin is missing share_plus 13.x falls back to a
/// 2x2 rect at the centre of the view instead of pointing at the control
/// that opened it (older share_plus builds, including the one in 1.0.8+31,
/// raised `PlatformException` instead). Pass the context of the control that
/// opened the sheet; when its box is not laid out a point in the middle of
/// the window keeps the popover inside the source view.
Rect sharePositionOriginOf(BuildContext? context) {
  if (context != null && context.mounted) {
    final renderObject = context.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      final rect = renderObject.localToGlobal(Offset.zero) & renderObject.size;
      if (rect.width > 0 && rect.height > 0) return rect;
    }
    final size = MediaQuery.maybeSizeOf(context);
    if (size != null && !size.isEmpty) {
      return Rect.fromCenter(
        center: size.center(Offset.zero),
        width: 1,
        height: 1,
      );
    }
  }
  return const Rect.fromLTWH(1, 1, 1, 1);
}
