// Panel de chat del copiloto: agente vivo anclado abajo a la derecha.
//
// Se superpone al contenido (Stack del HomePage). Cada mensaje dispara el
// bucle agéntico: el modelo llama a las tools (project_state, compose,
// apply_plan, MusicVAE, mezcla, engine_command…) y el proyecto cambia en
// vivo; cada tool ejecutada se muestra en el chat. El log vive en el
// AgentService, así que cerrar y reabrir el panel no lo borra.
import 'package:flutter/material.dart';

import '../ai/ai_settings.dart';
import '../ai/ai_settings_dialog.dart';
import '../ai/agent_service.dart';
import '../engine/engine_service.dart';
import '../l10n/l10n.dart';
import 'design.dart';

/// Panel flotante del copiloto. [onClose] cierra el panel.
class AgentChatPanel extends StatefulWidget {
  const AgentChatPanel({
    super.key,
    required this.service,
    required this.onClose,
  });

  final EngineService service;
  final VoidCallback onClose;

  @override
  State<AgentChatPanel> createState() => _AgentChatPanelState();
}

class _AgentChatPanelState extends State<AgentChatPanel> {
  late final AgentService _agent = AgentService.instance(widget.service);
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _syncSettings();
    if (_agent.chat.isEmpty) {
      _agent.chat.add(AgentChatEntry.assistant(context.l10n.agentWelcome));
    }
    // Progreso de la knowledge base (aprendiendo efectos) repinta el panel.
    _agent.knowledge.addListener(_onKnowledgeChanged);
    // Al abrir el panel, muestra lo ÚLTIMO (el historial puede ser largo).
    _scrollToEnd(force: true);
  }

  void _onKnowledgeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _agent.knowledge.removeListener(_onKnowledgeChanged);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Sincroniza la configuración del LLM (endpoint, modelo, key, límites).
  void _syncSettings() {
    _agent.aiSettings = AiSettingsSnapshot(
      baseUrl: AiSettings.baseUrl,
      model: AiSettings.model,
      apiKey: AiSettings.apiKey,
      temperature: AiSettings.temperature,
      maxTokens: AiSettings.maxTokens,
      timeoutSeconds: AiSettings.timeoutSeconds,
    );
  }

  Future<void> _openSettings() async {
    await showAiSettingsDialog(context);
    AiSettings.load();
    _syncSettings();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _agent.busy) return;
    _input.clear();
    _syncSettings(); // el usuario pudo cambiar ajustes con el panel abierto
    _scrollToEnd(force: true); // su mensaje, sea donde esté la vista
    try {
      // send() añade el mensaje del usuario y CADA tool al log; onEvent
      // repinta en vivo mientras el modelo trabaja (sin forzar el salto:
      // el usuario puede estar releyendo más arriba).
      await _agent.send(
        text,
        onEvent: () {
          if (mounted) setState(() {});
          _scrollToEnd();
        },
      );
    } catch (error) {
      _agent.logError('$error');
    }
    if (!mounted) return;
    setState(() {});
    _scrollToEnd(force: true); // la respuesta final
  }

  /// MusicVAE: regenera la melodía de la pista principal con los modelos
  /// Magenta locales (no es un LLM — inferencia local real).
  Future<void> _regenerateMelody() async {
    if (_agent.busy) return;
    setState(() => _agent.logTool('musicvae_melody', '…'));
    _scrollToEnd(force: true);
    try {
      // Usa la tool directamente: mismo camino que el LLM (un undo).
      final tools = _agent.buildTools();
      final tool = tools.firstWhere((t) => t.name == 'musicvae_melody');
      final result = await tool.call({});
      _agent.logTool(
        'musicvae_melody',
        result.contains('error') ? result : 'melodía regenerada y aplicada',
      );
    } catch (error) {
      _agent.logError('$error');
    }
    if (!mounted) return;
    setState(() {});
    _scrollToEnd(force: true);
  }

  void _clearChat() {
    setState(_agent.clearConversation);
    if (_agent.chat.isEmpty) {
      _agent.chat.add(AgentChatEntry.assistant(context.l10n.agentWelcome));
    }
  }

  /// Salta al final SOLO si el usuario ya estaba viendo el final (±120 px).
  /// El salto incondicional peleaba con el usuario: mientras el agente
  /// trabaja, cada evento de tool te devolvía abajo y no podías releer lo
  /// anterior. [force] solo para acciones iniciadas por el usuario (enviar
  /// mensaje, regenerar melodía).
  void _scrollToEnd({bool force = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final position = _scroll.position;
      final nearBottom = position.maxScrollExtent - position.pixels < 120;
      if (force || nearBottom) {
        _scroll.jumpTo(position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Material(
      elevation: 12,
      borderRadius: BorderRadius.circular(10),
      color: AppColors.surfaceHigh,
      child: SizedBox(
        width: 380,
        height: 560,
        child: Column(
          children: [
            _header(l10n),
            Divider(height: 1, color: AppColors.border),
            Expanded(
              child: Scrollbar(
                controller: _scroll,
                thumbVisibility: true,
                child: ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(10),
                  itemCount: _agent.chat.length,
                  itemBuilder: (context, index) => _entry(_agent.chat[index]),
                ),
              ),
            ),
            if (_agent.busy)
              const Padding(
                padding: EdgeInsets.all(6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text('…', style: TextStyle(fontSize: 11)),
                  ],
                ),
              ),
            Divider(height: 1, color: AppColors.border),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      enabled: !_agent.busy,
                      style: const TextStyle(fontSize: 13),
                      minLines: 1,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: l10n.agentInputHint,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: l10n.brainMusicVaeButton,
                    onPressed: _agent.busy ? null : _regenerateMelody,
                    icon: const Icon(Icons.music_note_rounded, size: 18),
                  ),
                  const SizedBox(width: 2),
                  IconButton.filled(
                    onPressed: _agent.busy ? null : _send,
                    icon: const Icon(Icons.send_rounded, size: 18),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(l10n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 8),
      child: Row(
        children: [
          Icon(Icons.psychology_alt_rounded, color: AppColors.accent, size: 18),
          const SizedBox(width: 8),
          // Expanded (no Spacer): si el título no absorbe el espacio sobrante,
          // la Row desborda y el layout aborta rompiendo el viewport de la
          // lista (sin scroll).
          Expanded(
            child: Text(
              l10n.brainDialogTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            tooltip: l10n.agentSettingsTooltip,
            icon: const Icon(Icons.settings_outlined, size: 16),
            onPressed: _openSettings,
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            tooltip: l10n.agentNewChat,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            onPressed: _clearChat,
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 16),
            onPressed: widget.onClose,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _entry(AgentChatEntry entry) {
    switch (entry.kind) {
      case AgentChatKind.user:
        return Align(
          alignment: Alignment.centerRight,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: blend(AppColors.surface, AppColors.accent, 0.18),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(entry.text, style: const TextStyle(fontSize: 12.5)),
          ),
        );
      case AgentChatKind.tool:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Icon(
                Icons.build_circle_outlined,
                size: 13,
                color: AppColors.textFaint,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '⚙ ${entry.tool} — ${entry.text}',
                  style: TextStyle(fontSize: 10.5, color: AppColors.textFaint),
                ),
              ),
            ],
          ),
        );
      case AgentChatKind.error:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(
            entry.text,
            style: TextStyle(fontSize: 12, color: AppColors.danger),
          ),
        );
      case AgentChatKind.assistant:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(entry.text, style: const TextStyle(fontSize: 12.5)),
        );
    }
  }
}
