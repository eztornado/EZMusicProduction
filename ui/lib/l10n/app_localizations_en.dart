// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Cadence';

  @override
  String get appNoClip => 'No clip';

  @override
  String get appEngineUnavailable => 'Engine unavailable';

  @override
  String appDylibError(String error) {
    return 'Could not load the engine library: $error\nBuild the engine: cmake --build build (or set CADENCE_ENGINE_DYLIB to its full path)';
  }

  @override
  String get appDylibOk => 'engine ok';

  @override
  String appStatusLine(String tracks, String duration) {
    return '$tracks tracks · $duration s · engine ok';
  }

  @override
  String get appWindowMixer => 'Mixer — EZMusicProduction';

  @override
  String get appWindowPianoRoll => 'Piano roll';

  @override
  String get appWindowAutomation => 'Automation';

  @override
  String get appMenuNew => 'New';

  @override
  String get appMenuOpen => 'Open…';

  @override
  String get appMenuSave => 'Save';

  @override
  String get appMenuExport => 'Export';

  @override
  String get appMenuSounds => 'Sounds';

  @override
  String get appMenuGrid => 'Grid';

  @override
  String get appMenuMixer => 'Mixer';

  @override
  String get appMenuPianoRoll => 'Piano roll';

  @override
  String get appMenuAutomation => 'Auto';

  @override
  String get appMenuPreferences => 'Preferences (audio, MIDI, remote)';

  @override
  String get appMenuRemote => 'Remote control';

  @override
  String get appMenuDebug => 'Debug';

  @override
  String get appMenuDebugTooltip => 'Open the real-time debug console';

  @override
  String get transportTempoTimeSig => 'Tempo and time signature';

  @override
  String get transportTempoHint => 'Tempo (BPM, 20–300)';

  @override
  String get transportTimeSig => 'Time signature';

  @override
  String get transportCancel => 'Cancel';

  @override
  String get transportApply => 'Apply';

  @override
  String get transportRecord => 'Record';

  @override
  String get transportStopRecording => 'Stop recording';

  @override
  String get transportMetronome => 'Metronome';

  @override
  String get transportFinishRecording => 'Finish recording (same as R)';

  @override
  String get transportPlayPause => 'Play / Pause';

  @override
  String get transportStop => 'Stop';

  @override
  String get transportIQ => 'IQ:';

  @override
  String get transportOff => 'Off';

  @override
  String get transportRestartAudio => 'Restart audio (recovers sound if it drops out)';

  @override
  String get transportUndo => 'Undo';

  @override
  String get transportRedo => 'Redo';

  @override
  String get mixerUndock => 'Undock the mixer into its own window';

  @override
  String mixerFxOf(String name) {
    return 'FX for $name';
  }

  @override
  String get mixerMaster => 'Master';

  @override
  String get mixerMasterFx => 'Master FX';

  @override
  String get mixerMinusInf => '-inf';

  @override
  String get timelineSplitAtPlayhead => 'Split at playhead';

  @override
  String get timelineDeleteClip => 'Delete clip';

  @override
  String get timelineTracks => 'Tracks';

  @override
  String get timelineAddTrack => 'Add track';

  @override
  String get timelineImport => 'Import';

  @override
  String get timelineImportPrompt => 'Import audio';

  @override
  String get timelineRename => 'Rename…';

  @override
  String get timelineColor => 'Color…';

  @override
  String get timelineChannel => 'Channel…';

  @override
  String get timelineInputLeft => 'Input: Left';

  @override
  String get timelineInputRight => 'Input: Right';

  @override
  String get timelineCreateMidiClipHere => 'Create MIDI clip here';

  @override
  String get timelineCreateMidiClipAtPlayhead => 'Create MIDI clip at playhead';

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
  String get timelineInternalSynth => 'Synth';

  @override
  String get timelineTrackInstrument => 'Track instrument';

  @override
  String get pianoRollClipUnavailable => 'Clip unavailable';

  @override
  String pianoRollTitle(String name) {
    return 'Piano roll — $name';
  }

  @override
  String get pianoRollHint => 'drag empty: select · drag: move · edge: length · Del: delete';

  @override
  String get pianoRollUndock => 'Undock into its own window';

  @override
  String get pianoRollToolMove => 'Move/resize notes';

  @override
  String get pianoRollToolDraw => 'Draw notes';

  @override
  String get pianoRollToolErase => 'Erase notes';

  @override
  String get pianoRollQuantize => 'QUANTIZE';

  @override
  String get pianoRollSwing => 'Swing';

  @override
  String get pianoRollCatch => 'Catch';

  @override
  String get pianoRollMax => 'Max';

  @override
  String get pianoRollIQ => 'iQ';

  @override
  String get pianoRollReset => 'Reset';

  @override
  String get pianoRollFreeze => 'Freeze';

  @override
  String get automationAddPluginHint => 'Add a plugin to this channel to automate its parameters';

  @override
  String get automationChoosePlugin => 'Choose plugin';

  @override
  String automationParams(String name) {
    return 'Parameters — $name';
  }

  @override
  String get automationCancel => 'Cancel';

  @override
  String get automationTitleNoTrack => 'Automation — select a track';

  @override
  String automationTitle(String name) {
    return 'Automation — $name';
  }

  @override
  String get automationVolume => 'Volume';

  @override
  String get automationPan => 'Pan';

  @override
  String get automationSustain => 'Pedal (sustain CC64)';

  @override
  String get automationAddParamLane => 'Add plugin parameter lane';

  @override
  String get automationHint => 'click: add point · drag: move · right-click: delete';

  @override
  String get automationUndock => 'Undock into its own window';

  @override
  String get automationNoSelection => 'Select a track in the header to edit its automation';

  @override
  String get automationEmpty => 'No automation — click to add points';

  @override
  String get automationParamLaneDefault => 'Param';

  @override
  String get channelUnavailable => 'Channel unavailable';

  @override
  String channelTitle(String name) {
    return 'Channel — $name';
  }

  @override
  String get channelInstrumentSection => 'INSTRUMENT';

  @override
  String get channelInternalSynth => 'Internal synth';

  @override
  String get channelInsertsSection => 'INSERTS';

  @override
  String channelFxOf(String name) {
    return 'FX for $name';
  }

  @override
  String get channelAddFx => 'Add FX';

  @override
  String get channelBypass => 'Bypass';

  @override
  String get channelEditPlugin => 'Edit plugin';

  @override
  String get channelRemove => 'Remove';

  @override
  String get exportTitle => 'Export';

  @override
  String get exportExported => 'Exported';

  @override
  String get exportOpenFolder => 'Open folder';

  @override
  String get exportFileName => 'File name';

  @override
  String get exportWav16 => 'WAV 16-bit';

  @override
  String get exportWav24 => 'WAV 24-bit';

  @override
  String exportRateInfo(String rate) {
    return 'Rate: project rate ($rate Hz) · stereo · offline render (faster than real time)';
  }

  @override
  String get exportMp3Soon => 'MP3: coming soon (needs an external encoder)';

  @override
  String get exportClose => 'Close';

  @override
  String get exportCancel => 'Cancel';

  @override
  String get exportExporting => 'Exporting…';

  @override
  String get progressLoadingProject => 'Loading project';

  @override
  String get progressReadingProject => 'Reading project…';

  @override
  String progressLoadingInstruments(int done, int total) {
    return 'Loading instruments… $done/$total';
  }

  @override
  String get progressRenderingProject => 'Rendering project';

  @override
  String get progressPreparingRender => 'Preparing render…';

  @override
  String get progressMixingAudio => 'Mixing audio…';

  @override
  String get progressImporting => 'Importing…';

  @override
  String get progressDontClose => 'Don\'t close this window while it finishes.';

  @override
  String get addTrackTitle => 'Add track';

  @override
  String get addTrackName => 'Name';

  @override
  String get addTrackColor => 'Color';

  @override
  String get addTrackType => 'Type';

  @override
  String get addTrackAudio => 'Audio';

  @override
  String get addTrackMidi => 'MIDI';

  @override
  String get addTrackCancel => 'Cancel';

  @override
  String get addTrackTrack => 'Track';

  @override
  String get addTrackCreate => 'Create track';

  @override
  String addTrackDefaultName(String n) {
    return 'Track $n';
  }

  @override
  String get pluginAddTitle => 'Add plugin';

  @override
  String get pluginSearchHint => 'Search plugin…';

  @override
  String get pluginScanning => 'Scanning…';

  @override
  String get pluginNoResults => 'No results';

  @override
  String get pluginKindInstrument => 'instrument';

  @override
  String get pluginKindEffect => 'effect';

  @override
  String get projectDefaultName => 'My project';

  @override
  String get projectSaveAs => 'Save project as…';

  @override
  String get projectNameLabel => 'Project name';

  @override
  String get projectCancel => 'Cancel';

  @override
  String get projectSave => 'Save';

  @override
  String get projectAppName => 'EZMusicProduction';

  @override
  String projectVersion(String version) {
    return 'Version $version';
  }

  @override
  String get projectAuthors => 'Created by EzTornado — Iván Pastor Simarro';

  @override
  String get projectWeb => 'www.ezmusicproduction.com';

  @override
  String get projectClose => 'Close';

  @override
  String get soundLibTitle => 'Sound library';

  @override
  String get soundLibSearchHint => 'Search…';

  @override
  String get soundLibAllTypes => 'All';

  @override
  String get soundLibLoops => 'Beds / Loops';

  @override
  String get soundLibOneShots => 'One-shots';

  @override
  String get soundLibCategories => 'Categories';

  @override
  String get soundLibCategoryAll => 'All';

  @override
  String get soundLibEmpty => 'Nothing here';

  @override
  String get soundLibFooter => 'Sounds from Wikimedia Commons and the Internet Archive under free licences (CC0 / public domain / CC-BY / BY-SA). Every download keeps its .license.txt attribution file — respect the licence in your work.';

  @override
  String soundLibSourceTooltip(String url, String license) {
    return 'Source: $url\nLicence: $license';
  }

  @override
  String soundLibAttributionAuthor(String name) {
    return 'Author: $name';
  }

  @override
  String soundLibAttributionLicense(String license) {
    return 'Licence: $license';
  }

  @override
  String soundLibAddedToTrack(String name) {
    return '$name added to the selected track';
  }

  @override
  String soundLibDownloadFailed(String name, String detail) {
    return 'Could not download $name: $detail';
  }

  @override
  String get soundLibLoop => 'Loop';

  @override
  String get soundLibOneShot => 'One-shot';

  @override
  String get soundLibInLibrary => 'In library';

  @override
  String get soundLibStop => 'Stop';

  @override
  String get soundLibListen => 'Audition';

  @override
  String get soundLibAdd => 'Add';

  @override
  String get soundLibDownload => 'Download';

  @override
  String soundLibLicenseFile(String url, String date) {
    return 'Source: $url\nDownloaded by EZMusicProduction on $date.\nCheck the terms at the linked source before commercial use.';
  }

  @override
  String get servicePluginsLoaded => 'Plugins loaded';

  @override
  String serviceAddFailed(String path, String detail) {
    return 'Could not add $path — generate the tones with `cadence-cli tone` or check CADENCE_ASSETS_DIR. ($detail)';
  }

  @override
  String serviceAudioDeviceError(String detail) {
    return 'Could not open the audio device: $detail';
  }

  @override
  String servicePluginsLoadedCount(String count) {
    return '$count plugins loaded';
  }

  @override
  String get serviceClipCopied => 'Clip copied';

  @override
  String get serviceSelectTrackToPaste => 'select the track to paste into';

  @override
  String get serviceClipPasted => 'Clip pasted';

  @override
  String get serviceFxAddFailed => 'Could not add the effect';

  @override
  String get serviceSelectTrackFirst => 'Select a track first';

  @override
  String get serviceRecordingInProgress => 'a recording is in progress';

  @override
  String serviceExportedTo(String path) {
    return 'Exported: $path';
  }

  @override
  String serviceSavedIn(String path) {
    return 'Saved to $path';
  }

  @override
  String get serviceNewProject => 'New project';

  @override
  String serviceFileNotFound(String path) {
    return 'file not found: $path';
  }

  @override
  String serviceNotCubaseProject(String detail) {
    return 'not a valid Cubase project: $detail';
  }

  @override
  String get serviceCprNoTracks => 'the .cpr contains no recognizable tracks';

  @override
  String serviceCubaseImported(String tracks, String notes) {
    return 'Cubase imported: $tracks tracks · $notes notes';
  }

  @override
  String serviceCubaseAudioClips(String placed) {
    return ' · $placed audio clips';
  }

  @override
  String serviceCubaseMissingAudio(String missing) {
    return ' · $missing audio without a file';
  }

  @override
  String serviceCubasePluginsRestored(String restored) {
    return ' · $restored with their state';
  }

  @override
  String serviceLoadingCubasePlugins(String index, String total) {
    return 'Loading Cubase plugins… $index/$total';
  }

  @override
  String serviceUnrecognizedFormat(String ext) {
    return 'Unrecognized format: $ext';
  }

  @override
  String serviceProjectLoaded(String path) {
    return 'Project loaded: $path';
  }

  @override
  String get serviceProjectNeedsName => 'give the project a name';

  @override
  String serviceSaved(String path) {
    return 'Saved: $path';
  }

  @override
  String get alertTitleError => 'Error';

  @override
  String get alertTitleWarning => 'Warning';

  @override
  String get alertTitleInfo => 'Information';

  @override
  String get alertClose => 'Close';

  @override
  String get alertTechnicalDetail => 'Technical details';

  @override
  String get prefTitle => 'Preferences';

  @override
  String get prefSectionTheme => 'Theme';

  @override
  String get prefThemeHelp => 'Background colour and the main colour for buttons, faders and controls.';

  @override
  String get prefThemeRed => 'Red';

  @override
  String get prefThemeBlue => 'Blue';

  @override
  String get prefThemeBlack => 'Black';

  @override
  String get prefThemeWhite => 'White';

  @override
  String get prefSectionLanguage => 'Language';

  @override
  String get prefLanguageSystem => 'Follow system';

  @override
  String get prefOutputDevice => 'Output device';

  @override
  String get prefInputDevice => 'Input device';

  @override
  String get prefSampleRate => 'Sample rate';

  @override
  String get prefBuffer => 'Buffer';

  @override
  String prefRoundTrip(String ms) {
    return '~$ms ms round trip';
  }

  @override
  String get prefMidiLatency => 'MIDI input latency';

  @override
  String get prefMidiLatencyHelp => 'ms — shifts MIDI recordings earlier; raise it if your notes sound late';

  @override
  String prefActiveInputs(String count) {
    return 'Active device inputs: $count';
  }

  @override
  String get prefNoInputs => '⚠ The active device has no inputs — to record, pick one with a microphone in \"Input device\"';

  @override
  String get prefRescan => 'Rescan devices';

  @override
  String get prefMidiInputTitle => 'MIDI input (pick a device)';

  @override
  String get prefNoMidi => 'No MIDI devices connected';

  @override
  String get aiTitle => 'Generate with AI';

  @override
  String aiTrackLabel(String name) {
    return 'Track: $name';
  }

  @override
  String get aiModeMelody => 'Melody';

  @override
  String get aiModeHarmony => 'Harmony';

  @override
  String get aiModeBass => 'Bass';

  @override
  String get aiModeDrums => 'Drums';

  @override
  String get aiBars => 'Bars';

  @override
  String get aiLength => 'Length';

  @override
  String aiHeardLabel(Object text) {
    return 'Heard: $text';
  }

  @override
  String get aiLongHint => 'Long clips use one candidate so generation stays quick.';

  @override
  String get aiVariations => 'Variations';

  @override
  String get aiTemperature => 'Creativity';

  @override
  String get aiPrompt => 'Prompt (optional)';

  @override
  String get aiPromptHint => 'e.g. darker, with arpeggios, in C minor';

  @override
  String get aiHarmonize => 'Add harmony';

  @override
  String get aiReplaceClip => 'Replace the clip';

  @override
  String get aiGenerate => 'Generate';

  @override
  String get aiRegenerate => 'Regenerate';

  @override
  String get aiApply => 'Apply to project';

  @override
  String get aiClose => 'Close';

  @override
  String get aiGenerating => 'Generating…';

  @override
  String get aiIdleHint => 'Pick a type and press Generate.';

  @override
  String get aiNoModel => 'Magenta models are not installed: the built-in generator will be used.';

  @override
  String get aiProviderLabel => 'Engine';

  @override
  String get aiKeyLabel => 'Key';

  @override
  String get aiChordsLabel => 'Chords';

  @override
  String get aiNotesLabel => 'Notes';

  @override
  String aiPromptUnderstood(String text) {
    return 'Interpreted as: $text';
  }

  @override
  String aiFailed(String error) {
    return 'Could not generate: $error';
  }

  @override
  String get aiBusy => 'A generation is already running';

  @override
  String get aiApplied => 'Generated clip applied';

  @override
  String get arrangerToolbarButton => 'Arrange';

  @override
  String get arrangerToolbarTooltip => 'Create a multi-track arrangement with AI';

  @override
  String get arrangerTitle => 'AI arranger';

  @override
  String get arrangerSubtitle => 'Compose several tracks at once with an external model';

  @override
  String get arrangerBrief => 'What do you want to create?';

  @override
  String get arrangerBriefHint => 'e.g. 16 bars of organic house: groovy drums, moving bass, warm pads and a simple lead';

  @override
  String get arrangerPrivacyHint => 'Only the compact context (tracks, chords and MIDI excerpts) is sent to the server you configure; audio never leaves this computer.';

  @override
  String get arrangerBars => 'Bars';

  @override
  String get arrangerBarsCustom => 'Custom';

  @override
  String get arrangerBarsRange => '1–64';

  @override
  String get arrangerBarsInvalid => 'Enter a number between 1 and 64.';

  @override
  String get arrangerStartBeginning => 'From the start of the project';

  @override
  String arrangerStartAtBar(int bar) {
    return 'From bar $bar';
  }

  @override
  String get arrangerNoKey => 'Set an API key in AI settings, or use a local server.';

  @override
  String get arrangerSettings => 'AI settings';

  @override
  String get arrangerThinking => 'The model is composing…';

  @override
  String get arrangerAnalyzing => 'Analyzing the brief and researching the style…';

  @override
  String get arrangerThinkingHint => 'The brief analysis and arrangement can take a few minutes. The project does not change until you apply it.';

  @override
  String get arrangerRefining => 'Refining the proposal…';

  @override
  String get arrangerCancelRequest => 'Cancel request';

  @override
  String get arrangerCancelling => 'Cancelling…';

  @override
  String get arrangerClose => 'Close';

  @override
  String get arrangerGenerate => 'Create arrangement';

  @override
  String get arrangerCancel => 'Cancel';

  @override
  String get arrangerDiscard => 'Discard';

  @override
  String get arrangerApply => 'Apply arrangement';

  @override
  String arrangerApplyFailed(String error) {
    return 'Could not apply: $error';
  }

  @override
  String arrangerGenerationFailed(String error) {
    return 'Could not generate: $error';
  }

  @override
  String get arrangerProposal => 'Proposal';

  @override
  String arrangerSummary(int newTracks, int reusedTracks, int clips, int notes) {
    return '$newTracks new · $reusedTracks reused · $clips clips · $notes notes';
  }

  @override
  String get arrangerPreviewHint => 'Applying it creates a single undo entry.';

  @override
  String get arrangerRefineHint => 'What to improve (optional)';

  @override
  String get arrangerRefineDefault => 'Improve the groove, voice leading and contrast between sections.';

  @override
  String get arrangerRefine => 'Refine';

  @override
  String get arrangerRoleTrack => 'track';

  @override
  String get arrangerInstrumentDefault => 'project instrument';

  @override
  String get arrangerExistingTrack => 'Existing';

  @override
  String get arrangerNewTrack => 'New';

  @override
  String arrangerTrackStats(int clips, int notes) {
    return '$clips clips · $notes notes';
  }

  @override
  String get arrangerSettingsTitle => 'AI settings';

  @override
  String get arrangerSettingsHint => 'Works with OpenAI, OpenRouter, LM Studio, Ollama and similar local servers.';

  @override
  String get arrangerBaseUrl => 'Server URL';

  @override
  String get arrangerModel => 'Model';

  @override
  String get arrangerApiKey => 'API key';

  @override
  String get arrangerApiKeyHint => 'Stored only on this computer';

  @override
  String get arrangerApiKeyKept => 'Leave empty to keep the current key';

  @override
  String get arrangerApiKeyPresent => 'Key configured';

  @override
  String get arrangerApiKeyMissing => 'No key';

  @override
  String get arrangerLocalNoKey => 'With a local server the key can be empty.';

  @override
  String get arrangerForgetKey => 'Forget saved key';

  @override
  String get arrangerTemperature => 'Creativity';

  @override
  String get arrangerMaxTokens => 'Maximum tokens';

  @override
  String get arrangerTimeout => 'Timeout';

  @override
  String get arrangerTimeoutHint => 'Maximum seconds to wait for the model while generating an arrangement. Increase it for slow models or local servers.';

  @override
  String get arrangerAnalyzeBrief => 'Analyze the brief before arranging';

  @override
  String get arrangerAnalyzeBriefHelp => 'Makes a first call to research style, scales, patterns and instrumentation. Turn it off on slow local models to save a call.';

  @override
  String get arrangerAutoRepair => 'Repair the plan automatically';

  @override
  String get arrangerAutoRepairHelp => 'If the plan misses the window or has invalid notes, makes an extra call to fix it. Turn it off to decide yourself when to use Refine.';

  @override
  String get arrangerTestConnection => 'Test connection';

  @override
  String get arrangerTestingConnection => 'Testing…';

  @override
  String get arrangerTestOk => 'Connection works. The model responded.';

  @override
  String arrangerTestFailed(String error) {
    return 'Connection failed: $error';
  }

  @override
  String get arrangerKeySecurity => 'The key is stored in a separate file with restricted permissions and is never written to the project or the logs.';

  @override
  String get arrangerInvalidUrl => 'The URL must start with http:// or https:// and include a server.';

  @override
  String get arrangerSave => 'Save';

  @override
  String get arrangerHideKey => 'Hide key';

  @override
  String get arrangerShowKey => 'Show key';

  @override
  String get aiArrangementApplied => 'Arrangement applied';

  @override
  String get mixToolbarButton => 'Mix assistant';

  @override
  String get mixToolbarTooltip => 'Analyze and fix the mix';

  @override
  String get mixDialogTitle => 'Mix assistant';

  @override
  String get mixPromptLabel => 'What should the mix sound like?';

  @override
  String get mixPromptHint => 'e.g. -14 LUFS, -1 dBTP, pop, gentle, master only';

  @override
  String get mixMasterOnly => 'Master bus only';

  @override
  String get mixAnalyze => 'Analyze mix';

  @override
  String get mixAnalyzing => 'Analyzing the mix…';

  @override
  String get mixApplyAll => 'Apply all fixes';

  @override
  String get mixApplyIssue => 'Apply fix';

  @override
  String get mixNoIssues => 'No issues found';

  @override
  String get mixIssues => 'Issues';

  @override
  String get mixPlan => 'Fix plan';

  @override
  String get mixTargets => 'Targets';

  @override
  String get mixMaster => 'Master';

  @override
  String get mixApplied => 'Mix fixes applied';

  @override
  String get mixBusy => 'A mix analysis is already running';

  @override
  String get mixFailed => 'Mix analysis failed';

  @override
  String get mixClose => 'Close';

  @override
  String get mixRetry => 'Analyze again';

  @override
  String get mixProjectEmpty => 'Add some tracks before analyzing the mix';

  @override
  String get mixLoudness => 'Loudness';

  @override
  String get mixTruePeak => 'True peak';

  @override
  String get mixProfile => 'Balance';

  @override
  String get mixSeverityHigh => 'High';

  @override
  String get mixSeverityMedium => 'Medium';

  @override
  String get mixSeverityLow => 'Low';

  @override
  String get mixNoMoves => 'No automatic fix';

  @override
  String get aiGenerateClip => 'Generate with AI…';

  @override
  String get aiRegenerateClip => 'Regenerate with AI…';

  @override
  String get aiGenerateAtPlayhead => 'Generate clip with AI…';

  @override
  String get aiToolbarButton => 'AI';

  @override
  String get aiToolbarTooltip => 'Generate a clip with AI on the selected instrument track';

  @override
  String get aiNoInstrumentTrack => 'Create or select an instrument track to generate with AI.';

  @override
  String get prefSectionDebug => 'Debugging';

  @override
  String get prefDebugMode => 'Debug mode';

  @override
  String get prefDebugModeHelp => 'Shows the Debug button in the top bar and records app activity, including AI Arrangement prompts.';

  @override
  String get debugConsoleTitle => 'Debug console';

  @override
  String get debugConsoleLive => 'Live';

  @override
  String get debugConsolePaused => 'Paused';

  @override
  String get debugConsolePause => 'Pause';

  @override
  String get debugConsoleResume => 'Resume';

  @override
  String get debugConsoleClear => 'Clear';

  @override
  String get debugConsoleCopy => 'Copy';

  @override
  String get debugConsoleEmpty => 'No activity yet. Run AI Arrangement to see the prompts sent and received.';

  @override
  String get prefSectionRemote => 'Remote control';

  @override
  String get prefRemoteEnable => 'Enable LAN remote control';

  @override
  String get prefRemotePort => 'Port';

  @override
  String get prefRemoteCode => 'Pairing code';

  @override
  String get prefRemoteCopy => 'Copy';

  @override
  String get prefRemoteCopied => 'Code copied';

  @override
  String get prefRemoteNewCode => 'New code';

  @override
  String get prefRemoteAddress => 'Address';

  @override
  String prefRemoteClients(int count) {
    return '$count client(s) connected';
  }

  @override
  String prefRemoteRunning(int port) {
    return 'Server running on port $port';
  }

  @override
  String get prefRemoteStopped => 'Server stopped';

  @override
  String get prefRemoteWarning => 'Anyone on your local network with the code can control this DAW.';

  @override
  String prefRemoteError(String error) {
    return 'Could not start: $error';
  }

  @override
  String get prefRemoteHelp => 'Open the remote app and enter this address and code.';

  @override
  String get prefNavAudio => 'Audio';

  @override
  String get prefNavPlugins => 'Plugins';

  @override
  String get prefNavMidi => 'MIDI';

  @override
  String get prefNavRemote => 'Remote control';

  @override
  String get prefNavInterface => 'Interface';

  @override
  String get prefNavShortcuts => 'Shortcuts';

  @override
  String get prefNavVersion => 'Version';

  @override
  String get prefAudioIntro => 'Audio output, input and engine performance.';

  @override
  String get prefPluginsIntro => 'Plugin library and the folders indexed by the engine.';

  @override
  String get prefMidiIntro => 'Input device and latency compensation.';

  @override
  String get prefRemoteIntro => 'Control the DAW from another device on your local network.';

  @override
  String get prefInterfaceIntro => 'Theme, interface language and development options.';

  @override
  String get prefShortcutsIntro => 'Browse and change the app\'s keyboard shortcuts.';

  @override
  String get prefVersionIntro => 'Information about the installed version.';

  @override
  String get prefSectionAudio => 'Audio device';

  @override
  String prefPluginsStatus(int count) {
    return '$count plugins indexed';
  }

  @override
  String get prefPluginsScanning => 'Scanning the library…';

  @override
  String get prefPluginsRescan => 'Rescan plugins';

  @override
  String get prefPluginsScanHint => 'Scanning runs in the background; the list updates when it finishes.';

  @override
  String get prefPluginsIndexedDirs => 'Indexed folders';

  @override
  String get prefPluginsAddDir => 'Add folder';

  @override
  String get prefPluginsAddDirTitle => 'Add plugin folder';

  @override
  String get prefPluginsAddDirHelp => 'Enter an absolute folder that contains VST3 plugins. You can use ~ for your home folder. The folder is created if it does not exist.';

  @override
  String get prefPluginsAddDirHint => 'Absolute path or ~/VST3';

  @override
  String get prefPluginsRemoveDir => 'Remove folder';

  @override
  String get prefPluginsRestoreDefaults => 'Restore defaults';

  @override
  String get prefPluginsDirsChanged => 'Changes saved. Press Rescan to update the library.';

  @override
  String prefPluginsDataDir(String path) {
    return 'Settings are stored in $path';
  }

  @override
  String get prefPluginsPathEmpty => 'Enter a path.';

  @override
  String get prefPluginsDirsHelp => 'Install VST3 plugins (.vst3) here. The engine walks these folders and registers what it finds.';

  @override
  String get prefPluginsDirExists => 'Available';

  @override
  String get prefPluginsDirMissing => 'Missing';

  @override
  String get prefPluginsNoDirectories => 'No search paths were found for this system.';

  @override
  String get prefPluginsAuNote => 'On macOS, AudioUnits are detected from the system registry, not by folder.';

  @override
  String get prefPluginsEmpty => 'No plugins indexed yet. Press Rescan to search the folders.';

  @override
  String get prefMidiScanHint => 'MIDI devices are detected automatically when connected.';

  @override
  String get prefLanguageHelp => 'The change applies to every window immediately.';

  @override
  String get prefShortcutsTitle => 'Keyboard shortcuts';

  @override
  String get prefShortcutsHint => 'Click a combination to change it. Mouse modifiers (such as the one that bypasses snapping) are not edited here.';

  @override
  String get prefShortcutEdit => 'Change shortcut';

  @override
  String get prefShortcutReset => 'Reset shortcut';

  @override
  String get prefShortcutResetAll => 'Reset all';

  @override
  String get prefShortcutDialogTitle => 'New shortcut';

  @override
  String get prefShortcutPressKeys => 'Press the key combination…';

  @override
  String prefShortcutConflict(String action) {
    return 'That combination is already assigned to “$action”.';
  }

  @override
  String get prefShortcutSaveProject => 'Save project';

  @override
  String get prefShortcutOpenProject => 'Open project';

  @override
  String get prefShortcutNewProject => 'New project';

  @override
  String get prefShortcutCopyClip => 'Copy clip';

  @override
  String get prefShortcutPasteClip => 'Paste clip';

  @override
  String get prefShortcutPlayPause => 'Play / pause';

  @override
  String get prefShortcutRecord => 'Record';

  @override
  String get prefShortcutSelectAllClips => 'Select all clips';

  @override
  String get prefShortcutClearSelection => 'Clear selection';

  @override
  String get prefShortcutDeleteSelection => 'Delete selection';

  @override
  String get prefShortcutSplitClip => 'Split clip at playhead';

  @override
  String get prefShortcutKeySpace => 'Space';

  @override
  String get prefShortcutKeyDelete => 'Del';

  @override
  String get appMenuPerformance => 'Performance (MiniLab 3)';

  @override
  String get performanceTitle => 'Performance';

  @override
  String get performanceSubtitle => 'Hardware control for the selected track';

  @override
  String get performanceTrack => 'Track';

  @override
  String get performanceDevice => 'Device';

  @override
  String get performanceSoftTakeover => 'Soft takeover';

  @override
  String get performanceRelative => 'Relative encoders';

  @override
  String get performanceLearn => 'Learn';

  @override
  String get performanceLearning => 'Move a control…';

  @override
  String get performanceCancelLearn => 'Cancel';

  @override
  String get performanceNoTrack => 'Select or create a track';

  @override
  String get performanceNoDevice => 'This track has no automatable device';

  @override
  String get performanceEncoder => 'ENC';

  @override
  String get performanceFader => 'FADER';

  @override
  String get performanceTrackVolume => 'Track volume';

  @override
  String get performanceTrackPan => 'Track pan';

  @override
  String get performanceMasterVolume => 'Master volume';

  @override
  String get performanceNoParameter => 'No parameter';

  @override
  String get performanceInput => 'MIDI input';

  @override
  String get performanceNoInput => 'No MIDI input';

  @override
  String get performanceHintCatch => 'Move a knob or fader. It catches when it reaches the current value.';

  @override
  String get performanceHintLearn => 'Click the target icon on a control, then move it to remap its CC.';

  @override
  String get performanceActions => 'Transport & actions';

  @override
  String get performanceActionHint => 'Click the target icon, then press a pad or button.';

  @override
  String get performanceActionUnassigned => 'Not assigned';

  @override
  String get performanceActionClear => 'Clear trigger';

  @override
  String get performanceLearningAction => 'Press a pad or button…';

  @override
  String get performanceTapTempo => 'Tap tempo';

  @override
  String get performanceClose => 'Close';

  @override
  String performanceParamCount(int count) {
    return '$count parameters';
  }

  @override
  String get performanceCatch => 'CATCH';

  @override
  String get performanceMidiActivity => 'MIDI activity';

  @override
  String get performanceGenericController => 'Generic controller';

  @override
  String get performanceMiniLab => 'MiniLab 3';

  @override
  String get brainDialogTitle => 'Studio Brain (local AI)';

  @override
  String get brainLocalBadge => 'No LLM · offline';

  @override
  String get brainTaskCompose => 'Compose from scratch';

  @override
  String get brainTaskExtend => 'Extend';

  @override
  String get brainTaskComplement => 'Complement';

  @override
  String get brainTaskFix => 'Fix';

  @override
  String get brainPromptHint => 'Describe what you want: \"trap oscuro con 808\", \"pop alegre para radio\", \"banda sonora épica\"…';

  @override
  String get brainStyleLabel => 'Style:';

  @override
  String get brainStyleAuto => 'Auto (from prompt)';

  @override
  String get brainSeedLabel => 'Seed:';

  @override
  String get brainPrivacyNote => '100% local · nothing leaves your machine';

  @override
  String get brainReplacesTrack => 'replaces content';

  @override
  String get brainFeedbackQuestion => 'Did the plan work for you?';

  @override
  String get brainFeedbackUpTooltip => 'Good — learn from this';

  @override
  String get brainFeedbackDownTooltip => 'Not really — avoid this direction';

  @override
  String get brainFeedbackNote => 'your feedback tunes future generations (local file)';

  @override
  String get brainClose => 'Close';

  @override
  String get brainApplyButton => 'Apply to project';

  @override
  String get brainGenerateButton => 'Generate';

  @override
  String get brainToolbarButton => 'Brain';

  @override
  String get brainToolbarTooltip => 'Studio Brain: compose, extend, complete or fix — local AI, no LLM';

  @override
  String get brainMusicVaeButton => '🎵 Melody (MusicVAE)';

  @override
  String get agentWelcome => 'Hi! I\'m your production copilot. Ask me to compose, extend, complete or fix — I can see your project and the installed plugins.';

  @override
  String get agentInputHint => 'Ask me anything about your project…';

  @override
  String get agentToolbarTooltip => 'Studio Brain: live AI copilot for your project';
}
