import 'package:flutter/widgets.dart';

/// The stress mark that [SyllabifiedWord.marked] puts before the tone syllable.
const String stressMark = 'ˈ';

/// Turns a marked transliteration such as `hā·ˈʾā·reṣ` into text spans in which
/// the stressed syllable is drawn bold instead of carrying the tick: at reading
/// sizes `ˈ` beside `ʾ` or `ʿ` reads as a doubled mark. Bold, not underline,
/// so the marks under ṯ, ḇ and ṣ stay readable.
TextSpan transliterationSpan(String marked, TextStyle style) {
  if (!marked.contains(stressMark)) return TextSpan(text: marked, style: style);

  final stressed = style.copyWith(fontWeight: FontWeight.w800);
  final children = <TextSpan>[];
  // Syllables are separated by '·' and words by spaces; keep both separators.
  final pieces = RegExp(r'[^·\s]+|[·\s]+').allMatches(marked).map((m) => m[0]!);
  for (final piece in pieces) {
    if (piece.startsWith(stressMark)) {
      children.add(
        TextSpan(text: piece.substring(stressMark.length), style: stressed),
      );
    } else {
      children.add(TextSpan(text: piece.replaceAll(stressMark, '')));
    }
  }
  return TextSpan(style: style, children: children);
}

/// A transliteration line that shows the tone by weight, not by a tick.
class TransliterationText extends StatelessWidget {
  final String marked;
  final TextStyle style;
  final TextAlign? textAlign;

  const TransliterationText(
    this.marked, {
    super.key,
    required this.style,
    this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      transliterationSpan(marked, style),
      textAlign: textAlign,
      // Latin letters, even inside a right-to-left Hebrew line.
      textDirection: TextDirection.ltr,
      semanticsLabel: marked.replaceAll(stressMark, ''),
    );
  }
}
