// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get appTitle => 'Aleph';

  @override
  String get continueReading => 'Continuar leyendo';

  @override
  String get selectLanguage => 'Selecciona tu idioma';

  @override
  String get next => 'Siguiente';

  @override
  String get getStarted => 'Comenzar';

  @override
  String get skip => 'Omitir';

  @override
  String get onboardingWelcomeTitle => 'Bienvenido';

  @override
  String get onboardingWelcomeDesc =>
      'Experimenta la Biblia en sus idiomas originales con traducciones lado a lado.';

  @override
  String get onboardingHebrewTitle => 'Hebreo - Antiguo Testamento';

  @override
  String get onboardingHebrewDesc =>
      'El Antiguo Testamento fue escrito en hebreo, de derecha a izquierda. Estos textos fueron compuestos hace más de 2.500 años e incluyen la Torá, los Salmos y los Profetas.';

  @override
  String get onboardingGreekTitle => 'Griego - Nuevo Testamento';

  @override
  String get onboardingGreekDesc =>
      'El Nuevo Testamento fue escrito en griego, de izquierda a derecha. Los Evangelios y las Epístolas fueron compuestos entre los años 50 y 100 d.C.';

  @override
  String get onboardingTapTitle => 'Toca cualquier palabra';

  @override
  String get onboardingTapDesc =>
      'Toca cualquier palabra para ver su definición, pronunciación e información gramatical. Mantén pulsada una palabra para ver su significado rápido sin perder tu lugar.';

  @override
  String get settings => 'Ajustes';

  @override
  String get settingsSaveFailed =>
      'No se pudo guardar este ajuste. Inténtalo de nuevo.';

  @override
  String get readerDataSectionTitle => 'Tus datos';

  @override
  String get readerDataExportTitle => 'Exportar datos del lector';

  @override
  String get readerDataExportSubtitle =>
      'Guarda tu progreso, marcadores, historial de repasos y ajustes en un archivo.';

  @override
  String get readerDataExportFailed =>
      'No se pudieron exportar tus datos. Inténtalo de nuevo.';

  @override
  String get readerDataDeleteTitle => 'Borrar todos los datos del lector';

  @override
  String get readerDataDeleteSubtitle =>
      'Quitar el progreso, los marcadores y los ajustes de este dispositivo.';

  @override
  String get readerDataDeleteConfirmTitle =>
      '¿Borrar todos los datos del lector?';

  @override
  String get readerDataDeleteConfirmBody =>
      'Esto elimina tu progreso de repetición espaciada, historial de repasos, marcadores, memorización, racha, posición de lectura, ajustes, opciones de consentimiento, identidad de analítica y contadores de uso de IA. No se puede deshacer.';

  @override
  String get readerDataDeleteConfirmAction => 'Borrar todo';

  @override
  String get readerDataDeleteFailed =>
      'No se pudieron borrar todos los datos del lector. Inténtalo de nuevo.';

  @override
  String get databaseRecoveryTitle =>
      'No se pudo preparar el texto de la Biblia';

  @override
  String get databaseRecoveryNoSpace =>
      'No hay suficiente espacio libre para descomprimir la base de datos de la Biblia. Libera espacio e inténtalo de nuevo.';

  @override
  String get databaseRecoveryGeneric =>
      'No se pudo preparar la base de datos de la Biblia. Inténtalo de nuevo.';

  @override
  String get readerDataFailedPartDatabase => 'progreso y marcadores';

  @override
  String get readerDataFailedPartSettings => 'ajustes y consentimiento';

  @override
  String get readerDataFailedPartAnalytics => 'identidad de analítica';

  @override
  String get readerDataFailedPartReminder => 'recordatorio de repaso';

  @override
  String get readerDataFailedPartExports => 'archivos exportados';

  @override
  String readerDataFailedRemaining(String parts) {
    return 'Falta por eliminar: $parts';
  }

  @override
  String get translation => 'Traducción';

  @override
  String get pronunciation => 'Mostrar pronunciación';

  @override
  String get pronunciationDesc => 'Mostrar transliteración sobre las palabras';

  @override
  String get fontSize => 'Tamaño de fuente';

  @override
  String get theme => 'Tema';

  @override
  String get themeSystem => 'Sistema';

  @override
  String get themeLight => 'Claro';

  @override
  String get themeDark => 'Oscuro';

  @override
  String get search => 'Buscar';

  @override
  String get searchHint => 'Buscar en el texto bíblico...';

  @override
  String get noResults => 'No se encontraron resultados';

  @override
  String get verseOfDay => 'Versículo del día';

  @override
  String get quickAccess => 'Acceso rápido';

  @override
  String get home => 'Inicio';

  @override
  String get books => 'Libros';

  @override
  String get oldTestament => 'Antiguo Testamento';

  @override
  String get newTestament => 'Nuevo Testamento';

  @override
  String get selectChapter => 'Seleccionar capítulo';

  @override
  String chapters(int count) {
    return '$count capítulos';
  }

  @override
  String get translationNotAvailable => 'Traducción no disponible';

  @override
  String get noLexiconEntry => 'No hay entrada léxica disponible';

  @override
  String get copyVerse => 'Copiar versículo';

  @override
  String get shareVerse => 'Compartir versículo';

  @override
  String get verseCopied => 'Versículo copiado al portapapeles';

  @override
  String get addBookmark => 'Agregar marcador';

  @override
  String get removeBookmark => 'Eliminar marcador';

  @override
  String get bookmarks => 'Marcadores';

  @override
  String get noBookmarks => 'Aún no hay marcadores';

  @override
  String get noBookmarksDesc =>
      'Mantén presionado un versículo y toca el ícono de marcador para guardarlo aquí.';

  @override
  String get removeBookmarkConfirmation => '¿Eliminar este marcador?';

  @override
  String bookmarkTimeYearsAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'hace # años',
      one: 'hace # año',
    );
    return '$_temp0';
  }

  @override
  String bookmarkTimeMonthsAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'hace # meses',
      one: 'hace # mes',
    );
    return '$_temp0';
  }

  @override
  String bookmarkTimeDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'hace # días',
      one: 'hace # día',
    );
    return '$_temp0';
  }

  @override
  String bookmarkTimeHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'hace # horas',
      one: 'hace # hora',
    );
    return '$_temp0';
  }

  @override
  String bookmarkTimeMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'hace # minutos',
      one: 'hace # minuto',
    );
    return '$_temp0';
  }

  @override
  String get bookmarkTimeJustNow => 'Ahora mismo';

  @override
  String get quickMeaning => 'Significado rápido';

  @override
  String get fullDefinition => 'Definición completa';

  @override
  String get pronunciationLabel => 'Pronunciación';

  @override
  String get hebrewOT => 'Hebreo • Antiguo Testamento';

  @override
  String get greekNT => 'Griego • Nuevo Testamento';

  @override
  String get appResponsible => 'Responsable de la app';

  @override
  String get legalNameLabel => 'Razón social';

  @override
  String get tradeNameLabel => 'Nombre comercial';

  @override
  String get cnpjLabel => 'CNPJ';

  @override
  String get tryAgain => 'Intentar de nuevo';

  @override
  String get somethingWentWrong => 'Algo salió mal';

  @override
  String get error => 'Error';

  @override
  String get learningMode => 'Modo de aprendizaje';

  @override
  String get learningModeDesc =>
      'Aprende de forma pasiva los idiomas originales al verlos en el texto.';

  @override
  String get learningSectionTitle => 'Aprendizaje';

  @override
  String get loading => 'Cargando...';

  @override
  String onboardingBibleLabel(String translation) {
    return 'Biblia: $translation';
  }

  @override
  String get syntaxTreeTitle => 'Árbol sintáctico';

  @override
  String get viewSyntaxTree => 'Ver árbol sintáctico';

  @override
  String get hebrewLabel => 'Hebreo';

  @override
  String get greekLabel => 'Griego';

  @override
  String get syntaxTreeTapHint =>
      'Toca cualquier nodo para ver su definición completa';

  @override
  String get noMorphologicalData =>
      'No hay datos morfológicos disponibles para este versículo.';

  @override
  String get posVerb => 'Verbo';

  @override
  String get posNoun => 'Sust.';

  @override
  String get posAdjectiveShort => 'Adj.';

  @override
  String get posPronoun => 'Pronombre';

  @override
  String get posPrepositionShort => 'Prep.';

  @override
  String get posConjunctionShort => 'Conj.';

  @override
  String strongsHebrewLabel(String number) {
    return 'Hebreo $number';
  }

  @override
  String strongsGreekLabel(String number) {
    return 'Griego $number';
  }

  @override
  String get lemmaDictionaryForm => 'Lema (forma de diccionario)';

  @override
  String get grammar => 'Gramática';

  @override
  String get topUsageByBook => 'Uso principal por libro';

  @override
  String get failedToLoadFrequencyData =>
      'No se pudieron cargar los datos de frecuencia.';

  @override
  String get noUsageDataAvailable => 'No hay datos de uso disponibles.';

  @override
  String get previousChapter => 'Capítulo anterior';

  @override
  String get nextChapter => 'Capítulo siguiente';

  @override
  String get createCinematicImage => 'Crear imagen cinematográfica';

  @override
  String get srsQuestionPrompt =>
      '¿Qué significa esta palabra en este contexto?';

  @override
  String get revealAnswer => 'Mostrar respuesta';

  @override
  String get didntKnow => 'No lo sabía';

  @override
  String get knewIt => 'Lo sabía';

  @override
  String get srsPositiveFeedback =>
      '¡Excelente! La memoria de la palabra aumentó.';

  @override
  String get srsNegativeFeedback =>
      'Sigue practicando. Mostraremos esta palabra más seguido.';

  @override
  String get srsSaveFailed =>
      'No se pudo guardar esta revisión. Inténtalo de nuevo.';

  @override
  String get bookmarkSaveFailed =>
      'No se pudo actualizar este marcador. Inténtalo de nuevo.';

  @override
  String get bookmarkRemoveFailed =>
      'No se pudo eliminar este marcador. Inténtalo de nuevo.';

  @override
  String get exportVerseTitle => 'Exportar versículo';

  @override
  String get shareImage => 'Compartir imagen';

  @override
  String get backgroundTheme => 'Tema de fondo';

  @override
  String get aspectRatio => 'Relación de aspecto';

  @override
  String get failedToExportImage => 'No se pudo exportar la imagen.';

  @override
  String get exportUnavailableTitle => 'Exportación no disponible';

  @override
  String get missingExportRouteData =>
      'Faltan datos de ruta para la exportación.';

  @override
  String get invalidExportRouteData =>
      'Datos de ruta no válidos para la exportación.';

  @override
  String get syntaxTreeUnavailableTitle => 'Árbol sintáctico no disponible';

  @override
  String get missingSyntaxTreeRouteData =>
      'Faltan datos de ruta para el árbol sintáctico.';

  @override
  String get invalidSyntaxTreeRouteData =>
      'Datos de ruta no válidos para el árbol sintáctico.';

  @override
  String get noStrongsAvailable => 'Sin Strong\'s';

  @override
  String get wordStudyTitle => 'Estudio de la palabra';

  @override
  String get seeAllUses => 'Ver todas las apariciones';

  @override
  String occurrencesTotal(int count) {
    return '$count apariciones en la Biblia';
  }

  @override
  String showingFirstOccurrences(int shown) {
    return 'Mostrando las primeras $shown apariciones';
  }

  @override
  String get wordStudyUnavailableTitle => 'Estudio de palabra no disponible';

  @override
  String get missingWordStudyRouteData =>
      'No se proporcionaron datos de la palabra para esta pantalla.';

  @override
  String get syntaxTreeHeuristicNotice =>
      'Esbozo gramatical basado en heurísticas del orden de palabras — no son datos sintácticos verificados.';

  @override
  String get readerMode => 'Modo lector';

  @override
  String get readerModeDesc =>
      'Muestra una pequeña traducción bajo las palabras raras mientras lees. Las palabras dominadas aparecen sin ayuda.';

  @override
  String get vocabularyTitle => 'Vocabulario';

  @override
  String get dueForReviewSection => 'Para repasar';

  @override
  String get mostFrequentSection => 'Palabras más frecuentes';

  @override
  String vocabularyCoverage(String percent) {
    return 'Estas palabras cubren el $percent% del texto — apréndelas primero.';
  }

  @override
  String get hebrewTextTitle => 'Texto hebreo';

  @override
  String get hebrewTextDesc =>
      'Leer con menos signos es un hito de aprendizaje';

  @override
  String get hebrewTextFull => 'Completo (con cantilación)';

  @override
  String get hebrewTextNoCantillation => 'Solo vocales';

  @override
  String get hebrewTextConsonantal => 'Solo consonantes';

  @override
  String get hebrewTextQere => 'Qere / Ketiv (escrito junto a lo leído)';

  @override
  String get otherEditions => 'Otras ediciones';

  @override
  String get otherEditionsOmitted => 'no aparece';

  @override
  String get qereTitle => 'Qere / Ketiv';

  @override
  String get qereReadLabel => 'Leído';

  @override
  String get qereWrittenLabel => 'Escrito';

  @override
  String get qereLemmaLabel => 'Leído como';

  @override
  String get memorizationTitle => 'Memorización';

  @override
  String get memorizationEmpty =>
      'Nada por aquí todavía. Añade un salmo y empieza a ocultar palabras.';

  @override
  String get addPassageTitle => 'Añadir pasaje';

  @override
  String get addPassageButton => 'Añadir';

  @override
  String get selectBookLabel => 'Libro';

  @override
  String get selectChapterLabel => 'Capítulo';

  @override
  String masteryLabel(String percent) {
    return 'Dominio $percent%';
  }

  @override
  String get dueNowLabel => 'Para repasar';

  @override
  String get deletePassageTooltip => 'Eliminar pasaje';

  @override
  String get levelWarmUp => 'Calentamiento';

  @override
  String get levelChallenge => 'Desafío';

  @override
  String get levelFirstLetters => 'Primeras letras';

  @override
  String get tapHiddenWordHint => 'Toca una palabra oculta para revelarla';

  @override
  String get howDidItGo => '¿Cómo te fue?';

  @override
  String get struggledButton => 'Me costó';

  @override
  String get gotItButton => 'Lo logré';

  @override
  String nextReviewInDays(int count) {
    return '¡Guardado! Próximo repaso en $count días.';
  }

  @override
  String nextReviewInHours(int count) {
    return '¡Guardado! Próximo repaso en $count horas.';
  }

  @override
  String get missingMemorizationRouteData =>
      'No se proporcionaron datos del pasaje para esta pantalla.';

  @override
  String get wordResultsSection => 'Palabras';

  @override
  String get verseResultsSection => 'Versículos';

  @override
  String get crossReferencesTitle => 'Referencias cruzadas';

  @override
  String get noCrossReferences =>
      'No hay referencias cruzadas para este versículo.';

  @override
  String get parsingQuizTitle => 'Práctica de análisis';

  @override
  String get whatFormIsThis => '¿Qué forma es esta?';

  @override
  String get nextQuestion => 'Siguiente';

  @override
  String quizScore(int score, int total) {
    return 'Acertaste $score de $total';
  }

  @override
  String get undoKnown => 'Deshacer';

  @override
  String get practiceAgain => 'Volver a practicar';

  @override
  String get doneButton => 'Listo';

  @override
  String get syntaxSourceMacula =>
      'Árboles sintácticos: MACULA hebreo y griego (Clear Bible), CC BY 4.0';

  @override
  String get showMore => 'Mostrar más';

  @override
  String get showLess => 'Mostrar menos';

  @override
  String get readabilityTitle => '¿Qué puedo leer?';

  @override
  String get readabilityAllBooks =>
      'Todos los libros, del más legible al menos';

  @override
  String get readabilityNoText => 'Todavía no hay texto cargado.';

  @override
  String get readabilityCanReadNow => 'Ya puedes leer este';

  @override
  String get readabilityClosest => 'El más cercano a poder leerse';

  @override
  String get readabilityEmptyTitle =>
      'Empieza a aprender palabras para llenar este mapa';

  @override
  String get readabilityEmptyBody =>
      'A medida que domines el vocabulario, cada libro mostrará cuánto puedes leer ya. Las palabras más frecuentes cubren la mayor parte del texto, así que al principio se avanza rápido.';

  @override
  String get openVocabulary => 'Abrir vocabulario';

  @override
  String get reciteAloud => 'Leer en voz alta';

  @override
  String get stopReciting => 'Detener la lectura';

  @override
  String get recitationPreparing => 'Preparando…';

  @override
  String get recitationStop => 'Detener';

  @override
  String get hearItRead => 'Escuchar la lectura';

  @override
  String get phraseSpacingTitle => 'Espaciado por frases';

  @override
  String get phraseSpacingDesc =>
      'Espacia el texto hebreo en los acentos masoréticos, para leer el versículo en unidades de sentido y no palabra por palabra.';

  @override
  String get autoVoice => 'Automática';

  @override
  String get recitationVoiceTitle => 'Voz de lectura';

  @override
  String get recitationVoiceDesc =>
      'Tu dispositivo lee palabras y capítulos con pronunciación moderna.';

  @override
  String get voicePackHelp =>
      'Elige Automática para usar Piper en los capítulos en griego tras descargar la voz.';

  @override
  String voicePackTitle(String size) {
    return 'Voz griega sin conexión Piper ($size bytes)';
  }

  @override
  String get voicePackDownload => 'Descargar voz';

  @override
  String voicePackCancel(int percent) {
    return 'Cancelar ($percent%)';
  }

  @override
  String get voicePackVerifying => 'Verificando archivos. Cancelar';

  @override
  String get voicePackRetry => 'Reintentar descarga';

  @override
  String get voicePackDelete => 'Eliminar voz';

  @override
  String get voicePackNetwork =>
      'No se pudo descargar la voz. Comprueba tu conexión.';

  @override
  String get voicePackIntegrity =>
      'Los archivos de voz no pasaron la verificación. Vuelve a descargarlos.';

  @override
  String get voicePackStorage =>
      'No se pudo actualizar la voz. Comprueba el espacio libre.';

  @override
  String get voicePackReady => 'Voz griega lista. Pulsa reproducir de nuevo.';

  @override
  String get voiceMissing =>
      'Tu dispositivo necesita una voz en hebreo o griego para leer en voz alta. Instalar una lleva un momento y solo hay que hacerlo una vez.';

  @override
  String get voiceUnsupported =>
      'Este dispositivo no tiene ningún motor de voz disponible.';

  @override
  String get voiceInstall => 'Instalar voz';

  @override
  String get voiceInstallUnavailable =>
      'Este dispositivo no tiene un instalador de voces que abrir.';

  @override
  String get recitationFailed => 'No se pudo iniciar la lectura.';

  @override
  String readBook(String book) {
    return 'Leer $book';
  }

  @override
  String readabilityCoverage(int percent, int count) {
    return 'Conoces el $percent % de su vocabulario: unas $count palabras desconocidas por capítulo.';
  }

  @override
  String recitationVerse(int number) {
    return 'Versículo $number';
  }

  @override
  String voiceMissingFor(String tradition) {
    return 'No hay ninguna voz de $tradition instalada en este dispositivo.';
  }

  @override
  String crossReferencesCount(int count) {
    return '$count referencias cruzadas';
  }

  @override
  String get onboardingRecitationTitle => 'Escucha la recitación';

  @override
  String get onboardingRecitationDesc =>
      'Pulsa reproducir para escuchar un capítulo con la voz de tu dispositivo. Ajusta la velocidad mientras escuchas. Para oír el griego sin conexión, descarga Piper en Ajustes si está disponible.';

  @override
  String get readingHintTitle => 'Tres formas de empezar';

  @override
  String get readingHintBody =>
      'Toca una palabra para ver su significado completo. Mantén pulsado para una vista rápida sin perder tu lugar. Pulsa ▶ arriba para escuchar el capítulo recitado.';

  @override
  String get readingHintDismiss => 'Entendido';

  @override
  String get explainTitle => 'Explicar este pasaje';

  @override
  String get explainLoading => 'Leyendo el pasaje…';

  @override
  String get explainDisclaimer =>
      'Escrito por IA. Puede equivocarse: contrástalo con el texto.';

  @override
  String get explainSettingTitle => 'Explicación de pasajes con IA';

  @override
  String get explainSettingDesc =>
      'Desactivado por defecto. Al activarlo, el pasaje que estás leyendo se envía por internet para ser explicado. Los informes de fallos, los recuentos opcionales de uso, las propinas y las comprobaciones de actualización también usan internet.';

  @override
  String get explainErrorOffline =>
      'Sin conexión. El tutor de IA necesita internet.';

  @override
  String get explainErrorRateLimited =>
      'Demasiadas solicitudes ahora mismo. Inténtalo en un momento.';

  @override
  String get explainErrorGeneric => 'No se pudo generar la explicación.';

  @override
  String get explainErrorDisabled =>
      'Las explicaciones con IA están desactivadas en Ajustes.';

  @override
  String get explainErrorMisconfigured =>
      'El servicio de IA no está configurado ahora mismo. Inténtalo más tarde.';

  @override
  String get explainRetry => 'Reintentar';

  @override
  String get explainLowQuality =>
      'Esta respuesta parece defectuosa. Inténtalo de nuevo; si sigue pasando, quizá haya que cambiar el modelo.';

  @override
  String explainFreeRemaining(int count) {
    return 'Te quedan $count explicaciones gratuitas hoy';
  }

  @override
  String get explainLimitReached =>
      'Has usado tus explicaciones gratuitas de hoy.';

  @override
  String explainLimitReset(String time) {
    return 'Límite diario alcanzado. Las explicaciones gratuitas se restablecen a las $time.';
  }

  @override
  String get explainUpgradeTitle => 'Ilimitado y con un modelo mejor';

  @override
  String get explainDiagnosticsTitle => 'Diagnóstico de la IA';

  @override
  String get explainDiagnosticsDesc =>
      'Tasa de acierto y velocidad del modelo que responde a tus preguntas. Consúltalo si las respuestas parecen peores de lo normal.';

  @override
  String get explainNoData => 'Aún no se han pedido explicaciones.';

  @override
  String get explainClearDiagnostics => 'Borrar historial';

  @override
  String get onboardingAiTitle => 'Pregunta sobre cualquier pasaje';

  @override
  String get onboardingAiDesc =>
      'Un tutor para tu pregunta: qué dice realmente el hebreo, qué lleva el griego que una traducción no alcanza. Toca el ✨ en cualquier versículo.';

  @override
  String get onboardingAiToggle => 'Activar el tutor de IA';

  @override
  String get onboardingAiPrivacy =>
      'Al activarlo, el versículo sobre el que preguntas se envía por internet para ser explicado. Los informes de fallos, los recuentos opcionales de uso, las propinas y las comprobaciones de actualización también usan internet; los informes de fallos y los recuentos de uso tienen su propio interruptor en Ajustes. Todo lo demás funciona sin conexión.';

  @override
  String get onboardingPrivacyTitle => 'Informes de fallos y privacidad';

  @override
  String get onboardingPrivacyDesc =>
      'Aleph envía informes de fallos por defecto para poder corregirlos. Nunca texto de versículos, preguntas ni historial de lectura. Puedes cambiarlo cuando quieras en Ajustes; el cambio se aplica al volver a abrir la app.';

  @override
  String get reciteFromHere => 'Recitar desde aquí';

  @override
  String get searchEmptyTitle => 'Buscar en la Biblia';

  @override
  String get searchEmptyBody =>
      'Escribe cualquier palabra de un versículo para encontrarlo. Las entradas del diccionario hebreo y griego aparecen debajo de los versículos.';

  @override
  String get alphabetTitle => 'El alfabeto';

  @override
  String get alphabetHebrewIntro =>
      'El hebreo se lee de derecha a izquierda. Tiene veintidós letras, todas consonantes: los puntos y trazos escritos encima y debajo son las vocales. Ve una letra a la vez; no hay prisa.';

  @override
  String get alphabetGreekIntro =>
      'El griego se lee de izquierda a derecha y tiene mayúsculas y minúsculas. A diferencia del hebreo, sus vocales son letras propias. Ve una letra a la vez; no hay prisa.';

  @override
  String get alphabetLettersSection => 'Letras';

  @override
  String get alphabetVowelsSection => 'Vocales';

  @override
  String get alphabetVowelsIntro =>
      'Las vocales son signos escritos alrededor de una letra. Aquí se muestran sobre la bet (ב).';

  @override
  String get alphabetFinalForm => 'final';

  @override
  String get alphabetExampleLabel => 'En la Biblia';

  @override
  String get wordConnections => 'Conexiones entre palabras';

  @override
  String get wordConnectionsDesc =>
      'Dibuja líneas hacia las otras apariciones de la palabra que tocas. Desactivado por defecto, porque las líneas cruzan el texto que estás leyendo.';

  @override
  String get memorizationSubtitle =>
      'Oculta palabras en un pasaje que ya lees con soltura.';

  @override
  String get onboardingTraditionTitle => '¿Qué escrituras lees?';

  @override
  String get onboardingTraditionDesc =>
      'Esto define el orden de los libros y cómo se llaman. No se oculta nada en ningún caso, y puedes cambiarlo en Ajustes.';

  @override
  String get traditionChristian => 'Antiguo y Nuevo Testamento';

  @override
  String get traditionChristianDesc =>
      'El orden cristiano, de Génesis a Apocalipsis.';

  @override
  String get traditionJewish => 'Tanaj';

  @override
  String get traditionJewishDesc =>
      'Torá, Nevi\'im y Ketuvim, en el orden judío tradicional.';

  @override
  String get tanakhTorah => 'Torá';

  @override
  String get tanakhNeviim => 'Nevi\'im — Profetas';

  @override
  String get tanakhKetuvim => 'Ketuvim — Escritos';

  @override
  String get hebrewBibleLabel => 'Biblia hebrea';

  @override
  String get traditionSettingTitle => 'Escrituras';

  @override
  String get reviewReminderSetting => 'Recordatorio diario de repaso';

  @override
  String get reviewReminderSettingSubtitle =>
      'Un aviso por la tarde cuando haya palabras pendientes';

  @override
  String get reviewReminderPermissionDenied =>
      'Las notificaciones de Aleph están desactivadas. Permítelas en los ajustes del dispositivo para activar el recordatorio.';

  @override
  String get reviewReminderUnavailable =>
      'Los recordatorios no están disponibles en este dispositivo.';

  @override
  String get reviewReminderScheduleFailed =>
      'No se pudo programar el recordatorio. Inténtalo de nuevo.';

  @override
  String reminderDueTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count palabras listas para repasar',
      one: '1 palabra lista para repasar',
    );
    return '$_temp0';
  }

  @override
  String get reminderDueBody => 'Cinco minutos ahora y no se te olvidarán.';

  @override
  String get reminderReadTitle => 'Tu versículo de hoy te espera';

  @override
  String get reminderReadBody =>
      'Lee un versículo en hebreo o griego antes de que termine el día.';

  @override
  String get pathTitle => 'Rutas de libros';

  @override
  String get pathHomeStart =>
      'Elige un libro y aprende justo las palabras que necesita';

  @override
  String get pathChooseBook => 'Elige un libro para leer en el original';

  @override
  String pathWordsToGoal(int count) {
    return 'Palabras que faltan para alcanzar el 80% del vocabulario: $count';
  }

  @override
  String pathCoverage(int percent, String book) {
    return 'Conoces el $percent% del vocabulario de $book';
  }

  @override
  String pathLearning(int percent) {
    return '$percent% contando las palabras que estás aprendiendo';
  }

  @override
  String get readTab => 'Leer';

  @override
  String get learnTab => 'Aprender';

  @override
  String get guidedReading => 'Lectura guiada';

  @override
  String get guidedReadingHint =>
      'Intenta leer un versículo en el original y luego consulta la traducción.';

  @override
  String get revealTranslation => 'Ver traducción';

  @override
  String get pathGoalReached =>
      'Las palabras que conoces o estás aprendiendo cubren el 80% del vocabulario. Prueba a leer un pasaje.';

  @override
  String get pathLearnNext => 'Aprender las siguientes palabras';

  @override
  String get pathWordsInBook => 'Palabras de este libro, de las más comunes';

  @override
  String get pathChangeBook => 'Cambiar de libro';

  @override
  String get pathShare => 'Compartir progreso';

  @override
  String shareCardHebrew(int percent, String book) {
    return 'Ya aprendí el $percent% de las palabras de $book en hebreo';
  }

  @override
  String shareCardGreek(int percent, String book) {
    return 'Ya aprendí el $percent% de las palabras de $book en griego';
  }

  @override
  String get shareCardFooter => 'Aprendiendo con Aleph';

  @override
  String get pathAllLearned =>
      'Ya empezaste todas las palabras de este libro. ¡Sigue repasando!';

  @override
  String get noReviews =>
      'No hay palabras pendientes. Prueba a leer un pasaje.';

  @override
  String sessionSummary(int count) {
    return 'Palabras practicadas: $count';
  }

  @override
  String get dailySessionStart => 'Tus 5 minutos de hoy';

  @override
  String streakDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count días seguidos',
      one: '1 día seguido',
    );
    return '$_temp0';
  }

  @override
  String get nameTitle => '¿Qué significa tu nombre?';

  @override
  String get nameHint => 'Escribe tu nombre';

  @override
  String nameMeans(String name, String meaning) {
    return '$name significa «$meaning»';
  }

  @override
  String nameCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Aparece $count veces en la Biblia',
      one: 'Aparece una vez en la Biblia',
    );
    return '$_temp0';
  }

  @override
  String get nameNotFound =>
      'Aún no está en nuestra lista. Prueba otra forma de escribirlo.';

  @override
  String get nameShare => 'Compartir';

  @override
  String get usageSharingTitle => 'Compartir recuentos de uso anónimos';

  @override
  String get usageSharingSubtitle =>
      'Qué funciones se usan y qué libro de la Biblia se abre. Nunca el capítulo ni el versículo, y nada que te identifique. Al desactivarlo se envía un último recuento y se borra el identificador anónimo.';

  @override
  String get crashReportingTitle => 'Enviar informes de fallos';

  @override
  String get crashReportingSubtitle =>
      'Envía detalles de fallos para poder corregirlos. Nunca texto de versículos, preguntas ni historial de lectura. El cambio se aplica al volver a abrir la app.';

  @override
  String get supportTitle => 'Apoyar Aleph';

  @override
  String get supportBody =>
      'Aleph es el trabajo de una persona: sin anuncios, sin suscripción, sin rastreo. Una contribución única mantiene el texto, las voces y las actualizaciones.';

  @override
  String get supportNote =>
      'Las contribuciones no desbloquean nada. Cada palabra de Aleph ya es tuya.';

  @override
  String get supportTierSmall => 'Una contribución pequeña';

  @override
  String get supportTierMedium => 'Una contribución generosa';

  @override
  String get supportTierLarge => 'Una contribución grande';

  @override
  String get supportThanks => 'Gracias. Eso ayuda de verdad.';

  @override
  String get supportUnavailable =>
      'Las contribuciones no están disponibles ahora.';

  @override
  String get supportClose => 'Ahora no';

  @override
  String get supportTerms => 'Términos';

  @override
  String get supportPrivacy => 'Privacidad';

  @override
  String get morphHebrew => 'Hebreo';

  @override
  String get morphAramaic => 'Arameo';

  @override
  String get morphAdjective => 'Adjetivo';

  @override
  String get morphConjunction => 'Conjunción';

  @override
  String get morphAdverb => 'Adverbio';

  @override
  String get morphNoun => 'Sustantivo';

  @override
  String get morphPronoun => 'Pronombre';

  @override
  String get morphPreposition => 'Preposición';

  @override
  String get morphSuffix => 'Sufijo';

  @override
  String get morphParticle => 'Partícula';

  @override
  String get morphVerb => 'Verbo';

  @override
  String get morphArticle => 'Artículo';

  @override
  String get morphInterjection => 'Interjección';

  @override
  String get morphCommon => 'común';

  @override
  String get morphProper => 'propio';

  @override
  String get morphGentilic => 'gentilicio';

  @override
  String get morphMasculine => 'masculino';

  @override
  String get morphFeminine => 'femenino';

  @override
  String get morphBothGenders => 'ambos géneros';

  @override
  String get morphNeuter => 'neutro';

  @override
  String get morphSingular => 'singular';

  @override
  String get morphPlural => 'plural';

  @override
  String get morphDual => 'dual';

  @override
  String get morphAbsolute => 'absoluto';

  @override
  String get morphConstruct => 'constructo';

  @override
  String get morphDetermined => 'determinado';

  @override
  String get morphFirstPerson => '1ª persona';

  @override
  String get morphSecondPerson => '2ª persona';

  @override
  String get morphThirdPerson => '3ª persona';

  @override
  String get morphPerfect => 'Perfecto';

  @override
  String get morphSequentialPerfect => 'Perfecto secuencial';

  @override
  String get morphImperfect => 'Imperfecto';

  @override
  String get morphSequentialImperfect => 'Imperfecto secuencial';

  @override
  String get morphCohortative => 'Cohortativo';

  @override
  String get morphJussive => 'Yusivo';

  @override
  String get morphImperative => 'Imperativo';

  @override
  String get morphParticipleActive => 'Participio activo';

  @override
  String get morphParticiplePassive => 'Participio pasivo';

  @override
  String get morphInfinitiveAbsolute => 'Infinitivo absoluto';

  @override
  String get morphInfinitiveConstruct => 'Infinitivo constructo';

  @override
  String get morphCardinalNumber => 'número cardinal';

  @override
  String get morphOrdinalNumber => 'número ordinal';

  @override
  String get morphDemonstrative => 'demostrativo';

  @override
  String get morphIndefinite => 'indefinido';

  @override
  String get morphInterrogative => 'interrogativo';

  @override
  String get morphPersonal => 'personal';

  @override
  String get morphRelative => 'relativo';

  @override
  String get morphReciprocal => 'recíproco';

  @override
  String get morphReflexive => 'reflexivo';

  @override
  String get morphPossessive => 'posesivo';

  @override
  String get morphCorrelative => 'correlativo';

  @override
  String get morphDirectional => 'direccional';

  @override
  String get morphParagogicHe => 'he paragógico';

  @override
  String get morphParagogicNun => 'nun paragógico';

  @override
  String get morphPronominal => 'pronominal';

  @override
  String get morphPresent => 'Presente';

  @override
  String get morphFuture => 'Futuro';

  @override
  String get morphAorist => 'Aoristo';

  @override
  String get morphPluperfect => 'Pluscuamperfecto';

  @override
  String get morphNoTense => 'Sin tiempo';

  @override
  String get morphActive => 'Activo';

  @override
  String get morphMiddle => 'Medio';

  @override
  String get morphPassive => 'Pasivo';

  @override
  String get morphMiddlePassive => 'Medio/Pasivo';

  @override
  String get morphMiddleDeponent => 'Deponente medio';

  @override
  String get morphPassiveDeponent => 'Deponente pasivo';

  @override
  String get morphMiddlePassiveDeponent => 'Deponente medio/pasivo';

  @override
  String get morphIndicative => 'Indicativo';

  @override
  String get morphSubjunctive => 'Subjuntivo';

  @override
  String get morphOptative => 'Optativo';

  @override
  String get morphInfinitive => 'Infinitivo';

  @override
  String get morphParticiple => 'Participio';

  @override
  String get morphNominative => 'Nominativo';

  @override
  String get morphGenitive => 'Genitivo';

  @override
  String get morphDative => 'Dativo';

  @override
  String get morphAccusative => 'Acusativo';

  @override
  String get morphVocative => 'Vocativo';

  @override
  String get contentSourceNote =>
      'Se muestra en inglés; aún no hay traducción disponible.';

  @override
  String get contentLoadError =>
      'No se pudo cargar este contenido. Inténtalo de nuevo.';

  @override
  String get diagnosticsSuccess => 'Éxito';

  @override
  String get diagnosticsMedian => 'Tiempo mediano';

  @override
  String get diagnosticsCalls => 'Solicitudes';

  @override
  String get diagnosticsPoorAnswers => 'Respuestas deficientes';

  @override
  String get diagnosticsErrors => 'Errores';

  @override
  String get diagnosticsLastProblem => 'Último problema';

  @override
  String get diagnosticsInUse => 'En uso';

  @override
  String get diagnosticsNotUsed => 'Aún no utilizado';

  @override
  String get diagnosticsTooEarly => 'Aún es pronto para evaluar';

  @override
  String get diagnosticsEarlyProblems =>
      'Aún es pronto para evaluar. Hubo problemas.';

  @override
  String get diagnosticsFailing => 'Está fallando. Cambia de modelo.';

  @override
  String get diagnosticsUnreliable => 'Poco fiable. Considera cambiarlo.';

  @override
  String get diagnosticsSlow => 'Muy lento. Considera cambiarlo.';

  @override
  String get diagnosticsMostlyGood =>
      'En general funciona. Algunas respuestas deficientes.';

  @override
  String get diagnosticsHealthy => 'Funciona bien';

  @override
  String get sensesLabel => 'Sentidos';

  @override
  String get sensesUnavailable =>
      'Esta entrada no tiene sentidos numerados en el diccionario.';

  @override
  String get rootLabel => 'Raíz';

  @override
  String get rootWordsTitle => 'Palabras de esta raíz';

  @override
  String rootWordCount(int count) {
    return '$count palabras';
  }

  @override
  String get formsInTextLabel => 'Formas en el texto';

  @override
  String get formsInTextNote =>
      'Solo las formas que aparecen realmente en el texto.';

  @override
  String showAllCount(int count) {
    return 'Ver las $count';
  }

  @override
  String get markAsKnown => 'Marcar como conocida';

  @override
  String get markedAsKnown => 'Conocida';

  @override
  String get markAsKnownDone =>
      'Marcada como conocida. Dejará de glosarse en modo lectura.';

  @override
  String get transliterationLabel => 'Transliteración';

  @override
  String get refersToLabel => 'Se refiere a';

  @override
  String get subjectLabel => 'Sujeto';

  @override
  String get firstStepsHomeTitle => 'Empieza aquí';

  @override
  String get firstStepsHomeDesc => 'Tres letras, un versículo, cinco palabras.';

  @override
  String get firstStepsTitle => 'Tu primer versículo';

  @override
  String get firstStepsLettersTitle => 'Tres letras';

  @override
  String get firstStepsLettersDesc =>
      'Toca el altavoz para escuchar una palabra que empieza con cada letra.';

  @override
  String get firstStepsWordTitle => 'Una palabra';

  @override
  String get firstStepsWordDesc =>
      'Las letras que acabas de ver, dentro de una palabra de la Biblia.';

  @override
  String get firstStepsVerseTitle => 'Un versículo';

  @override
  String get firstStepsVerseDesc =>
      'Cada palabra lleva su sonido y su sentido. Aquí nada es un examen.';

  @override
  String get firstStepsVerseHint =>
      'Toca cualquier palabra para ver su entrada completa.';

  @override
  String get firstStepsReviewTitle => 'Cinco palabras';

  @override
  String get firstStepsReviewDesc =>
      'Las cinco palabras que vale la pena guardar de este versículo. Una pasada y listo.';

  @override
  String get firstStepsReviewButton => 'Repasar estas cinco';

  @override
  String get firstStepsStart => 'Empezar';

  @override
  String get firstStepsContinue => 'Continuar';

  @override
  String get firstStepsRestart => 'Empezar de nuevo';

  @override
  String firstVerseInMinutes(int minutes) {
    return 'Tu primer versículo en $minutes minutos.';
  }

  @override
  String get firstVerseUnderMinute =>
      'Tu primer versículo en menos de un minuto.';

  @override
  String get firstStepsDoneTitle => 'Esa es la entrada';

  @override
  String get firstStepsDoneDesc =>
      'Letras, una palabra, un versículo, cinco palabras que volverás a encontrar. El lector está abierto para ti.';

  @override
  String get firstStepsDoneReader => 'Abrir el lector';

  @override
  String get verseLabel => 'Versículo';
}
