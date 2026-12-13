import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_ja.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('es'),
    Locale('ja')
  ];

  /// No description provided for @appTitle.
  ///
  /// In es, this message translates to:
  /// **'Cadence'**
  String get appTitle;

  /// No description provided for @appNoClip.
  ///
  /// In es, this message translates to:
  /// **'Sin clip'**
  String get appNoClip;

  /// No description provided for @appEngineUnavailable.
  ///
  /// In es, this message translates to:
  /// **'Engine no disponible'**
  String get appEngineUnavailable;

  /// No description provided for @appDylibError.
  ///
  /// In es, this message translates to:
  /// **'No se pudo cargar la librería del motor: {error}\nCompila el engine: cmake --build build (o define CADENCE_ENGINE_DYLIB con la ruta completa)'**
  String appDylibError(String error);

  /// No description provided for @appDylibOk.
  ///
  /// In es, this message translates to:
  /// **'engine ok'**
  String get appDylibOk;

  /// No description provided for @appStatusLine.
  ///
  /// In es, this message translates to:
  /// **'{tracks} pistas · {duration} s · engine ok'**
  String appStatusLine(String tracks, String duration);

  /// No description provided for @appWindowMixer.
  ///
  /// In es, this message translates to:
  /// **'Mixer — EZMusicProduction'**
  String get appWindowMixer;

  /// No description provided for @appWindowPianoRoll.
  ///
  /// In es, this message translates to:
  /// **'Piano roll'**
  String get appWindowPianoRoll;

  /// No description provided for @appWindowAutomation.
  ///
  /// In es, this message translates to:
  /// **'Automatización'**
  String get appWindowAutomation;

  /// No description provided for @appMenuNew.
  ///
  /// In es, this message translates to:
  /// **'Nuevo'**
  String get appMenuNew;

  /// No description provided for @appMenuOpen.
  ///
  /// In es, this message translates to:
  /// **'Abrir…'**
  String get appMenuOpen;

  /// No description provided for @appMenuSave.
  ///
  /// In es, this message translates to:
  /// **'Guardar'**
  String get appMenuSave;

  /// No description provided for @appMenuExport.
  ///
  /// In es, this message translates to:
  /// **'Exportar'**
  String get appMenuExport;

  /// No description provided for @appMenuSounds.
  ///
  /// In es, this message translates to:
  /// **'Sonidos'**
  String get appMenuSounds;

  /// No description provided for @appMenuGrid.
  ///
  /// In es, this message translates to:
  /// **'Rejilla'**
  String get appMenuGrid;

  /// No description provided for @appMenuMixer.
  ///
  /// In es, this message translates to:
  /// **'Mixer'**
  String get appMenuMixer;

  /// No description provided for @appMenuPianoRoll.
  ///
  /// In es, this message translates to:
  /// **'Piano roll'**
  String get appMenuPianoRoll;

  /// No description provided for @appMenuAutomation.
  ///
  /// In es, this message translates to:
  /// **'Auto'**
  String get appMenuAutomation;

  /// No description provided for @appMenuPreferences.
  ///
  /// In es, this message translates to:
  /// **'Preferencias (audio, MIDI, remoto)'**
  String get appMenuPreferences;

  /// No description provided for @appMenuRemote.
  ///
  /// In es, this message translates to:
  /// **'Control remoto'**
  String get appMenuRemote;

  /// No description provided for @appMenuDebug.
  ///
  /// In es, this message translates to:
  /// **'Debug'**
  String get appMenuDebug;

  /// No description provided for @appMenuDebugTooltip.
  ///
  /// In es, this message translates to:
  /// **'Abrir la consola de depuración en tiempo real'**
  String get appMenuDebugTooltip;

  /// No description provided for @transportTempoTimeSig.
  ///
  /// In es, this message translates to:
  /// **'Tempo y compás'**
  String get transportTempoTimeSig;

  /// No description provided for @transportTempoHint.
  ///
  /// In es, this message translates to:
  /// **'Tempo (BPM, 20–300)'**
  String get transportTempoHint;

  /// No description provided for @transportTimeSig.
  ///
  /// In es, this message translates to:
  /// **'Compás'**
  String get transportTimeSig;

  /// No description provided for @transportCancel.
  ///
  /// In es, this message translates to:
  /// **'Cancelar'**
  String get transportCancel;

  /// No description provided for @transportApply.
  ///
  /// In es, this message translates to:
  /// **'Aplicar'**
  String get transportApply;

  /// No description provided for @transportRecord.
  ///
  /// In es, this message translates to:
  /// **'Grabar'**
  String get transportRecord;

  /// No description provided for @transportStopRecording.
  ///
  /// In es, this message translates to:
  /// **'Detener grabación'**
  String get transportStopRecording;

  /// No description provided for @transportMetronome.
  ///
  /// In es, this message translates to:
  /// **'Metrónomo'**
  String get transportMetronome;

  /// No description provided for @transportFinishRecording.
  ///
  /// In es, this message translates to:
  /// **'Finalizar grabación (equivale a R)'**
  String get transportFinishRecording;

  /// No description provided for @transportPlayPause.
  ///
  /// In es, this message translates to:
  /// **'Play / Pausa'**
  String get transportPlayPause;

  /// No description provided for @transportStop.
  ///
  /// In es, this message translates to:
  /// **'Stop'**
  String get transportStop;

  /// No description provided for @transportIQ.
  ///
  /// In es, this message translates to:
  /// **'IQ:'**
  String get transportIQ;

  /// No description provided for @transportOff.
  ///
  /// In es, this message translates to:
  /// **'Off'**
  String get transportOff;

  /// No description provided for @transportRestartAudio.
  ///
  /// In es, this message translates to:
  /// **'Reiniciar audio (recupera el sonido si se corta)'**
  String get transportRestartAudio;

  /// No description provided for @transportUndo.
  ///
  /// In es, this message translates to:
  /// **'Undo'**
  String get transportUndo;

  /// No description provided for @transportRedo.
  ///
  /// In es, this message translates to:
  /// **'Redo'**
  String get transportRedo;

  /// No description provided for @mixerUndock.
  ///
  /// In es, this message translates to:
  /// **'Desacoplar el mixer en su propia ventana'**
  String get mixerUndock;

  /// No description provided for @mixerFxOf.
  ///
  /// In es, this message translates to:
  /// **'FX de {name}'**
  String mixerFxOf(String name);

  /// No description provided for @mixerMaster.
  ///
  /// In es, this message translates to:
  /// **'Master'**
  String get mixerMaster;

  /// No description provided for @mixerMasterFx.
  ///
  /// In es, this message translates to:
  /// **'FX de master'**
  String get mixerMasterFx;

  /// No description provided for @mixerMinusInf.
  ///
  /// In es, this message translates to:
  /// **'-inf'**
  String get mixerMinusInf;

  /// No description provided for @timelineSplitAtPlayhead.
  ///
  /// In es, this message translates to:
  /// **'Dividir en el playhead'**
  String get timelineSplitAtPlayhead;

  /// No description provided for @timelineDeleteClip.
  ///
  /// In es, this message translates to:
  /// **'Borrar clip'**
  String get timelineDeleteClip;

  /// No description provided for @timelineTracks.
  ///
  /// In es, this message translates to:
  /// **'Tracks'**
  String get timelineTracks;

  /// No description provided for @timelineAddTrack.
  ///
  /// In es, this message translates to:
  /// **'Añadir pista'**
  String get timelineAddTrack;

  /// No description provided for @timelineImport.
  ///
  /// In es, this message translates to:
  /// **'Importar'**
  String get timelineImport;

  /// No description provided for @timelineImportPrompt.
  ///
  /// In es, this message translates to:
  /// **'Importar audio'**
  String get timelineImportPrompt;

  /// No description provided for @timelineRename.
  ///
  /// In es, this message translates to:
  /// **'Rename…'**
  String get timelineRename;

  /// No description provided for @timelineColor.
  ///
  /// In es, this message translates to:
  /// **'Color…'**
  String get timelineColor;

  /// No description provided for @timelineChannel.
  ///
  /// In es, this message translates to:
  /// **'Canal…'**
  String get timelineChannel;

  /// No description provided for @timelineInputLeft.
  ///
  /// In es, this message translates to:
  /// **'Input: Left'**
  String get timelineInputLeft;

  /// No description provided for @timelineInputRight.
  ///
  /// In es, this message translates to:
  /// **'Input: Right'**
  String get timelineInputRight;

  /// No description provided for @timelineCreateMidiClipHere.
  ///
  /// In es, this message translates to:
  /// **'Crear clip MIDI aquí'**
  String get timelineCreateMidiClipHere;

  /// No description provided for @timelineCreateMidiClipAtPlayhead.
  ///
  /// In es, this message translates to:
  /// **'Crear clip MIDI en el playhead'**
  String get timelineCreateMidiClipAtPlayhead;

  /// No description provided for @timelineMute.
  ///
  /// In es, this message translates to:
  /// **'Mute'**
  String get timelineMute;

  /// No description provided for @timelineSolo.
  ///
  /// In es, this message translates to:
  /// **'Solo'**
  String get timelineSolo;

  /// No description provided for @timelineDeleteTrack.
  ///
  /// In es, this message translates to:
  /// **'Delete track'**
  String get timelineDeleteTrack;

  /// No description provided for @timelineRenameTrack.
  ///
  /// In es, this message translates to:
  /// **'Rename track'**
  String get timelineRenameTrack;

  /// No description provided for @timelineCancel.
  ///
  /// In es, this message translates to:
  /// **'Cancel'**
  String get timelineCancel;

  /// No description provided for @timelineOk.
  ///
  /// In es, this message translates to:
  /// **'OK'**
  String get timelineOk;

  /// No description provided for @timelineTrackColor.
  ///
  /// In es, this message translates to:
  /// **'Track color'**
  String get timelineTrackColor;

  /// No description provided for @timelineInternalSynth.
  ///
  /// In es, this message translates to:
  /// **'Sinte'**
  String get timelineInternalSynth;

  /// No description provided for @timelineTrackInstrument.
  ///
  /// In es, this message translates to:
  /// **'Instrumento de pista'**
  String get timelineTrackInstrument;

  /// No description provided for @pianoRollClipUnavailable.
  ///
  /// In es, this message translates to:
  /// **'Clip no disponible'**
  String get pianoRollClipUnavailable;

  /// No description provided for @pianoRollTitle.
  ///
  /// In es, this message translates to:
  /// **'Piano roll — {name}'**
  String pianoRollTitle(String name);

  /// No description provided for @pianoRollHint.
  ///
  /// In es, this message translates to:
  /// **'arrastrar en vacío: seleccionar · arrastrar: mover · borde: largo · Supr: borrar'**
  String get pianoRollHint;

  /// No description provided for @pianoRollUndock.
  ///
  /// In es, this message translates to:
  /// **'Desacoplar en su propia ventana'**
  String get pianoRollUndock;

  /// No description provided for @pianoRollToolMove.
  ///
  /// In es, this message translates to:
  /// **'Mover/estirar notas'**
  String get pianoRollToolMove;

  /// No description provided for @pianoRollToolDraw.
  ///
  /// In es, this message translates to:
  /// **'Dibujar notas'**
  String get pianoRollToolDraw;

  /// No description provided for @pianoRollToolErase.
  ///
  /// In es, this message translates to:
  /// **'Borrar notas'**
  String get pianoRollToolErase;

  /// No description provided for @pianoRollQuantize.
  ///
  /// In es, this message translates to:
  /// **'CUANTIZAR'**
  String get pianoRollQuantize;

  /// No description provided for @pianoRollSwing.
  ///
  /// In es, this message translates to:
  /// **'Swing'**
  String get pianoRollSwing;

  /// No description provided for @pianoRollCatch.
  ///
  /// In es, this message translates to:
  /// **'Catch'**
  String get pianoRollCatch;

  /// No description provided for @pianoRollMax.
  ///
  /// In es, this message translates to:
  /// **'Máx'**
  String get pianoRollMax;

  /// No description provided for @pianoRollIQ.
  ///
  /// In es, this message translates to:
  /// **'iQ'**
  String get pianoRollIQ;

  /// No description provided for @pianoRollReset.
  ///
  /// In es, this message translates to:
  /// **'Reset'**
  String get pianoRollReset;

  /// No description provided for @pianoRollFreeze.
  ///
  /// In es, this message translates to:
  /// **'Freeze'**
  String get pianoRollFreeze;

  /// No description provided for @automationAddPluginHint.
  ///
  /// In es, this message translates to:
  /// **'Añade un plugin a este canal para automatizar sus parámetros'**
  String get automationAddPluginHint;

  /// No description provided for @automationChoosePlugin.
  ///
  /// In es, this message translates to:
  /// **'Elige plugin'**
  String get automationChoosePlugin;

  /// No description provided for @automationParams.
  ///
  /// In es, this message translates to:
  /// **'Parámetros — {name}'**
  String automationParams(String name);

  /// No description provided for @automationCancel.
  ///
  /// In es, this message translates to:
  /// **'Cancelar'**
  String get automationCancel;

  /// No description provided for @automationTitleNoTrack.
  ///
  /// In es, this message translates to:
  /// **'Automatización — selecciona una pista'**
  String get automationTitleNoTrack;

  /// No description provided for @automationTitle.
  ///
  /// In es, this message translates to:
  /// **'Automatización — {name}'**
  String automationTitle(String name);

  /// No description provided for @automationVolume.
  ///
  /// In es, this message translates to:
  /// **'Volumen'**
  String get automationVolume;

  /// No description provided for @automationPan.
  ///
  /// In es, this message translates to:
  /// **'Pan'**
  String get automationPan;

  /// No description provided for @automationSustain.
  ///
  /// In es, this message translates to:
  /// **'Pedal (sustain CC64)'**
  String get automationSustain;

  /// No description provided for @automationAddParamLane.
  ///
  /// In es, this message translates to:
  /// **'Añadir lane de parámetro de plugin'**
  String get automationAddParamLane;

  /// No description provided for @automationHint.
  ///
  /// In es, this message translates to:
  /// **'click: añadir punto · arrastrar: mover · click derecho: borrar'**
  String get automationHint;

  /// No description provided for @automationUndock.
  ///
  /// In es, this message translates to:
  /// **'Desacoplar en su propia ventana'**
  String get automationUndock;

  /// No description provided for @automationNoSelection.
  ///
  /// In es, this message translates to:
  /// **'Selecciona una pista en el header para editar su automatización'**
  String get automationNoSelection;

  /// No description provided for @automationEmpty.
  ///
  /// In es, this message translates to:
  /// **'Sin automatización — click para añadir puntos'**
  String get automationEmpty;

  /// No description provided for @automationParamLaneDefault.
  ///
  /// In es, this message translates to:
  /// **'Param'**
  String get automationParamLaneDefault;

  /// No description provided for @channelUnavailable.
  ///
  /// In es, this message translates to:
  /// **'Canal no disponible'**
  String get channelUnavailable;

  /// No description provided for @channelTitle.
  ///
  /// In es, this message translates to:
  /// **'Canal — {name}'**
  String channelTitle(String name);

  /// No description provided for @channelInstrumentSection.
  ///
  /// In es, this message translates to:
  /// **'INSTRUMENTO'**
  String get channelInstrumentSection;

  /// No description provided for @channelInternalSynth.
  ///
  /// In es, this message translates to:
  /// **'Sinte interno'**
  String get channelInternalSynth;

  /// No description provided for @channelInsertsSection.
  ///
  /// In es, this message translates to:
  /// **'INSERTS'**
  String get channelInsertsSection;

  /// No description provided for @channelFxOf.
  ///
  /// In es, this message translates to:
  /// **'FX de {name}'**
  String channelFxOf(String name);

  /// No description provided for @channelAddFx.
  ///
  /// In es, this message translates to:
  /// **'Añadir FX'**
  String get channelAddFx;

  /// No description provided for @channelBypass.
  ///
  /// In es, this message translates to:
  /// **'Bypass'**
  String get channelBypass;

  /// No description provided for @channelEditPlugin.
  ///
  /// In es, this message translates to:
  /// **'Editar plugin'**
  String get channelEditPlugin;

  /// No description provided for @channelRemove.
  ///
  /// In es, this message translates to:
  /// **'Quitar'**
  String get channelRemove;

  /// No description provided for @exportTitle.
  ///
  /// In es, this message translates to:
  /// **'Exportar'**
  String get exportTitle;

  /// No description provided for @exportExported.
  ///
  /// In es, this message translates to:
  /// **'Exportado'**
  String get exportExported;

  /// No description provided for @exportOpenFolder.
  ///
  /// In es, this message translates to:
  /// **'Abrir carpeta'**
  String get exportOpenFolder;

  /// No description provided for @exportFileName.
  ///
  /// In es, this message translates to:
  /// **'Nombre del fichero'**
  String get exportFileName;

  /// No description provided for @exportWav16.
  ///
  /// In es, this message translates to:
  /// **'WAV 16-bit'**
  String get exportWav16;

  /// No description provided for @exportWav24.
  ///
  /// In es, this message translates to:
  /// **'WAV 24-bit'**
  String get exportWav24;

  /// No description provided for @exportRateInfo.
  ///
  /// In es, this message translates to:
  /// **'Frecuencia: la del proyecto ({rate} Hz) · estéreo · render offline (más rápido que el tiempo real)'**
  String exportRateInfo(String rate);

  /// No description provided for @exportMp3Soon.
  ///
  /// In es, this message translates to:
  /// **'MP3: próximamente (requiere codificador externo)'**
  String get exportMp3Soon;

  /// No description provided for @exportClose.
  ///
  /// In es, this message translates to:
  /// **'Cerrar'**
  String get exportClose;

  /// No description provided for @exportCancel.
  ///
  /// In es, this message translates to:
  /// **'Cancelar'**
  String get exportCancel;

  /// No description provided for @exportExporting.
  ///
  /// In es, this message translates to:
  /// **'Exportando…'**
  String get exportExporting;

  /// No description provided for @progressLoadingProject.
  ///
  /// In es, this message translates to:
  /// **'Cargando proyecto'**
  String get progressLoadingProject;

  /// No description provided for @progressReadingProject.
  ///
  /// In es, this message translates to:
  /// **'Leyendo el proyecto…'**
  String get progressReadingProject;

  /// No description provided for @progressLoadingInstruments.
  ///
  /// In es, this message translates to:
  /// **'Cargando instrumentos… {done}/{total}'**
  String progressLoadingInstruments(int done, int total);

  /// No description provided for @progressRenderingProject.
  ///
  /// In es, this message translates to:
  /// **'Renderizando proyecto'**
  String get progressRenderingProject;

  /// No description provided for @progressPreparingRender.
  ///
  /// In es, this message translates to:
  /// **'Preparando el render…'**
  String get progressPreparingRender;

  /// No description provided for @progressMixingAudio.
  ///
  /// In es, this message translates to:
  /// **'Mezclando audio…'**
  String get progressMixingAudio;

  /// No description provided for @progressImporting.
  ///
  /// In es, this message translates to:
  /// **'Importando…'**
  String get progressImporting;

  /// No description provided for @progressDontClose.
  ///
  /// In es, this message translates to:
  /// **'No cierres esta ventana mientras termina.'**
  String get progressDontClose;

  /// No description provided for @addTrackTitle.
  ///
  /// In es, this message translates to:
  /// **'Añadir pista'**
  String get addTrackTitle;

  /// No description provided for @addTrackName.
  ///
  /// In es, this message translates to:
  /// **'Nombre'**
  String get addTrackName;

  /// No description provided for @addTrackColor.
  ///
  /// In es, this message translates to:
  /// **'Color'**
  String get addTrackColor;

  /// No description provided for @addTrackType.
  ///
  /// In es, this message translates to:
  /// **'Tipo'**
  String get addTrackType;

  /// No description provided for @addTrackAudio.
  ///
  /// In es, this message translates to:
  /// **'Audio'**
  String get addTrackAudio;

  /// No description provided for @addTrackMidi.
  ///
  /// In es, this message translates to:
  /// **'MIDI'**
  String get addTrackMidi;

  /// No description provided for @addTrackCancel.
  ///
  /// In es, this message translates to:
  /// **'Cancelar'**
  String get addTrackCancel;

  /// No description provided for @addTrackTrack.
  ///
  /// In es, this message translates to:
  /// **'Pista'**
  String get addTrackTrack;

  /// No description provided for @addTrackCreate.
  ///
  /// In es, this message translates to:
  /// **'Crear pista'**
  String get addTrackCreate;

  /// No description provided for @addTrackDefaultName.
  ///
  /// In es, this message translates to:
  /// **'Pista {n}'**
  String addTrackDefaultName(String n);

  /// No description provided for @pluginAddTitle.
  ///
  /// In es, this message translates to:
  /// **'Añadir plugin'**
  String get pluginAddTitle;

  /// No description provided for @pluginSearchHint.
  ///
  /// In es, this message translates to:
  /// **'Buscar plugin…'**
  String get pluginSearchHint;

  /// No description provided for @pluginScanning.
  ///
  /// In es, this message translates to:
  /// **'Escaneando…'**
  String get pluginScanning;

  /// No description provided for @pluginNoResults.
  ///
  /// In es, this message translates to:
  /// **'Sin resultados'**
  String get pluginNoResults;

  /// No description provided for @pluginKindInstrument.
  ///
  /// In es, this message translates to:
  /// **'instrumento'**
  String get pluginKindInstrument;

  /// No description provided for @pluginKindEffect.
  ///
  /// In es, this message translates to:
  /// **'efecto'**
  String get pluginKindEffect;

  /// No description provided for @projectDefaultName.
  ///
  /// In es, this message translates to:
  /// **'Mi proyecto'**
  String get projectDefaultName;

  /// No description provided for @projectSaveAs.
  ///
  /// In es, this message translates to:
  /// **'Guardar proyecto como…'**
  String get projectSaveAs;

  /// No description provided for @projectNameLabel.
  ///
  /// In es, this message translates to:
  /// **'Nombre del proyecto'**
  String get projectNameLabel;

  /// No description provided for @projectCancel.
  ///
  /// In es, this message translates to:
  /// **'Cancelar'**
  String get projectCancel;

  /// No description provided for @projectSave.
  ///
  /// In es, this message translates to:
  /// **'Guardar'**
  String get projectSave;

  /// No description provided for @projectAppName.
  ///
  /// In es, this message translates to:
  /// **'EZMusicProduction'**
  String get projectAppName;

  /// No description provided for @projectVersion.
  ///
  /// In es, this message translates to:
  /// **'Versión {version}'**
  String projectVersion(String version);

  /// No description provided for @projectAuthors.
  ///
  /// In es, this message translates to:
  /// **'Creado por EzTornado — Iván Pastor Simarro'**
  String get projectAuthors;

  /// No description provided for @projectWeb.
  ///
  /// In es, this message translates to:
  /// **'www.ezmusicproduction.com'**
  String get projectWeb;

  /// No description provided for @projectClose.
  ///
  /// In es, this message translates to:
  /// **'Cerrar'**
  String get projectClose;

  /// No description provided for @soundLibTitle.
  ///
  /// In es, this message translates to:
  /// **'Biblioteca de sonidos'**
  String get soundLibTitle;

  /// No description provided for @soundLibSearchHint.
  ///
  /// In es, this message translates to:
  /// **'Buscar…'**
  String get soundLibSearchHint;

  /// No description provided for @soundLibAllTypes.
  ///
  /// In es, this message translates to:
  /// **'Todo'**
  String get soundLibAllTypes;

  /// No description provided for @soundLibLoops.
  ///
  /// In es, this message translates to:
  /// **'Bases / Loops'**
  String get soundLibLoops;

  /// No description provided for @soundLibOneShots.
  ///
  /// In es, this message translates to:
  /// **'One-shots'**
  String get soundLibOneShots;

  /// No description provided for @soundLibCategories.
  ///
  /// In es, this message translates to:
  /// **'Categorías'**
  String get soundLibCategories;

  /// No description provided for @soundLibCategoryAll.
  ///
  /// In es, this message translates to:
  /// **'Todas'**
  String get soundLibCategoryAll;

  /// No description provided for @soundLibEmpty.
  ///
  /// In es, this message translates to:
  /// **'Nada por aquí'**
  String get soundLibEmpty;

  /// No description provided for @soundLibFooter.
  ///
  /// In es, this message translates to:
  /// **'Sonidos de Wikimedia Commons e Internet Archive bajo licencias libres (CC0 / dominio público / CC-BY / BY-SA). Cada descarga guarda su fichero de atribución .license.txt — respeta la licencia en tus obras.'**
  String get soundLibFooter;

  /// No description provided for @soundLibSourceTooltip.
  ///
  /// In es, this message translates to:
  /// **'Fuente: {url}\nLicencia: {license}'**
  String soundLibSourceTooltip(String url, String license);

  /// No description provided for @soundLibAttributionAuthor.
  ///
  /// In es, this message translates to:
  /// **'Autor: {name}'**
  String soundLibAttributionAuthor(String name);

  /// No description provided for @soundLibAttributionLicense.
  ///
  /// In es, this message translates to:
  /// **'Licencia: {license}'**
  String soundLibAttributionLicense(String license);

  /// No description provided for @soundLibAddedToTrack.
  ///
  /// In es, this message translates to:
  /// **'{name} añadido a la pista seleccionada'**
  String soundLibAddedToTrack(String name);

  /// No description provided for @soundLibDownloadFailed.
  ///
  /// In es, this message translates to:
  /// **'No se pudo descargar {name}: {detail}'**
  String soundLibDownloadFailed(String name, String detail);

  /// No description provided for @soundLibLoop.
  ///
  /// In es, this message translates to:
  /// **'Loop'**
  String get soundLibLoop;

  /// No description provided for @soundLibOneShot.
  ///
  /// In es, this message translates to:
  /// **'One-shot'**
  String get soundLibOneShot;

  /// No description provided for @soundLibInLibrary.
  ///
  /// In es, this message translates to:
  /// **'En biblioteca'**
  String get soundLibInLibrary;

  /// No description provided for @soundLibStop.
  ///
  /// In es, this message translates to:
  /// **'Detener'**
  String get soundLibStop;

  /// No description provided for @soundLibListen.
  ///
  /// In es, this message translates to:
  /// **'Escuchar'**
  String get soundLibListen;

  /// No description provided for @soundLibAdd.
  ///
  /// In es, this message translates to:
  /// **'Añadir'**
  String get soundLibAdd;

  /// No description provided for @soundLibDownload.
  ///
  /// In es, this message translates to:
  /// **'Descargar'**
  String get soundLibDownload;

  /// No description provided for @soundLibLicenseFile.
  ///
  /// In es, this message translates to:
  /// **'Fuente: {url}\nDescargado por EZMusicProduction el {date}.\nComprueba los términos en la fuente enlazada antes de un uso comercial.'**
  String soundLibLicenseFile(String url, String date);

  /// No description provided for @servicePluginsLoaded.
  ///
  /// In es, this message translates to:
  /// **'Plugins cargados'**
  String get servicePluginsLoaded;

  /// No description provided for @serviceAddFailed.
  ///
  /// In es, this message translates to:
  /// **'No se pudo añadir {path} — genera los tonos con `cadence-cli tone` o revisa CADENCE_ASSETS_DIR. ({detail})'**
  String serviceAddFailed(String path, String detail);

  /// No description provided for @serviceAudioDeviceError.
  ///
  /// In es, this message translates to:
  /// **'No se pudo abrir el dispositivo de audio: {detail}'**
  String serviceAudioDeviceError(String detail);

  /// No description provided for @servicePluginsLoadedCount.
  ///
  /// In es, this message translates to:
  /// **'{count} plugins cargados'**
  String servicePluginsLoadedCount(String count);

  /// No description provided for @serviceClipCopied.
  ///
  /// In es, this message translates to:
  /// **'Clip copiado'**
  String get serviceClipCopied;

  /// No description provided for @serviceSelectTrackToPaste.
  ///
  /// In es, this message translates to:
  /// **'selecciona la pista donde pegar'**
  String get serviceSelectTrackToPaste;

  /// No description provided for @serviceClipPasted.
  ///
  /// In es, this message translates to:
  /// **'Clip pegado'**
  String get serviceClipPasted;

  /// No description provided for @serviceFxAddFailed.
  ///
  /// In es, this message translates to:
  /// **'No se pudo añadir el efecto'**
  String get serviceFxAddFailed;

  /// No description provided for @serviceSelectTrackFirst.
  ///
  /// In es, this message translates to:
  /// **'Selecciona una pista primero'**
  String get serviceSelectTrackFirst;

  /// No description provided for @serviceRecordingInProgress.
  ///
  /// In es, this message translates to:
  /// **'hay una grabación en curso'**
  String get serviceRecordingInProgress;

  /// No description provided for @serviceExportedTo.
  ///
  /// In es, this message translates to:
  /// **'Exportado: {path}'**
  String serviceExportedTo(String path);

  /// No description provided for @serviceSavedIn.
  ///
  /// In es, this message translates to:
  /// **'Guardado en {path}'**
  String serviceSavedIn(String path);

  /// No description provided for @serviceNewProject.
  ///
  /// In es, this message translates to:
  /// **'Proyecto nuevo'**
  String get serviceNewProject;

  /// No description provided for @serviceFileNotFound.
  ///
  /// In es, this message translates to:
  /// **'no existe el fichero: {path}'**
  String serviceFileNotFound(String path);

  /// No description provided for @serviceNotCubaseProject.
  ///
  /// In es, this message translates to:
  /// **'no es un proyecto de Cubase válido: {detail}'**
  String serviceNotCubaseProject(String detail);

  /// No description provided for @serviceCprNoTracks.
  ///
  /// In es, this message translates to:
  /// **'el .cpr no contiene pistas reconocibles'**
  String get serviceCprNoTracks;

  /// No description provided for @serviceCubaseImported.
  ///
  /// In es, this message translates to:
  /// **'Cubase importado: {tracks} pistas · {notes} notas'**
  String serviceCubaseImported(String tracks, String notes);

  /// No description provided for @serviceCubaseAudioClips.
  ///
  /// In es, this message translates to:
  /// **' · {placed} clips de audio'**
  String serviceCubaseAudioClips(String placed);

  /// No description provided for @serviceCubaseMissingAudio.
  ///
  /// In es, this message translates to:
  /// **' · {missing} audio sin fichero'**
  String serviceCubaseMissingAudio(String missing);

  /// No description provided for @serviceCubasePluginsRestored.
  ///
  /// In es, this message translates to:
  /// **' · {restored} con su estado'**
  String serviceCubasePluginsRestored(String restored);

  /// No description provided for @serviceLoadingCubasePlugins.
  ///
  /// In es, this message translates to:
  /// **'Cargando plugins de Cubase… {index}/{total}'**
  String serviceLoadingCubasePlugins(String index, String total);

  /// No description provided for @serviceUnrecognizedFormat.
  ///
  /// In es, this message translates to:
  /// **'Formato no reconocido: {ext}'**
  String serviceUnrecognizedFormat(String ext);

  /// No description provided for @serviceProjectLoaded.
  ///
  /// In es, this message translates to:
  /// **'Proyecto cargado: {path}'**
  String serviceProjectLoaded(String path);

  /// No description provided for @serviceProjectNeedsName.
  ///
  /// In es, this message translates to:
  /// **'pon un nombre al proyecto'**
  String get serviceProjectNeedsName;

  /// No description provided for @serviceSaved.
  ///
  /// In es, this message translates to:
  /// **'Guardado: {path}'**
  String serviceSaved(String path);

  /// No description provided for @alertTitleError.
  ///
  /// In es, this message translates to:
  /// **'Error'**
  String get alertTitleError;

  /// No description provided for @alertTitleWarning.
  ///
  /// In es, this message translates to:
  /// **'Aviso'**
  String get alertTitleWarning;

  /// No description provided for @alertTitleInfo.
  ///
  /// In es, this message translates to:
  /// **'Información'**
  String get alertTitleInfo;

  /// No description provided for @alertClose.
  ///
  /// In es, this message translates to:
  /// **'Cerrar'**
  String get alertClose;

  /// No description provided for @alertTechnicalDetail.
  ///
  /// In es, this message translates to:
  /// **'Detalles técnicos'**
  String get alertTechnicalDetail;

  /// No description provided for @prefTitle.
  ///
  /// In es, this message translates to:
  /// **'Preferencias'**
  String get prefTitle;

  /// No description provided for @prefSectionTheme.
  ///
  /// In es, this message translates to:
  /// **'Tema'**
  String get prefSectionTheme;

  /// No description provided for @prefThemeHelp.
  ///
  /// In es, this message translates to:
  /// **'Color de fondo y color principal de botones, faders y controles.'**
  String get prefThemeHelp;

  /// No description provided for @prefThemeRed.
  ///
  /// In es, this message translates to:
  /// **'Rojo'**
  String get prefThemeRed;

  /// No description provided for @prefThemeBlue.
  ///
  /// In es, this message translates to:
  /// **'Azul'**
  String get prefThemeBlue;

  /// No description provided for @prefThemeBlack.
  ///
  /// In es, this message translates to:
  /// **'Negro'**
  String get prefThemeBlack;

  /// No description provided for @prefThemeWhite.
  ///
  /// In es, this message translates to:
  /// **'Blanco'**
  String get prefThemeWhite;

  /// No description provided for @prefSectionLanguage.
  ///
  /// In es, this message translates to:
  /// **'Idioma'**
  String get prefSectionLanguage;

  /// No description provided for @prefLanguageSystem.
  ///
  /// In es, this message translates to:
  /// **'Seguir al sistema'**
  String get prefLanguageSystem;

  /// No description provided for @prefOutputDevice.
  ///
  /// In es, this message translates to:
  /// **'Dispositivo de salida'**
  String get prefOutputDevice;

  /// No description provided for @prefInputDevice.
  ///
  /// In es, this message translates to:
  /// **'Dispositivo de entrada'**
  String get prefInputDevice;

  /// No description provided for @prefSampleRate.
  ///
  /// In es, this message translates to:
  /// **'Sample rate'**
  String get prefSampleRate;

  /// No description provided for @prefBuffer.
  ///
  /// In es, this message translates to:
  /// **'Buffer'**
  String get prefBuffer;

  /// No description provided for @prefRoundTrip.
  ///
  /// In es, this message translates to:
  /// **'~{ms} ms ida y vuelta'**
  String prefRoundTrip(String ms);

  /// No description provided for @prefMidiLatency.
  ///
  /// In es, this message translates to:
  /// **'Latencia MIDI entrada'**
  String get prefMidiLatency;

  /// No description provided for @prefMidiLatencyHelp.
  ///
  /// In es, this message translates to:
  /// **'ms — desplaza las grabaciones MIDI antes; súbela si tus notas suenan tarde'**
  String get prefMidiLatencyHelp;

  /// No description provided for @prefActiveInputs.
  ///
  /// In es, this message translates to:
  /// **'Entradas activas del dispositivo: {count}'**
  String prefActiveInputs(String count);

  /// No description provided for @prefNoInputs.
  ///
  /// In es, this message translates to:
  /// **'⚠ El dispositivo activo no tiene entradas — para grabar, elige en \"Dispositivo de entrada\" uno con micrófono'**
  String get prefNoInputs;

  /// No description provided for @prefRescan.
  ///
  /// In es, this message translates to:
  /// **'Re-escanear dispositivos'**
  String get prefRescan;

  /// No description provided for @prefMidiInputTitle.
  ///
  /// In es, this message translates to:
  /// **'Entrada MIDI (elige un dispositivo)'**
  String get prefMidiInputTitle;

  /// No description provided for @prefNoMidi.
  ///
  /// In es, this message translates to:
  /// **'No hay dispositivos MIDI conectados'**
  String get prefNoMidi;

  /// No description provided for @aiTitle.
  ///
  /// In es, this message translates to:
  /// **'Generar con IA'**
  String get aiTitle;

  /// No description provided for @aiTrackLabel.
  ///
  /// In es, this message translates to:
  /// **'Pista: {name}'**
  String aiTrackLabel(String name);

  /// No description provided for @aiModeMelody.
  ///
  /// In es, this message translates to:
  /// **'Melodía'**
  String get aiModeMelody;

  /// No description provided for @aiModeHarmony.
  ///
  /// In es, this message translates to:
  /// **'Armonía'**
  String get aiModeHarmony;

  /// No description provided for @aiModeBass.
  ///
  /// In es, this message translates to:
  /// **'Bajo'**
  String get aiModeBass;

  /// No description provided for @aiModeDrums.
  ///
  /// In es, this message translates to:
  /// **'Batería'**
  String get aiModeDrums;

  /// No description provided for @aiBars.
  ///
  /// In es, this message translates to:
  /// **'Compases'**
  String get aiBars;

  /// No description provided for @aiLength.
  ///
  /// In es, this message translates to:
  /// **'Duración'**
  String get aiLength;

  /// No description provided for @aiHeardLabel.
  ///
  /// In es, this message translates to:
  /// **'Escuchado: {text}'**
  String aiHeardLabel(Object text);

  /// No description provided for @aiLongHint.
  ///
  /// In es, this message translates to:
  /// **'Los clips largos usan un candidato para que la generación sea rápida.'**
  String get aiLongHint;

  /// No description provided for @aiVariations.
  ///
  /// In es, this message translates to:
  /// **'Variaciones'**
  String get aiVariations;

  /// No description provided for @aiTemperature.
  ///
  /// In es, this message translates to:
  /// **'Creatividad'**
  String get aiTemperature;

  /// No description provided for @aiPrompt.
  ///
  /// In es, this message translates to:
  /// **'Indicación (opcional)'**
  String get aiPrompt;

  /// No description provided for @aiPromptHint.
  ///
  /// In es, this message translates to:
  /// **'p. ej. más oscuro, con arpegios, en Do menor'**
  String get aiPromptHint;

  /// No description provided for @aiHarmonize.
  ///
  /// In es, this message translates to:
  /// **'Añadir armonía'**
  String get aiHarmonize;

  /// No description provided for @aiReplaceClip.
  ///
  /// In es, this message translates to:
  /// **'Reemplazar el clip'**
  String get aiReplaceClip;

  /// No description provided for @aiGenerate.
  ///
  /// In es, this message translates to:
  /// **'Generar'**
  String get aiGenerate;

  /// No description provided for @aiRegenerate.
  ///
  /// In es, this message translates to:
  /// **'Regenerar'**
  String get aiRegenerate;

  /// No description provided for @aiApply.
  ///
  /// In es, this message translates to:
  /// **'Aplicar al proyecto'**
  String get aiApply;

  /// No description provided for @aiClose.
  ///
  /// In es, this message translates to:
  /// **'Cerrar'**
  String get aiClose;

  /// No description provided for @aiGenerating.
  ///
  /// In es, this message translates to:
  /// **'Generando…'**
  String get aiGenerating;

  /// No description provided for @aiIdleHint.
  ///
  /// In es, this message translates to:
  /// **'Elige el tipo y pulsa Generar.'**
  String get aiIdleHint;

  /// No description provided for @aiNoModel.
  ///
  /// In es, this message translates to:
  /// **'Los modelos Magenta no están instalados: se usará el generador interno.'**
  String get aiNoModel;

  /// No description provided for @aiProviderLabel.
  ///
  /// In es, this message translates to:
  /// **'Motor'**
  String get aiProviderLabel;

  /// No description provided for @aiKeyLabel.
  ///
  /// In es, this message translates to:
  /// **'Tonalidad'**
  String get aiKeyLabel;

  /// No description provided for @aiChordsLabel.
  ///
  /// In es, this message translates to:
  /// **'Acordes'**
  String get aiChordsLabel;

  /// No description provided for @aiNotesLabel.
  ///
  /// In es, this message translates to:
  /// **'Notas'**
  String get aiNotesLabel;

  /// No description provided for @aiPromptUnderstood.
  ///
  /// In es, this message translates to:
  /// **'Interpretación: {text}'**
  String aiPromptUnderstood(String text);

  /// No description provided for @aiFailed.
  ///
  /// In es, this message translates to:
  /// **'No se pudo generar: {error}'**
  String aiFailed(String error);

  /// No description provided for @aiBusy.
  ///
  /// In es, this message translates to:
  /// **'Ya hay una generación en curso'**
  String get aiBusy;

  /// No description provided for @aiApplied.
  ///
  /// In es, this message translates to:
  /// **'Clip generado aplicado'**
  String get aiApplied;

  /// No description provided for @arrangerToolbarButton.
  ///
  /// In es, this message translates to:
  /// **'Arreglo'**
  String get arrangerToolbarButton;

  /// No description provided for @arrangerToolbarTooltip.
  ///
  /// In es, this message translates to:
  /// **'Crear un arreglo de varias pistas con IA'**
  String get arrangerToolbarTooltip;

  /// No description provided for @arrangerTitle.
  ///
  /// In es, this message translates to:
  /// **'Arreglista IA'**
  String get arrangerTitle;

  /// No description provided for @arrangerSubtitle.
  ///
  /// In es, this message translates to:
  /// **'Compón varias pistas a la vez con un modelo externo'**
  String get arrangerSubtitle;

  /// No description provided for @arrangerBrief.
  ///
  /// In es, this message translates to:
  /// **'¿Qué quieres crear?'**
  String get arrangerBrief;

  /// No description provided for @arrangerBriefHint.
  ///
  /// In es, this message translates to:
  /// **'p. ej. house orgánico de 16 compases: batería con groove, bajo con movimiento, pads cálidos y un lead sencillo'**
  String get arrangerBriefHint;

  /// No description provided for @arrangerPrivacyHint.
  ///
  /// In es, this message translates to:
  /// **'Solo se envía el contexto resumido (pistas, acordes y fragmentos MIDI) al servidor que configures; el audio no sale del equipo.'**
  String get arrangerPrivacyHint;

  /// No description provided for @arrangerBars.
  ///
  /// In es, this message translates to:
  /// **'Compases'**
  String get arrangerBars;

  /// No description provided for @arrangerBarsCustom.
  ///
  /// In es, this message translates to:
  /// **'Otro'**
  String get arrangerBarsCustom;

  /// No description provided for @arrangerBarsRange.
  ///
  /// In es, this message translates to:
  /// **'1–64'**
  String get arrangerBarsRange;

  /// No description provided for @arrangerBarsInvalid.
  ///
  /// In es, this message translates to:
  /// **'Introduce un número entre 1 y 64.'**
  String get arrangerBarsInvalid;

  /// No description provided for @arrangerStartBeginning.
  ///
  /// In es, this message translates to:
  /// **'Desde el inicio del proyecto'**
  String get arrangerStartBeginning;

  /// No description provided for @arrangerStartAtBar.
  ///
  /// In es, this message translates to:
  /// **'Desde el compás {bar}'**
  String arrangerStartAtBar(int bar);

  /// No description provided for @arrangerNoKey.
  ///
  /// In es, this message translates to:
  /// **'Configura una clave de API en Ajustes de IA, o usa un servidor local.'**
  String get arrangerNoKey;

  /// No description provided for @arrangerSettings.
  ///
  /// In es, this message translates to:
  /// **'Ajustes de IA'**
  String get arrangerSettings;

  /// No description provided for @arrangerThinking.
  ///
  /// In es, this message translates to:
  /// **'El modelo está componiendo…'**
  String get arrangerThinking;

  /// No description provided for @arrangerAnalyzing.
  ///
  /// In es, this message translates to:
  /// **'Analizando el brief e investigando el estilo…'**
  String get arrangerAnalyzing;

  /// No description provided for @arrangerThinkingHint.
  ///
  /// In es, this message translates to:
  /// **'El análisis del brief y el arreglo pueden tardar varios minutos. El proyecto no cambia hasta que apliques.'**
  String get arrangerThinkingHint;

  /// No description provided for @arrangerRefining.
  ///
  /// In es, this message translates to:
  /// **'Refinando la propuesta…'**
  String get arrangerRefining;

  /// No description provided for @arrangerCancelRequest.
  ///
  /// In es, this message translates to:
  /// **'Cancelar petición'**
  String get arrangerCancelRequest;

  /// No description provided for @arrangerCancelling.
  ///
  /// In es, this message translates to:
  /// **'Cancelando…'**
  String get arrangerCancelling;

  /// No description provided for @arrangerClose.
  ///
  /// In es, this message translates to:
  /// **'Cerrar'**
  String get arrangerClose;

  /// No description provided for @arrangerGenerate.
  ///
  /// In es, this message translates to:
  /// **'Crear arreglo'**
  String get arrangerGenerate;

  /// No description provided for @arrangerCancel.
  ///
  /// In es, this message translates to:
  /// **'Cancelar'**
  String get arrangerCancel;

  /// No description provided for @arrangerDiscard.
  ///
  /// In es, this message translates to:
  /// **'Descartar'**
  String get arrangerDiscard;

  /// No description provided for @arrangerApply.
  ///
  /// In es, this message translates to:
  /// **'Aplicar arreglo'**
  String get arrangerApply;

  /// No description provided for @arrangerApplyFailed.
  ///
  /// In es, this message translates to:
  /// **'No se pudo aplicar: {error}'**
  String arrangerApplyFailed(String error);

  /// No description provided for @arrangerGenerationFailed.
  ///
  /// In es, this message translates to:
  /// **'No se pudo generar: {error}'**
  String arrangerGenerationFailed(String error);

  /// No description provided for @arrangerProposal.
  ///
  /// In es, this message translates to:
  /// **'Propuesta'**
  String get arrangerProposal;

  /// No description provided for @arrangerSummary.
  ///
  /// In es, this message translates to:
  /// **'{newTracks} nuevas · {reusedTracks} reutilizadas · {clips} clips · {notes} notas'**
  String arrangerSummary(int newTracks, int reusedTracks, int clips, int notes);

  /// No description provided for @arrangerPreviewHint.
  ///
  /// In es, this message translates to:
  /// **'Al aplicarla se crea una sola entrada de deshacer.'**
  String get arrangerPreviewHint;

  /// No description provided for @arrangerRefineHint.
  ///
  /// In es, this message translates to:
  /// **'Qué mejorar (opcional)'**
  String get arrangerRefineHint;

  /// No description provided for @arrangerRefineDefault.
  ///
  /// In es, this message translates to:
  /// **'Mejora el groove, la conducción de voces y el contraste entre secciones.'**
  String get arrangerRefineDefault;

  /// No description provided for @arrangerRefine.
  ///
  /// In es, this message translates to:
  /// **'Refinar'**
  String get arrangerRefine;

  /// No description provided for @arrangerRoleTrack.
  ///
  /// In es, this message translates to:
  /// **'pista'**
  String get arrangerRoleTrack;

  /// No description provided for @arrangerInstrumentDefault.
  ///
  /// In es, this message translates to:
  /// **'instrumento del proyecto'**
  String get arrangerInstrumentDefault;

  /// No description provided for @arrangerExistingTrack.
  ///
  /// In es, this message translates to:
  /// **'Existente'**
  String get arrangerExistingTrack;

  /// No description provided for @arrangerNewTrack.
  ///
  /// In es, this message translates to:
  /// **'Nueva'**
  String get arrangerNewTrack;

  /// No description provided for @arrangerTrackStats.
  ///
  /// In es, this message translates to:
  /// **'{clips} clips · {notes} notas'**
  String arrangerTrackStats(int clips, int notes);

  /// No description provided for @arrangerSettingsTitle.
  ///
  /// In es, this message translates to:
  /// **'Ajustes de IA'**
  String get arrangerSettingsTitle;

  /// No description provided for @arrangerSettingsHint.
  ///
  /// In es, this message translates to:
  /// **'Compatible con OpenAI, OpenRouter, LM Studio, Ollama y servidores locales similares.'**
  String get arrangerSettingsHint;

  /// No description provided for @arrangerBaseUrl.
  ///
  /// In es, this message translates to:
  /// **'URL del servidor'**
  String get arrangerBaseUrl;

  /// No description provided for @arrangerModel.
  ///
  /// In es, this message translates to:
  /// **'Modelo'**
  String get arrangerModel;

  /// No description provided for @arrangerApiKey.
  ///
  /// In es, this message translates to:
  /// **'Clave de API'**
  String get arrangerApiKey;

  /// No description provided for @arrangerApiKeyHint.
  ///
  /// In es, this message translates to:
  /// **'Se guarda solo en este equipo'**
  String get arrangerApiKeyHint;

  /// No description provided for @arrangerApiKeyKept.
  ///
  /// In es, this message translates to:
  /// **'Déjala vacía para conservar la clave actual'**
  String get arrangerApiKeyKept;

  /// No description provided for @arrangerApiKeyPresent.
  ///
  /// In es, this message translates to:
  /// **'Clave configurada'**
  String get arrangerApiKeyPresent;

  /// No description provided for @arrangerApiKeyMissing.
  ///
  /// In es, this message translates to:
  /// **'Sin clave'**
  String get arrangerApiKeyMissing;

  /// No description provided for @arrangerLocalNoKey.
  ///
  /// In es, this message translates to:
  /// **'Si usas un servidor local, la clave puede estar vacía.'**
  String get arrangerLocalNoKey;

  /// No description provided for @arrangerForgetKey.
  ///
  /// In es, this message translates to:
  /// **'Olvidar clave guardada'**
  String get arrangerForgetKey;

  /// No description provided for @arrangerTemperature.
  ///
  /// In es, this message translates to:
  /// **'Creatividad'**
  String get arrangerTemperature;

  /// No description provided for @arrangerMaxTokens.
  ///
  /// In es, this message translates to:
  /// **'Máximo de tokens'**
  String get arrangerMaxTokens;

  /// No description provided for @arrangerTimeout.
  ///
  /// In es, this message translates to:
  /// **'Tiempo de espera'**
  String get arrangerTimeout;

  /// No description provided for @arrangerTimeoutHint.
  ///
  /// In es, this message translates to:
  /// **'Segundos máximos que se esperará al modelo al generar un arreglo. Súbelo para modelos lentos o servidores locales.'**
  String get arrangerTimeoutHint;

  /// No description provided for @arrangerAnalyzeBrief.
  ///
  /// In es, this message translates to:
  /// **'Analizar el brief antes de arreglar'**
  String get arrangerAnalyzeBrief;

  /// No description provided for @arrangerAnalyzeBriefHelp.
  ///
  /// In es, this message translates to:
  /// **'Hace una primera llamada para investigar estilo, escalas, patrones e instrumentación. Desactívalo en modelos locales lentos para ahorrar una llamada.'**
  String get arrangerAnalyzeBriefHelp;

  /// No description provided for @arrangerAutoRepair.
  ///
  /// In es, this message translates to:
  /// **'Reparar el plan automáticamente'**
  String get arrangerAutoRepair;

  /// No description provided for @arrangerAutoRepairHelp.
  ///
  /// In es, this message translates to:
  /// **'Si el plan no cubre la ventana o tiene notas inválidas, hace una llamada extra para corregirlo. Desactívalo para decidir tú cuándo usar Refinar.'**
  String get arrangerAutoRepairHelp;

  /// No description provided for @arrangerTestConnection.
  ///
  /// In es, this message translates to:
  /// **'Probar conexión'**
  String get arrangerTestConnection;

  /// No description provided for @arrangerTestingConnection.
  ///
  /// In es, this message translates to:
  /// **'Probando…'**
  String get arrangerTestingConnection;

  /// No description provided for @arrangerTestOk.
  ///
  /// In es, this message translates to:
  /// **'Conexión correcta. El modelo ha respondido.'**
  String get arrangerTestOk;

  /// No description provided for @arrangerTestFailed.
  ///
  /// In es, this message translates to:
  /// **'Fallo de conexión: {error}'**
  String arrangerTestFailed(String error);

  /// No description provided for @arrangerKeySecurity.
  ///
  /// In es, this message translates to:
  /// **'La clave se guarda en un archivo aparte con permisos restringidos y nunca se escribe en el proyecto ni en los registros.'**
  String get arrangerKeySecurity;

  /// No description provided for @arrangerInvalidUrl.
  ///
  /// In es, this message translates to:
  /// **'La URL debe empezar por http:// o https:// e incluir un servidor.'**
  String get arrangerInvalidUrl;

  /// No description provided for @arrangerSave.
  ///
  /// In es, this message translates to:
  /// **'Guardar'**
  String get arrangerSave;

  /// No description provided for @arrangerHideKey.
  ///
  /// In es, this message translates to:
  /// **'Ocultar clave'**
  String get arrangerHideKey;

  /// No description provided for @arrangerShowKey.
  ///
  /// In es, this message translates to:
  /// **'Mostrar clave'**
  String get arrangerShowKey;

  /// No description provided for @aiArrangementApplied.
  ///
  /// In es, this message translates to:
  /// **'Arreglo aplicado'**
  String get aiArrangementApplied;

  /// No description provided for @mixToolbarButton.
  ///
  /// In es, this message translates to:
  /// **'Asistente de mezcla'**
  String get mixToolbarButton;

  /// No description provided for @mixToolbarTooltip.
  ///
  /// In es, this message translates to:
  /// **'Analiza y corrige la mezcla'**
  String get mixToolbarTooltip;

  /// No description provided for @mixDialogTitle.
  ///
  /// In es, this message translates to:
  /// **'Asistente de mezcla'**
  String get mixDialogTitle;

  /// No description provided for @mixPromptLabel.
  ///
  /// In es, this message translates to:
  /// **'¿Cómo debería sonar la mezcla?'**
  String get mixPromptLabel;

  /// No description provided for @mixPromptHint.
  ///
  /// In es, this message translates to:
  /// **'p. ej. -14 LUFS, -1 dBTP, pop, suave, solo máster'**
  String get mixPromptHint;

  /// No description provided for @mixMasterOnly.
  ///
  /// In es, this message translates to:
  /// **'Solo bus máster'**
  String get mixMasterOnly;

  /// No description provided for @mixAnalyze.
  ///
  /// In es, this message translates to:
  /// **'Analizar mezcla'**
  String get mixAnalyze;

  /// No description provided for @mixAnalyzing.
  ///
  /// In es, this message translates to:
  /// **'Analizando la mezcla…'**
  String get mixAnalyzing;

  /// No description provided for @mixApplyAll.
  ///
  /// In es, this message translates to:
  /// **'Aplicar todas las correcciones'**
  String get mixApplyAll;

  /// No description provided for @mixApplyIssue.
  ///
  /// In es, this message translates to:
  /// **'Aplicar'**
  String get mixApplyIssue;

  /// No description provided for @mixNoIssues.
  ///
  /// In es, this message translates to:
  /// **'No se han encontrado problemas'**
  String get mixNoIssues;

  /// No description provided for @mixIssues.
  ///
  /// In es, this message translates to:
  /// **'Problemas'**
  String get mixIssues;

  /// No description provided for @mixPlan.
  ///
  /// In es, this message translates to:
  /// **'Plan de correcciones'**
  String get mixPlan;

  /// No description provided for @mixTargets.
  ///
  /// In es, this message translates to:
  /// **'Objetivos'**
  String get mixTargets;

  /// No description provided for @mixMaster.
  ///
  /// In es, this message translates to:
  /// **'Máster'**
  String get mixMaster;

  /// No description provided for @mixApplied.
  ///
  /// In es, this message translates to:
  /// **'Correcciones aplicadas'**
  String get mixApplied;

  /// No description provided for @mixBusy.
  ///
  /// In es, this message translates to:
  /// **'Ya hay un análisis de mezcla en curso'**
  String get mixBusy;

  /// No description provided for @mixFailed.
  ///
  /// In es, this message translates to:
  /// **'Error al analizar la mezcla'**
  String get mixFailed;

  /// No description provided for @mixClose.
  ///
  /// In es, this message translates to:
  /// **'Cerrar'**
  String get mixClose;

  /// No description provided for @mixRetry.
  ///
  /// In es, this message translates to:
  /// **'Analizar de nuevo'**
  String get mixRetry;

  /// No description provided for @mixProjectEmpty.
  ///
  /// In es, this message translates to:
  /// **'Añade pistas antes de analizar la mezcla'**
  String get mixProjectEmpty;

  /// No description provided for @mixLoudness.
  ///
  /// In es, this message translates to:
  /// **'Sonoridad'**
  String get mixLoudness;

  /// No description provided for @mixTruePeak.
  ///
  /// In es, this message translates to:
  /// **'Pico real'**
  String get mixTruePeak;

  /// No description provided for @mixProfile.
  ///
  /// In es, this message translates to:
  /// **'Balance'**
  String get mixProfile;

  /// No description provided for @mixSeverityHigh.
  ///
  /// In es, this message translates to:
  /// **'Alta'**
  String get mixSeverityHigh;

  /// No description provided for @mixSeverityMedium.
  ///
  /// In es, this message translates to:
  /// **'Media'**
  String get mixSeverityMedium;

  /// No description provided for @mixSeverityLow.
  ///
  /// In es, this message translates to:
  /// **'Baja'**
  String get mixSeverityLow;

  /// No description provided for @mixNoMoves.
  ///
  /// In es, this message translates to:
  /// **'Sin corrección automática'**
  String get mixNoMoves;

  /// No description provided for @aiGenerateClip.
  ///
  /// In es, this message translates to:
  /// **'Generar con IA…'**
  String get aiGenerateClip;

  /// No description provided for @aiRegenerateClip.
  ///
  /// In es, this message translates to:
  /// **'Regenerar con IA…'**
  String get aiRegenerateClip;

  /// No description provided for @aiGenerateAtPlayhead.
  ///
  /// In es, this message translates to:
  /// **'Generar clip con IA…'**
  String get aiGenerateAtPlayhead;

  /// No description provided for @aiToolbarButton.
  ///
  /// In es, this message translates to:
  /// **'IA'**
  String get aiToolbarButton;

  /// No description provided for @aiToolbarTooltip.
  ///
  /// In es, this message translates to:
  /// **'Generar un clip con IA en la pista de instrumento seleccionada'**
  String get aiToolbarTooltip;

  /// No description provided for @aiNoInstrumentTrack.
  ///
  /// In es, this message translates to:
  /// **'Crea o selecciona una pista de instrumento para generar con IA.'**
  String get aiNoInstrumentTrack;

  /// No description provided for @prefSectionDebug.
  ///
  /// In es, this message translates to:
  /// **'Depuración'**
  String get prefSectionDebug;

  /// No description provided for @prefDebugMode.
  ///
  /// In es, this message translates to:
  /// **'Modo debug'**
  String get prefDebugMode;

  /// No description provided for @prefDebugModeHelp.
  ///
  /// In es, this message translates to:
  /// **'Muestra el botón Debug en la barra superior y registra la actividad de la app, incluidos los prompts de Arreglo IA.'**
  String get prefDebugModeHelp;

  /// No description provided for @debugConsoleTitle.
  ///
  /// In es, this message translates to:
  /// **'Consola de depuración'**
  String get debugConsoleTitle;

  /// No description provided for @debugConsoleLive.
  ///
  /// In es, this message translates to:
  /// **'En vivo'**
  String get debugConsoleLive;

  /// No description provided for @debugConsolePaused.
  ///
  /// In es, this message translates to:
  /// **'Pausada'**
  String get debugConsolePaused;

  /// No description provided for @debugConsolePause.
  ///
  /// In es, this message translates to:
  /// **'Pausar'**
  String get debugConsolePause;

  /// No description provided for @debugConsoleResume.
  ///
  /// In es, this message translates to:
  /// **'Reanudar'**
  String get debugConsoleResume;

  /// No description provided for @debugConsoleClear.
  ///
  /// In es, this message translates to:
  /// **'Limpiar'**
  String get debugConsoleClear;

  /// No description provided for @debugConsoleCopy.
  ///
  /// In es, this message translates to:
  /// **'Copiar'**
  String get debugConsoleCopy;

  /// No description provided for @debugConsoleEmpty.
  ///
  /// In es, this message translates to:
  /// **'Sin actividad todavía. Ejecuta Arreglo IA para ver los prompts enviados y recibidos.'**
  String get debugConsoleEmpty;

  /// No description provided for @prefSectionRemote.
  ///
  /// In es, this message translates to:
  /// **'Control remoto'**
  String get prefSectionRemote;

  /// No description provided for @prefRemoteEnable.
  ///
  /// In es, this message translates to:
  /// **'Activar control remoto por LAN'**
  String get prefRemoteEnable;

  /// No description provided for @prefRemotePort.
  ///
  /// In es, this message translates to:
  /// **'Puerto'**
  String get prefRemotePort;

  /// No description provided for @prefRemoteCode.
  ///
  /// In es, this message translates to:
  /// **'Código de emparejamiento'**
  String get prefRemoteCode;

  /// No description provided for @prefRemoteCopy.
  ///
  /// In es, this message translates to:
  /// **'Copiar'**
  String get prefRemoteCopy;

  /// No description provided for @prefRemoteCopied.
  ///
  /// In es, this message translates to:
  /// **'Código copiado'**
  String get prefRemoteCopied;

  /// No description provided for @prefRemoteNewCode.
  ///
  /// In es, this message translates to:
  /// **'Nuevo código'**
  String get prefRemoteNewCode;

  /// No description provided for @prefRemoteAddress.
  ///
  /// In es, this message translates to:
  /// **'Dirección'**
  String get prefRemoteAddress;

  /// No description provided for @prefRemoteClients.
  ///
  /// In es, this message translates to:
  /// **'{count} cliente(s) conectado(s)'**
  String prefRemoteClients(int count);

  /// No description provided for @prefRemoteRunning.
  ///
  /// In es, this message translates to:
  /// **'Servidor activo en el puerto {port}'**
  String prefRemoteRunning(int port);

  /// No description provided for @prefRemoteStopped.
  ///
  /// In es, this message translates to:
  /// **'Servidor detenido'**
  String get prefRemoteStopped;

  /// No description provided for @prefRemoteWarning.
  ///
  /// In es, this message translates to:
  /// **'Cualquiera en tu red local que tenga el código puede controlar esta DAW.'**
  String get prefRemoteWarning;

  /// No description provided for @prefRemoteError.
  ///
  /// In es, this message translates to:
  /// **'No se pudo iniciar: {error}'**
  String prefRemoteError(String error);

  /// No description provided for @prefRemoteHelp.
  ///
  /// In es, this message translates to:
  /// **'Abre la app remota y escribe esta dirección y el código.'**
  String get prefRemoteHelp;

  /// No description provided for @prefNavAudio.
  ///
  /// In es, this message translates to:
  /// **'Audio'**
  String get prefNavAudio;

  /// No description provided for @prefNavPlugins.
  ///
  /// In es, this message translates to:
  /// **'Plugins'**
  String get prefNavPlugins;

  /// No description provided for @prefNavMidi.
  ///
  /// In es, this message translates to:
  /// **'MIDI'**
  String get prefNavMidi;

  /// No description provided for @prefNavRemote.
  ///
  /// In es, this message translates to:
  /// **'Control remoto'**
  String get prefNavRemote;

  /// No description provided for @prefNavInterface.
  ///
  /// In es, this message translates to:
  /// **'Interfaz'**
  String get prefNavInterface;

  /// No description provided for @prefNavShortcuts.
  ///
  /// In es, this message translates to:
  /// **'Atajos'**
  String get prefNavShortcuts;

  /// No description provided for @prefNavVersion.
  ///
  /// In es, this message translates to:
  /// **'Versión'**
  String get prefNavVersion;

  /// No description provided for @prefAudioIntro.
  ///
  /// In es, this message translates to:
  /// **'Salida, entrada y rendimiento del motor de audio.'**
  String get prefAudioIntro;

  /// No description provided for @prefPluginsIntro.
  ///
  /// In es, this message translates to:
  /// **'Biblioteca de plugins y carpetas que indexa el motor.'**
  String get prefPluginsIntro;

  /// No description provided for @prefMidiIntro.
  ///
  /// In es, this message translates to:
  /// **'Dispositivo de entrada y compensación de latencia.'**
  String get prefMidiIntro;

  /// No description provided for @prefRemoteIntro.
  ///
  /// In es, this message translates to:
  /// **'Controla la DAW desde otro dispositivo de tu red local.'**
  String get prefRemoteIntro;

  /// No description provided for @prefInterfaceIntro.
  ///
  /// In es, this message translates to:
  /// **'Tema, idioma de la interfaz y opciones de desarrollo.'**
  String get prefInterfaceIntro;

  /// No description provided for @prefShortcutsIntro.
  ///
  /// In es, this message translates to:
  /// **'Consulta y cambia las combinaciones de teclado de la app.'**
  String get prefShortcutsIntro;

  /// No description provided for @prefVersionIntro.
  ///
  /// In es, this message translates to:
  /// **'Información de la versión instalada.'**
  String get prefVersionIntro;

  /// No description provided for @prefSectionAudio.
  ///
  /// In es, this message translates to:
  /// **'Dispositivo de audio'**
  String get prefSectionAudio;

  /// No description provided for @prefPluginsStatus.
  ///
  /// In es, this message translates to:
  /// **'{count} plugins indexados'**
  String prefPluginsStatus(int count);

  /// No description provided for @prefPluginsScanning.
  ///
  /// In es, this message translates to:
  /// **'Escaneando la biblioteca…'**
  String get prefPluginsScanning;

  /// No description provided for @prefPluginsRescan.
  ///
  /// In es, this message translates to:
  /// **'Re-escanear plugins'**
  String get prefPluginsRescan;

  /// No description provided for @prefPluginsScanHint.
  ///
  /// In es, this message translates to:
  /// **'El escaneo se ejecuta en segundo plano; la lista se actualiza al terminar.'**
  String get prefPluginsScanHint;

  /// No description provided for @prefPluginsIndexedDirs.
  ///
  /// In es, this message translates to:
  /// **'Directorios indexados'**
  String get prefPluginsIndexedDirs;

  /// No description provided for @prefPluginsAddDir.
  ///
  /// In es, this message translates to:
  /// **'Añadir carpeta'**
  String get prefPluginsAddDir;

  /// No description provided for @prefPluginsAddDirTitle.
  ///
  /// In es, this message translates to:
  /// **'Añadir directorio de plugins'**
  String get prefPluginsAddDirTitle;

  /// No description provided for @prefPluginsAddDirHelp.
  ///
  /// In es, this message translates to:
  /// **'Escribe una ruta absoluta que contenga plugins VST3. Puedes usar ~ para tu carpeta personal. La carpeta se creará si no existe.'**
  String get prefPluginsAddDirHelp;

  /// No description provided for @prefPluginsAddDirHint.
  ///
  /// In es, this message translates to:
  /// **'Ruta absoluta o ~/VST3'**
  String get prefPluginsAddDirHint;

  /// No description provided for @prefPluginsRemoveDir.
  ///
  /// In es, this message translates to:
  /// **'Quitar carpeta'**
  String get prefPluginsRemoveDir;

  /// No description provided for @prefPluginsRestoreDefaults.
  ///
  /// In es, this message translates to:
  /// **'Restaurar predeterminados'**
  String get prefPluginsRestoreDefaults;

  /// No description provided for @prefPluginsDirsChanged.
  ///
  /// In es, this message translates to:
  /// **'Cambios guardados. Pulsa Re-escanear para actualizar la biblioteca.'**
  String get prefPluginsDirsChanged;

  /// No description provided for @prefPluginsDataDir.
  ///
  /// In es, this message translates to:
  /// **'Los ajustes se guardan en {path}'**
  String prefPluginsDataDir(String path);

  /// No description provided for @prefPluginsPathEmpty.
  ///
  /// In es, this message translates to:
  /// **'Escribe una ruta.'**
  String get prefPluginsPathEmpty;

  /// No description provided for @prefPluginsDirsHelp.
  ///
  /// In es, this message translates to:
  /// **'Copia aquí los plugins VST3 (.vst3). El motor recorre estas carpetas y registra lo que encuentra.'**
  String get prefPluginsDirsHelp;

  /// No description provided for @prefPluginsDirExists.
  ///
  /// In es, this message translates to:
  /// **'Disponible'**
  String get prefPluginsDirExists;

  /// No description provided for @prefPluginsDirMissing.
  ///
  /// In es, this message translates to:
  /// **'No existe'**
  String get prefPluginsDirMissing;

  /// No description provided for @prefPluginsNoDirectories.
  ///
  /// In es, this message translates to:
  /// **'No se han encontrado rutas de búsqueda para este sistema.'**
  String get prefPluginsNoDirectories;

  /// No description provided for @prefPluginsAuNote.
  ///
  /// In es, this message translates to:
  /// **'En macOS los AudioUnit se detectan desde el registro del sistema, no por carpeta.'**
  String get prefPluginsAuNote;

  /// No description provided for @prefPluginsEmpty.
  ///
  /// In es, this message translates to:
  /// **'Todavía no hay plugins indexados. Pulsa Re-escanear para buscar en las carpetas.'**
  String get prefPluginsEmpty;

  /// No description provided for @prefMidiScanHint.
  ///
  /// In es, this message translates to:
  /// **'Los dispositivos MIDI se detectan automáticamente al conectarlos.'**
  String get prefMidiScanHint;

  /// No description provided for @prefLanguageHelp.
  ///
  /// In es, this message translates to:
  /// **'El cambio se aplica al instante a todas las ventanas.'**
  String get prefLanguageHelp;

  /// No description provided for @prefShortcutsTitle.
  ///
  /// In es, this message translates to:
  /// **'Atajos de teclado'**
  String get prefShortcutsTitle;

  /// No description provided for @prefShortcutsHint.
  ///
  /// In es, this message translates to:
  /// **'Haz clic en una combinación para cambiarla. Los modificadores del ratón (como el que desactiva el snap) no se editan aquí.'**
  String get prefShortcutsHint;

  /// No description provided for @prefShortcutEdit.
  ///
  /// In es, this message translates to:
  /// **'Cambiar atajo'**
  String get prefShortcutEdit;

  /// No description provided for @prefShortcutReset.
  ///
  /// In es, this message translates to:
  /// **'Restablecer atajo'**
  String get prefShortcutReset;

  /// No description provided for @prefShortcutResetAll.
  ///
  /// In es, this message translates to:
  /// **'Restablecer todos'**
  String get prefShortcutResetAll;

  /// No description provided for @prefShortcutDialogTitle.
  ///
  /// In es, this message translates to:
  /// **'Nuevo atajo'**
  String get prefShortcutDialogTitle;

  /// No description provided for @prefShortcutPressKeys.
  ///
  /// In es, this message translates to:
  /// **'Pulsa la combinación de teclas…'**
  String get prefShortcutPressKeys;

  /// No description provided for @prefShortcutConflict.
  ///
  /// In es, this message translates to:
  /// **'Esa combinación ya está asignada a «{action}».'**
  String prefShortcutConflict(String action);

  /// No description provided for @prefShortcutSaveProject.
  ///
  /// In es, this message translates to:
  /// **'Guardar proyecto'**
  String get prefShortcutSaveProject;

  /// No description provided for @prefShortcutOpenProject.
  ///
  /// In es, this message translates to:
  /// **'Abrir proyecto'**
  String get prefShortcutOpenProject;

  /// No description provided for @prefShortcutNewProject.
  ///
  /// In es, this message translates to:
  /// **'Nuevo proyecto'**
  String get prefShortcutNewProject;

  /// No description provided for @prefShortcutCopyClip.
  ///
  /// In es, this message translates to:
  /// **'Copiar clip'**
  String get prefShortcutCopyClip;

  /// No description provided for @prefShortcutPasteClip.
  ///
  /// In es, this message translates to:
  /// **'Pegar clip'**
  String get prefShortcutPasteClip;

  /// No description provided for @prefShortcutPlayPause.
  ///
  /// In es, this message translates to:
  /// **'Reproducir / pausar'**
  String get prefShortcutPlayPause;

  /// No description provided for @prefShortcutRecord.
  ///
  /// In es, this message translates to:
  /// **'Grabar'**
  String get prefShortcutRecord;

  /// No description provided for @prefShortcutSelectAllClips.
  ///
  /// In es, this message translates to:
  /// **'Seleccionar todos los clips'**
  String get prefShortcutSelectAllClips;

  /// No description provided for @prefShortcutClearSelection.
  ///
  /// In es, this message translates to:
  /// **'Quitar selección'**
  String get prefShortcutClearSelection;

  /// No description provided for @prefShortcutDeleteSelection.
  ///
  /// In es, this message translates to:
  /// **'Borrar selección'**
  String get prefShortcutDeleteSelection;

  /// No description provided for @prefShortcutSplitClip.
  ///
  /// In es, this message translates to:
  /// **'Dividir clip en el playhead'**
  String get prefShortcutSplitClip;

  /// No description provided for @prefShortcutKeySpace.
  ///
  /// In es, this message translates to:
  /// **'Espacio'**
  String get prefShortcutKeySpace;

  /// No description provided for @prefShortcutKeyDelete.
  ///
  /// In es, this message translates to:
  /// **'Supr'**
  String get prefShortcutKeyDelete;

  /// No description provided for @appMenuPerformance.
  ///
  /// In es, this message translates to:
  /// **'Interpretación (MiniLab 3)'**
  String get appMenuPerformance;

  /// No description provided for @performanceTitle.
  ///
  /// In es, this message translates to:
  /// **'Interpretación'**
  String get performanceTitle;

  /// No description provided for @performanceSubtitle.
  ///
  /// In es, this message translates to:
  /// **'Control por hardware de la pista seleccionada'**
  String get performanceSubtitle;

  /// No description provided for @performanceTrack.
  ///
  /// In es, this message translates to:
  /// **'Pista'**
  String get performanceTrack;

  /// No description provided for @performanceDevice.
  ///
  /// In es, this message translates to:
  /// **'Dispositivo'**
  String get performanceDevice;

  /// No description provided for @performanceSoftTakeover.
  ///
  /// In es, this message translates to:
  /// **'Captura suave'**
  String get performanceSoftTakeover;

  /// No description provided for @performanceRelative.
  ///
  /// In es, this message translates to:
  /// **'Encoders relativos'**
  String get performanceRelative;

  /// No description provided for @performanceLearn.
  ///
  /// In es, this message translates to:
  /// **'Aprender'**
  String get performanceLearn;

  /// No description provided for @performanceLearning.
  ///
  /// In es, this message translates to:
  /// **'Mueve un control…'**
  String get performanceLearning;

  /// No description provided for @performanceCancelLearn.
  ///
  /// In es, this message translates to:
  /// **'Cancelar'**
  String get performanceCancelLearn;

  /// No description provided for @performanceNoTrack.
  ///
  /// In es, this message translates to:
  /// **'Selecciona o crea una pista'**
  String get performanceNoTrack;

  /// No description provided for @performanceNoDevice.
  ///
  /// In es, this message translates to:
  /// **'Esta pista no tiene un dispositivo automatizable'**
  String get performanceNoDevice;

  /// No description provided for @performanceEncoder.
  ///
  /// In es, this message translates to:
  /// **'ENC'**
  String get performanceEncoder;

  /// No description provided for @performanceFader.
  ///
  /// In es, this message translates to:
  /// **'FADER'**
  String get performanceFader;

  /// No description provided for @performanceTrackVolume.
  ///
  /// In es, this message translates to:
  /// **'Volumen de pista'**
  String get performanceTrackVolume;

  /// No description provided for @performanceTrackPan.
  ///
  /// In es, this message translates to:
  /// **'Pan de pista'**
  String get performanceTrackPan;

  /// No description provided for @performanceMasterVolume.
  ///
  /// In es, this message translates to:
  /// **'Volumen master'**
  String get performanceMasterVolume;

  /// No description provided for @performanceNoParameter.
  ///
  /// In es, this message translates to:
  /// **'Sin parámetro'**
  String get performanceNoParameter;

  /// No description provided for @performanceInput.
  ///
  /// In es, this message translates to:
  /// **'Entrada MIDI'**
  String get performanceInput;

  /// No description provided for @performanceNoInput.
  ///
  /// In es, this message translates to:
  /// **'Sin entrada MIDI'**
  String get performanceNoInput;

  /// No description provided for @performanceHintCatch.
  ///
  /// In es, this message translates to:
  /// **'Mueve un knob o fader. Engancha cuando alcanza el valor actual.'**
  String get performanceHintCatch;

  /// No description provided for @performanceHintLearn.
  ///
  /// In es, this message translates to:
  /// **'Pulsa el icono de objetivo en un control y muévelo para reasignar su CC.'**
  String get performanceHintLearn;

  /// No description provided for @performanceActions.
  ///
  /// In es, this message translates to:
  /// **'Transporte y acciones'**
  String get performanceActions;

  /// No description provided for @performanceActionHint.
  ///
  /// In es, this message translates to:
  /// **'Pulsa el icono de objetivo y después un pad o botón.'**
  String get performanceActionHint;

  /// No description provided for @performanceActionUnassigned.
  ///
  /// In es, this message translates to:
  /// **'Sin asignar'**
  String get performanceActionUnassigned;

  /// No description provided for @performanceActionClear.
  ///
  /// In es, this message translates to:
  /// **'Borrar disparador'**
  String get performanceActionClear;

  /// No description provided for @performanceLearningAction.
  ///
  /// In es, this message translates to:
  /// **'Pulsa un pad o botón…'**
  String get performanceLearningAction;

  /// No description provided for @performanceTapTempo.
  ///
  /// In es, this message translates to:
  /// **'Tap tempo'**
  String get performanceTapTempo;

  /// No description provided for @performanceClose.
  ///
  /// In es, this message translates to:
  /// **'Cerrar'**
  String get performanceClose;

  /// No description provided for @performanceParamCount.
  ///
  /// In es, this message translates to:
  /// **'{count} parámetros'**
  String performanceParamCount(int count);

  /// No description provided for @performanceCatch.
  ///
  /// In es, this message translates to:
  /// **'CAPTURA'**
  String get performanceCatch;

  /// No description provided for @performanceMidiActivity.
  ///
  /// In es, this message translates to:
  /// **'Actividad MIDI'**
  String get performanceMidiActivity;

  /// No description provided for @performanceGenericController.
  ///
  /// In es, this message translates to:
  /// **'Controlador genérico'**
  String get performanceGenericController;

  /// No description provided for @performanceMiniLab.
  ///
  /// In es, this message translates to:
  /// **'MiniLab 3'**
  String get performanceMiniLab;

  /// No description provided for @brainDialogTitle.
  ///
  /// In es, this message translates to:
  /// **'Studio Brain (IA local)'**
  String get brainDialogTitle;

  /// No description provided for @brainLocalBadge.
  ///
  /// In es, this message translates to:
  /// **'Sin LLM · offline'**
  String get brainLocalBadge;

  /// No description provided for @brainTaskCompose.
  ///
  /// In es, this message translates to:
  /// **'Componer desde cero'**
  String get brainTaskCompose;

  /// No description provided for @brainTaskExtend.
  ///
  /// In es, this message translates to:
  /// **'Ampliar'**
  String get brainTaskExtend;

  /// No description provided for @brainTaskComplement.
  ///
  /// In es, this message translates to:
  /// **'Completar'**
  String get brainTaskComplement;

  /// No description provided for @brainTaskFix.
  ///
  /// In es, this message translates to:
  /// **'Corregir'**
  String get brainTaskFix;

  /// No description provided for @brainPromptHint.
  ///
  /// In es, this message translates to:
  /// **'Describe lo que quieres: \"trap oscuro con 808\", \"pop alegre para radio\", \"banda sonora épica\"…'**
  String get brainPromptHint;

  /// No description provided for @brainStyleLabel.
  ///
  /// In es, this message translates to:
  /// **'Estilo:'**
  String get brainStyleLabel;

  /// No description provided for @brainStyleAuto.
  ///
  /// In es, this message translates to:
  /// **'Auto (del prompt)'**
  String get brainStyleAuto;

  /// No description provided for @brainSeedLabel.
  ///
  /// In es, this message translates to:
  /// **'Semilla:'**
  String get brainSeedLabel;

  /// No description provided for @brainPrivacyNote.
  ///
  /// In es, this message translates to:
  /// **'100% local · nada sale de tu equipo'**
  String get brainPrivacyNote;

  /// No description provided for @brainReplacesTrack.
  ///
  /// In es, this message translates to:
  /// **'reemplaza contenido'**
  String get brainReplacesTrack;

  /// No description provided for @brainFeedbackQuestion.
  ///
  /// In es, this message translates to:
  /// **'¿Te sirvió el plan?'**
  String get brainFeedbackQuestion;

  /// No description provided for @brainFeedbackUpTooltip.
  ///
  /// In es, this message translates to:
  /// **'Bien — aprender de esto'**
  String get brainFeedbackUpTooltip;

  /// No description provided for @brainFeedbackDownTooltip.
  ///
  /// In es, this message translates to:
  /// **'No — evitar esta dirección'**
  String get brainFeedbackDownTooltip;

  /// No description provided for @brainFeedbackNote.
  ///
  /// In es, this message translates to:
  /// **'tu feedback ajusta las generaciones futuras (fichero local)'**
  String get brainFeedbackNote;

  /// No description provided for @brainClose.
  ///
  /// In es, this message translates to:
  /// **'Cerrar'**
  String get brainClose;

  /// No description provided for @brainApplyButton.
  ///
  /// In es, this message translates to:
  /// **'Aplicar al proyecto'**
  String get brainApplyButton;

  /// No description provided for @brainGenerateButton.
  ///
  /// In es, this message translates to:
  /// **'Generar'**
  String get brainGenerateButton;

  /// No description provided for @brainToolbarButton.
  ///
  /// In es, this message translates to:
  /// **'Brain'**
  String get brainToolbarButton;

  /// No description provided for @brainToolbarTooltip.
  ///
  /// In es, this message translates to:
  /// **'Studio Brain: componer, ampliar, completar o corregir — IA local sin LLM'**
  String get brainToolbarTooltip;

  /// No description provided for @brainMusicVaeButton.
  ///
  /// In es, this message translates to:
  /// **'🎵 Melodía (MusicVAE)'**
  String get brainMusicVaeButton;

  /// No description provided for @agentWelcome.
  ///
  /// In es, this message translates to:
  /// **'¡Hola! Soy tu copiloto de producción. Pídeme componer, ampliar, completar o corregir — veo tu proyecto y los plugins instalados.'**
  String get agentWelcome;

  /// No description provided for @agentInputHint.
  ///
  /// In es, this message translates to:
  /// **'Pídeme lo que quieras para tu proyecto…'**
  String get agentInputHint;

  /// No description provided for @agentToolbarTooltip.
  ///
  /// In es, this message translates to:
  /// **'Studio Brain: copiloto IA vivo para tu proyecto'**
  String get agentToolbarTooltip;
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['en', 'es', 'ja'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {


  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en': return AppLocalizationsEn();
    case 'es': return AppLocalizationsEs();
    case 'ja': return AppLocalizationsJa();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.'
  );
}
