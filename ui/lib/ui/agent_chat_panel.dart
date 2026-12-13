// Panel de chat del copiloto: agente vivo anclado abajo a la derecha.
//
// Se superpone al contenido (Stack del HomePage) y puede colapsarse a una
// burbuja. Cada mensaje del usuario dispara el bucle agéntico: el modelo
// llama a las tools (project_state, compose, apply_plan, MusicVAE…) y el
// proyecto cambia en vivo; cada tool ejecutada se muestra en el chat.
import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/ai_settings.dart';
import '../engine/engine_service.dart';
import '../ai/agent_service.dart';
import '../l10n/l10n.dart';
import 'design.dart';

/// Panel flotante del copiloto. [onToggle] cierra el panel.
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

class _ChatEntry {
  _ChatEntry.user(this.text) : kind = _Kind.user, tool = null;
  _ChatEntry.assistant(this.text) : kind = _Kind.assistant, tool = null;
  _ChatEntry.tool(this.tool, this.text) : kind = _Kind.tool;
  _ChatEntry.error(this.text) : kind = _Kind.error, tool = null;

  final String text;
  final String? tool;
  final _Kind kind;
}

enum _Kind { user, assistant, tool, error }

class _AgentChatPanelState extends State<AgentChatPanel> {
  late final AgentService _agent = AgentService.instance(widget.service);
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_ChatEntry> _entries = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Sincroniza la configuración del LLM (endpoint, modelo, key).
    _agent.aiSettings = AiSettingsSnapshot(
      baseUrl: AiSettings.baseUrl,
      model: AiSettings.model,
      apiKey: AiSettings.apiKey,
    );
    _entries.add(_ChatEntry.assistant(
        context.l10n.agentWelcome));
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    _input.clear();
    setState(() {
      _entries.add(_ChatEntry.user(text));
      _busy = true;
    });
    _scrollToEnd();

    Future<void>.delayed(const Duration(milliseconds: 50), () async {
      try {
        final reply = await _agent.send(
          text,
          onToolEvent: (tool, summary) {
            if (!mounted) return;
            setState(() => _entries.add(_ChatEntry.tool(tool, summary)));
            _scrollToEnd();
          },
        );
        if (!mounted) return;
        setState(() {
          _entries.add(_ChatEntry.assistant(reply));
          _busy = false;
        });
        _scrollToEnd();
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _entries.add(_ChatEntry.error('$error'));
          _busy = false;
        });
        _scrollToEnd();
      }
    });
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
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
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(10),
                itemCount: _entries.length,
                itemBuilder: (context, index) => _entry(_entries[index]),
              ),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(6),
                child: Row(children: [
                  SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                  SizedBox(width: 8),
                  Text('…', style: TextStyle(fontSize: 11)),
                ]),
              ),
            Divider(height: 1, color: AppColors.border),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      enabled: !_busy,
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
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _busy ? null : _send,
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
          Text(l10n.brainDialogTitle,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.close, size: 16),
            onPressed: widget.onClose,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _entry(_ChatEntry entry) {
    switch (entry.kind) {
      case _Kind.user:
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
      case _Kind.tool:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Icon(Icons.build_circle_outlined,
                  size: 13, color: AppColors.textFaint),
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
      case _Kind.error:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(entry.text,
              style: TextStyle(fontSize: 12, color: AppColors.danger)),
        );
      case _Kind.assistant:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(entry.text, style: const TextStyle(fontSize: 12.5)),
        );
    }
  }
}
