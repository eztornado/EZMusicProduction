// Cadence UI — app shell, demo project loader, timeline + transport.
// Multi-window: lower zones (piano roll / automation / mixer) can UNDOCK
// into their own OS windows (desktop_multi_window, one FlutterEngine per
// window) — every window attaches to the SAME engine handle, so edits work
// from anywhere (multi-monitor, Cubase/Mixcraft style).

import 'dart:async';
import 'dart:ui' show AppExitResponse;
import 'dart:convert';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'app_paths.dart';
import 'controller/controller_service.dart';
import 'engine/engine_service.dart';
import 'engine/plugin_directories.dart';
import 'l10n/l10n.dart';
import 'l10n/locale_store.dart';
import 'remote/remote_settings.dart';

import 'ai/agent_service.dart';
import 'ai/ai_settings.dart';
import 'debug/debug_log.dart';
import 'debug/debug_settings.dart';
import 'shortcuts/shortcut_settings.dart';
import 'ui/mix_assistant_dialog.dart' show showMixAssistantDialog;
import 'ui/app_alert.dart';
import 'ui/agent_chat_panel.dart';
import 'ui/automation_lane.dart';
import 'ui/debug_console_window.dart';
import 'ui/design.dart';
import 'ui/export_dialog.dart';
import 'ui/theme_settings.dart';
import 'ui/sound_library_dialog.dart';
import 'ui/mixer_zone.dart';
import 'ui/performance_panel.dart' show showPerformancePanel;
import 'ui/project_dialogs.dart';
import 'ui/piano_roll.dart';
import 'ui/preferences_dialog.dart';
import 'ui/remote_dialog.dart';
import 'ui/timeline_view.dart';
import 'ui/transport_bar.dart';

Future<void> main(List<String> args) async {
  // Datos persistentes por plataforma (configuración, plugins propios,
  // proyectos y exportaciones). También migra ajustes antiguos de
  // ~/Music/Cadence la primera vez.
  ensureCadenceDirectories();
  // Idioma elegido en Preferencias. Cada ventana es un proceso aparte, asi
  // que lo lee tambien la principal.
  LocaleStore.load();
  // Paleta elegida en Preferencias > Interfaz > Tema. Se aplica antes de
  // construir MaterialApp para que el primer frame ya salga con sus colores.
  ThemeStore.load();
  // Preferencias del control remoto (mismo fichero de interfaz). Solo la
  // ventana principal arranca el servidor; las sub-ventanas comparten motor.
  RemoteSettings.load();
  AiSettings.load();
  DebugSettings.load();
  ShortcutSettings.load();
  // Captura debugPrint y deja el log listo en todas las ventanas/procesos.
  DebugLog.configure();
  // Sub-window engines relaunch main with ['multi_window', windowId, json].
  if (args.isNotEmpty && args[0] == 'multi_window') {
    final conf =
        args.length > 2 && args[2].isNotEmpty
            ? (jsonDecode(args[2]) as Map<String, dynamic>)
            : <String, dynamic>{};
    final handle = (conf['engine'] as num).toInt();
    final service = EngineService.attachEngine(handle);
    service.refresh();
    // Own frame tick + periodic snapshot refresh (this isolate has no UI
    // ticker tied to the main window).
    final frameTick = ValueNotifier<int>(0);
    Timer.periodic(const Duration(milliseconds: 33), (_) => frameTick.value++);
    Timer.periodic(const Duration(milliseconds: 150), (_) {
      service.pumpPluginJobs();
      service.refresh();
    });
    WindowController.fromCurrentEngine(); // binds this engine to its window
    runApp(
      SubWindowApp(
        panel: conf['panel'] as String? ?? 'mixer',
        clipId: conf['clipId'] as int? ?? -1,
        service: service,
        frameTick: frameTick,
      ),
    );
    return;
  }
  runApp(const CadenceApp());
}

/// Full-window host for one undocked panel.
class SubWindowApp extends StatelessWidget {
  const SubWindowApp({
    super.key,
    required this.panel,
    required this.clipId,
    required this.service,
    required this.frameTick,
  });

  final String panel;
  final int clipId;
  final EngineService service;
  final ValueListenable<int> frameTick;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale?>(
      valueListenable: appLocale,
      builder:
          (context, locale, _) => ValueListenableBuilder<AppThemeId>(
            valueListenable: appTheme,
            builder:
                (context, theme, _) => MaterialApp(
                  debugShowCheckedModeBanner: false,
                  locale: locale,
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  // `supportedUiLocales` (y no la lista generada, que va en orden
                  // alfabetico) para que el idioma de reserva — sistema en un idioma que
                  // no hablamos — sea el espanol, no el ingles.
                  supportedLocales: supportedUiLocales,
                  onGenerateTitle: (context) => context.l10n.appTitle,
                  builder: (context, child) {
                    L10n.bind(context.l10n);
                    return child ?? const SizedBox.shrink();
                  },
                  theme: cadenceTheme(),
                  // El cuerpo se construye DENTRO del MaterialApp: necesita contexto de
                  // traducciones (y `panel` puede ser 'piano_roll' sin clip).
                  home: ValueListenableBuilder<AppThemeId>(
                    valueListenable: appTheme,
                    builder:
                        (context, theme, _) => Builder(
                          builder: (context) => Scaffold(body: _body(context)),
                        ),
                  ),
                ),
          ),
    );
  }

  Widget _body(BuildContext context) {
    switch (panel) {
      case 'piano_roll':
        return clipId > 0
            ? PianoRoll(service: service, clipId: clipId, frameTick: frameTick)
            : Center(child: Text(context.l10n.appNoClip));
      case 'automation':
        return AutomationLane(
          service: service,
          frameTick: frameTick,
          height: null,
        );
      case 'debug_console':
        return const DebugConsoleWindow();
      default:
        return MixerZone(service: service, frameTick: frameTick, height: null);
    }
  }
}

/// Tema común a la ventana principal y a las sub-ventanas. La paleta activa
/// la fija [ThemeStore]; las superficies y controles propios leen AppColors.
ThemeData cadenceTheme() {
  final p = AppColors.palette;
  final scheme =
      p.isLight
          ? ColorScheme.light(
            primary: p.accent,
            onPrimary: p.onAccent,
            secondary: p.accent,
            onSecondary: p.onAccent,
            surface: p.surface,
            onSurface: p.text,
            error: p.danger,
            onError: Colors.white,
            outline: p.border,
          )
          : ColorScheme.dark(
            primary: p.accent,
            onPrimary: p.onAccent,
            secondary: p.accent,
            onSecondary: p.onAccent,
            surface: p.surface,
            onSurface: p.text,
            error: p.danger,
            onError: Colors.white,
            outline: p.border,
          );
  return ThemeData(
    brightness: p.brightness,
    useMaterial3: true,
    scaffoldBackgroundColor: p.bgDeep,
    canvasColor: p.bgDeep,
    cardColor: p.surface,
    colorScheme: scheme,
    dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: p.textDim),
    textTheme: TextTheme(
      bodyLarge: TextStyle(color: p.text, fontSize: 13),
      bodyMedium: TextStyle(color: p.text, fontSize: 12),
      bodySmall: TextStyle(color: p.textDim, fontSize: 10.5),
      labelMedium: TextStyle(color: p.textDim, fontSize: 11),
    ),
    inputDecorationTheme: InputDecorationTheme(
      hintStyle: TextStyle(color: p.textFaint, fontSize: 12),
      labelStyle: TextStyle(color: p.textDim, fontSize: 12),
      prefixIconColor: p.textDim,
      suffixIconColor: p.textDim,
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: p.accent),
      ),
      enabledBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: p.border),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        color: p.surfaceHigh,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.borderStrong),
      ),
      textStyle: TextStyle(color: p.text, fontSize: 10.5),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: p.accent,
      inactiveTrackColor: p.border,
      thumbColor: p.text,
      overlayColor: p.accent.withValues(alpha: 0.12),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.surfaceHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: p.borderStrong),
      ),
      textStyle: TextStyle(color: p.text, fontSize: 12),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.borderStrong),
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(p.borderStrong),
      trackColor: const WidgetStatePropertyAll(Colors.transparent),
      radius: const Radius.circular(4),
    ),
  );
}

/// Compact toolbar button shared by the desktop shell. Hover and active states
/// are painted locally (the toolbar is a plain Container, not a Material card).
class _ToolbarButton extends StatefulWidget {
  const _ToolbarButton({
    required this.label,
    required this.onTap,
    this.icon,
    this.active = false,
    this.accent = false,
    this.tooltip,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool active;
  final bool accent;
  final String? tooltip;

  @override
  State<_ToolbarButton> createState() => _ToolbarButtonState();
}

class _ToolbarButtonState extends State<_ToolbarButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final foreground =
        widget.active || widget.accent
            ? AppColors.accent
            : (_hovered ? AppColors.text : AppColors.textDim);
    final background =
        widget.active
            ? AppColors.accentSoft
            : (_hovered
                ? AppColors.surfaceAlt
                : (widget.accent
                    ? AppColors.accentSoft.withValues(alpha: 0.35)
                    : Colors.transparent));
    return Tooltip(
      message: widget.tooltip ?? widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color:
                    widget.active
                        ? AppColors.accent.withValues(alpha: 0.55)
                        : Colors.transparent,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon != null) ...[
                  Icon(widget.icon, size: 14, color: foreground),
                  const SizedBox(width: 5),
                ],
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolbarSeparator extends StatelessWidget {
  const _ToolbarSeparator();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 16,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: AppColors.border,
    );
  }
}

class CadenceApp extends StatelessWidget {
  const CadenceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale?>(
      valueListenable: appLocale,
      builder:
          (context, locale, _) => ValueListenableBuilder<AppThemeId>(
            valueListenable: appTheme,
            builder:
                (context, theme, _) => MaterialApp(
                  debugShowCheckedModeBanner: false,
                  locale: locale,
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  // `supportedUiLocales` (y no la lista generada, que va en orden
                  // alfabetico) para que el idioma de reserva — sistema en un idioma que
                  // no hablamos — sea el espanol, no el ingles.
                  supportedLocales: supportedUiLocales,
                  onGenerateTitle: (context) => context.l10n.appTitle,
                  builder: (context, child) {
                    L10n.bind(context.l10n);
                    return child ?? const SizedBox.shrink();
                  },
                  theme: cadenceTheme(),
                  // Rebuild the shell when the palette changes: the custom
                  // painters read AppColors directly and do not depend on
                  // Theme.of, so the MaterialApp rebuild alone is not enough.
                  home: ValueListenableBuilder<AppThemeId>(
                    valueListenable: appTheme,
                    // New instance (not the const canonical one) so the
                    // StatefulWidget is updated and its whole subtree is
                    // rebuilt with the new AppColors values.
                    builder: (context, theme, _) => HomePage(),
                  ),
                ),
          ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  EngineService? _service;
  ControllerService? _controller;
  late final Ticker _ticker;
  late final AppLifecycleListener _lifecycle;
  final ValueNotifier<int> _frameTick = ValueNotifier(0);

  /// Fatal: la dylib del motor no se pudo cargar (sin servicio no hay app).
  /// Se guarda el error CRUDO; el texto traducido se compone en build().
  String? _dylibError;
  bool get _editorOpen => _service?.editorClipId != null;
  // Undocked panels: 'piano_roll' | 'automation' | 'mixer' → window id.
  final Map<String, String> _undocked = {};
  // Vertical size of the docked lower zone, per panel (drag the divider).
  final Map<String, double> _zoneHeights = {
    'piano_roll': 320,
    'automation': 190,
    'mixer': 320,
  };
  String? _visiblePanel; // which zone is docked right now

  double _zoneHeight(String panel) {
    final h = _zoneHeights[panel] ?? 260;
    // The zone never eats more than ~65% of the window; tracks keep space.
    final maxZone = MediaQuery.of(context).size.height * 0.65;
    return h.clamp(_minZoneHeight, maxZone);
  }

  static const double _minZoneHeight = 120;

  @override
  void initState() {
    super.initState();
    try {
      _service = EngineService();
    } catch (error) {
      _dylibError = error.toString();
    }
    final service = _service;
    if (service != null) {
      // Long-lived: mappings keep working while the performance panel is
      // closed, exactly like a hardware surface.
      _controller = ControllerService(service)..start();
    }
    // Flutter does not dispose the widget tree when the macOS window is
    // closed. Destroy the engine (and every live VST3 instance) explicitly on
    // exit; otherwise plugin static destructors run with live instances and
    // Analog Lab V aborts inside __cxa_finalize_ranges.
    _lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        _controller?.dispose();
        _controller = null;
        _service?.dispose();
        _service = null;
        return AppExitResponse.exit;
      },
      onDetach: () {
        _controller?.dispose();
        _controller = null;
        _service?.dispose();
        _service = null;
      },
    );
    ShortcutSettings.revision.addListener(_onShortcutsChanged);
    var frameCount = 0;
    _ticker = createTicker((_) {
      frameCount++;
      if (frameCount % 2 == 0) {
        _frameTick.value++; // ~30 fps for UI updates
        _service?.pumpPluginJobs(); // deferred plugin loads (project open)
      }
      if (frameCount % 60 == 0) _pruneClosedSubWindows();
    })..start();
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  void _openPerformance() {
    final service = _service;
    final controller = _controller;
    if (service == null || controller == null) return;
    showPerformancePanel(context, service, controller);
  }

  /// Opens [panel] in its own window and hides the docked copy.
  Future<void> _undock(String panel, String title, {int clipId = -1}) async {
    final service = _service;
    if (service == null || _undocked.containsKey(panel)) return;
    final conf = jsonEncode({
      'panel': panel,
      'clipId': clipId,
      'engine': service.engineHandleAddress,
      'title': title,
    });
    final controller = await WindowController.create(
      WindowConfiguration(arguments: conf, hiddenAtLaunch: false),
    );
    await controller.show();
    setState(() {
      _undocked[panel] = controller.windowId;
    });
  }

  /// Sub-windows that the user closed re-dock into the main window.
  Future<void> _pruneClosedSubWindows() async {
    if (_undocked.isEmpty) return;
    try {
      final all = await WindowController.getAll();
      final alive = all.map((w) => w.windowId).toSet();
      final closed =
          _undocked.entries
              .where((e) => !alive.contains(e.value))
              .map((e) => e.key)
              .toList();
      if (closed.isEmpty) return;
      setState(() {
        for (final panel in closed) {
          _undocked.remove(panel);
        }
      });
    } catch (_) {}
  }

  Future<void> _boot() async {
    final service = _service;
    if (service == null) return;

    service.loadDeviceSettings(); // may be absent on first run
    // The plugin folders are user-editable and persisted. Apply them before
    // the first scan so a custom list is never silently replaced by defaults.
    final pluginDirs = PluginDirectoryStore().load();
    service.setPluginSearchDirectories([
      for (final dir in pluginDirs) dir.path,
    ]);
    // The audio device opens lazily on the first play/record call.
    // The project starts EMPTY: open yours with Abrir (⌘O).
    service.updateWindowTitle();
    // Knowledge base de efectos para el agente: curados + enriquecimiento
    // LLM en background SI hay clave configurada. Nunca bloquea el arranque.
    if (AiSettings.hasKey) {
      unawaited(AgentService.instance(service).knowledge.start());
    }
    if (RemoteSettings.enabled) _startRemoteServer();
  }

  /// Arranca el servidor de control remoto si el usuario lo dejó activo en
  /// Preferencias. El puerto y el código se persisten para que la app remota
  /// pueda reconectar tras reiniciar la DAW.
  void _startRemoteServer() {
    final service = _service;
    if (service == null) return;
    final error = service.startRemoteServer(
      port: RemoteSettings.port,
      token: RemoteSettings.token,
    );
    if (error != null) {
      debugPrint('Remote server: $error');
      return;
    }
    RemoteSettings.save(
      enabled: true,
      port: service.remoteServerPort,
      token: service.remoteServerToken,
    );
  }

  /// Panel del copiloto (agente vivo) — abajo a la derecha.
  bool _agentPanelOpen = false;

  /// Abre la consola de depuración en su propia ventana. Solo existe mientras
  /// el modo debug está activo, así que no se ofrece en el arranque normal.
  Future<void> _openDebugConsole() async {
    if (_undocked.containsKey('debug_console')) return;
    await _undock('debug_console', context.l10n.debugConsoleTitle);
  }

  void _onShortcutsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    ShortcutSettings.revision.removeListener(_onShortcutsChanged);
    _lifecycle.dispose();
    _ticker.dispose();
    _frameTick.dispose();
    _service?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    if (service == null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              _dylibError == null
                  ? context.l10n.appEngineUnavailable
                  : context.l10n.appDylibError(_dylibError!),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.danger),
            ),
          ),
        ),
      );
    }

    // Which lower zone is docked right now (divider + per-panel heights).
    _visiblePanel =
        _editorOpen && service.editorClipId != null
            ? 'piano_roll'
            : service.mixerOpen
            ? 'mixer'
            : service.automationOpen
            ? 'automation'
            : null;

    return Scaffold(
      // Los atajos globales (espacio = play, R = grabar) DEPENDEN del foco:
      // mientras se escribe en el chat del agente (o cualquier campo de
      // texto) no deben existir bindings, o el CallbackShortcuts se come la
      // pulsación y el carácter nunca llega al campo. ListenableBuilder
      // sobre FocusManager repinta al cambiar el foco.
      body: ListenableBuilder(
        listenable: FocusManager.instance,
        builder: (context, _) {
          final bindings =
              _isEditingText()
                  ? const <ShortcutActivator, VoidCallback>{}
                  : <ShortcutActivator, VoidCallback>{
                    ShortcutSettings.activatorFor(ShortcutAction.saveProject):
                        () => _saveProject(context),
                    ShortcutSettings.activatorFor(ShortcutAction.openProject):
                        () => showOpenDialog(context, service),
                    ShortcutSettings.activatorFor(
                      ShortcutAction.newProject,
                    ): () {
                      final error = service.newEmptyProject();
                      if (error != null) showAppError(context, error);
                    },
                    ShortcutSettings.activatorFor(ShortcutAction.copyClip): () {
                      service.copySelectedClip();
                    },
                    ShortcutSettings.activatorFor(
                      ShortcutAction.pasteClip,
                    ): () {
                      final error = service.pasteClipboard();
                      if (error != null) showAppError(context, error);
                    },
                    // Cubase-style transport keys.
                    ShortcutSettings.activatorFor(
                      ShortcutAction.playPause,
                    ): () {
                      // Play/pausa también cierra la toma: no debería hacer falta
                      // volver a pulsar R para ver lo que se acaba de tocar.
                      if (service.isRecording) {
                        service.stopRecord();
                      } else if (service.isPlaying) {
                        service.pause();
                      } else {
                        final error = service.play();
                        if (error != null) showAppError(context, error);
                      }
                    },
                    ShortcutSettings.activatorFor(ShortcutAction.record): () {
                      if (service.isRecording) {
                        service.stopRecord();
                      } else {
                        final error = service.startRecord();
                        if (error != null) showAppError(context, error);
                      }
                    },
                  };
          return CallbackShortcuts(
            bindings: bindings,
            child: Focus(
              autofocus: true,
              child: Stack(
                children: [
                  Column(
                    children: [
                      // Toolbar: proyecto + vistas + estado. La distribución no cambia
                      // (barra superior, timeline, zona inferior, transporte); solo el
                      // lenguaje visual: botones compactos, un único acento y jerarquía.
                      Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: AppColors.bgPanel,
                          border: Border(
                            bottom: BorderSide(color: AppColors.border),
                          ),
                        ),
                        child: Row(
                          children: [
                            GestureDetector(
                              onTap: () => showAboutAppDialog(context),
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(5),
                                      child: Image.asset(
                                        'assets/branding/icon.png',
                                        width: 22,
                                        height: 22,
                                        fit: BoxFit.cover,
                                        filterQuality: FilterQuality.high,
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                    Text(
                                      context.l10n.projectAppName,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.1,
                                        color: AppColors.text,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            const _ToolbarSeparator(),
                            const SizedBox(width: 4),
                            Expanded(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    _ToolbarButton(
                                      icon: Icons.note_add_outlined,
                                      label: context.l10n.appMenuNew,
                                      onTap: () {
                                        final error = service.newEmptyProject();
                                        if (error != null) {
                                          showAppError(context, error);
                                        }
                                      },
                                    ),
                                    _ToolbarButton(
                                      icon: Icons.folder_open_outlined,
                                      label: context.l10n.appMenuOpen,
                                      onTap:
                                          () =>
                                              showOpenDialog(context, service),
                                    ),
                                    _ToolbarButton(
                                      icon: Icons.save_outlined,
                                      label: context.l10n.appMenuSave,
                                      onTap: () => _saveProject(context),
                                    ),
                                    _ToolbarButton(
                                      icon: Icons.ios_share_rounded,
                                      label: context.l10n.appMenuExport,
                                      onTap:
                                          () => showExportDialog(
                                            context,
                                            service,
                                          ),
                                    ),
                                    const SizedBox(width: 3),
                                    const _ToolbarSeparator(),
                                    const SizedBox(width: 1),
                                    _ToolbarButton(
                                      icon: Icons.library_music_outlined,
                                      label: context.l10n.appMenuSounds,
                                      onTap:
                                          () => showSoundLibraryDialog(
                                            context,
                                            service,
                                          ),
                                    ),
                                    _ToolbarButton(
                                      icon: Icons.psychology_alt_rounded,
                                      label: context.l10n.brainToolbarButton,
                                      accent: true,
                                      active: _agentPanelOpen,
                                      tooltip: context.l10n.agentToolbarTooltip,
                                      onTap:
                                          () => setState(
                                            () =>
                                                _agentPanelOpen =
                                                    !_agentPanelOpen,
                                          ),
                                    ),
                                    _ToolbarButton(
                                      icon: Icons.tune_rounded,
                                      label: context.l10n.mixToolbarButton,
                                      tooltip: context.l10n.mixToolbarTooltip,
                                      onTap:
                                          () => showMixAssistantDialog(
                                            context,
                                            service,
                                          ),
                                    ),
                                    const SizedBox(width: 3),
                                    const _ToolbarSeparator(),
                                    const SizedBox(width: 1),
                                    _ToolbarButton(
                                      icon: Icons.grid_on_rounded,
                                      label: context.l10n.appMenuGrid,
                                      active: service.snapToGrid,
                                      onTap: () {
                                        service.toggleSnapToGrid();
                                        setState(() {});
                                      },
                                    ),
                                    _ToolbarButton(
                                      icon: Icons.equalizer_rounded,
                                      label: context.l10n.appMenuMixer,
                                      active: service.mixerOpen,
                                      onTap: () {
                                        service.toggleMixerOpen();
                                        setState(() {});
                                      },
                                    ),
                                    _ToolbarButton(
                                      icon: Icons.graphic_eq_rounded,
                                      label: '',
                                      tooltip: context.l10n.appMenuPerformance,
                                      onTap: _openPerformance,
                                    ),
                                    _ToolbarButton(
                                      icon: Icons.piano_rounded,
                                      label: context.l10n.appMenuPianoRoll,
                                      active: _editorOpen,
                                      onTap: () {
                                        final service = _service;
                                        if (service == null) return;
                                        if (_editorOpen) {
                                          service.closeEditor();
                                        } else if (service.selectedClipIsMidi) {
                                          service.openEditor(
                                            service.selectedClipId!,
                                          );
                                        }
                                        setState(() {});
                                      },
                                    ),
                                    const SizedBox(width: 3),
                                    const _ToolbarSeparator(),
                                    const SizedBox(width: 1),
                                    ListenableBuilder(
                                      listenable: service,
                                      builder: (context, _) {
                                        final running =
                                            service.remoteServerRunning;
                                        return _ToolbarButton(
                                          icon:
                                              running
                                                  ? Icons.wifi_tethering
                                                  : Icons.wifi_tethering_off,
                                          label: context.l10n.appMenuRemote,
                                          active: running,
                                          onTap:
                                              () => showRemoteControlDialog(
                                                context,
                                                service,
                                              ),
                                        );
                                      },
                                    ),
                                    ValueListenableBuilder<bool>(
                                      valueListenable: DebugSettings.notifier,
                                      builder: (context, debugEnabled, _) {
                                        if (!debugEnabled) {
                                          return const SizedBox.shrink();
                                        }
                                        return _ToolbarButton(
                                          icon: Icons.terminal_rounded,
                                          label: context.l10n.appMenuDebug,
                                          tooltip:
                                              context.l10n.appMenuDebugTooltip,
                                          onTap: _openDebugConsole,
                                        );
                                      },
                                    ),
                                    _ToolbarButton(
                                      icon: Icons.settings_outlined,
                                      label: '',
                                      tooltip: context.l10n.appMenuPreferences,
                                      onTap:
                                          () => showPreferencesDialog(
                                            context,
                                            service,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 200,
                              child: Text(
                                context.l10n.appStatusLine(
                                  '${service.trackCount}',
                                  service.snapshot.durationSeconds
                                      .toStringAsFixed(2),
                                ),
                                textAlign: TextAlign.right,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textFaint,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: AppColors.border),
                      Expanded(
                        child: TimelineView(
                          service: service,
                          frameTick: _frameTick,
                          onOpenMidiEditor: (clipId) {
                            service.openEditor(clipId);
                            service.closeMixer();
                            setState(() {});
                          },
                        ),
                      ),
                      // Undocked zones live in their own window; the main window hides
                      // them so the tracks get the space. Closing the sub-window re-docks.
                      if (_visiblePanel != null) ...[
                        // Divider between tracks and the lower zone: DRAG vertically to
                        // give the zone more/less vertical space (Cubase-style).
                        GestureDetector(
                          onVerticalDragUpdate: (d) {
                            final panel = _visiblePanel!;
                            setState(() {
                              _zoneHeights[panel] =
                                  ((_zoneHeights[panel] ?? 260) - d.delta.dy)
                                      .clamp(_minZoneHeight, double.infinity);
                            });
                          },
                          child: MouseRegion(
                            cursor: SystemMouseCursors.resizeRow,
                            child: Container(
                              height: 8,
                              color: AppColors.bgPanel,
                              alignment: Alignment.center,
                              child: Container(
                                width: 44,
                                height: 2,
                                color: AppColors.borderStrong,
                              ),
                            ),
                          ),
                        ),
                        if (_visiblePanel == 'piano_roll' &&
                            !_undocked.containsKey('piano_roll'))
                          SizedBox(
                            height: _zoneHeight('piano_roll'),
                            child: PianoRoll(
                              service: service,
                              clipId: service.editorClipId!,
                              frameTick: _frameTick,
                              onUndock:
                                  () => _undock(
                                    'piano_roll',
                                    context.l10n.appWindowPianoRoll,
                                    clipId: service.editorClipId!,
                                  ),
                            ),
                          )
                        else if (_visiblePanel == 'mixer' &&
                            !_undocked.containsKey('mixer'))
                          SizedBox(
                            height: _zoneHeight('mixer'),
                            child: MixerZone(
                              service: service,
                              frameTick: _frameTick,
                              onUndock:
                                  () => _undock(
                                    'mixer',
                                    context.l10n.appWindowMixer,
                                  ),
                            ),
                          )
                        else if (_visiblePanel == 'automation' &&
                            !_undocked.containsKey('automation'))
                          SizedBox(
                            height: _zoneHeight('automation'),
                            child: AutomationLane(
                              service: service,
                              frameTick: _frameTick,
                              onUndock:
                                  () => _undock(
                                    'automation',
                                    context.l10n.appWindowAutomation,
                                  ),
                            ),
                          ),
                        Divider(height: 1, color: AppColors.border),
                      ],
                      TransportBar(
                        service: service,
                        frameTick: _frameTick,
                        onError: (error) => showAppError(context, error),
                      ),
                    ],
                  ),
                  // Chat del agente vivo (fusión Brain/Arreglo): overlay flotante
                  // abajo a la derecha, por encima de timeline y zonas inferiores.
                  if (_agentPanelOpen)
                    Positioned(
                      right: 14,
                      bottom: 14,
                      child: AgentChatPanel(
                        service: service,
                        onClose: () => setState(() => _agentPanelOpen = false),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// True si el foco está dentro de un campo de texto (chat del agente,
  /// renombrar pista/clips…): los atajos globales deben soltar la tecla para
  /// que se pueda escribir espacio, R, etc.
  bool _isEditingText() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    if (context.widget is EditableText || context.widget is TextField) {
      return true;
    }
    var editing = false;
    context.visitAncestorElements((element) {
      if (element.widget is EditableText || element.widget is TextField) {
        editing = true;
        return false;
      }
      return true;
    });
    return editing;
  }

  /// Guardar: reuses the current file when there is one, otherwise the
  /// name dialog. ⌘S routes here too.
  void _saveProject(BuildContext context) {
    final service = _service;
    if (service == null) return;
    if (service.lastProjectPath != null) {
      service.saveProject(service.lastProjectPath!);
    } else {
      showSaveAsDialog(context, service);
    }
  }
}
