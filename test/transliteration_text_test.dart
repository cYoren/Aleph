import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/shared/widgets/transliteration_text.dart';

void main() {
  const base = TextStyle(fontSize: 12);

  String plain(TextSpan span) => span.toPlainText();

  test('drops the tick and draws the tone syllable bold', () {
    final span = transliterationSpan('hā·ˈʾā·reṣ', base);
    expect(plain(span), 'hā·ʾā·reṣ');
    final stressed = span.children!
        .whereType<TextSpan>()
        .where((s) => s.style?.fontWeight == FontWeight.w800)
        .map((s) => s.text)
        .toList();
    expect(stressed, ['ʾā']);
  });

  test('a line without a stress mark is passed through as is', () {
    final span = transliterationSpan('bə·rēʾ·šîṯ', base);
    expect(plain(span), 'bə·rēʾ·šîṯ');
    expect(span.children, isNull);
  });

  test('in a line of several words only the tone syllables are marked', () {
    final span = transliterationSpan('bə·rēʾ·ˈšîṯ bā·ˈrāʾ', base);
    expect(plain(span), 'bə·rēʾ·šîṯ bā·rāʾ');
    final stressed = span.children!
        .whereType<TextSpan>()
        .where((s) => s.style?.fontWeight == FontWeight.w800)
        .map((s) => s.text)
        .toList();
    expect(stressed, ['šîṯ', 'rāʾ']);
  });

  test('never leaves a tick in the text', () {
    for (final marked in ['ˈʾēṯ', 'bə·rēʾ·ˈšîṯ', 'û·maḇ·ˈdîl']) {
      expect(
        plain(transliterationSpan(marked, base)).contains(stressMark),
        isFalse,
      );
    }
  });
}
