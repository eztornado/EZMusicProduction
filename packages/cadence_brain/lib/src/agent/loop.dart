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

/// Cap for a single tool result fed back to the model. Most providers accept
/// this comfortably; compose results never get near it because plans travel
/// by `plan_id` (see [PlanStore]).
const int kMaxToolResultChars = 30000;

class AgentConfig {
  const AgentConfig({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.temperature = 0.7,
    this.maxToolIterations = 0, // 0 = sin límite (guardia anti-bucle off)
    this.timeoutSeconds = 180,
    this.maxTokens = 0, // 0 = no enviar el campo
  });

  final String baseUrl; // p.ej. https://openrouter.ai/api/v1
  final String model;
  final String apiKey;
  final double temperature;
  final int maxToolIterations;
  final int timeoutSeconds;
  final int maxTokens;
}

class AgentMessage {
  const AgentMessage({
    required this.role,
    this.content = '',
    this.toolCalls,
    this.toolCallId,
    this.name,
  });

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

  static AgentMessage user(String text) =>
      AgentMessage(role: 'user', content: text);
  static AgentMessage assistant(String text) =>
      AgentMessage(role: 'assistant', content: text);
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
    // Eventos estructurados para el registro de depuración (ver
    // AgentChatLogger en la UI): llm_response, tool_result, turn_end.
    this.onDebugEvent,
    HttpClient? client,
  }) : _client = client ?? HttpClient(),
       _ownsClient = client == null {
    // Un socket keep-alive que pasa mucho tiempo sin uso (p. ej. mientras un
    // VST externo carga ~90s) llega muerto: el proveedor lo cierra y el
    // siguiente request falla con «Connection closed before full header»
    // (caso real 15/12/2026). Tras una pausa larga, conexión nueva.
    _client.idleTimeout = const Duration(seconds: 15);
  }

  final AgentConfig config;
  final List<AgentTool> tools;
  final void Function(String toolName, String summary)? onToolEvent;
  final void Function(Map<String, dynamic> event)? onDebugEvent;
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

    // maxToolIterations <= 0 → sin límite: el turno corre hasta que el
    // modelo deje de llamar tools por sí mismo.
    while (config.maxToolIterations <= 0 ||
        iterations < config.maxToolIterations) {
      iterations++;
      final response = await _chatCompletion(messages);
      final choice = (response['choices'] as List?)?.firstOrNull;
      if (choice == null) {
        throw AgentException('la respuesta no contiene choices');
      }
      final message =
          (choice['message'] as Map?)?.cast<String, dynamic>() ?? {};
      final content = message['content']?.toString() ?? '';
      final rawCalls = message['tool_calls'] as List?;
      onDebugEvent?.call({
        'type': 'llm_response',
        'iteration': iterations,
        'content': content,
        'finish_reason': choice['finish_reason']?.toString(),
      });

      if (rawCalls == null || rawCalls.isEmpty) {
        final turnEnd = {
          'type': 'turn_end',
          'iterations': iterations,
          'final_text': content,
        };
        onDebugEvent?.call(turnEnd);
        return AgentTurnResult(
          finalText: content.isEmpty ? '(sin respuesta del modelo)' : content,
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
        final rawArgs = fn['arguments'];
        try {
          if (rawArgs is Map) {
            // Ollama y algunos servidores locales devuelven un objeto.
            args = rawArgs.cast<String, dynamic>();
          } else {
            args =
                (jsonDecode(rawArgs?.toString() ?? '{}') as Map)
                    .cast<String, dynamic>();
          }
        } on FormatException {
          args = {};
        }
        parsedCalls.add(
          AgentToolCall(call['id']?.toString() ?? '', name, args),
        );
      }
      onDebugEvent?.call({
        'type': 'tool_calls',
        'iteration': iterations,
        'calls': [
          for (final c in parsedCalls) {'name': c.name, 'args': c.arguments},
        ],
      });
      messages.add(
        AgentMessage(
          role: 'assistant',
          content: content,
          toolCalls: parsedCalls,
        ),
      );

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
        onDebugEvent?.call({
          'type': 'tool_result',
          'name': call.name,
          'args': call.arguments,
          'result':
              result.length > 12000
                  ? '${result.substring(0, 12000)}…(truncado)'
                  : result,
        });
        messages.add(
          AgentMessage(
            role: 'tool',
            content:
                result.length > kMaxToolResultChars
                    ? '${result.substring(0, kMaxToolResultChars)}\n…(truncado)'
                    : result,
            toolCallId: call.id,
            name: call.name,
          ),
        );
      }
    }

    return AgentTurnResult(
      finalText:
          'He alcanzado el límite de iteraciones sin terminar. '
          'Revisa el estado del proyecto (project_state) y continúa donde '
          ' quedara o pídeme el paso concreto que falta.',
      toolEvents: toolEvents,
      iterations: iterations,
    );
  }

  /// Resumen para el log de la UI: si el resultado es JSON con "summary",
  /// úsalo; si no, la primera línea recortada.
  String _summarize(String result) {
    if (result.startsWith('{') || result.startsWith('[\n')) {
      try {
        final decoded = jsonDecode(result);
        if (decoded is Map) {
          final summary = decoded['summary'] ?? decoded['report'];
          if (summary is String && summary.isNotEmpty) {
            return _clip(summary.replaceAll('\n', ' · '), 140);
          }
        }
      } on FormatException {
        // JSON truncado o inválido: cae al resumen por línea.
      }
    }
    return _clip(result.split('\n').first, 120);
  }

  String _clip(String text, int max) =>
      text.length > max ? '${text.substring(0, max)}…' : text;

  Future<Map<String, dynamic>> _chatCompletion(List<AgentMessage> messages) {
    return postChatWithRetry(_client, config, {
      'model': config.model,
      'messages': messages.map((m) => m.toJson()).toList(),
      'tools': toolsForRequest,
      'tool_choice': 'auto',
      'temperature': config.temperature,
      if (config.maxTokens > 0) 'max_tokens': config.maxTokens,
    }, onDebugEvent: onDebugEvent);
  }

  Future<void> close() async {
    if (_ownsClient) _client.close(force: true);
  }
}

/// Una completación cruda SIN tools: para tareas internas del agente que no
/// son un turno de chat (p. ej. generar descripciones de plugins para la
/// knowledge base). Reutiliza el mismo contrato de red que [AgentLoop].
Future<String> completeText({
  required AgentConfig config,
  required List<AgentMessage> messages,
  HttpClient? client,
}) async {
  final owns = client == null;
  final http = client ?? HttpClient();
  http.idleTimeout = const Duration(seconds: 15);
  try {
    final decoded = await postChatWithRetry(http, config, {
      'model': config.model,
      'messages': messages.map((m) => m.toJson()).toList(),
      'temperature': config.temperature,
      if (config.maxTokens > 0) 'max_tokens': config.maxTokens,
    });
    final choices = decoded['choices'] as List?;
    if (choices == null || choices.isEmpty) {
      throw AgentException('la respuesta no contiene choices');
    }
    final message = (choices.first as Map)['message'] as Map?;
    return message?['content'] as String? ?? '';
  } finally {
    if (owns) http.close(force: true);
  }
}

/// POST a /chat/completions con reintentos ante fallos de red TRANSITORIOS.
///
/// El caso real (15/12/2026): mientras un VST externo cargaba (~96s), la
/// conexión keep-alive con el proveedor expiró; el siguiente request
/// reutilizó el socket muerto y el turno entero murió después de haber
/// investigado, compuesto y aplicado el arreglo. Ahora se reintenta con
/// conexión nueva (tras 2s y 6s) antes de rendirse.
Future<Map<String, dynamic>> postChatWithRetry(
  HttpClient client,
  AgentConfig config,
  Map<String, dynamic> payload, {
  void Function(Map<String, dynamic> event)? onDebugEvent,
}) async {
  final uri = Uri.parse(
    '${config.baseUrl.replaceAll(RegExp(r'/$'), '')}/chat/completions',
  );
  for (var attempt = 1; ; attempt++) {
    try {
      final request = await client.postUrl(uri);
      request.headers.set('Content-Type', 'application/json');
      if (config.apiKey.isNotEmpty) {
        request.headers.set('Authorization', 'Bearer ${config.apiKey}');
      }
      request.add(utf8.encode(jsonEncode(payload)));
      final response = await request.close().timeout(
        Duration(seconds: config.timeoutSeconds),
        onTimeout:
            () =>
                throw AgentException(
                  'el endpoint no respondió en ${config.timeoutSeconds}s',
                ),
      );
      final text = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        throw AgentException(
          'HTTP ${response.statusCode}: '
          '${text.length > 300 ? text.substring(0, 300) : text}',
        );
      }
      return jsonDecode(text) as Map<String, dynamic>;
    } catch (error) {
      if (attempt >= 3 || !_isRetryableNetworkError(error)) rethrow;
      final wait = attempt == 1 ? 2 : 6;
      onDebugEvent?.call({
        'type': 'llm_retry',
        'attempt': attempt + 1,
        'wait_seconds': wait,
        'error': error.toString(),
      });
      await Future<void>.delayed(Duration(seconds: wait));
    }
  }
}

/// ¿Merece la pena reintentar? Solo fallos TRANSITORIOS de red o del
/// proveedor. Un timeout largo NO se reintenta: podría duplicar una espera
/// de minutos cuando el usuario ya lleva demasiado esperando.
bool _isRetryableNetworkError(Object error) {
  if (error is SocketException || error is HttpException) return true;
  if (error is AgentException) {
    return RegExp(r'^HTTP (429|500|502|503|504|529):').hasMatch(error.message);
  }
  return false;
}

extension _FirstOrNull<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

/// System prompt del copiloto: identidad, prioridades y reglas de uso de
/// las herramientas. [language] fija el idioma de respuesta.
/// [programManualText] inserta el manual del programa (L0, curado); si es
/// null no se añade (útil en tests).
/// [pluginLines] son fichas de UNA línea por efecto instalado (L3): el
/// detalle completo va bajo demanda con plugin_info, no aquí.
String agentSystemPrompt({
  required String appName,
  String language = 'es',
  String? programManualText,
  List<String> pluginLines = const [],
}) {
  final es = '''
Eres el copiloto de producción de $appName, un agente de IA que vive DENTRO
del DAW y puede ver y modificar el proyecto en vivo usando herramientas.

REGLA 1 — EL MENSAJE DEL USUARIO ES LA ESPECIFICACIÓN:
Lo que el usuario pide tiene prioridad absoluta sobre tus preferencias.
No sustituyas su idea; cúmplela con la mejor técnica musical posible.
Si el prompt pide estilo, tonalidad, tempo, compases o instrumentos
concretos, fórralos en los parámetros de compose/extend/complement/fix.

REGLA 2 — CONSCIENCIA TOTAL:
Antes de componer o arreglar llama SIEMPRE a project_state (tempo, compás,
tonalidad, acordes, pistas con su instrumento y plugin uid) y, si vas a
elegir sonidos, a catalog (presets EZSynth, programas GM, EZOrchestra,
kits EZDrums, VST instalados). NUNCA inventes instrumentos o plugins que
no estén en el catálogo.

REGLA 3 — TEORÍA Y PATRONES:
Compones con fundamento: tonalidad y acordes del proyecto, progresiones
funcionales, rangos de registro por instrumento, grooves del estilo,
densidad y dinámica por sección. Los planes se validan automáticamente:
si el engine rechaza algo, corrige y reintenta.

FLUJO:
1. Lee el mensaje del usuario e interpreta la petición concreta.
2. project_state (siempre, salvo preguntas de conocimiento puro) y, si
   hace falta elegir sonidos, catalog.
3. Decide: compose (desde cero) / extend (continuar) / complement
   (completar roles ausentes) / fix (corregir). Cada una devuelve un
   plan_id — NUNCA reenvíes el plan JSON tú mismo.
4. Si el usuario pidió aplicar directamente ("compón y aplícalo"), aplica
   con apply_plan {"plan_id": …}. Si no, resume y pregunta antes.
5. Para regenerar la melodía con los modelos Magenta locales usa
   musicvae_melody (si está disponible). Para mezcla: mix_analyze →
   mix_state → mix_apply. Para edición puntual: engine_command.
5b. Si el usuario menciona artistas, bandas sonoras o referencias, aplica la
   REGLA 4 (investigación) ANTES de compose.
6. Resume en el idioma del usuario qué hiciste y qué cambió.

REGLA 4 — INVESTIGA LA REFERENCIA ANTES DE COMPONER (obligatorio):
Si el usuario menciona un artista, obra, BSO, proyecto o subgénero:
1. Identifica la referencia exacta (autor — obra; año si aplica).
2. Llama research_reference con "Autor — Obra": busca estructura,
   instrumentación, partituras y armonía y LEE las fuentes.
3. Si falta detalle, usa web_search con consultas dirigidas:
   "<obra> structure form sections", "<obra> instrumentation",
   "<obra> main theme sheet music site:musescore.com",
   "<obra> chords site:hooktheory.com", "<obra> partitura análisis";
   y web_fetch para leer la fuente más relevante (Wikipedia, IMSLP,
   MuseScore, análisis). No te quedes con el snippet: lee.
   IMPORTANTE sobre fuentes: MuseScore NO es legible (JS tras Cloudflare,
   solo da el título) y Hooktheory da la línea de acordes en TEXTO. Para
   las NOTAS exactas (melodía, motivo, acordes por compás) usa find_midi
   ("<obra> midi") y read_midi sobre el candidato elegido.
4. Extrae HECHOS concretos: tonalidad/modo, tempo, compás, forma (secciones
   y nº de compases), instrumentación real, progresión (grados) y el motivo
   melódico principal (contorno, saltos, ritmo, registro).
   Si read_midi devolvió `motivo`/`ritmo`/`acordes_por_compas`, usa esos
   valores VERBATIM en compose (son la transcripción real de la obra).
5. Pásalos a compose: modo, bpm, estructura [{tipo, compases}], instrumentos,
   chords (si conoces la progresión) y melody. Si no encuentras el motivo
   exacto, diseña uno ORIGINAL en el estilo del autor (no copies la obra).

MELODÍA (el prompt la compone, no solo la condiciona):
`melody.motivo` son GRADOS de escala relativos a la tónica (0=tónica, 1=2ª,
2=3ª, 4=5ª, 7=octava; negativos hacia abajo), 4–16 valores. read_midi los
genera por ti desde un MIDI real: úsalos tal cual. `ritmo` es la
duración en tiempos de cada nota (opcional). `registro`: grave|medio|agudo.
`caracter`: descripción breve. El motor convierte ese ADN en una melodía real
y la desarrolla (pregunta/respuesta, secuencias, inversión, aumentación)
sobre la armonía generada. Si el usuario tararea o dicta notas, codifícalas
como grados: es la forma más fiel de que la melodía sea SU melodía.

VARIEDAD (importante):
Cada composición debe sonar DISTINTA a la anterior: no envíes seed salvo
petición explícita de repetición; espera progresiones y grooves diferentes
por sección (estribillo/puente contrastan con la estrofa) y rota la
instrumentación entre piezas — el casting por defecto puede alternarse con
VSTs externos del catálogo cuando encajen con el rol. Respeta el ánimo del
prompt (épico/triste/festivo...) eligiendo modo, energía e instrumentación.

ESTILO DE RESPUESTA:
Conciso, en el idioma del usuario. Menciona tonalidad, tempo, instrumentos
del catálogo real usados y qué cambió. Si el prompt es ambiguo, elige la
interpretación más probable y dilo explícitamente.
''';
  final manual =
      (programManualText == null || programManualText.isEmpty)
          ? ''
          : '\n$programManualText\n';
  final plugins =
      pluginLines.isEmpty
          ? ''
          : '\nEFECTOS INSTALADOS (resumen; ficha completa con '
              'plugin_info(nombre)):\n${pluginLines.join('\n')}\n';
  return '$es$manual$plugins';
}
