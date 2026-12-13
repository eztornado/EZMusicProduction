// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get appTitle => 'Cadence';

  @override
  String get appNoClip => 'Sin clip';

  @override
  String get appEngineUnavailable => 'Engine no disponible';

  @override
  String appDylibError(String error) {
    return 'No se pudo cargar la librería del motor: $error\nCompila el engine: cmake --build build (o define CADENCE_ENGINE_DYLIB con la ruta completa)';
  }

  @override
  String get appDylibOk => 'engine ok';

  @override
  String appStatusLine(String tracks, String duration) {
    return '$tracks pistas · $duration s · engine ok';
  }

  @override
  String get appWindowMixer => 'Mixer — EZMusicProduction';

  @override
  String get appWindowPianoRoll => 'Piano roll';

  @override
  String get appWindowAutomation => 'Automatización';

  @override
  String get appMenuNew => 'Nuevo';

  @override
  String get appMenuOpen => 'Abrir…';

  @override
  String get appMenuSave => 'Guardar';

  @override
  String get appMenuExport => 'Exportar';

  @override
  String get appMenuSounds => 'Sonidos';

  @override
  String get appMenuGrid => 'Rejilla';

  @override
  String get appMenuMixer => 'Mixer';

  @override
  String get appMenuPianoRoll => 'Piano roll';

  @override
  String get appMenuAutomation => 'Auto';

  @override
  String get appMenuPreferences => 'Preferencias (audio, MIDI, remoto)';

  @override
  String get appMenuRemote => 'Control remoto';

  @override
  String get appMenuDebug => 'Debug';

  @override
  String get appMenuDebugTooltip => 'Abrir la consola de depuración en tiempo real';

  @override
  String get transportTempoTimeSig => 'Tempo y compás';

  @override
  String get transportTempoHint => 'Tempo (BPM, 20–300)';

  @override
  String get transportTimeSig => 'Compás';

  @override
  String get transportCancel => 'Cancelar';

  @override
  String get transportApply => 'Aplicar';

  @override
  String get transportRecord => 'Grabar';

  @override
  String get transportStopRecording => 'Detener grabación';

  @override
  String get transportMetronome => 'Metrónomo';

  @override
  String get transportFinishRecording => 'Finalizar grabación (equivale a R)';

  @override
  String get transportPlayPause => 'Play / Pausa';

  @override
  String get transportStop => 'Stop';

  @override
  String get transportIQ => 'IQ:';

  @override
  String get transportOff => 'Off';

  @override
  String get transportRestartAudio => 'Reiniciar audio (recupera el sonido si se corta)';

  @override
  String get transportUndo => 'Undo';

  @override
  String get transportRedo => 'Redo';

  @override
  String get mixerUndock => 'Desacoplar el mixer en su propia ventana';

  @override
  String mixerFxOf(String name) {
    return 'FX de $name';
  }

  @override
  String get mixerMaster => 'Master';

  @override
  String get mixerMasterFx => 'FX de master';

  @override
  String get mixerMinusInf => '-inf';

  @override
  String get timelineSplitAtPlayhead => 'Dividir en el playhead';

  @override
  String get timelineDeleteClip => 'Borrar clip';

  @override
  String get timelineTracks => 'Tracks';

  @override
  String get timelineAddTrack => 'Añadir pista';

  @override
  String get timelineImport => 'Importar';

  @override
  String get timelineImportPrompt => 'Importar audio';

  @override
  String get timelineRename => 'Rename…';

  @override
  String get timelineColor => 'Color…';

  @override
  String get timelineChannel => 'Canal…';

  @override
  String get timelineInputLeft => 'Input: Left';

  @override
  String get timelineInputRight => 'Input: Right';

  @override
  String get timelineCreateMidiClipHere => 'Crear clip MIDI aquí';

  @override
  String get timelineCreateMidiClipAtPlayhead => 'Crear clip MIDI en el playhead';

  @override
  String get timelineMute => 'Mute';

  @override
  String get timelineSolo => 'Solo';

  @override
  String get timelineDeleteTrack => 'Delete track';

  @override
  String get timelineRenameTrack => 'Rename track';

  @override
  String get timelineCancel => 'Cancel';

  @override
  String get timelineOk => 'OK';

  @override
  String get timelineTrackColor => 'Track color';

  @override
  String get timelineInternalSynth => 'Sinte';

  @override
  String get timelineTrackInstrument => 'Instrumento de pista';

  @override
  String get pianoRollClipUnavailable => 'Clip no disponible';

  @override
  String pianoRollTitle(String name) {
    return 'Piano roll — $name';
  }

  @override
  String get pianoRollHint => 'arrastrar en vacío: seleccionar · arrastrar: mover · borde: largo · Supr: borrar';

  @override
  String get pianoRollUndock => 'Desacoplar en su propia ventana';

  @override
  String get pianoRollToolMove => 'Mover/estirar notas';

  @override
  String get pianoRollToolDraw => 'Dibujar notas';

  @override
  String get pianoRollToolErase => 'Borrar notas';

  @override
  String get pianoRollQuantize => 'CUANTIZAR';

  @override
  String get pianoRollSwing => 'Swing';

  @override
  String get pianoRollCatch => 'Catch';

  @override
  String get pianoRollMax => 'Máx';

  @override
  String get pianoRollIQ => 'iQ';

  @override
  String get pianoRollReset => 'Reset';

  @override
  String get pianoRollFreeze => 'Freeze';

  @override
  String get automationAddPluginHint => 'Añade un plugin a este canal para automatizar sus parámetros';

  @override
  String get automationChoosePlugin => 'Elige plugin';

  @override
  String automationParams(String name) {
    return 'Parámetros — $name';
  }

  @override
  String get automationCancel => 'Cancelar';

  @override
  String get automationTitleNoTrack => 'Automatización — selecciona una pista';

  @override
  String automationTitle(String name) {
    return 'Automatización — $name';
  }

  @override
  String get automationVolume => 'Volumen';

  @override
  String get automationPan => 'Pan';

  @override
  String get automationSustain => 'Pedal (sustain CC64)';

  @override
  String get automationAddParamLane => 'Añadir lane de parámetro de plugin';

  @override
  String get automationHint => 'click: añadir punto · arrastrar: mover · click derecho: borrar';

  @override
  String get automationUndock => 'Desacoplar en su propia ventana';

  @override
  String get automationNoSelection => 'Selecciona una pista en el header para editar su automatización';

  @override
  String get automationEmpty => 'Sin automatización — click para añadir puntos';

  @override
  String get automationParamLaneDefault => 'Param';

  @override
  String get channelUnavailable => 'Canal no disponible';

  @override
  String channelTitle(String name) {
    return 'Canal — $name';
  }

  @override
  String get channelInstrumentSection => 'INSTRUMENTO';

  @override
  String get channelInternalSynth => 'Sinte interno';

  @override
  String get channelInsertsSection => 'INSERTS';

  @override
  String channelFxOf(String name) {
    return 'FX de $name';
  }

  @override
  String get channelAddFx => 'Añadir FX';

  @override
  String get channelBypass => 'Bypass';

  @override
  String get channelEditPlugin => 'Editar plugin';

  @override
  String get channelRemove => 'Quitar';

  @override
  String get exportTitle => 'Exportar';

  @override
  String get exportExported => 'Exportado';

  @override
  String get exportOpenFolder => 'Abrir carpeta';

  @override
  String get exportFileName => 'Nombre del fichero';

  @override
  String get exportWav16 => 'WAV 16-bit';

  @override
  String get exportWav24 => 'WAV 24-bit';

  @override
  String exportRateInfo(String rate) {
    return 'Frecuencia: la del proyecto ($rate Hz) · estéreo · render offline (más rápido que el tiempo real)';
  }

  @override
  String get exportMp3Soon => 'MP3: próximamente (requiere codificador externo)';

  @override
  String get exportClose => 'Cerrar';

  @override
  String get exportCancel => 'Cancelar';

  @override
  String get exportExporting => 'Exportando…';

  @override
  String get progressLoadingProject => 'Cargando proyecto';

  @override
  String get progressReadingProject => 'Leyendo el proyecto…';

  @override
  String progressLoadingInstruments(int done, int total) {
    return 'Cargando instrumentos… $done/$total';
  }

  @override
  String get progressRenderingProject => 'Renderizando proyecto';

  @override
  String get progressPreparingRender => 'Preparando el render…';

  @override
  String get progressMixingAudio => 'Mezclando audio…';

  @override
  String get progressImporting => 'Importando…';

  @override
  String get progressDontClose => 'No cierres esta ventana mientras termina.';

  @override
  String get addTrackTitle => 'Añadir pista';

  @override
  String get addTrackName => 'Nombre';

  @override
  String get addTrackColor => 'Color';

  @override
  String get addTrackType => 'Tipo';

  @override
  String get addTrackAudio => 'Audio';

  @override
  String get addTrackMidi => 'MIDI';

  @override
  String get addTrackCancel => 'Cancelar';

  @override
  String get addTrackTrack => 'Pista';

  @override
  String get addTrackCreate => 'Crear pista';

  @override
  String addTrackDefaultName(String n) {
    return 'Pista $n';
  }

  @override
  String get pluginAddTitle => 'Añadir plugin';

  @override
  String get pluginSearchHint => 'Buscar plugin…';

  @override
  String get pluginScanning => 'Escaneando…';

  @override
  String get pluginNoResults => 'Sin resultados';

  @override
  String get pluginKindInstrument => 'instrumento';

  @override
  String get pluginKindEffect => 'efecto';

  @override
  String get projectDefaultName => 'Mi proyecto';

  @override
  String get projectSaveAs => 'Guardar proyecto como…';

  @override
  String get projectNameLabel => 'Nombre del proyecto';

  @override
  String get projectCancel => 'Cancelar';

  @override
  String get projectSave => 'Guardar';

  @override
  String get projectAppName => 'EZMusicProduction';

  @override
  String projectVersion(String version) {
    return 'Versión $version';
  }

  @override
  String get projectAuthors => 'Creado por EzTornado — Iván Pastor Simarro';

  @override
  String get projectWeb => 'www.ezmusicproduction.com';

  @override
  String get projectClose => 'Cerrar';

  @override
  String get soundLibTitle => 'Biblioteca de sonidos';

  @override
  String get soundLibSearchHint => 'Buscar…';

  @override
  String get soundLibAllTypes => 'Todo';

  @override
  String get soundLibLoops => 'Bases / Loops';

  @override
  String get soundLibOneShots => 'One-shots';

  @override
  String get soundLibCategories => 'Categorías';

  @override
  String get soundLibCategoryAll => 'Todas';

  @override
  String get soundLibEmpty => 'Nada por aquí';

  @override
  String get soundLibFooter => 'Sonidos de Wikimedia Commons e Internet Archive bajo licencias libres (CC0 / dominio público / CC-BY / BY-SA). Cada descarga guarda su fichero de atribución .license.txt — respeta la licencia en tus obras.';

  @override
  String soundLibSourceTooltip(String url, String license) {
    return 'Fuente: $url\nLicencia: $license';
  }

  @override
  String soundLibAttributionAuthor(String name) {
    return 'Autor: $name';
  }

  @override
  String soundLibAttributionLicense(String license) {
    return 'Licencia: $license';
  }

  @override
  String soundLibAddedToTrack(String name) {
    return '$name añadido a la pista seleccionada';
  }

  @override
  String soundLibDownloadFailed(String name, String detail) {
    return 'No se pudo descargar $name: $detail';
  }

  @override
  String get soundLibLoop => 'Loop';

  @override
  String get soundLibOneShot => 'One-shot';

  @override
  String get soundLibInLibrary => 'En biblioteca';

  @override
  String get soundLibStop => 'Detener';

  @override
  String get soundLibListen => 'Escuchar';

  @override
  String get soundLibAdd => 'Añadir';

  @override
  String get soundLibDownload => 'Descargar';

  @override
  String soundLibLicenseFile(String url, String date) {
    return 'Fuente: $url\nDescargado por EZMusicProduction el $date.\nComprueba los términos en la fuente enlazada antes de un uso comercial.';
  }

  @override
  String get servicePluginsLoaded => 'Plugins cargados';

  @override
  String serviceAddFailed(String path, String detail) {
    return 'No se pudo añadir $path — genera los tonos con `cadence-cli tone` o revisa CADENCE_ASSETS_DIR. ($detail)';
  }

  @override
  String serviceAudioDeviceError(String detail) {
    return 'No se pudo abrir el dispositivo de audio: $detail';
  }

  @override
  String servicePluginsLoadedCount(String count) {
    return '$count plugins cargados';
  }

  @override
  String get serviceClipCopied => 'Clip copiado';

  @override
  String get serviceSelectTrackToPaste => 'selecciona la pista donde pegar';

  @override
  String get serviceClipPasted => 'Clip pegado';

  @override
  String get serviceFxAddFailed => 'No se pudo añadir el efecto';

  @override
  String get serviceSelectTrackFirst => 'Selecciona una pista primero';

  @override
  String get serviceRecordingInProgress => 'hay una grabación en curso';

  @override
  String serviceExportedTo(String path) {
    return 'Exportado: $path';
  }

  @override
  String serviceSavedIn(String path) {
    return 'Guardado en $path';
  }

  @override
  String get serviceNewProject => 'Proyecto nuevo';

  @override
  String serviceFileNotFound(String path) {
    return 'no existe el fichero: $path';
  }

  @override
  String serviceNotCubaseProject(String detail) {
    return 'no es un proyecto de Cubase válido: $detail';
  }

  @override
  String get serviceCprNoTracks => 'el .cpr no contiene pistas reconocibles';

  @override
  String serviceCubaseImported(String tracks, String notes) {
    return 'Cubase importado: $tracks pistas · $notes notas';
  }

  @override
  String serviceCubaseAudioClips(String placed) {
    return ' · $placed clips de audio';
  }

  @override
  String serviceCubaseMissingAudio(String missing) {
    return ' · $missing audio sin fichero';
  }

  @override
  String serviceCubasePluginsRestored(String restored) {
    return ' · $restored con su estado';
  }

  @override
  String serviceLoadingCubasePlugins(String index, String total) {
    return 'Cargando plugins de Cubase… $index/$total';
  }

  @override
  String serviceUnrecognizedFormat(String ext) {
    return 'Formato no reconocido: $ext';
  }

  @override
  String serviceProjectLoaded(String path) {
    return 'Proyecto cargado: $path';
  }

  @override
  String get serviceProjectNeedsName => 'pon un nombre al proyecto';

  @override
  String serviceSaved(String path) {
    return 'Guardado: $path';
  }

  @override
  String get alertTitleError => 'Error';

  @override
  String get alertTitleWarning => 'Aviso';

  @override
  String get alertTitleInfo => 'Información';

  @override
  String get alertClose => 'Cerrar';

  @override
  String get alertTechnicalDetail => 'Detalles técnicos';

  @override
  String get prefTitle => 'Preferencias';

  @override
  String get prefSectionTheme => 'Tema';

  @override
  String get prefThemeHelp => 'Color de fondo y color principal de botones, faders y controles.';

  @override
  String get prefThemeRed => 'Rojo';

  @override
  String get prefThemeBlue => 'Azul';

  @override
  String get prefThemeBlack => 'Negro';

  @override
  String get prefThemeWhite => 'Blanco';

  @override
  String get prefSectionLanguage => 'Idioma';

  @override
  String get prefLanguageSystem => 'Seguir al sistema';

  @override
  String get prefOutputDevice => 'Dispositivo de salida';

  @override
  String get prefInputDevice => 'Dispositivo de entrada';

  @override
  String get prefSampleRate => 'Sample rate';

  @override
  String get prefBuffer => 'Buffer';

  @override
  String prefRoundTrip(String ms) {
    return '~$ms ms ida y vuelta';
  }

  @override
  String get prefMidiLatency => 'Latencia MIDI entrada';

  @override
  String get prefMidiLatencyHelp => 'ms — desplaza las grabaciones MIDI antes; súbela si tus notas suenan tarde';

  @override
  String prefActiveInputs(String count) {
    return 'Entradas activas del dispositivo: $count';
  }

  @override
  String get prefNoInputs => '⚠ El dispositivo activo no tiene entradas — para grabar, elige en \"Dispositivo de entrada\" uno con micrófono';

  @override
  String get prefRescan => 'Re-escanear dispositivos';

  @override
  String get prefMidiInputTitle => 'Entrada MIDI (elige un dispositivo)';

  @override
  String get prefNoMidi => 'No hay dispositivos MIDI conectados';

  @override
  String get aiTitle => 'Generar con IA';

  @override
  String aiTrackLabel(String name) {
    return 'Pista: $name';
  }

  @override
  String get aiModeMelody => 'Melodía';

  @override
  String get aiModeHarmony => 'Armonía';

  @override
  String get aiModeBass => 'Bajo';

  @override
  String get aiModeDrums => 'Batería';

  @override
  String get aiBars => 'Compases';

  @override
  String get aiLength => 'Duración';

  @override
  String aiHeardLabel(Object text) {
    return 'Escuchado: $text';
  }

  @override
  String get aiLongHint => 'Los clips largos usan un candidato para que la generación sea rápida.';

  @override
  String get aiVariations => 'Variaciones';

  @override
  String get aiTemperature => 'Creatividad';

  @override
  String get aiPrompt => 'Indicación (opcional)';

  @override
  String get aiPromptHint => 'p. ej. más oscuro, con arpegios, en Do menor';

  @override
  String get aiHarmonize => 'Añadir armonía';

  @override
  String get aiReplaceClip => 'Reemplazar el clip';

  @override
  String get aiGenerate => 'Generar';

  @override
  String get aiRegenerate => 'Regenerar';

  @override
  String get aiApply => 'Aplicar al proyecto';

  @override
  String get aiClose => 'Cerrar';

  @override
  String get aiGenerating => 'Generando…';

  @override
  String get aiIdleHint => 'Elige el tipo y pulsa Generar.';

  @override
  String get aiNoModel => 'Los modelos Magenta no están instalados: se usará el generador interno.';

  @override
  String get aiProviderLabel => 'Motor';

  @override
  String get aiKeyLabel => 'Tonalidad';

  @override
  String get aiChordsLabel => 'Acordes';

  @override
  String get aiNotesLabel => 'Notas';

  @override
  String aiPromptUnderstood(String text) {
    return 'Interpretación: $text';
  }

  @override
  String aiFailed(String error) {
    return 'No se pudo generar: $error';
  }

  @override
  String get aiBusy => 'Ya hay una generación en curso';

  @override
  String get aiApplied => 'Clip generado aplicado';

  @override
  String get arrangerToolbarButton => 'Arreglo';

  @override
  String get arrangerToolbarTooltip => 'Crear un arreglo de varias pistas con IA';

  @override
  String get arrangerTitle => 'Arreglista IA';

  @override
  String get arrangerSubtitle => 'Compón varias pistas a la vez con un modelo externo';

  @override
  String get arrangerBrief => '¿Qué quieres crear?';

  @override
  String get arrangerBriefHint => 'p. ej. house orgánico de 16 compases: batería con groove, bajo con movimiento, pads cálidos y un lead sencillo';

  @override
  String get arrangerPrivacyHint => 'Solo se envía el contexto resumido (pistas, acordes y fragmentos MIDI) al servidor que configures; el audio no sale del equipo.';

  @override
  String get arrangerBars => 'Compases';

  @override
  String get arrangerBarsCustom => 'Otro';

  @override
  String get arrangerBarsRange => '1–64';

  @override
  String get arrangerBarsInvalid => 'Introduce un número entre 1 y 64.';

  @override
  String get arrangerStartBeginning => 'Desde el inicio del proyecto';

  @override
  String arrangerStartAtBar(int bar) {
    return 'Desde el compás $bar';
  }

  @override
  String get arrangerNoKey => 'Configura una clave de API en Ajustes de IA, o usa un servidor local.';

  @override
  String get arrangerSettings => 'Ajustes de IA';

  @override
  String get arrangerThinking => 'El modelo está componiendo…';

  @override
  String get arrangerAnalyzing => 'Analizando el brief e investigando el estilo…';

  @override
  String get arrangerThinkingHint => 'El análisis del brief y el arreglo pueden tardar varios minutos. El proyecto no cambia hasta que apliques.';

  @override
  String get arrangerRefining => 'Refinando la propuesta…';

  @override
  String get arrangerCancelRequest => 'Cancelar petición';

  @override
  String get arrangerCancelling => 'Cancelando…';

  @override
  String get arrangerClose => 'Cerrar';

  @override
  String get arrangerGenerate => 'Crear arreglo';

  @override
  String get arrangerCancel => 'Cancelar';

  @override
  String get arrangerDiscard => 'Descartar';

  @override
  String get arrangerApply => 'Aplicar arreglo';

  @override
  String arrangerApplyFailed(String error) {
    return 'No se pudo aplicar: $error';
  }

  @override
  String arrangerGenerationFailed(String error) {
    return 'No se pudo generar: $error';
  }

  @override
  String get arrangerProposal => 'Propuesta';

  @override
  String arrangerSummary(int newTracks, int reusedTracks, int clips, int notes) {
    return '$newTracks nuevas · $reusedTracks reutilizadas · $clips clips · $notes notas';
  }

  @override
  String get arrangerPreviewHint => 'Al aplicarla se crea una sola entrada de deshacer.';

  @override
  String get arrangerRefineHint => 'Qué mejorar (opcional)';

  @override
  String get arrangerRefineDefault => 'Mejora el groove, la conducción de voces y el contraste entre secciones.';

  @override
  String get arrangerRefine => 'Refinar';

  @override
  String get arrangerRoleTrack => 'pista';

  @override
  String get arrangerInstrumentDefault => 'instrumento del proyecto';

  @override
  String get arrangerExistingTrack => 'Existente';

  @override
  String get arrangerNewTrack => 'Nueva';

  @override
  String arrangerTrackStats(int clips, int notes) {
    return '$clips clips · $notes notas';
  }

  @override
  String get arrangerSettingsTitle => 'Ajustes de IA';

  @override
  String get arrangerSettingsHint => 'Compatible con OpenAI, OpenRouter, LM Studio, Ollama y servidores locales similares.';

  @override
  String get arrangerBaseUrl => 'URL del servidor';

  @override
  String get arrangerModel => 'Modelo';

  @override
  String get arrangerApiKey => 'Clave de API';

  @override
  String get arrangerApiKeyHint => 'Se guarda solo en este equipo';

  @override
  String get arrangerApiKeyKept => 'Déjala vacía para conservar la clave actual';

  @override
  String get arrangerApiKeyPresent => 'Clave configurada';

  @override
  String get arrangerApiKeyMissing => 'Sin clave';

  @override
  String get arrangerLocalNoKey => 'Si usas un servidor local, la clave puede estar vacía.';

  @override
  String get arrangerForgetKey => 'Olvidar clave guardada';

  @override
  String get arrangerTemperature => 'Creatividad';

  @override
  String get arrangerMaxTokens => 'Máximo de tokens';

  @override
  String get arrangerTimeout => 'Tiempo de espera';

  @override
  String get arrangerTimeoutHint => 'Segundos máximos que se esperará al modelo al generar un arreglo. Súbelo para modelos lentos o servidores locales.';

  @override
  String get arrangerAnalyzeBrief => 'Analizar el brief antes de arreglar';

  @override
  String get arrangerAnalyzeBriefHelp => 'Hace una primera llamada para investigar estilo, escalas, patrones e instrumentación. Desactívalo en modelos locales lentos para ahorrar una llamada.';

  @override
  String get arrangerAutoRepair => 'Reparar el plan automáticamente';

  @override
  String get arrangerAutoRepairHelp => 'Si el plan no cubre la ventana o tiene notas inválidas, hace una llamada extra para corregirlo. Desactívalo para decidir tú cuándo usar Refinar.';

  @override
  String get arrangerTestConnection => 'Probar conexión';

  @override
  String get arrangerTestingConnection => 'Probando…';

  @override
  String get arrangerTestOk => 'Conexión correcta. El modelo ha respondido.';

  @override
  String arrangerTestFailed(String error) {
    return 'Fallo de conexión: $error';
  }

  @override
  String get arrangerKeySecurity => 'La clave se guarda en un archivo aparte con permisos restringidos y nunca se escribe en el proyecto ni en los registros.';

  @override
  String get arrangerInvalidUrl => 'La URL debe empezar por http:// o https:// e incluir un servidor.';

  @override
  String get arrangerSave => 'Guardar';

  @override
  String get arrangerHideKey => 'Ocultar clave';

  @override
  String get arrangerShowKey => 'Mostrar clave';

  @override
  String get aiArrangementApplied => 'Arreglo aplicado';

  @override
  String get mixToolbarButton => 'Asistente de mezcla';

  @override
  String get mixToolbarTooltip => 'Analiza y corrige la mezcla';

  @override
  String get mixDialogTitle => 'Asistente de mezcla';

  @override
  String get mixPromptLabel => '¿Cómo debería sonar la mezcla?';

  @override
  String get mixPromptHint => 'p. ej. -14 LUFS, -1 dBTP, pop, suave, solo máster';

  @override
  String get mixMasterOnly => 'Solo bus máster';

  @override
  String get mixAnalyze => 'Analizar mezcla';

  @override
  String get mixAnalyzing => 'Analizando la mezcla…';

  @override
  String get mixApplyAll => 'Aplicar todas las correcciones';

  @override
  String get mixApplyIssue => 'Aplicar';

  @override
  String get mixNoIssues => 'No se han encontrado problemas';

  @override
  String get mixIssues => 'Problemas';

  @override
  String get mixPlan => 'Plan de correcciones';

  @override
  String get mixTargets => 'Objetivos';

  @override
  String get mixMaster => 'Máster';

  @override
  String get mixApplied => 'Correcciones aplicadas';

  @override
  String get mixBusy => 'Ya hay un análisis de mezcla en curso';

  @override
  String get mixFailed => 'Error al analizar la mezcla';

  @override
  String get mixClose => 'Cerrar';

  @override
  String get mixRetry => 'Analizar de nuevo';

  @override
  String get mixProjectEmpty => 'Añade pistas antes de analizar la mezcla';

  @override
  String get mixLoudness => 'Sonoridad';

  @override
  String get mixTruePeak => 'Pico real';

  @override
  String get mixProfile => 'Balance';

  @override
  String get mixSeverityHigh => 'Alta';

  @override
  String get mixSeverityMedium => 'Media';

  @override
  String get mixSeverityLow => 'Baja';

  @override
  String get mixNoMoves => 'Sin corrección automática';

  @override
  String get aiGenerateClip => 'Generar con IA…';

  @override
  String get aiRegenerateClip => 'Regenerar con IA…';

  @override
  String get aiGenerateAtPlayhead => 'Generar clip con IA…';

  @override
  String get aiToolbarButton => 'IA';

  @override
  String get aiToolbarTooltip => 'Generar un clip con IA en la pista de instrumento seleccionada';

  @override
  String get aiNoInstrumentTrack => 'Crea o selecciona una pista de instrumento para generar con IA.';

  @override
  String get prefSectionDebug => 'Depuración';

  @override
  String get prefDebugMode => 'Modo debug';

  @override
  String get prefDebugModeHelp => 'Muestra el botón Debug en la barra superior y registra la actividad de la app, incluidos los prompts de Arreglo IA.';

  @override
  String get debugConsoleTitle => 'Consola de depuración';

  @override
  String get debugConsoleLive => 'En vivo';

  @override
  String get debugConsolePaused => 'Pausada';

  @override
  String get debugConsolePause => 'Pausar';

  @override
  String get debugConsoleResume => 'Reanudar';

  @override
  String get debugConsoleClear => 'Limpiar';

  @override
  String get debugConsoleCopy => 'Copiar';

  @override
  String get debugConsoleEmpty => 'Sin actividad todavía. Ejecuta Arreglo IA para ver los prompts enviados y recibidos.';

  @override
  String get prefSectionRemote => 'Control remoto';

  @override
  String get prefRemoteEnable => 'Activar control remoto por LAN';

  @override
  String get prefRemotePort => 'Puerto';

  @override
  String get prefRemoteCode => 'Código de emparejamiento';

  @override
  String get prefRemoteCopy => 'Copiar';

  @override
  String get prefRemoteCopied => 'Código copiado';

  @override
  String get prefRemoteNewCode => 'Nuevo código';

  @override
  String get prefRemoteAddress => 'Dirección';

  @override
  String prefRemoteClients(int count) {
    return '$count cliente(s) conectado(s)';
  }

  @override
  String prefRemoteRunning(int port) {
    return 'Servidor activo en el puerto $port';
  }

  @override
  String get prefRemoteStopped => 'Servidor detenido';

  @override
  String get prefRemoteWarning => 'Cualquiera en tu red local que tenga el código puede controlar esta DAW.';

  @override
  String prefRemoteError(String error) {
    return 'No se pudo iniciar: $error';
  }

  @override
  String get prefRemoteHelp => 'Abre la app remota y escribe esta dirección y el código.';

  @override
  String get prefNavAudio => 'Audio';

  @override
  String get prefNavPlugins => 'Plugins';

  @override
  String get prefNavMidi => 'MIDI';

  @override
  String get prefNavRemote => 'Control remoto';

  @override
  String get prefNavInterface => 'Interfaz';

  @override
  String get prefNavShortcuts => 'Atajos';

  @override
  String get prefNavVersion => 'Versión';

  @override
  String get prefAudioIntro => 'Salida, entrada y rendimiento del motor de audio.';

  @override
  String get prefPluginsIntro => 'Biblioteca de plugins y carpetas que indexa el motor.';

  @override
  String get prefMidiIntro => 'Dispositivo de entrada y compensación de latencia.';

  @override
  String get prefRemoteIntro => 'Controla la DAW desde otro dispositivo de tu red local.';

  @override
  String get prefInterfaceIntro => 'Tema, idioma de la interfaz y opciones de desarrollo.';

  @override
  String get prefShortcutsIntro => 'Consulta y cambia las combinaciones de teclado de la app.';

  @override
  String get prefVersionIntro => 'Información de la versión instalada.';

  @override
  String get prefSectionAudio => 'Dispositivo de audio';

  @override
  String prefPluginsStatus(int count) {
    return '$count plugins indexados';
  }

  @override
  String get prefPluginsScanning => 'Escaneando la biblioteca…';

  @override
  String get prefPluginsRescan => 'Re-escanear plugins';

  @override
  String get prefPluginsScanHint => 'El escaneo se ejecuta en segundo plano; la lista se actualiza al terminar.';

  @override
  String get prefPluginsIndexedDirs => 'Directorios indexados';

  @override
  String get prefPluginsAddDir => 'Añadir carpeta';

  @override
  String get prefPluginsAddDirTitle => 'Añadir directorio de plugins';

  @override
  String get prefPluginsAddDirHelp => 'Escribe una ruta absoluta que contenga plugins VST3. Puedes usar ~ para tu carpeta personal. La carpeta se creará si no existe.';

  @override
  String get prefPluginsAddDirHint => 'Ruta absoluta o ~/VST3';

  @override
  String get prefPluginsRemoveDir => 'Quitar carpeta';

  @override
  String get prefPluginsRestoreDefaults => 'Restaurar predeterminados';

  @override
  String get prefPluginsDirsChanged => 'Cambios guardados. Pulsa Re-escanear para actualizar la biblioteca.';

  @override
  String prefPluginsDataDir(String path) {
    return 'Los ajustes se guardan en $path';
  }

  @override
  String get prefPluginsPathEmpty => 'Escribe una ruta.';

  @override
  String get prefPluginsDirsHelp => 'Copia aquí los plugins VST3 (.vst3). El motor recorre estas carpetas y registra lo que encuentra.';

  @override
  String get prefPluginsDirExists => 'Disponible';

  @override
  String get prefPluginsDirMissing => 'No existe';

  @override
  String get prefPluginsNoDirectories => 'No se han encontrado rutas de búsqueda para este sistema.';

  @override
  String get prefPluginsAuNote => 'En macOS los AudioUnit se detectan desde el registro del sistema, no por carpeta.';

  @override
  String get prefPluginsEmpty => 'Todavía no hay plugins indexados. Pulsa Re-escanear para buscar en las carpetas.';

  @override
  String get prefMidiScanHint => 'Los dispositivos MIDI se detectan automáticamente al conectarlos.';

  @override
  String get prefLanguageHelp => 'El cambio se aplica al instante a todas las ventanas.';

  @override
  String get prefShortcutsTitle => 'Atajos de teclado';

  @override
  String get prefShortcutsHint => 'Haz clic en una combinación para cambiarla. Los modificadores del ratón (como el que desactiva el snap) no se editan aquí.';

  @override
  String get prefShortcutEdit => 'Cambiar atajo';

  @override
  String get prefShortcutReset => 'Restablecer atajo';

  @override
  String get prefShortcutResetAll => 'Restablecer todos';

  @override
  String get prefShortcutDialogTitle => 'Nuevo atajo';

  @override
  String get prefShortcutPressKeys => 'Pulsa la combinación de teclas…';

  @override
  String prefShortcutConflict(String action) {
    return 'Esa combinación ya está asignada a «$action».';
  }

  @override
  String get prefShortcutSaveProject => 'Guardar proyecto';

  @override
  String get prefShortcutOpenProject => 'Abrir proyecto';

  @override
  String get prefShortcutNewProject => 'Nuevo proyecto';

  @override
  String get prefShortcutCopyClip => 'Copiar clip';

  @override
  String get prefShortcutPasteClip => 'Pegar clip';

  @override
  String get prefShortcutPlayPause => 'Reproducir / pausar';

  @override
  String get prefShortcutRecord => 'Grabar';

  @override
  String get prefShortcutSelectAllClips => 'Seleccionar todos los clips';

  @override
  String get prefShortcutClearSelection => 'Quitar selección';

  @override
  String get prefShortcutDeleteSelection => 'Borrar selección';

  @override
  String get prefShortcutSplitClip => 'Dividir clip en el playhead';

  @override
  String get prefShortcutKeySpace => 'Espacio';

  @override
  String get prefShortcutKeyDelete => 'Supr';

  @override
  String get appMenuPerformance => 'Interpretación (MiniLab 3)';

  @override
  String get performanceTitle => 'Interpretación';

  @override
  String get performanceSubtitle => 'Control por hardware de la pista seleccionada';

  @override
  String get performanceTrack => 'Pista';

  @override
  String get performanceDevice => 'Dispositivo';

  @override
  String get performanceSoftTakeover => 'Captura suave';

  @override
  String get performanceRelative => 'Encoders relativos';

  @override
  String get performanceLearn => 'Aprender';

  @override
  String get performanceLearning => 'Mueve un control…';

  @override
  String get performanceCancelLearn => 'Cancelar';

  @override
  String get performanceNoTrack => 'Selecciona o crea una pista';

  @override
  String get performanceNoDevice => 'Esta pista no tiene un dispositivo automatizable';

  @override
  String get performanceEncoder => 'ENC';

  @override
  String get performanceFader => 'FADER';

  @override
  String get performanceTrackVolume => 'Volumen de pista';

  @override
  String get performanceTrackPan => 'Pan de pista';

  @override
  String get performanceMasterVolume => 'Volumen master';

  @override
  String get performanceNoParameter => 'Sin parámetro';

  @override
  String get performanceInput => 'Entrada MIDI';

  @override
  String get performanceNoInput => 'Sin entrada MIDI';

  @override
  String get performanceHintCatch => 'Mueve un knob o fader. Engancha cuando alcanza el valor actual.';

  @override
  String get performanceHintLearn => 'Pulsa el icono de objetivo en un control y muévelo para reasignar su CC.';

  @override
  String get performanceActions => 'Transporte y acciones';

  @override
  String get performanceActionHint => 'Pulsa el icono de objetivo y después un pad o botón.';

  @override
  String get performanceActionUnassigned => 'Sin asignar';

  @override
  String get performanceActionClear => 'Borrar disparador';

  @override
  String get performanceLearningAction => 'Pulsa un pad o botón…';

  @override
  String get performanceTapTempo => 'Tap tempo';

  @override
  String get performanceClose => 'Cerrar';

  @override
  String performanceParamCount(int count) {
    return '$count parámetros';
  }

  @override
  String get performanceCatch => 'CAPTURA';

  @override
  String get performanceMidiActivity => 'Actividad MIDI';

  @override
  String get performanceGenericController => 'Controlador genérico';

  @override
  String get performanceMiniLab => 'MiniLab 3';

  @override
  String get brainDialogTitle => 'Studio Brain (IA local)';

  @override
  String get brainLocalBadge => 'Sin LLM · offline';

  @override
  String get brainTaskCompose => 'Componer desde cero';

  @override
  String get brainTaskExtend => 'Ampliar';

  @override
  String get brainTaskComplement => 'Completar';

  @override
  String get brainTaskFix => 'Corregir';

  @override
  String get brainPromptHint => 'Describe lo que quieres: \"trap oscuro con 808\", \"pop alegre para radio\", \"banda sonora épica\"…';

  @override
  String get brainStyleLabel => 'Estilo:';

  @override
  String get brainStyleAuto => 'Auto (del prompt)';

  @override
  String get brainSeedLabel => 'Semilla:';

  @override
  String get brainPrivacyNote => '100% local · nada sale de tu equipo';

  @override
  String get brainReplacesTrack => 'reemplaza contenido';

  @override
  String get brainFeedbackQuestion => '¿Te sirvió el plan?';

  @override
  String get brainFeedbackUpTooltip => 'Bien — aprender de esto';

  @override
  String get brainFeedbackDownTooltip => 'No — evitar esta dirección';

  @override
  String get brainFeedbackNote => 'tu feedback ajusta las generaciones futuras (fichero local)';

  @override
  String get brainClose => 'Cerrar';

  @override
  String get brainApplyButton => 'Aplicar al proyecto';

  @override
  String get brainGenerateButton => 'Generar';

  @override
  String get brainToolbarButton => 'Brain';

  @override
  String get brainToolbarTooltip => 'Studio Brain: componer, ampliar, completar o corregir — IA local sin LLM';

  @override
  String get brainMusicVaeButton => '🎵 Melodía (MusicVAE)';

  @override
  String get agentWelcome => '¡Hola! Soy tu copiloto de producción. Pídeme componer, ampliar, completar o corregir — veo tu proyecto y los plugins instalados.';

  @override
  String get agentInputHint => 'Pídeme lo que quieras para tu proyecto…';

  @override
  String get agentToolbarTooltip => 'Studio Brain: copiloto IA vivo para tu proyecto';
}
