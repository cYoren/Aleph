import 'package:flutter/widgets.dart';

/// Lay out from the saved verse in both directions. No pixel estimates or
/// hidden rendering of the preceding verses, even with large text in Psalm 119.
class VerseList extends StatefulWidget {
  const VerseList({
    super.key,
    required this.start,
    required this.count,
    required this.itemBuilder,
    required this.padding,
  });

  final int start;
  final int count;
  final IndexedWidgetBuilder itemBuilder;
  final EdgeInsets padding;

  @override
  State<VerseList> createState() => _VerseListState();
}

class _VerseListState extends State<VerseList> {
  // Saving while scrolling must not move the origin under the reader.
  late final int origin = widget.start.clamp(0, widget.count - 1);
  final center = GlobalKey();
  final controller = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomScrollView(
    controller: controller,
    center: center,
    semanticChildCount: widget.count,
    slivers: [
      if (origin > 0)
        SliverPadding(
          padding: widget.padding.copyWith(bottom: 0),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, i) => widget.itemBuilder(context, origin - i - 1),
              semanticIndexCallback: (_, i) => origin - i - 1,
              childCount: origin,
            ),
          ),
        ),
      SliverPadding(
        key: center,
        padding: widget.padding.copyWith(
          top: origin == 0 ? widget.padding.top : 0,
        ),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, i) => widget.itemBuilder(context, origin + i),
            semanticIndexOffset: origin,
            childCount: widget.count - origin,
          ),
        ),
      ),
    ],
  );
}
