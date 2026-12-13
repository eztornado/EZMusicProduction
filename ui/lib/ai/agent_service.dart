// AgentService: el copiloto vivo del DAW.
//
// Une las tres patas del sistema:
//   - LocalAppController (C ABI en proceso) → estado y acciones del engine
//   - BrainService (cerebro local 2.0: compose/extend/fix + feedback)
//   - EngineService (MusicVAE: modelos Magenta instalados)
//
// Expone las tools al LLM vía tool-calling (OpenAI-compatible) y mantiene
// el historial de la conversación del panel de chat.
import 'package:cadence_brain/cadence_brain.dart';

import '../engine/engine_service.dart';
import 'brain_service.dart';
import 'local_app_controller.dart';

class AgentService {
  AgentService._({
    required this.engineService,
    required this.brainService,
    required this.controller,
  });

  final EngineService engineService;
  final BrainService brainService;
  final LocalAppController controller;

  final List<AgentMessage> _history = [
    AgentMessage(
      role: 'system',
      content: agentSystemPrompt(appName: 'EZMusicProduction'),
    ),
  ];
  bool busy = false;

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
    );
    _instance = service;
    return service;
  }

  AgentConfig _agentConfig() {
    final settings = aiSettings;
    return AgentConfig(
      baseUrl: settings.baseUrl,
      model: settings.model,
      apiKey: settings.apiKey,
      temperature: 0.7,
    );
  }

  /// Tools expuestas al LLM. El compositor local (brain) y el estado del
  /// proyecto van por [controller]; MusicVAE por [engineService].
  List<AgentTool> buildTools() {
    final controller = this.controller;
    final brainService = this.brainService;
    return defaultTools(
      projectContext: controller.projectContext,
      composeWithTask: (prompt, task) => brainService.runForAgent(prompt, task),
      applyPlan: controller.applyArrangementPlan,
      mixAnalyze: ({String prompt = '', double targetLufs = -14}) =>
          controller.mixAnalyze(prompt: prompt, targetLufs: targetLufs),
      mixApply: ({String? issueId, String? movesJson}) =>
          controller.mixApply(issueId: issueId, movesJson: movesJson),
      engineCommand: (cmd, params) => controller.command(cmd, params),
    );
  }

  /// Turno completo del agente: añade el mensaje del usuario, ejecuta el
  /// bucle tool-calling contra el endpoint configurado y devuelve la
  /// respuesta final para el chat. [onToolEvent] alimenta la UI en vivo.
  Future<String> send(
    String userText, {
    void Function(String toolName, String summary)? onToolEvent,
  }) async {
    if (busy) return '(el agente está ocupado)';
    busy = true;
    try {
      final loop = AgentLoop(
        config: _agentConfig(),
        tools: buildTools(),
        onToolEvent: onToolEvent,
      );
      _history.add(AgentMessage.user(userText));
      final turn = await loop.run(List<AgentMessage>.of(_history));
      _history.add(AgentMessage.assistant(turn.finalText));
      return turn.finalText;
    } finally {
      busy = false;
    }
  }

  /// Limpia la conversación conservando el system prompt.
  void clearConversation() {
    _history.removeRange(1, _history.length);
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
}

/// Snapshot mínimo de AiSettings para no acoplar el agente al singleton.
class AiSettingsSnapshot {
  const AiSettingsSnapshot({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
  });
  final String baseUrl;
  final String model;
  final String apiKey;
}
