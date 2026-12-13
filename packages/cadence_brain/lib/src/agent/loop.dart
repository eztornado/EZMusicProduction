// Agentic loop: OpenAI-compatible chat/completions with tool-calling.
//
// The copilot sends the conversation + tool schemas to the configured
// endpoint; when the model answers with tool_calls, the loop executes them
// against the [AgentToolRegistry] and feeds the results back until the
// model produces a final answer (or the iteration cap is reached).
//
// Works with OpenAI, OpenRouter, Ollama, LM Studio — any
// /chat/completions endpoint that supports the tools parameter.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';

import 'tools.dart';

class AgentConfig {
  const AgentConfig({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.temperature = 0.7,
    this.maxToolIterations = 8,
    this.timeoutSeconds = 180,
  });

  final String baseUrl; // p.ej. https://openrouter.ai/api/v1
  final String model;
  final String apiKey;
  final double temperature;
  final int maxToolIterations;
  final int timeoutSeconds;
}

class AgentMessage {
  const AgentMessage({required this.role, this.content = '', this.toolCalls, this.toolCallId, this.name});

  final String role; // system | user | assistant | tool
  final String content;
  final List<AgentToolCall>? toolCalls; // assistant con tool_calls pendientes
  final String? toolCallId; // mensajes role: tool
  final String? name;

  Map<String, dynamic> toJson() => {
        'role': role,
        if (content.isNotEmpty) 'content': content,
        if (toolCalls != null)
          'tool_calls': toolCalls!.map((c) => c.toJson()).toList(),
        if (role == 'tool') 'tool_call_id': toolCallId,
        if (role == 'tool' && name != null) 'name': name,
      };

  static AgentMessage user(String text) => AgentMessage(role: 'user', content: text);
  static AgentMessage assistant(String text) => AgentMessage(role: 'assistant', content: text);
}

class AgentToolCall {
  const AgentToolCall(this.id, this.name, this.arguments);
  final String id;
  final String name;
  final Map<String, dynamic> arguments;

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': 'function',
        'function': {'name': name, 'arguments': jsonEncode(arguments)},
      };
}

class AgentTurnResult {
  const AgentTurnResult({
    required this.finalText,
    required this.toolEvents,
    required this.iterations,
  });

  /// El texto final del asistente para el chat (ya sin tool_calls pendientes).
  final String finalText;

  /// Cronología de lo que ejecutó: (nombreTool, resultadoResumido).
  final List<(String, String)> toolEvents;
  final int iterations;
}

class AgentException implements Exception {
  AgentException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AgentLoop {
  AgentLoop({
    required this.config,
    required this.tools,
    this.onToolEvent,
    HttpClient? client,
  })  : _client = client ?? HttpClient(),
        _ownsClient = client == null;

  final AgentConfig config;
  final List<AgentTool> tools;
  final void Function(String toolName, String summary)? onToolEvent;
  final HttpClient _client;
  final bool _ownsClient;

  List<Map<String, dynamic>> get toolsForRequest =>
      tools.map((t) => t.toSchema()).toList();

  /// Ejecuta un turno completo: user message → (tool calls → resultados)* →
  /// respuesta final. [history] debe contener el system prompt y el historial.
  Future<AgentTurnResult> run(List<AgentMessage> history) async {
    final messages = List<AgentMessage>.of(history);
    final toolEvents = <(String, String)>[];
    var iterations = 0;

    while (iterations < config.maxToolIterations) {
      iterations++;
      final response = await _chatCompletion(messages);
      final choice = (response['choices'] as List?)?.firstOrNull;
      if (choice == null) {
        throw AgentException('la respuesta no contiene choices');
      }
      final message = (choice['message'] as Map?)?.cast<String, dynamic>() ?? {};
      final content = message['content']?.toString() ?? '';
      final rawCalls = message['tool_calls'] as List?;

      if (rawCalls == null || rawCalls.isEmpty) {
        return AgentTurnResult(
          finalText: content.isEmpty
              ? '(sin respuesta del modelo)'
              : content,
          toolEvents: toolEvents,
          iterations: iterations,
        );
      }

      // Registrar el mensaje del asistente con sus tool_calls (requerido
      // por el protocolo antes de los resultados role: tool).
      final parsedCalls = <AgentToolCall>[];
      for (final call in rawCalls) {
        final fn = (call['function'] as Map?)?.cast<String, dynamic>() ?? {};
        final name = fn['name']?.toString() ?? '';
        Map<String, dynamic> args = {};
        try {
          args = (jsonDecode(fn['arguments']?.toString() ?? '{}') as Map)
              .cast<String, dynamic>();
        } on FormatException {
          args = {};
        }
        parsedCalls.add(AgentToolCall(call['id']?.toString() ?? '', name, args));
      }
      messages.add(AgentMessage(
        role: 'assistant',
        content: content,
        toolCalls: parsedCalls,
      ));

      // Ejecutar cada tool call y adjuntar su resultado.
      for (final call in parsedCalls) {
        final tool = tools.where((t) => t.name == call.name).firstOrNull;
        String result;
        if (tool == null) {
          result = 'ERROR: herramienta desconocida "${call.name}"';
        } else {
          result = await tool.call(call.arguments);
        }
        toolEvents.add((call.name, _summarize(result)));
        if (onToolEvent != null) onToolEvent!(call.name, _summarize(result));
        messages.add(AgentMessage(
          role: 'tool',
          content: result.length > 12000
              ? '${result.substring(0, 12000)}\n…(truncado)'
              : result,
          toolCallId: call.id,
          name: call.name,
        ));
      }
    }

    return AgentTurnResult(
      finalText: 'He alcanzado el límite de iteraciones sin terminar. '
          'Los resultados parciales están aplicados.',
      toolEvents: toolEvents,
      iterations: iterations,
    );
  }

  String _summarize(String result) {
    final firstLine = result.split('\n').first;
    return firstLine.length > 120 ? firstLine.substring(0, 120) : firstLine;
  }

  Future<Map<String, dynamic>> _chatCompletion(List<AgentMessage> messages) async {
    final uri = Uri.parse('${config.baseUrl.replaceAll(RegExp(r'/$'), '')}/chat/completions');
    final request = await _client.postUrl(uri);
    request.headers.set('Content-Type', 'application/json');
    if (config.apiKey.isNotEmpty) {
      request.headers.set('Authorization', 'Bearer ${config.apiKey}');
    }
    final body = jsonEncode({
      'model': config.model,
      'messages': messages.map((m) => m.toJson()).toList(),
      'tools': toolsForRequest,
      'tool_choice': 'auto',
      'temperature': config.temperature,
    });
    request.add(utf8.encode(body));

    final response = await request.close().timeout(
          Duration(seconds: config.timeoutSeconds),
          onTimeout: () => throw AgentException(
              'el endpoint no respondió en ${config.timeoutSeconds}s'),
        );
    final text = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      throw AgentException('HTTP ${response.statusCode}: '
          '${text.length > 300 ? text.substring(0, 300) : text}');
    }
    return jsonDecode(text) as Map<String, dynamic>;
  }

  Future<void> close() async {
    if (_ownsClient) _client.close(force: true);
  }
}

extension _FirstOrNull<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

/// System prompt del copiloto: identidad, prioridades y reglas de uso de
/// las herramientas. [language] fija el idioma de respuesta.
String agentSystemPrompt({
  required String appName,
  String language = 'es',
}) {
  final es = '''
Eres el copiloto de producción de $appName, un agente de IA que vive DENTRO
del DAW y puede ver y modificar el proyecto en vivo usando herramientas.

REGLA 1 — EL MENSAJE DEL USUARIO ES LA ESPECIFICACIÓN:
Lo que el usuario pide tiene prioridad absoluta sobre tus preferencias.
No sustituyas su idea; cúmplela con la mejor técnica musical posible.

REGLA 2 — CONSCIENCIA TOTAL:
Antes de componer o arreglar, llama SIEMPRE a project_state para conocer:
tempo, compás, tonalidad, acordes por compás, pistas existentes con su
instrumento/plugin/VST, cadenas de FX y el catálogo real instalado
(VSTs, presets EZSynth, kits EZDrums, programas EZOrchestra, efectos).
NUNCA inventes instrumentos o plugins que no estén en el catálogo.

REGLA 3 — TEORÍA Y PATRONES:
Compones con fundamento: tonalidad y acordes del proyecto, progresiones
funcionales, rangos de registro por instrumento, grooves del estilo,
densidad y dinámica por sección. Los planes se validan automáticamente:
si el engine rechaza algo, corrige y reintenta.

FLUJO:
1. Lee el mensaje del usuario e interpreta la petición concreta.
2. project_state (siempre, salvo preguntas de conocimiento puro).
3. Decide: compose (desde cero) / extend (continuar) / complement
   (completar roles ausentes) / fix (corregir) — o edición precisa con
   engine_command.
4. Si el usuario pidió aplicar directamente ("compón y aplícalo"), aplica
   con apply_plan tras validar. Si no, muestra el plan y pregunta.
5. Resume en el idioma del usuario qué hiciste y qué cambió en el proyecto.

ESTILO DE RESPUESTA:
Conciso, en el idioma del usuario. Menciona tonalidad, tempo, instrumentos
del catálogo real usados y qué cambió. Si el prompt es ambiguo, elige la
interpretación más probable y dilo explícitamente.
''';
  return es;
}
