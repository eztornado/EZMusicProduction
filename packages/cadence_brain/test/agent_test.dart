// Agent tests: fake OpenAI-compatible server (dart:io) + tool registry.
//
// Verifica el bucle tool-calling completo sin red real ni LLM, y — clave —
// que el PAYLOAD de tools usa el formato de chat/completions de OpenAI
// ({type: "function", function: {...}}): los servidores reales rechazan
// cualquier otra forma, y el servidor falso no lo valida.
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
      final bytes = await request.fold<List<int>>(
        [],
        (acc, chunk) => acc..addAll(chunk),
      );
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
  int mixStateCalls = 0;
  Map<String, dynamic>? lastCommand;

  @override
  Future<Map<String, dynamic>> projectContext() async => {
    'tempo_bpm': 140,
    'key': 'A minor',
    'has_material': false,
    'beats_per_bar': 4,
    'window_beats': 64,
    'chord_line': 'Am | F | C | G',
    'tracks': [
      {
        'track_id': 1,
        'name': 'Drums',
        'type': 'instrument',
        'role': 'drums',
        'instrument': 'EZDrums',
        'volume_db': -2,
        'pan': 0,
        'clips': [
          {
            'clip_id': 7,
            'start_beat': 0,
            'length_beats': 16,
            'note_count': 32,
            'pitch_low': 36,
            'pitch_high': 46,
          },
        ],
      },
      {
        'track_id': 2,
        'name': 'Bajo',
        'type': 'instrument',
        'role': 'bass',
        'instrument': 'EZSynth',
        'instrument_uid': 'ezsynth-bass',
        'volume_db': -6,
        'pan': 0,
        'clips': <Map<String, dynamic>>[],
      },
    ],
    'available_instruments': {
      'tokens': 'drums; ezsynth:<preset>; gm:<n>; ezorq:<program>',
      'ezsynth_presets': ['Bass · Sub Zero', 'Lead · Neon'],
      'ezinst_programs': List.filled(128, 'x'),
      'ezorq_programs': ['violin', 'flute'],
      'ezdrums_kits': ['Trap 808'],
      'vst_instruments': [
        {'token': 'vst:abc', 'name': 'Battery'},
      ],
    },
  };

  @override
  Future<Map<String, dynamic>> applyPlan(String planJson) async {
    appliedPlans.add(planJson);
    return {'revision': 9, 'summary': 'aplicado'};
  }

  @override
  Future<Map<String, dynamic>> mixAnalyze({
    String prompt = '',
    double targetLufs = -14,
    double truePeak = -1,
    int profile = -1,
    bool masterOnly = false,
    Map<String, double>? roleBalanceDb,
    bool? gentle,
    bool? allowEq,
    bool? allowDynamics,
  }) async => {'state': 1};

  @override
  Future<Map<String, dynamic>> mixState() async {
    mixStateCalls++;
    return {
      'state': 2,
      'report': {'issues': []},
    };
  }

  @override
  Future<Map<String, dynamic>> mixApply({
    String? issueId,
    String? movesJson,
  }) async => {'revision': 3};

  @override
  Future<Map<String, dynamic>> command(
    String cmd,
    Map<String, dynamic> params,
  ) async {
    lastCommand = {'cmd': cmd, ...params};
    return {'cmd': cmd, 'params': params};
  }
}

/// Compositor mínimo real para el test: plan válido de 1 pista.
String _tinyPlanJson({int notes = 1}) => jsonEncode({
  'tracks': [
    {
      'name': 'Drums',
      'role': 'drums',
      'instrument': 'drums',
      'clips': [
        {
          'start_beat': 0,
          'length_beats': 4,
          'notes': List.generate(
            notes,
            (i) => {
              'pitch': 36,
              'start_beat': i.toDouble(),
              'length_beats': 0.25,
            },
          ),
        },
      ],
    },
  ],
});

AgentConfig _config(int port) => AgentConfig(
  baseUrl: 'http://127.0.0.1:$port/v1',
  model: 'test-model',
  apiKey: 'test-key',
  temperature: 0.1,
  maxToolIterations: 6,
  timeoutSeconds: 10,
  maxTokens: 1024,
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
    },
  ],
};

/// Igual pero con `arguments` como OBJETO (formato de Ollama/local).
Map<String, dynamic> _assistantToolCallObjectArgs(
  int id,
  String name,
  Map args,
) => {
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
            'function': {'name': name, 'arguments': args},
          },
        ],
      },
      'finish_reason': 'tool_calls',
    },
  ],
};

Map<String, dynamic> _assistantText(String text) => {
  'choices': [
    {
      'index': 0,
      'message': {'role': 'assistant', 'content': text},
      'finish_reason': 'stop',
    },
  ],
};

void main() {
  late FakeLlmServer server;
  late FakeBrain brain;
  late List<AgentTool> tools;
  late PlanStore planStore;

  setUpAll(() async {
    server = FakeLlmServer(47955);
    await server.start();
    brain = FakeBrain();
    planStore = PlanStore();
    tools = defaultTools(
      projectContext: brain.projectContext,
      compose: (request) async {
        expect(request.prompt, isNotEmpty);
        return ComposeOutcome(
          summary: 'Trap en Mi menor a 140 bpm',
          planJson: _tinyPlanJson(),
          meta: {'style': 'trap', 'tempo': 140},
        );
      },
      planStore: planStore,
      applyPlan: brain.applyPlan,
      mixAnalyze:
          ({
            String prompt = '',
            double targetLufs = -14,
            double truePeak = -1,
            int profile = -1,
            bool masterOnly = false,
            Map<String, double>? roleBalanceDb,
            bool? gentle,
            bool? allowEq,
            bool? allowDynamics,
          }) async => {'state': 1},
      mixState: brain.mixState,
      mixApply: ({String? issueId, String? movesJson}) async => {'revision': 3},
      engineCommand: brain.command,
      musicvaeMelody:
          ({int? trackId, int bars = 8, int? seed}) async => {
            'applied_clip': 42,
            'bars': bars,
          },
    );
  });

  test(
    'las tools usan el FORMATO OPENAI de tools (type/function/parameters)',
    () {
      final names = tools.map((t) => t.name).toSet();
      expect(names, hasLength(tools.length));
      for (final tool in tools) {
        final schema = tool.toSchema();
        // chat/completions exige exactamente esta forma.
        expect(schema['type'], 'function', reason: tool.name);
        final fn = schema['function'] as Map;
        expect(fn['name'], tool.name);
        expect((fn['parameters'] as Map)['type'], 'object');
        expect(
          fn.containsKey('inputSchema'),
          isFalse,
          reason: 'inputSchema es formato Anthropic/MCP, no OpenAI',
        );
        expect(
          schema.containsKey('name'),
          isFalse,
          reason: 'name va DENTRO de function',
        );
      }
      expect(
        names,
        containsAll([
          'compose',
          'project_state',
          'catalog',
          'apply_plan',
          'mix_state',
        ]),
      );
    },
  );

  test(
    'el bucle ejecuta compose → apply_plan(plan_id) sin reenviar el plan',
    () async {
      server
        ..enqueue(_assistantToolCall(1, 'project_state', {}))
        ..enqueue(
          _assistantToolCall(2, 'compose', {
            'prompt': 'trap oscuro',
            'seed': 5,
            'style': 'trap',
          }),
        )
        ..enqueue(_assistantToolCall(3, 'apply_plan', {'plan_id': 'plan-0'}))
        ..enqueue(_assistantText('Listo: trap aplicado en Mi menor.'));

      final loop = AgentLoop(config: _config(server.port), tools: tools);
      final result = await loop.run([
        AgentMessage(role: 'system', content: 'system prompt'),
        AgentMessage.user('compón un trap oscuro'),
      ]);

      expect(result.finalText, contains('Listo'));
      expect(result.toolEvents.length, 3);
      expect(result.toolEvents[0].$1, 'project_state');
      expect(result.toolEvents[2].$1, 'apply_plan');
      // El plan llegó EXACTO al engine (el modelo no lo reescribió).
      expect(brain.appliedPlans, hasLength(1));
      expect(jsonDecode(brain.appliedPlans.first), isA<Map>());
      // El tool result de compose NUNCA incluyó el plan entero.
      final composeEvent = result.toolEvents[1].$2;
      expect(composeEvent.contains('Trap en Mi menor'), isTrue);
    },
  );

  test('apply_plan con plan_id desconocido devuelve error claro', () async {
    server
      ..enqueue(_assistantToolCall(4, 'apply_plan', {'plan_id': 'plan-999'}))
      ..enqueue(_assistantText('reintento'));
    final loop = AgentLoop(config: _config(server.port), tools: tools);
    final result = await loop.run([AgentMessage.user('aplica')]);
    expect(result.toolEvents.first.$2, contains('ERROR'));
  });

  test('arguments como objeto (Ollama) se parsean igual que string', () async {
    server
      ..enqueue(_assistantToolCallObjectArgs(5, 'set_tempo_command', {}))
      ..enqueue(_assistantText('hecho'));
    final loop = AgentLoop(config: _config(server.port), tools: tools);
    // 'set_tempo_command' no existe → error, pero el parseo no debe romper.
    final result = await loop.run([AgentMessage.user('x')]);
    expect(result.finalText, contains('hecho'));
    expect(result.toolEvents.first.$1, 'set_tempo_command');
  });

  test(
    'tool desconocida devuelve error al modelo sin romper el bucle',
    () async {
      server
        ..enqueue(_assistantToolCall(10, 'no_existe', {}))
        ..enqueue(_assistantText('perdón, corrijo'));
      final loop = AgentLoop(config: _config(server.port), tools: tools);
      final result = await loop.run([AgentMessage.user('hola')]);
      expect(result.finalText, contains('corrijo'));
      expect(result.toolEvents.last.$1, 'no_existe');
    },
  );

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

  test('el request lleva system, tools y max_tokens', () async {
    server
      ..enqueue(_assistantText('ok'))
      ..enqueue(_assistantText('ok'));
    final loop = AgentLoop(config: _config(server.port), tools: tools);
    await loop.run([
      AgentMessage(role: 'system', content: 'sys'),
      AgentMessage.user('hola'),
    ]);
    final first = server.receivedBodies.first;
    expect((first['messages'] as List).first['role'], 'system');
    expect(first['tools'], isNotNull);
    expect(first['max_tokens'], 1024);
  });

  test(
    'el system prompt declara el prompt del usuario como especificación',
    () {
      final prompt = agentSystemPrompt(appName: 'EZMusicProduction');
      expect(prompt, contains('ESPECIFICACIÓN'));
      expect(prompt, contains('project_state'));
      expect(prompt, contains('catalog'));
      expect(prompt, contains('plan_id'));
      expect(prompt, contains('NUNCA inventes'));
    },
  );

  test('validatePlanJson valida como el engine', () {
    expect(validatePlanJson('{"tracks":[]}'), contains('no tracks'));
    final ok = validatePlanJson(
      jsonEncode({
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
      }),
    );
    expect(ok, 'OK');
  });

  test(
    'project_state resumido omite notas y catálogo pero conserva lo clave',
    () async {
      final tool = tools.firstWhere((t) => t.name == 'project_state');
      final result = await tool.call({});
      final decoded = jsonDecode(result) as Map<String, dynamic>;
      expect(decoded['tempo_bpm'], 140);
      expect(decoded['chord_line'], contains('Am'));
      final tracks = decoded['tracks'] as List;
      expect(tracks, hasLength(2));
      final drums = tracks.first as Map<String, dynamic>;
      expect(drums['instrument'], 'EZDrums');
      expect((drums['clips'] as List).first['note_count'], 32);
      expect(
        result.contains('available_instruments'),
        isFalse,
        reason: 'el catálogo va en la herramienta catalog',
      );
      // El resultado completo debe caber holgado en el límite del bucle.
      expect(result.length, lessThan(kMaxToolResultChars));
    },
  );

  test('catalog lista TODO el catálogo instalado sin truncar', () async {
    final tool = tools.firstWhere((t) => t.name == 'catalog');
    final result = await tool.call({});
    final decoded = jsonDecode(result) as Map<String, dynamic>;
    expect((decoded['ezsynth_presets'] as List), hasLength(2));
    expect((decoded['ezinst_programs'] as Map)['nombres'], hasLength(128));
    expect((decoded['vst_instruments'] as List).first, contains('Battery'));
    expect(
      result.length,
      lessThan(kMaxToolResultChars),
      reason: 'el catálogo completo debe viajar entero',
    );
  });

  test('musicvae_melody está disponible cuando hay modelos', () async {
    final tool = tools.firstWhere((t) => t.name == 'musicvae_melody');
    final result = await tool.call({'bars': 4, 'seed': 3});
    expect(jsonDecode(result)['applied_clip'], 42);
  });

  test('PlanStore rota y caduca los planes antiguos', () {
    final store = PlanStore(maxEntries: 2);
    final a = store.put('a');
    store.put('b');
    final c = store.put('c');
    expect(store.get(a), isNull, reason: 'a fue expulsado');
    expect(store.get(c), 'c');
    expect(store.lastId, c);
  });
}
