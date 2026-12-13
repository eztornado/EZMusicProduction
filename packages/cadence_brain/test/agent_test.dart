// Agent loop tests: fake OpenAI-compatible server (dart:io) + tool registry.
// Verifica el bucle tool-calling completo sin red real ni LLM.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

/// Servidor fijo que responde chat/completions con una cola de respuestas
/// escrita por el test: tool_calls primero, contenido final después.
class FakeLlmServer {
  FakeLlmServer(this.port);
  final int port;
  HttpServer? _server;
  final List<Map<String, dynamic>> _queue = [];
  final List<Map<String, dynamic>> receivedBodies = [];

  void enqueue(Map<String, dynamic> response) => _queue.add(response);

  Future<void> start() async {
    _server = await HttpServer.bind('127.0.0.1', port);
    _server!.listen((request) async {
      final bytes = await request.fold<List<int>>([], (acc, chunk) => acc..addAll(chunk));
      final bodyText = utf8.decode(bytes);
      receivedBodies.add(jsonDecode(bodyText) as Map<String, dynamic>);
      final next = _queue.isNotEmpty ? _queue.removeAt(0) : null;
      request.response.headers.contentType = ContentType.json;
      if (next == null) {
        request.response.statusCode = 500;
        request.response.write(jsonEncode({'error': 'no scripted response'}));
      } else {
        request.response.write(jsonEncode(next));
      }
      await request.response.close();
    });
  }

  Future<void> close() async {
    await _server?.close(force: true);
  }
}

/// Facade falsa que graba lo que el agente le pide.
class FakeBrain implements AgentBrain {
  final List<String> appliedPlans = [];
  int mixCalls = 0;

  @override
  Future<Map<String, dynamic>> projectContext() async => {
        'tempo_bpm': 140,
        'key': 'A minor',
        'has_material': false,
        'beats_per_bar': 4,
        'window_beats': 64,
        'tracks': [],
        'available_instruments': {
          'ezsynth_presets': ['Bass · Sub Zero'],
          'ezinst_programs': List.filled(128, 'x'),
          'ezorq_programs': [],
          'ezdrums_kits': ['Trap 808'],
          'vst_instruments': [],
        },
      };

  @override
  Future<Map<String, dynamic>> applyPlan(String planJson) async {
    appliedPlans.add(planJson);
    return {'revision': 9, 'summary': 'aplicado'};
  }

  @override
  Future<Map<String, dynamic>> mixAnalyze(
          {String prompt = '', double targetLufs = -14}) async =>
      {'state': 1};

  @override
  Future<Map<String, dynamic>> mixApply(
          {String? issueId, String? movesJson}) async =>
      {'revision': 3};

  @override
  Future<Map<String, dynamic>> command(
          String cmd, Map<String, dynamic> params) async =>
      {'cmd': cmd, 'params': params};
}

AgentConfig _config(int port) => AgentConfig(
      baseUrl: 'http://127.0.0.1:$port/v1',
      model: 'test-model',
      apiKey: 'test-key',
      temperature: 0.1,
      maxToolIterations: 6,
      timeoutSeconds: 10,
    );

Map<String, dynamic> _assistantToolCall(int id, String name, Map args) => {
      'choices': [
        {
          'index': 0,
          'message': {
            'role': 'assistant',
            'content': null,
            'tool_calls': [
              {
                'id': 'call_$id',
                'type': 'function',
                'function': {'name': name, 'arguments': jsonEncode(args)},
              },
            ],
          },
          'finish_reason': 'tool_calls',
        }
      ],
    };

Map<String, dynamic> _assistantText(String text) => {
      'choices': [
        {
          'index': 0,
          'message': {'role': 'assistant', 'content': text},
          'finish_reason': 'stop',
        }
      ],
    };

void main() {
  late FakeLlmServer server;
  late FakeBrain brain;
  late List<AgentTool> tools;

  setUpAll(() async {
    server = FakeLlmServer(47955);
    await server.start();
    brain = FakeBrain();
    tools = defaultTools(
      projectContext: brain.projectContext,
      composeWithTask: (prompt, task) async {
        // Compositor mínimo real para el test: plan válido de 1 pista.
        final plan = {
          'title': 'Test',
          'tracks': [
            {
              'name': 'Drums',
              'role': 'drums',
              'instrument': 'drums',
              'clips': [
                {
                  'start_beat': 0,
                  'length_beats': 4,
                  'notes': [
                    {'pitch': 36, 'start_beat': 0, 'length_beats': 0.25},
                  ],
                },
              ],
            },
          ],
        };
        return jsonEncode(plan);
      },
      applyPlan: brain.applyPlan,
      mixAnalyze: brain.mixAnalyze,
      mixApply: brain.mixApply,
      engineCommand: brain.command,
    );
  });

  test('las tools tienen schemas válidos y nombres únicos', () {
    final names = tools.map((t) => t.name).toSet();
    expect(names, hasLength(tools.length));
    for (final tool in tools) {
      final schema = tool.toSchema();
      expect(schema['name'], isNotEmpty);
      expect((schema['inputSchema'] as Map)['type'], 'object');
    }
    expect(names, containsAll(['compose', 'project_state', 'apply_plan']));
  });

  test('el bucle ejecuta tool_calls y termina con respuesta final', () async {
    server
      ..enqueue(_assistantToolCall(1, 'project_state', {}))
      ..enqueue(_assistantToolCall(2, 'compose', {'prompt': 'trap oscuro', 'seed': 5}))
      ..enqueue(_assistantToolCall(3, 'apply_plan', {
        'plan': '{"tracks":[{"name":"Drums","role":"drums","instrument":"drums",'
            '"clips":[{"start_beat":0,"length_beats":4,"notes":[]}]}]}',
      }))
      ..enqueue(_assistantText('Listo: trap aplicado en Re menor.'));

    final loop = AgentLoop(config: _config(server.port), tools: tools);
    final result = await loop.run([
      AgentMessage(role: 'system', content: 'system prompt'),
      AgentMessage.user('compón un trap oscuro'),
    ]);

    expect(result.finalText, contains('Listo'));
    expect(result.toolEvents.length, 3);
    expect(result.toolEvents[0].$1, 'project_state');
    expect(result.toolEvents[1].$1, 'compose');
    expect(result.toolEvents[2].$1, 'apply_plan');
    expect(brain.appliedPlans, hasLength(1));
    // El system prompt y el historial viajan en el request.
    final first = server.receivedBodies.first;
    expect((first['messages'] as List).first['role'], 'system');
    expect(first['tools'], isNotNull);
  });

  test('tool desconocida devuelve error al modelo sin romper el bucle', () async {
    server
      ..enqueue(_assistantToolCall(10, 'no_existe', {}))
      ..enqueue(_assistantText('perdón, corrijo'));
    final loop = AgentLoop(config: _config(server.port), tools: tools);
    final result = await loop.run([AgentMessage.user('hola')]);
    expect(result.finalText, contains('corrijo'));
    expect(result.toolEvents.last.$1, 'no_existe');
  });

  test('HTTP error se convierte en AgentException', () async {
    final bad = FakeLlmServer(47956);
    await bad.start();
    bad.enqueue({'status': 500}); // sin choices → 500 del fake
    final loop = AgentLoop(config: _config(bad.port), tools: tools);
    await expectLater(
      loop.run([AgentMessage.user('x')]),
      throwsA(isA<AgentException>()),
    );
    await bad.close();
  });

  test('el system prompt declara el prompt del usuario como especificación',
      () {
    final prompt = agentSystemPrompt(appName: 'EZMusicProduction');
    expect(prompt, contains('ESPECIFICACIÓN'));
    expect(prompt, contains('project_state'));
    expect(prompt, contains('NUNCA inventes'));
  });

  test('validatePlanJson valida como el engine', () {
    expect(validatePlanJson('{"tracks":[]}'), contains('no tracks'));
    final ok = validatePlanJson(jsonEncode({
      'tracks': [
        {
          'name': 'X',
          'clips': [
            {
              'start_beat': 0,
              'length_beats': 4,
              'notes': [
                {'pitch': 60, 'start_beat': 0, 'length_beats': 1},
              ],
            },
          ],
        },
      ],
    }));
    expect(ok, 'OK');
  });
}
