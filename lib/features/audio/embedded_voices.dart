/// Piper voice files are downloaded together from a fixed Aleph revision.
/// The paths identify the original sherpa conversion and generated IPA data.
library;

/// A VITS voice available for offline installation.
class EmbeddedVoice {
  const EmbeddedVoice({
    required this.id,
    required this.languageCode,
    required this.isHebrew,
    required this.sampleRate,
    required this.license,
    required this.attribution,
    required this.modelAsset,
    required this.tokensAsset,
    required this.lexiconAsset,
  });

  /// Stable identifier, also the directory name under `assets/voices/`.
  final String id;

  /// BCP-47 language tag this voice speaks.
  final String languageCode;

  final bool isHebrew;

  /// Sampling rate of the model's output, in Hz.
  final int sampleRate;

  /// Human-readable license summary, shown in attribution notes.
  final String license;
  final String attribution;

  /// Paths in the pinned source repository.
  final String modelAsset;
  final String tokensAsset;
  final String lexiconAsset;
}

const String _elId = 'el_GR-rapunzelina-low';
const String _elBase = 'assets/voices/$_elId';

/// The optional Greek voice: Piper `el_GR/rapunzelina` (Modern Greek).
///
/// Redistributable: the Piper voice weights come from the MIT-licensed
/// `rhasspy/piper-voices` repository, the training data is the CC0 Rapunzelina
/// corpus. sherpa-onnx 2 uses generated IPA pronunciations; no eSpeak
/// code or dictionary data is bundled.
const EmbeddedVoice kEmbeddedGreekVoice = EmbeddedVoice(
  id: _elId,
  languageCode: 'el-GR',
  isHebrew: false,
  sampleRate: 16000,
  license: 'MIT weights / CC0 training data / generated IPA lexicon',
  attribution:
      'Piper el_GR/rapunzelina (rhasspy/piper-voices, MIT; data CC0), '
      'converted by sherpa-onnx. Corpus pronunciations generated at build time.',
  modelAsset: '$_elBase/el_GR-rapunzelina-low.onnx',
  tokensAsset: '$_elBase/tokens.txt',
  lexiconAsset: '$_elBase/lexicon.txt',
);

/// Every downloadable voice, keyed by language tag.
const Map<String, EmbeddedVoice> kEmbeddedVoices = {
  'el-GR': kEmbeddedGreekVoice,
};

/// Why Hebrew has no bundled voice.
///
/// The only Piper Hebrew voice (`he_IL/saspeech/medium`) was trained on the
/// SASPEECH corpus (OpenSLR 134), whose licence is *"Custom non-commercial"*.
/// It cannot be redistributed in an app distributed through the App Store or
/// Play Store, and no permissively-licensed, mobile-sized Hebrew TTS model is
/// validated for this project. Hebrew therefore keeps the device voice as its path, and
/// this string is the honest reason, shown in Settings.
const String kHebrewEmbeddedVoiceUnavailableReason =
    'No bundled Hebrew voice has been validated for Aleph yet, '
    'so Hebrew uses your device voice.';

/// The optional voice for a testament, or null when there is none.
EmbeddedVoice? embeddedVoiceFor({required bool isHebrew}) =>
    isHebrew ? null : kEmbeddedVoices['el-GR'];
