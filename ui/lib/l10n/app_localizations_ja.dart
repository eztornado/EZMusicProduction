// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get appTitle => 'Cadence';

  @override
  String get appNoClip => 'クリップなし';

  @override
  String get appEngineUnavailable => 'エンジンを利用できません';

  @override
  String appDylibError(String error) {
    return 'エンジンライブラリを読み込めませんでした: $error\nエンジンをビルドしてください: cmake --build build（または CADENCE_ENGINE_DYLIB にパスを設定）';
  }

  @override
  String get appDylibOk => 'engine ok';

  @override
  String appStatusLine(String tracks, String duration) {
    return '$tracks トラック · $duration 秒 · engine ok';
  }

  @override
  String get appWindowMixer => 'ミキサー — EZMusicProduction';

  @override
  String get appWindowPianoRoll => 'ピアノロール';

  @override
  String get appWindowAutomation => 'オートメーション';

  @override
  String get appMenuNew => '新規';

  @override
  String get appMenuOpen => '開く…';

  @override
  String get appMenuSave => '保存';

  @override
  String get appMenuExport => '書き出し';

  @override
  String get appMenuSounds => 'サウンド';

  @override
  String get appMenuGrid => 'グリッド';

  @override
  String get appMenuMixer => 'ミキサー';

  @override
  String get appMenuPianoRoll => 'ピアノロール';

  @override
  String get appMenuAutomation => 'オートメーション';

  @override
  String get appMenuPreferences => '環境設定（オーディオ・MIDI・リモート）';

  @override
  String get appMenuRemote => 'リモートコントロール';

  @override
  String get appMenuDebug => 'デバッグ';

  @override
  String get appMenuDebugTooltip => 'リアルタイムデバッグコンソールを開く';

  @override
  String get transportTempoTimeSig => 'テンポと拍子';

  @override
  String get transportTempoHint => 'テンポ（BPM、20〜300）';

  @override
  String get transportTimeSig => '拍子';

  @override
  String get transportCancel => 'キャンセル';

  @override
  String get transportApply => '適用';

  @override
  String get transportRecord => '録音';

  @override
  String get transportStopRecording => '録音を停止';

  @override
  String get transportMetronome => 'メトロノーム';

  @override
  String get transportFinishRecording => '録音を終了（R と同じ）';

  @override
  String get transportPlayPause => '再生 / 一時停止';

  @override
  String get transportStop => '停止';

  @override
  String get transportIQ => 'IQ:';

  @override
  String get transportOff => 'オフ';

  @override
  String get transportRestartAudio => 'オーディオを再起動（音が途切れたときに復帰します）';

  @override
  String get transportUndo => '元に戻す';

  @override
  String get transportRedo => 'やり直す';

  @override
  String get mixerUndock => 'ミキサーを別ウィンドウに分離';

  @override
  String mixerFxOf(String name) {
    return '$name の FX';
  }

  @override
  String get mixerMaster => 'マスター';

  @override
  String get mixerMasterFx => 'マスター FX';

  @override
  String get mixerMinusInf => '-inf';

  @override
  String get timelineSplitAtPlayhead => '再生ヘッドで分割';

  @override
  String get timelineDeleteClip => 'クリップを削除';

  @override
  String get timelineTracks => 'トラック';

  @override
  String get timelineAddTrack => 'トラックを追加';

  @override
  String get timelineImport => '読み込み';

  @override
  String get timelineImportPrompt => 'オーディオを読み込む';

  @override
  String get timelineRename => '名前を変更…';

  @override
  String get timelineColor => '色…';

  @override
  String get timelineChannel => 'チャンネル…';

  @override
  String get timelineInputLeft => '入力: 左';

  @override
  String get timelineInputRight => '入力: 右';

  @override
  String get timelineCreateMidiClipHere => 'ここにMIDIクリップを作成';

  @override
  String get timelineCreateMidiClipAtPlayhead => 'プレイヘッドにMIDIクリップを作成';

  @override
  String get timelineMute => 'ミュート';

  @override
  String get timelineSolo => 'ソロ';

  @override
  String get timelineDeleteTrack => 'トラックを削除';

  @override
  String get timelineRenameTrack => 'トラック名を変更';

  @override
  String get timelineCancel => 'キャンセル';

  @override
  String get timelineOk => 'OK';

  @override
  String get timelineTrackColor => 'トラックの色';

  @override
  String get timelineInternalSynth => 'シンセ';

  @override
  String get timelineTrackInstrument => 'トラック音源';

  @override
  String get pianoRollClipUnavailable => 'クリップを利用できません';

  @override
  String pianoRollTitle(String name) {
    return 'ピアノロール — $name';
  }

  @override
  String get pianoRollHint => '空白ドラッグ: 選択 · ドラッグ: 移動 · 端: 長さ · Del: 削除';

  @override
  String get pianoRollUndock => '別ウィンドウに分離';

  @override
  String get pianoRollToolMove => 'ノートを移動/伸縮';

  @override
  String get pianoRollToolDraw => 'ノートを描画';

  @override
  String get pianoRollToolErase => 'ノートを消去';

  @override
  String get pianoRollQuantize => 'クオンタイズ';

  @override
  String get pianoRollSwing => 'スウィング';

  @override
  String get pianoRollCatch => 'キャッチ';

  @override
  String get pianoRollMax => '最大';

  @override
  String get pianoRollIQ => 'iQ';

  @override
  String get pianoRollReset => 'リセット';

  @override
  String get pianoRollFreeze => 'フリーズ';

  @override
  String get automationAddPluginHint => 'このチャンネルにプラグインを追加すると、パラメーターを自動化できます';

  @override
  String get automationChoosePlugin => 'プラグインを選択';

  @override
  String automationParams(String name) {
    return 'パラメーター — $name';
  }

  @override
  String get automationCancel => 'キャンセル';

  @override
  String get automationTitleNoTrack => 'オートメーション — トラックを選択してください';

  @override
  String automationTitle(String name) {
    return 'オートメーション — $name';
  }

  @override
  String get automationVolume => '音量';

  @override
  String get automationPan => 'パン';

  @override
  String get automationSustain => 'ペダル（サステイン CC64）';

  @override
  String get automationAddParamLane => 'プラグインのパラメーター レーンを追加';

  @override
  String get automationHint => 'クリック: ポイント追加 · ドラッグ: 移動 · 右クリック: 削除';

  @override
  String get automationUndock => '別ウィンドウに分離';

  @override
  String get automationNoSelection => 'ヘッダーでトラックを選択するとオートメーションを編集できます';

  @override
  String get automationEmpty => 'オートメーションなし — クリックでポイントを追加';

  @override
  String get automationParamLaneDefault => 'パラメーター';

  @override
  String get channelUnavailable => 'チャンネルを利用できません';

  @override
  String channelTitle(String name) {
    return 'チャンネル — $name';
  }

  @override
  String get channelInstrumentSection => 'インストゥルメント';

  @override
  String get channelInternalSynth => '内蔵シンセ';

  @override
  String get channelInsertsSection => 'インサート';

  @override
  String channelFxOf(String name) {
    return '$name の FX';
  }

  @override
  String get channelAddFx => 'FX を追加';

  @override
  String get channelBypass => 'バイパス';

  @override
  String get channelEditPlugin => 'プラグインを編集';

  @override
  String get channelRemove => '削除';

  @override
  String get exportTitle => '書き出し';

  @override
  String get exportExported => '書き出し完了';

  @override
  String get exportOpenFolder => 'フォルダを開く';

  @override
  String get exportFileName => 'ファイル名';

  @override
  String get exportWav16 => 'WAV 16-bit';

  @override
  String get exportWav24 => 'WAV 24-bit';

  @override
  String exportRateInfo(String rate) {
    return 'サンプルレート: プロジェクト設定（$rate Hz）· ステレオ · オフライン レンダリング（リアルタイムより高速）';
  }

  @override
  String get exportMp3Soon => 'MP3: 近日対応（外部エンコーダーが必要です）';

  @override
  String get exportClose => '閉じる';

  @override
  String get exportCancel => 'キャンセル';

  @override
  String get exportExporting => '書き出し中…';

  @override
  String get progressLoadingProject => 'プロジェクトを読み込み中';

  @override
  String get progressReadingProject => 'プロジェクトを読み込み中…';

  @override
  String progressLoadingInstruments(int done, int total) {
    return '楽器を読み込み中… $done/$total';
  }

  @override
  String get progressRenderingProject => 'プロジェクトをレンダリング中';

  @override
  String get progressPreparingRender => 'レンダリングを準備中…';

  @override
  String get progressMixingAudio => 'オーディオをミックス中…';

  @override
  String get progressImporting => 'インポート中…';

  @override
  String get progressDontClose => '完了するまでこのウィンドウを閉じないでください。';

  @override
  String get addTrackTitle => 'トラックを追加';

  @override
  String get addTrackName => '名前';

  @override
  String get addTrackColor => '色';

  @override
  String get addTrackType => '種類';

  @override
  String get addTrackAudio => 'オーディオ';

  @override
  String get addTrackMidi => 'MIDI';

  @override
  String get addTrackCancel => 'キャンセル';

  @override
  String get addTrackTrack => 'トラック';

  @override
  String get addTrackCreate => 'トラックを作成';

  @override
  String addTrackDefaultName(String n) {
    return 'トラック $n';
  }

  @override
  String get pluginAddTitle => 'プラグインを追加';

  @override
  String get pluginSearchHint => 'プラグインを検索…';

  @override
  String get pluginScanning => 'スキャン中…';

  @override
  String get pluginNoResults => '結果なし';

  @override
  String get pluginKindInstrument => 'インストゥルメント';

  @override
  String get pluginKindEffect => 'エフェクト';

  @override
  String get projectDefaultName => 'マイプロジェクト';

  @override
  String get projectSaveAs => 'プロジェクトを別名で保存…';

  @override
  String get projectNameLabel => 'プロジェクト名';

  @override
  String get projectCancel => 'キャンセル';

  @override
  String get projectSave => '保存';

  @override
  String get projectAppName => 'EZMusicProduction';

  @override
  String projectVersion(String version) {
    return 'バージョン $version';
  }

  @override
  String get projectAuthors => '制作: EzTornado — Iván Pastor Simarro';

  @override
  String get projectWeb => 'www.ezmusicproduction.com';

  @override
  String get projectClose => '閉じる';

  @override
  String get soundLibTitle => 'サウンド ライブラリ';

  @override
  String get soundLibSearchHint => '検索…';

  @override
  String get soundLibAllTypes => 'すべて';

  @override
  String get soundLibLoops => 'ベース / ループ';

  @override
  String get soundLibOneShots => 'ワンショット';

  @override
  String get soundLibCategories => 'カテゴリ';

  @override
  String get soundLibCategoryAll => 'すべて';

  @override
  String get soundLibEmpty => '該当なし';

  @override
  String get soundLibFooter => 'Wikimedia Commons と Internet Archive の自由ライセンス（CC0 / パブリックドメイン / CC-BY / BY-SA）のサウンドです。各ダウンロードには帰属表示の .license.txt が保存されます — 作品でのライセンス遵守をお願いします。';

  @override
  String soundLibSourceTooltip(String url, String license) {
    return '出典: $url\nライセンス: $license';
  }

  @override
  String soundLibAttributionAuthor(String name) {
    return '作者: $name';
  }

  @override
  String soundLibAttributionLicense(String license) {
    return 'ライセンス: $license';
  }

  @override
  String soundLibAddedToTrack(String name) {
    return '$name を選択中のトラックに追加しました';
  }

  @override
  String soundLibDownloadFailed(String name, String detail) {
    return '$name をダウンロードできませんでした: $detail';
  }

  @override
  String get soundLibLoop => 'ループ';

  @override
  String get soundLibOneShot => 'ワンショット';

  @override
  String get soundLibInLibrary => 'ライブラリ内';

  @override
  String get soundLibStop => '停止';

  @override
  String get soundLibListen => '試聴';

  @override
  String get soundLibAdd => '追加';

  @override
  String get soundLibDownload => 'ダウンロード';

  @override
  String soundLibLicenseFile(String url, String date) {
    return '出典: $url\nEZMusicProduction が $date にダウンロード。\n商用利用の前に、リンク先の利用条件をご確認ください。';
  }

  @override
  String get servicePluginsLoaded => 'プラグインを読み込みました';

  @override
  String serviceAddFailed(String path, String detail) {
    return '$path を追加できませんでした — `cadence-cli tone` でトーンを生成するか、CADENCE_ASSETS_DIR を確認してください。（$detail）';
  }

  @override
  String serviceAudioDeviceError(String detail) {
    return 'オーディオデバイスを開けませんでした: $detail';
  }

  @override
  String servicePluginsLoadedCount(String count) {
    return '$count プラグインを読み込みました';
  }

  @override
  String get serviceClipCopied => 'クリップをコピーしました';

  @override
  String get serviceSelectTrackToPaste => '貼り付け先のトラックを選択してください';

  @override
  String get serviceClipPasted => 'クリップを貼り付けました';

  @override
  String get serviceFxAddFailed => 'エフェクトを追加できませんでした';

  @override
  String get serviceSelectTrackFirst => '先にトラックを選択してください';

  @override
  String get serviceRecordingInProgress => '録音中です';

  @override
  String serviceExportedTo(String path) {
    return '書き出し完了: $path';
  }

  @override
  String serviceSavedIn(String path) {
    return '$path に保存しました';
  }

  @override
  String get serviceNewProject => '新規プロジェクト';

  @override
  String serviceFileNotFound(String path) {
    return 'ファイルが見つかりません: $path';
  }

  @override
  String serviceNotCubaseProject(String detail) {
    return '有効な Cubase プロジェクトではありません: $detail';
  }

  @override
  String get serviceCprNoTracks => '.cpr に認識できるトラックがありません';

  @override
  String serviceCubaseImported(String tracks, String notes) {
    return 'Cubase を読み込みました: $tracks トラック · $notes ノート';
  }

  @override
  String serviceCubaseAudioClips(String placed) {
    return ' · オーディオクリップ $placed';
  }

  @override
  String serviceCubaseMissingAudio(String missing) {
    return ' · ファイルのないオーディオ $missing';
  }

  @override
  String serviceCubasePluginsRestored(String restored) {
    return ' · 状態付きで復元 $restored';
  }

  @override
  String serviceLoadingCubasePlugins(String index, String total) {
    return 'Cubase のプラグインを読み込み中… $index/$total';
  }

  @override
  String serviceUnrecognizedFormat(String ext) {
    return '未対応の形式: $ext';
  }

  @override
  String serviceProjectLoaded(String path) {
    return 'プロジェクトを読み込みました: $path';
  }

  @override
  String get serviceProjectNeedsName => 'プロジェクト名を入力してください';

  @override
  String serviceSaved(String path) {
    return '保存しました: $path';
  }

  @override
  String get alertTitleError => 'エラー';

  @override
  String get alertTitleWarning => '警告';

  @override
  String get alertTitleInfo => '情報';

  @override
  String get alertClose => '閉じる';

  @override
  String get alertTechnicalDetail => '技術的な詳細';

  @override
  String get prefTitle => '環境設定';

  @override
  String get prefSectionTheme => 'テーマ';

  @override
  String get prefThemeHelp => '背景色と、ボタン・フェーダー・コントロールのメインカラー。';

  @override
  String get prefThemeRed => 'レッド';

  @override
  String get prefThemeBlue => 'ブルー';

  @override
  String get prefThemeBlack => 'ブラック';

  @override
  String get prefThemeWhite => 'ホワイト';

  @override
  String get prefSectionLanguage => '言語';

  @override
  String get prefLanguageSystem => 'システムに従う';

  @override
  String get prefOutputDevice => '出力デバイス';

  @override
  String get prefInputDevice => '入力デバイス';

  @override
  String get prefSampleRate => 'サンプルレート';

  @override
  String get prefBuffer => 'バッファ';

  @override
  String prefRoundTrip(String ms) {
    return '~$ms ms（往復）';
  }

  @override
  String get prefMidiLatency => 'MIDI 入力レイテンシー';

  @override
  String get prefMidiLatencyHelp => 'ms — MIDI 録音を前にずらします。ノートが遅れて聴こえる場合は値を上げてください';

  @override
  String prefActiveInputs(String count) {
    return 'デバイスの有効な入力数: $count';
  }

  @override
  String get prefNoInputs => '⚠ 使用中のデバイスに入力がありません — 録音するには「入力デバイス」でマイクのあるデバイスを選んでください';

  @override
  String get prefRescan => 'デバイスを再スキャン';

  @override
  String get prefMidiInputTitle => 'MIDI 入力（デバイスを選択）';

  @override
  String get prefNoMidi => 'MIDI デバイスが接続されていません';

  @override
  String get aiTitle => 'AI で生成';

  @override
  String aiTrackLabel(String name) {
    return 'トラック: $name';
  }

  @override
  String get aiModeMelody => 'メロディ';

  @override
  String get aiModeHarmony => 'ハーモニー';

  @override
  String get aiModeBass => 'ベース';

  @override
  String get aiModeDrums => 'ドラム';

  @override
  String get aiBars => '小節';

  @override
  String get aiLength => '長さ';

  @override
  String aiHeardLabel(Object text) {
    return '聴取: $text';
  }

  @override
  String get aiLongHint => '長いクリップは生成を速くするため候補を1つ使います。';

  @override
  String get aiVariations => 'バリエーション';

  @override
  String get aiTemperature => '創造性';

  @override
  String get aiPrompt => 'プロンプト（任意）';

  @override
  String get aiPromptHint => '例: 暗めに、アルペジオ付き、ハ短調で';

  @override
  String get aiHarmonize => 'ハーモニーを追加';

  @override
  String get aiReplaceClip => 'クリップを置き換える';

  @override
  String get aiGenerate => '生成';

  @override
  String get aiRegenerate => '再生成';

  @override
  String get aiApply => 'プロジェクトに適用';

  @override
  String get aiClose => '閉じる';

  @override
  String get aiGenerating => '生成中…';

  @override
  String get aiIdleHint => '種類を選んで「生成」を押してください。';

  @override
  String get aiNoModel => 'Magenta モデルが未インストールです: 内蔵ジェネレーターを使用します。';

  @override
  String get aiProviderLabel => 'エンジン';

  @override
  String get aiKeyLabel => 'キー';

  @override
  String get aiChordsLabel => 'コード';

  @override
  String get aiNotesLabel => 'ノート';

  @override
  String aiPromptUnderstood(String text) {
    return '解釈: $text';
  }

  @override
  String aiFailed(String error) {
    return '生成できませんでした: $error';
  }

  @override
  String get aiBusy => '生成がすでに実行中です';

  @override
  String get aiApplied => '生成したクリップを適用しました';

  @override
  String get arrangerToolbarButton => 'アレンジ';

  @override
  String get arrangerToolbarTooltip => 'AIで複数トラックのアレンジを作成';

  @override
  String get arrangerTitle => 'AI アレンジャー';

  @override
  String get arrangerSubtitle => '外部モデルで複数トラックを同時に作曲';

  @override
  String get arrangerBrief => '何を作りますか？';

  @override
  String get arrangerBriefHint => '例：16小節のオーガニックハウス。グルーヴのあるドラム、動くベース、温かいパッド、シンプルなリード';

  @override
  String get arrangerPrivacyHint => '送信されるのは要約されたコンテキスト（トラック、コード、MIDIの抜粋）のみです。音声はこのコンピューターから出ません。';

  @override
  String get arrangerBars => '小節';

  @override
  String get arrangerBarsCustom => 'その他';

  @override
  String get arrangerBarsRange => '1〜64';

  @override
  String get arrangerBarsInvalid => '1〜64の数値を入力してください。';

  @override
  String get arrangerStartBeginning => 'プロジェクトの先頭から';

  @override
  String arrangerStartAtBar(int bar) {
    return '$bar小節から';
  }

  @override
  String get arrangerNoKey => 'AI設定でAPIキーを設定するか、ローカルサーバーを使用してください。';

  @override
  String get arrangerSettings => 'AI設定';

  @override
  String get arrangerThinking => 'モデルが作曲しています…';

  @override
  String get arrangerAnalyzing => 'ブリーフを分析し、スタイルを調査しています…';

  @override
  String get arrangerThinkingHint => 'ブリーフの分析とアレンジには数分かかることがあります。適用するまでプロジェクトは変更されません。';

  @override
  String get arrangerRefining => '提案を改善しています…';

  @override
  String get arrangerCancelRequest => 'リクエストをキャンセル';

  @override
  String get arrangerCancelling => 'キャンセル中…';

  @override
  String get arrangerClose => '閉じる';

  @override
  String get arrangerGenerate => 'アレンジを作成';

  @override
  String get arrangerCancel => 'キャンセル';

  @override
  String get arrangerDiscard => '破棄';

  @override
  String get arrangerApply => 'アレンジを適用';

  @override
  String arrangerApplyFailed(String error) {
    return '適用できませんでした：$error';
  }

  @override
  String arrangerGenerationFailed(String error) {
    return '生成できませんでした：$error';
  }

  @override
  String get arrangerProposal => '提案';

  @override
  String arrangerSummary(int newTracks, int reusedTracks, int clips, int notes) {
    return '新規 $newTracks · 再利用 $reusedTracks · $clips クリップ · $notes ノート';
  }

  @override
  String get arrangerPreviewHint => '適用すると元に戻す操作は1回分になります。';

  @override
  String get arrangerRefineHint => '改善点（任意）';

  @override
  String get arrangerRefineDefault => 'グルーヴ、声部進行、セクションの対比を改善してください。';

  @override
  String get arrangerRefine => '改善';

  @override
  String get arrangerRoleTrack => 'トラック';

  @override
  String get arrangerInstrumentDefault => 'プロジェクトの音源';

  @override
  String get arrangerExistingTrack => '既存';

  @override
  String get arrangerNewTrack => '新規';

  @override
  String arrangerTrackStats(int clips, int notes) {
    return '$clips クリップ · $notes ノート';
  }

  @override
  String get arrangerSettingsTitle => 'AI設定';

  @override
  String get arrangerSettingsHint => 'OpenAI、OpenRouter、LM Studio、Ollama などの互換サーバーに対応しています。';

  @override
  String get arrangerBaseUrl => 'サーバーURL';

  @override
  String get arrangerModel => 'モデル';

  @override
  String get arrangerApiKey => 'APIキー';

  @override
  String get arrangerApiKeyHint => 'このコンピューターにのみ保存されます';

  @override
  String get arrangerApiKeyKept => '空欄のままにすると現在のキーを保持します';

  @override
  String get arrangerApiKeyPresent => 'キー設定済み';

  @override
  String get arrangerApiKeyMissing => 'キーなし';

  @override
  String get arrangerLocalNoKey => 'ローカルサーバーの場合、キーは空欄でもかまいません。';

  @override
  String get arrangerForgetKey => '保存したキーを削除';

  @override
  String get arrangerTemperature => '創造性';

  @override
  String get arrangerMaxTokens => '最大トークン数';

  @override
  String get arrangerTimeout => 'タイムアウト';

  @override
  String get arrangerTimeoutHint => 'アレンジ生成時にモデルを待つ最大秒数です。遅いモデルやローカルサーバーでは増やしてください。';

  @override
  String get arrangerAnalyzeBrief => 'アレンジ前にブリーフを分析';

  @override
  String get arrangerAnalyzeBriefHelp => 'スタイル、スケール、パターン、楽器編成を調べるために最初の呼び出しを行います。遅いローカルモデルではオフにすると呼び出しを節約できます。';

  @override
  String get arrangerAutoRepair => 'プランを自動修復';

  @override
  String get arrangerAutoRepairHelp => 'プランが指定範囲を満たさない、または無効な音がある場合に追加の呼び出しで修正します。オフにすると「洗練」を押したときだけ実行します。';

  @override
  String get arrangerTestConnection => '接続をテスト';

  @override
  String get arrangerTestingConnection => 'テスト中…';

  @override
  String get arrangerTestOk => '接続に成功しました。モデルが応答しました。';

  @override
  String arrangerTestFailed(String error) {
    return '接続に失敗しました：$error';
  }

  @override
  String get arrangerKeySecurity => 'キーは制限された権限の別ファイルに保存され、プロジェクトやログには書き込まれません。';

  @override
  String get arrangerInvalidUrl => 'URLは http:// または https:// で始まり、サーバーを含む必要があります。';

  @override
  String get arrangerSave => '保存';

  @override
  String get arrangerHideKey => 'キーを隠す';

  @override
  String get arrangerShowKey => 'キーを表示';

  @override
  String get aiArrangementApplied => 'アレンジを適用しました';

  @override
  String get mixToolbarButton => 'ミックスアシスタント';

  @override
  String get mixToolbarTooltip => 'ミックスを分析・修正';

  @override
  String get mixDialogTitle => 'ミックスアシスタント';

  @override
  String get mixPromptLabel => 'ミックスの目標は？';

  @override
  String get mixPromptHint => '例: -14 LUFS、-1 dBTP、ポップ、控えめ、マスターのみ';

  @override
  String get mixMasterOnly => 'マスターバスのみ';

  @override
  String get mixAnalyze => 'ミックスを分析';

  @override
  String get mixAnalyzing => 'ミックスを分析中…';

  @override
  String get mixApplyAll => 'すべての修正を適用';

  @override
  String get mixApplyIssue => '適用';

  @override
  String get mixNoIssues => '問題は見つかりませんでした';

  @override
  String get mixIssues => '問題';

  @override
  String get mixPlan => '修正プラン';

  @override
  String get mixTargets => '目標';

  @override
  String get mixMaster => 'マスター';

  @override
  String get mixApplied => 'ミックスの修正を適用しました';

  @override
  String get mixBusy => 'ミックス分析がすでに実行中です';

  @override
  String get mixFailed => 'ミックス分析に失敗しました';

  @override
  String get mixClose => '閉じる';

  @override
  String get mixRetry => '再分析';

  @override
  String get mixProjectEmpty => 'ミックスを分析する前にトラックを追加してください';

  @override
  String get mixLoudness => 'ラウドネス';

  @override
  String get mixTruePeak => 'トゥルーピーク';

  @override
  String get mixProfile => 'バランス';

  @override
  String get mixSeverityHigh => '高';

  @override
  String get mixSeverityMedium => '中';

  @override
  String get mixSeverityLow => '低';

  @override
  String get mixNoMoves => '自動修正なし';

  @override
  String get aiGenerateClip => 'AI で生成…';

  @override
  String get aiRegenerateClip => 'AI で再生成…';

  @override
  String get aiGenerateAtPlayhead => 'AI でクリップを生成…';

  @override
  String get aiToolbarButton => 'AI';

  @override
  String get aiToolbarTooltip => '選択したインストゥルメントトラックに AI でクリップを生成';

  @override
  String get aiNoInstrumentTrack => 'AI 生成を使うにはインストゥルメントトラックを作成または選択してください。';

  @override
  String get prefSectionDebug => 'デバッグ';

  @override
  String get prefDebugMode => 'デバッグモード';

  @override
  String get prefDebugModeHelp => '上部バーにデバッグボタンを表示し、AIアレンジのプロンプトを含むアプリの活動を記録します。';

  @override
  String get debugConsoleTitle => 'デバッグコンソール';

  @override
  String get debugConsoleLive => 'ライブ';

  @override
  String get debugConsolePaused => '一時停止';

  @override
  String get debugConsolePause => '一時停止';

  @override
  String get debugConsoleResume => '再開';

  @override
  String get debugConsoleClear => 'クリア';

  @override
  String get debugConsoleCopy => 'コピー';

  @override
  String get debugConsoleEmpty => 'まだ活動がありません。AIアレンジを実行すると、送受信したプロンプトが表示されます。';

  @override
  String get prefSectionRemote => 'リモートコントロール';

  @override
  String get prefRemoteEnable => 'LAN リモートコントロールを有効にする';

  @override
  String get prefRemotePort => 'ポート';

  @override
  String get prefRemoteCode => 'ペアリングコード';

  @override
  String get prefRemoteCopy => 'コピー';

  @override
  String get prefRemoteCopied => 'コードをコピーしました';

  @override
  String get prefRemoteNewCode => '新しいコード';

  @override
  String get prefRemoteAddress => 'アドレス';

  @override
  String prefRemoteClients(int count) {
    return '$count クライアント接続中';
  }

  @override
  String prefRemoteRunning(int port) {
    return 'ポート $port でサーバー稼働中';
  }

  @override
  String get prefRemoteStopped => 'サーバー停止中';

  @override
  String get prefRemoteWarning => 'コードを知っているローカルネットワーク上の誰でもこの DAW を操作できます。';

  @override
  String prefRemoteError(String error) {
    return '起動できませんでした: $error';
  }

  @override
  String get prefRemoteHelp => 'リモートアプリでこのアドレスとコードを入力してください。';

  @override
  String get prefNavAudio => 'オーディオ';

  @override
  String get prefNavPlugins => 'プラグイン';

  @override
  String get prefNavMidi => 'MIDI';

  @override
  String get prefNavRemote => 'リモートコントロール';

  @override
  String get prefNavInterface => 'インターフェース';

  @override
  String get prefNavShortcuts => 'ショートカット';

  @override
  String get prefNavVersion => 'バージョン';

  @override
  String get prefAudioIntro => 'オーディオの出力・入力とエンジンのパフォーマンス。';

  @override
  String get prefPluginsIntro => 'プラグインライブラリとエンジンが索引するフォルダー。';

  @override
  String get prefMidiIntro => '入力デバイスとレイテンシー補正。';

  @override
  String get prefRemoteIntro => 'ローカルネットワーク上の別のデバイスから DAW を操作します。';

  @override
  String get prefInterfaceIntro => 'テーマ、インターフェースの言語、開発向けオプション。';

  @override
  String get prefShortcutsIntro => 'アプリのキーボードショートカットを確認・変更します。';

  @override
  String get prefVersionIntro => 'インストールされているバージョンの情報。';

  @override
  String get prefSectionAudio => 'オーディオデバイス';

  @override
  String prefPluginsStatus(int count) {
    return '$count 個のプラグインを索引済み';
  }

  @override
  String get prefPluginsScanning => 'ライブラリをスキャン中…';

  @override
  String get prefPluginsRescan => 'プラグインを再スキャン';

  @override
  String get prefPluginsScanHint => 'スキャンはバックグラウンドで実行され、終了すると一覧が更新されます。';

  @override
  String get prefPluginsIndexedDirs => '索引するフォルダー';

  @override
  String get prefPluginsAddDir => 'フォルダーを追加';

  @override
  String get prefPluginsAddDirTitle => 'プラグインフォルダーを追加';

  @override
  String get prefPluginsAddDirHelp => 'VST3 プラグインを含む絶対パスを入力してください。ホームフォルダーは ~ で指定できます。フォルダーが存在しない場合は作成されます。';

  @override
  String get prefPluginsAddDirHint => '絶対パスまたは ~/VST3';

  @override
  String get prefPluginsRemoveDir => 'フォルダーを削除';

  @override
  String get prefPluginsRestoreDefaults => 'デフォルトに戻す';

  @override
  String get prefPluginsDirsChanged => '変更を保存しました。ライブラリを更新するには再スキャンを押してください。';

  @override
  String prefPluginsDataDir(String path) {
    return '設定の保存先: $path';
  }

  @override
  String get prefPluginsPathEmpty => 'パスを入力してください。';

  @override
  String get prefPluginsDirsHelp => 'VST3 プラグイン（.vst3）をここに置いてください。エンジンがこれらのフォルダーを走査して登録します。';

  @override
  String get prefPluginsDirExists => '利用可能';

  @override
  String get prefPluginsDirMissing => '存在しません';

  @override
  String get prefPluginsNoDirectories => 'このシステムの検索パスが見つかりませんでした。';

  @override
  String get prefPluginsAuNote => 'macOS では AudioUnit はフォルダーではなくシステムの登録情報から検出されます。';

  @override
  String get prefPluginsEmpty => 'まだプラグインが索引されていません。再スキャンを押してフォルダーを検索してください。';

  @override
  String get prefMidiScanHint => 'MIDI デバイスは接続すると自動的に検出されます。';

  @override
  String get prefLanguageHelp => '変更はすべてのウィンドウにすぐ反映されます。';

  @override
  String get prefShortcutsTitle => 'キーボードショートカット';

  @override
  String get prefShortcutsHint => '組み合わせをクリックすると変更できます。マウス修飾キー（スナップを無効にするキーなど）はここでは編集できません。';

  @override
  String get prefShortcutEdit => 'ショートカットを変更';

  @override
  String get prefShortcutReset => 'ショートカットをリセット';

  @override
  String get prefShortcutResetAll => 'すべてリセット';

  @override
  String get prefShortcutDialogTitle => '新しいショートカット';

  @override
  String get prefShortcutPressKeys => 'キーの組み合わせを押してください…';

  @override
  String prefShortcutConflict(String action) {
    return 'その組み合わせは「$action」に割り当てられています。';
  }

  @override
  String get prefShortcutSaveProject => 'プロジェクトを保存';

  @override
  String get prefShortcutOpenProject => 'プロジェクトを開く';

  @override
  String get prefShortcutNewProject => '新規プロジェクト';

  @override
  String get prefShortcutCopyClip => 'クリップをコピー';

  @override
  String get prefShortcutPasteClip => 'クリップを貼り付け';

  @override
  String get prefShortcutPlayPause => '再生 / 一時停止';

  @override
  String get prefShortcutRecord => '録音';

  @override
  String get prefShortcutSelectAllClips => 'すべてのクリップを選択';

  @override
  String get prefShortcutClearSelection => '選択を解除';

  @override
  String get prefShortcutDeleteSelection => '選択範囲を削除';

  @override
  String get prefShortcutSplitClip => '再生ヘッドでクリップを分割';

  @override
  String get prefShortcutKeySpace => 'スペース';

  @override
  String get prefShortcutKeyDelete => 'Delete';

  @override
  String get appMenuPerformance => 'パフォーマンス (MiniLab 3)';

  @override
  String get performanceTitle => 'パフォーマンス';

  @override
  String get performanceSubtitle => '選択トラックのハードウェア操作';

  @override
  String get performanceTrack => 'トラック';

  @override
  String get performanceDevice => 'デバイス';

  @override
  String get performanceSoftTakeover => 'ソフトテイクオーバー';

  @override
  String get performanceRelative => '相対エンコーダー';

  @override
  String get performanceLearn => '学習';

  @override
  String get performanceLearning => 'コントロールを動かしてください…';

  @override
  String get performanceCancelLearn => 'キャンセル';

  @override
  String get performanceNoTrack => 'トラックを選択または作成してください';

  @override
  String get performanceNoDevice => 'このトラックには操作可能なデバイスがありません';

  @override
  String get performanceEncoder => 'ENC';

  @override
  String get performanceFader => 'FADER';

  @override
  String get performanceTrackVolume => 'トラック音量';

  @override
  String get performanceTrackPan => 'トラックパン';

  @override
  String get performanceMasterVolume => 'マスター音量';

  @override
  String get performanceNoParameter => 'パラメーターなし';

  @override
  String get performanceInput => 'MIDI 入力';

  @override
  String get performanceNoInput => 'MIDI 入力なし';

  @override
  String get performanceHintCatch => 'ノブまたはフェーダーを動かしてください。現在値に達すると追従します。';

  @override
  String get performanceHintLearn => 'コントロールのターゲットアイコンを押してから動かすと CC を再割り当てできます。';

  @override
  String get performanceActions => 'トランスポートとアクション';

  @override
  String get performanceActionHint => 'ターゲットアイコンを押してから、パッドかボタンを押します。';

  @override
  String get performanceActionUnassigned => '未割り当て';

  @override
  String get performanceActionClear => 'トリガーを消去';

  @override
  String get performanceLearningAction => 'パッドかボタンを押してください…';

  @override
  String get performanceTapTempo => 'タップテンポ';

  @override
  String get performanceClose => '閉じる';

  @override
  String performanceParamCount(int count) {
    return '$count パラメーター';
  }

  @override
  String get performanceCatch => 'キャッチ';

  @override
  String get performanceMidiActivity => 'MIDI アクティビティ';

  @override
  String get performanceGenericController => '汎用コントローラー';

  @override
  String get performanceMiniLab => 'MiniLab 3';

  @override
  String get brainDialogTitle => 'Studio Brain（ローカルAI）';

  @override
  String get brainLocalBadge => 'LLMなし・オフライン';

  @override
  String get brainTaskCompose => 'ゼロから作曲';

  @override
  String get brainTaskExtend => '拡張';

  @override
  String get brainTaskComplement => '補完';

  @override
  String get brainTaskFix => '修正';

  @override
  String get brainPromptHint => 'やりたいことを書いてください：\"ダークなトラップ\"、\"明るいポップ\"、\"壮大なサントラ\"など';

  @override
  String get brainStyleLabel => 'スタイル：';

  @override
  String get brainStyleAuto => '自動（プロンプトから）';

  @override
  String get brainSeedLabel => 'シード：';

  @override
  String get brainPrivacyNote => '100%ローカル・外部送信なし';

  @override
  String get brainReplacesTrack => '内容を置き換え';

  @override
  String get brainFeedbackQuestion => 'このプランは役に立ちましたか？';

  @override
  String get brainFeedbackUpTooltip => '良い — これから学ぶ';

  @override
  String get brainFeedbackDownTooltip => '今ひとつ — この方向を避ける';

  @override
  String get brainFeedbackNote => 'フィードバックは今後の生成に反映されます（ローカルファイル）';

  @override
  String get brainClose => '閉じる';

  @override
  String get brainApplyButton => 'プロジェクトに適用';

  @override
  String get brainGenerateButton => '生成';

  @override
  String get brainToolbarButton => 'Brain';

  @override
  String get brainToolbarTooltip => 'Studio Brain：作曲・拡張・補完・修正 — LLMなしのローカルAI';

  @override
  String get brainMusicVaeButton => '🎵 メロディ（MusicVAE）';

  @override
  String get agentWelcome => 'こんにちは！プロダクション・コパイロットです。作曲・拡張・補完・修正を依頼できます。プロジェクトとプラグインを把握しています。';

  @override
  String get agentInputHint => 'プロジェクトについて何でも依頼…';

  @override
  String get agentToolbarTooltip => 'Studio Brain：プロジェクトのライブAIコパイロット';
}
