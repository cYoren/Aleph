import 'dart:math' as math;

import '../../../shared/utils/vocabulary_filter.dart';

/// Chooses which lexicon row stands for a Strong's number when it has several.
///
/// One Strong's number can own a row per lemma the source text uses: the
/// dictionary word (בֵּן "son"), rare inflected forms (בְּנוֹ "beno"), compound
/// name markers ("7262+") and proclitic forms (מִ beside מִן). The headword
/// is, in order:
/// 1. a real word: a lemma with letters, not a numeric marker;
/// 2. for Hebrew, not a one-consonant proclitic form;
/// 3. the lemma most words of the text carry;
/// 4. for Greek, the lemma closest to the number's own transliteration (all
///    Greek rows share Strong's transliteration, so it names the headword);
/// 5. the shorter lemma, then the alphabetically first, so the result never
///    depends on the order SQLite returns rows in.
class HeadwordCandidate {
  const HeadwordCandidate({
    required this.strongsId,
    required this.lemma,
    required this.count,
    this.transliteration,
  });

  final String strongsId;
  final String lemma;
  final int count;
  final String? transliteration;
}

/// Whether [a] should be the headword rather than [b] (same Strong's number).
bool prefersHeadword(HeadwordCandidate a, HeadwordCandidate b) {
  final aWord = _hasLetter(a.lemma), bWord = _hasLetter(b.lemma);
  if (aWord != bWord) return aWord;

  final hebrew = a.strongsId.startsWith('H');
  final aPrefix = isProcliticPrefix(a.lemma, isHebrew: hebrew);
  final bPrefix = isProcliticPrefix(b.lemma, isHebrew: hebrew);
  if (aPrefix != bPrefix) return bPrefix;

  if (a.count != b.count) return a.count > b.count;

  if (a.strongsId.startsWith('G')) {
    final aSim = _closeness(a), bSim = _closeness(b);
    if (aSim != bSim) return aSim > bSim;
  }

  if (a.lemma.length != b.lemma.length) return a.lemma.length < b.lemma.length;
  return a.lemma.compareTo(b.lemma) < 0;
}

final RegExp _letter = RegExp(r'\p{L}', unicode: true);

bool _hasLetter(String s) => _letter.hasMatch(s);

/// 0 to 1: how close the romanized Greek lemma is to its transliteration.
double _closeness(HeadwordCandidate c) {
  final t = c.transliteration;
  if (t == null || t.isEmpty) return 0;
  final a = romanizeGreek(c.lemma);
  final b = foldDiacritics(t).replaceAll('y', 'u');
  final longest = math.max(a.length, b.length);
  if (longest == 0) return 0;
  return 1 - _levenshtein(a, b) / longest;
}

const Map<String, String> _greek = {
  'α': 'a',
  'β': 'b',
  'γ': 'g',
  'δ': 'd',
  'ε': 'e',
  'ζ': 'z',
  'η': 'e',
  'θ': 'th',
  'ι': 'i',
  'κ': 'k',
  'λ': 'l',
  'μ': 'm',
  'ν': 'n',
  'ξ': 'x',
  'ο': 'o',
  'π': 'p',
  'ρ': 'r',
  'σ': 's',
  'ς': 's',
  'τ': 't',
  'υ': 'u',
  'φ': 'ph',
  'χ': 'ch',
  'ψ': 'ps',
  'ω': 'o',
};

/// Greek in plain Latin letters, accents and breathings dropped (λόγος →
/// logos). Only good for comparing, not for showing.
String romanizeGreek(String s) =>
    foldDiacritics(s).split('').map((c) => _greek[c] ?? c).join();

/// Lower case with accents removed from Latin and Greek letters.
String foldDiacritics(String s) {
  final out = StringBuffer();
  for (final rune in s.toLowerCase().runes) {
    final ch = String.fromCharCode(rune);
    if (rune >= 0x0300 && rune <= 0x036F) continue; // combining marks
    out.write(_fold[ch] ?? ch);
  }
  return out.toString();
}

final Map<String, String> _fold = () {
  final from = _accented.runes.toList();
  final to = _bare.runes.toList();
  return {
    for (var i = 0; i < from.length; i++)
      String.fromCharCode(from[i]): String.fromCharCode(to[i]),
  };
}();

int _levenshtein(String a, String b) {
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      current[j] = math.min(
        math.min(previous[j] + 1, current[j - 1] + 1),
        previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
      );
    }
    previous = current;
  }
  return previous[b.length];
}

// Generated from Unicode NFD: each precomposed Latin or Greek letter in
// [_accented] maps to the lower-case base letter at the same index in [_bare].
const String _accented =
    'ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÐÑÒÓÔÕÖØÙÚÛÜÝÞàáâãäåçèéêëìíîïñòóôõöùúûüýÿĀāĂăĄąĆćĈĉĊċČčĎďĐĒēĔĕĖėĘęĚěĜĝĞğĠġĢģĤĥĦĨĩĪīĬĭĮįİĲĴĵĶķĹĺĻļĽľĿŁŃńŅņŇňŊŌōŎŏŐőŒŔŕŖŗŘřŚśŜŝŞşŠšŢţŤťŦŨũŪūŬŭŮůŰűŲųŴŵŶŷŸŹźŻżŽžƁƂƄƆƇƉƊƋƎƏƐƑƓƔƖƗƘƜƝƟƠơƢƤƦƧƩƬƮƯưƱƲƳƵƷƸƼǄǅǇǈǊǋǍǎǏǐǑǒǓǔǕǖǗǘǙǚǛǜǞǟǠǡǢǣǤǦǧǨǩǪǫǬǭǮǯǰǱǲǴǵǶǷǸǹǺǻǼǽǾǿȀȁȂȃȄȅȆȇȈȉȊȋȌȍȎȏȐȑȒȓȔȕȖȗȘșȚțȜȞȟȠȢȤȦȧȨȩȪȫȬȭȮȯȰȱȲȳȺȻȽȾɁɃɄɅɆɈɊɌɎḀḁḂḃḄḅḆḇḈḉḊḋḌḍḎḏḐḑḒḓḔḕḖḗḘḙḚḛḜḝḞḟḠḡḢḣḤḥḦḧḨḩḪḫḬḭḮḯḰḱḲḳḴḵḶḷḸḹḺḻḼḽḾḿṀṁṂṃṄṅṆṇṈṉṊṋṌṍṎṏṐṑṒṓṔṕṖṗṘṙṚṛṜṝṞṟṠṡṢṣṤṥṦṧṨṩṪṫṬṭṮṯṰṱṲṳṴṵṶṷṸṹṺṻṼṽṾṿẀẁẂẃẄẅẆẇẈẉẊẋẌẍẎẏẐẑẒẓẔẕẖẗẘẙẛẞẠạẢảẤấẦầẨẩẪẫẬậẮắẰằẲẳẴẵẶặẸẹẺẻẼẽẾếỀềỂểỄễỆệỈỉỊịỌọỎỏỐốỒồỔổỖỗỘộỚớỜờỞởỠỡỢợỤụỦủỨứỪừỬửỮữỰựỲỳỴỵỶỷỸỹỺỼỾͰͲʹͶͿΆΈΉΊΌΎΏΐΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩΪΫάέήίΰϊϋόύώϏϓϔϘϚϜϞϠϢϤϦϨϪϬϮϴϷϹϺϽϾϿἀἁἂἃἄἅἆἇἈἉἊἋἌἍἎἏἐἑἒἓἔἕἘἙἚἛἜἝἠἡἢἣἤἥἦἧἨἩἪἫἬἭἮἯἰἱἲἳἴἵἶἷἸἹἺἻἼἽἾἿὀὁὂὃὄὅὈὉὊὋὌὍὐὑὒὓὔὕὖὗὙὛὝὟὠὡὢὣὤὥὦὧὨὩὪὫὬὭὮὯὰάὲέὴήὶίὸόὺύὼώᾀᾁᾂᾃᾄᾅᾆᾇᾈᾉᾊᾋᾌᾍᾎᾏᾐᾑᾒᾓᾔᾕᾖᾗᾘᾙᾚᾛᾜᾝᾞᾟᾠᾡᾢᾣᾤᾥᾦᾧᾨᾩᾪᾫᾬᾭᾮᾯᾰᾱᾲᾳᾴᾶᾷᾸᾹᾺΆᾼιῂῃῄῆῇῈΈῊΉῌῐῑῒΐῖῗῘῙῚΊῠῡῢΰῤῥῦῧῨῩῪΎῬῲῳῴῶῷῸΌῺΏῼ';
const String _bare =
    'aaaaaaæceeeeiiiiðnoooooøuuuuyþaaaaaaceeeeiiiinooooouuuuyyaaaaaaccccccccddđeeeeeeeeeegggggggghhħiiiiiiiiiĳjjkkllllllŀłnnnnnnŋooooooœrrrrrrssssssssttttŧuuuuuuuuuuuuwwyyyzzzzzzɓƃƅɔƈɖɗƌǝəɛƒɠɣɩɨƙɯɲɵooƣƥʀƨʃƭʈuuʊʋƴƶʒƹƽǆǆǉǉǌǌaaiioouuuuuuuuuuaaaaææǥggkkooooʒʒjǳǳggƕƿnnaaææøøaaaaeeeeiiiioooorrrruuuussttȝhhƞȣȥaaeeooooooooyyⱥȼƚⱦɂƀʉʌɇɉɋɍɏaabbbbbbccddddddddddeeeeeeeeeeffgghhhhhhhhhhiiiikkkkkkllllllllmmmmmmnnnnnnnnoooooooopppprrrrrrrrssssssssssttttttttuuuuuuuuuuvvvvwwwwwwwwwwxxxxyyzzzzzzhtwyſßaaaaaaaaaaaaaaaaaaaaaaaaeeeeeeeeeeeeeeeeiiiioooooooooooooooooooooooouuuuuuuuuuuuuuyyyyyyyyỻỽỿͱͳʹͷϳαεηιουωιαβγδεζηθικλμνξοπρστυφχψωιυαεηιυιυουωϗϒϒϙϛϝϟϡϣϥϧϩϫϭϯθϸϲϻͻͼͽααααααααααααααααεεεεεεεεεεεεηηηηηηηηηηηηηηηηιιιιιιιιιιιιιιιιοοοοοοοοοοοουυυυυυυυυυυυωωωωωωωωωωωωωωωωααεεηηιιοουυωωααααααααααααααααηηηηηηηηηηηηηηηηωωωωωωωωωωωωωωωωααααααααααααιηηηηηεεηηηιιιιιιιιιιυυυυρρυυυυυυρωωωωωοοωωω';
