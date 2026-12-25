// AgentService: el copiloto vivo del DAW.
//
// Une las tres patas del sistema:
//   - LocalAppController (C ABI en proceso) → estado y acciones del engine
//   - BrainService (cerebro local 2.0: compose/extend/fix + feedback)
//   - EngineService (MusicVAE: modelos Magenta instalados)
//
// Expone las tools al LLM vía tool-calling (OpenAI-compatible) y mantiene
// el historial del chat para que el panel sobreviva a abrirse y cerrarse.
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';

import '../engine/engine_service.dart';
import 'brain_service.dart';
import 'local_app_controller.dart';
import 'agent_chat_logger.dart';
import '../debug/debug_settings.dart';
import 'plugin_knowledge_service.dart';
import 'web_search_service.dart';

/// Una entrada del log del chat (user/assistant/tool/error).
class AgentChatEntry {
  const AgentChatEntry.assistant(this.text)
    : kind = AgentChatKind.assistant,
      tool = null;
  const AgentChatEntry.user(this.text) : kind = AgentChatKind.user, tool = null;
  const AgentChatEntry.tool(this.tool, this.text) : kind = AgentChatKind.tool;
  const AgentChatEntry.error(this.text)
    : kind = AgentChatKind.error,
      tool = null;

  final String text;
  final String? tool;
  final AgentChatKind kind;
}

enum AgentChatKind { user, assistant, tool, error }

class AgentService {
  AgentService._({
    required this.engineService,
    required this.brainService,
    required this.controller,
    required this.knowledge,
  });

  final EngineService engineService;
  final BrainService brainService;
  final LocalAppController controller;

  /// Knowledge base de efectos (curados EZ + enriquecimiento LLM cacheado).
  final PluginKnowledgeService knowledge;
  final PlanStore _planStore = PlanStore();

  /// Log visible del chat (sobrevive a cerrar y abrir el panel).
  final List<AgentChatEntry> chat = [];

  List<AgentMessage> _history = [];
  bool busy = false;

  /// Compone el system prompt: base + manual del programa (L0) + una línea
  /// por efecto instalado (L3; el detalle va por plugin_info). Se repinta
  /// cuando la knowledge base termina de enriquecerse.
  void _refreshSystemPrompt() {
    final content = agentSystemPrompt(
      appName: 'EZMusicProduction',
      programManualText: programManual(),
      pluginLines: knowledge.pluginLines(),
    );
    if (_history.isEmpty) {
      _history = [AgentMessage(role: 'system', content: content)];
    } else {
      _history[0] = AgentMessage(role: 'system', content: content);
    }
  }

  /// Configuración del LLM inyectada por la UI desde AiSettings.
  AiSettingsSnapshot aiSettings = const AiSettingsSnapshot(
    baseUrl: 'https://openrouter.ai/api/v1',
    model: 'openai/gpt-4.1-mini',
    apiKey: '',
  );

  static AgentService? _instance;

  static AgentService instance(EngineService engineService) {
    final existing = _instance;
    if (existing != null && identical(existing.engineService, engineService)) {
      return existing;
    }
    final service = AgentService._(
      engineService: engineService,
      brainService: BrainService.instance(engineService.engine),
      controller: LocalAppController(engineService.engine),
      knowledge: PluginKnowledgeService(engineService),
    );
    service._refreshSystemPrompt();
    // Si la knowledge base termina de enriquecerse, el prompt se actualiza.
    service.knowledge.addListener(service._refreshSystemPrompt);
    _instance = service;
    return service;
  }

  AgentConfig _agentConfig() {
    final settings = aiSettings;
    return AgentConfig(
      baseUrl: settings.baseUrl,
      model: settings.model,
      apiKey: settings.apiKey,
      temperature: settings.temperature,
      maxTokens: settings.maxTokens,
      timeoutSeconds: settings.timeoutSeconds,
    );
  }

  /// Tools expuestas al LLM. El compositor local (brain) y el estado del
  /// proyecto van por [controller]; MusicVAE por [engineService].
  List<AgentTool> buildTools() {
    final controller = this.controller;
    final brainService = this.brainService;
    final engineService = this.engineService;
    return defaultTools(
      projectContext: controller.projectContext,
      compose: (request) => brainService.runForAgent(request),
      planStore: _planStore,
      applyPlan: (planJson) async {
        final result = await controller.applyArrangementPlan(planJson);
        _syncUi();
        return result;
      },
      mixAnalyze: (
          {String prompt = '',
          double targetLufs = -14,
          double truePeak = -1,
          int profile = -1,
          bool masterOnly = false,
          Map<String, double>? roleBalanceDb,
          bool? gentle,
          bool? allowEq,
          bool? allowDynamics}) =>
          controller.mixAnalyze(
            prompt: prompt,
            targetLufs: targetLufs,
            truePeak: truePeak,
            profile: profile,
            masterOnly: masterOnly,
            roleBalanceDb: roleBalanceDb,
            gentle: gentle,
            allowEq: allowEq,
            allowDynamics: allowDynamics,
          ),
      mixState: () => _waitMixState(controller),
      mixApply: ({String? issueId, String? movesJson}) async {
        final result = await controller.mixApply(
          issueId: issueId,
          movesJson: movesJson,
        );
        _syncUi();
        return result;
      },
      engineCommand: (cmd, params) async {
        final result = await controller.command(cmd, params);
        _syncUi();
        return result;
      },
      pluginInfo: (name, trackId, slot) => knowledge.info(name, trackId, slot),
      webSearch: (query) => WebSearchService.search(query),
      webFetch: (url) => WebSearchService.fetchPage(url),
      researchReference: (reference) =>
          WebSearchService.researchReference(reference),
      findMidi: (query) => WebSearchService.searchMidi(query),
      readMidi: (url) => WebSearchService.fetchMidiSummary(url),
      musicvaeMelody: ({int? trackId, int bars = 8, int? seed}) async {
        final resolvedTrack = trackId ?? await _firstMelodyTrack(controller);
        if (resolvedTrack == null) {
          return {
            'error': 'no hay ninguna pista MIDI con clips para regenerar',
          };
        }
        final clipId = await regenerateMelodyMusicVAE(
          trackId: resolvedTrack,
          anchorSeconds: engineService.positionSeconds,
          bars: bars,
          seed: seed,
        );
        return clipId == null
            ? {
              'error':
                  'MusicVAE no disponible o el job falló (¿modelos '
                  'AI instalados en ~/Music/EZMusicProduction/AI Models?)',
            }
            : {'applied_clip': clipId, 'track_id': resolvedTrack, 'bars': bars};
      },
    );
  }

  /// El agente muta el proyecto por [LocalAppController] (bindings directos
  /// al engine). El snapshot que pinta timeline/mixer/status vive en
  /// [EngineService] y solo se refresca en SUS métodos: sin este sync, la
  /// línea de tiempo queda vacía aunque el engine tenga el material (y suene).
  /// [EngineService.refresh] re-pulla el snapshot y notifica a los listeners.
  void _syncUi() {
    engineService.refresh();
  }

  /// mix_state con espera acotada: el análisis es un job del engine que
  /// tarda unos segundos. Sin esto el modelo sondea en bucle y agota las
  /// iteraciones (visto con un LLM real).
  Future<Map<String, dynamic>> _waitMixState(
    LocalAppController controller,
  ) async {
    final deadline = DateTime.now().add(const Duration(seconds: 25));
    var state = await controller.mixState();
    while (state['running'] == true && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      state = await controller.mixState();
    }
    if (state['running'] == true) {
      return {
        ...state,
        'nota':
            'sigue analizando; pide el resultado en un momento '
            '(vuelve a llamar a mix_state UNA vez)',
      };
    }
    return state;
  }

  /// Primera pista MIDI con clips cuyo rol sea melodía (o la primera con
  /// clips, a falta de esa). Sirve de destino por defecto de MusicVAE.
  Future<int?> _firstMelodyTrack(LocalAppController controller) async {
    final context = await controller.projectContext();
    int? fallback;
    for (final track
        in (context['tracks'] as List? ?? const []).whereType<Map>()) {
      final id = (track['track_id'] as num?)?.toInt() ?? -1;
      if (id <= 0) continue;
      final hasClips = ((track['clips'] as List?) ?? const []).isNotEmpty;
      if (!hasClips) continue;
      if ((track['role'] as String? ?? '') == 'melody') return id;
      fallback ??= id;
    }
    return fallback;
  }

  /// Turno completo del agente: añade el mensaje del usuario, ejecuta el
  /// bucle tool-calling contra el endpoint configurado y devuelve la
  /// respuesta final para el chat. [onEvent] se llama cuando el log cambia
  /// (mensaje del usuario, cada tool ejecutada) para que la UI repinte en
  /// vivo sin esperar a que termine el turno.
  Future<String> send(String userText, {void Function()? onEvent}) async {
    if (busy) return '(el agente está ocupado)';
    busy = true;
    chat.add(AgentChatEntry.user(userText));
    onEvent?.call();
    final config = _agentConfig();
    if (DebugSettings.enabled) {
      AgentChatLogger.logTurnStart(
        userText: userText,
        model: config.model,
        baseUrl: config.baseUrl,
        maxTokens: config.maxTokens,
      );
    }
    try {
      final loop = AgentLoop(
        config: config,
        tools: buildTools(),
        onToolEvent: (tool, summary) {
          chat.add(AgentChatEntry.tool(tool, summary));
          onEvent?.call();
        },
        // Registro persistente del turno en modo debug (JSONL en brain/).
        onDebugEvent: DebugSettings.enabled
            ? (event) => AgentChatLogger.log(event)
            : null,
      );
      _history.add(AgentMessage.user(userText));
      final turn = await loop.run(List<AgentMessage>.of(_history));
      // El modelo a veces responde VACÍO tras tool errors (p.ej. un plan
      // rechazado dos veces): nunca dejar al usuario sin explicación.
      var finalText = turn.finalText.trim();
      if (finalText.isEmpty && turn.toolEvents.isNotEmpty) {
        final last = turn.toolEvents.last.$2;
        finalText = 'No pude completar la edición. Último resultado: '
            '${last.isEmpty ? '(sin detalle)' : last}\n'
            '¿Pruebo con un alcance menor (una pista o un parámetro)?';
      }
      _history.add(AgentMessage.assistant(finalText));
      chat.add(AgentChatEntry.assistant(finalText));
      return finalText;
    } catch (error) {
      if (DebugSettings.enabled) {
        AgentChatLogger.logError('send', error);
      }
      // Todo lo YA aplicado (planes, FX, mixer, engine_command) está a salvo:
      // solo murió el turno de chat. Mensaje accionable en vez del stack crudo
      // y el historial conserva la petición para poder continuar.
      final text = error.toString();
      final networkLost =
          error is SocketException ||
          error is HttpException ||
          text.contains('Connection closed') ||
          text.contains('el endpoint no respondió') ||
          text.contains('Connection reset');
      if (networkLost) {
        throw Exception(
          'Se perdió la conexión con el modelo. Tu proyecto está intacto; '
          'escribe «sigue» para continuar donde quedó. ($text)',
        );
      }
      rethrow;
    } finally {
      busy = false;
      onEvent?.call();
    }
  }

  /// MusicVAE: regenera la melodía de una pista con los modelos Magenta
  /// locales y aplica el resultado como UNA entrada de undo. Devuelve el
  /// clip id, o null si los modelos no están o el job falla.
  Future<int?> regenerateMelodyMusicVAE({
    required int trackId,
    required double anchorSeconds,
    required int bars,
    int? seed,
  }) async {
    if (!engineService.aiModelAvailable(0)) return null;
    final started = engineService.startAiGeneration(
      trackId: trackId,
      anchorSeconds: anchorSeconds,
      mode: 0,
      bars: bars,
      temperature: 0.95,
      seed: seed ?? 0,
      replaceClip: true,
      harmonize: true,
      useModel: true,
    );
    if (!started) return null;
    final deadline = DateTime.now().add(const Duration(seconds: 90));
    while (DateTime.now().isBefore(deadline)) {
      engineService.pollAiGeneration();
      final state = engineService.aiGeneration.state;
      if (state == 2) return engineService.applyAiGeneration();
      if (state == 3) return null;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return null;
  }

  // ---- chat log helpers -----------------------------------------------------

  void logUser(String text) => chat.add(AgentChatEntry.user(text));

  void logAssistant(String text) => chat.add(AgentChatEntry.assistant(text));

  void logTool(String tool, String summary) =>
      chat.add(AgentChatEntry.tool(tool, summary));

  void logError(String text) => chat.add(AgentChatEntry.error(text));

  /// Nueva conversación: borra el log visible y el historial del LLM
  /// (conserva el system prompt).
  void clearConversation() {
    chat.clear();
    _history.removeRange(1, _history.length);
  }
}

/// Snapshot mínimo de AiSettings para no acoplar el agente al singleton.
class AiSettingsSnapshot {
  const AiSettingsSnapshot({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.temperature = 0.7,
    this.maxTokens = 0,
    this.timeoutSeconds = 180,
  });
  final String baseUrl;
  final String model;
  final String apiKey;
  final double temperature;
  final int maxTokens;
  final int timeoutSeconds;
}
