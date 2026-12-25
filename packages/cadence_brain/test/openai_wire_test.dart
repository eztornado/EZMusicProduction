// Contrato de red con proveedores OpenAI-compatibles (OpenAI, OpenRouter,
// Ollama, LM Studio, z.ai…). El mock anterior aceptaba cualquier payload y
// daba falsos verdes: este servidor RECHAZA como un proveedor real.
//
// Valida:
//   - forma exacta de `tools`: {type:"function", function:{name, description,
//     parameters:{type, properties, required}}} (sin inputSchema ni name arriba)
//   - cada property declara `type`
//   - todo assistant con tool_calls va seguido de role:"tool" con el MISMO id
//   - el plan viaja por plan_id: el resultado de compose no lo contiene y
//     apply_plan recibe el id que devolvió compose
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

class _StrictProvider {
  _StrictProvider(this.planJson);

  final String planJson;
  final List<Map<String, dynamic>> requests = [];
  String? planId;
  int state = 0;
  HttpServer? _server;

  int get port => _server!.port;

  Future<void> start() async {
    _server = await HttpServer.bind('127.0.0.1', 0);
    _server!.listen((request) async {
      try {
        final text = await utf8.decoder.bind(request).join();
        final body = jsonDecode(text) as Map<String, dynamic>;
        requests.add(body);
        _validate(body);
        final response = _advance(body);
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(response));
      } catch (error) {
        request.response.statusCode = 400;
        request.response.write(
          jsonEncode({
            'error': {'message': '$error'},
          }),
        );
      }
      await request.response.close();
    });
  }

  Future<void> close() => _server?.close(force: true) ?? Future.value();

  Never _bad(String why) => throw StateError('CONTRATO: $why');

  void _validate(Map<String, dynamic> body) {
    if (body['model'] is! String) _bad('model');
    final messages = body['messages'];
    if (messages is! List || messages.isEmpty) _bad('messages');
    final tools = body['tools'];
    if (tools is! List || tools.isEmpty) _bad('tools');
    for (final tool in tools) {
      if (tool is! Map) _bad('tool no es objeto');
      if (tool['type'] != 'function') _bad('tool.type != function');
      if (tool.containsKey('inputSchema')) _bad('inputSchema (formato MCP)');
      if (tool.containsKey('name')) _bad('name en el nivel superior');
      final fn = tool['function'];
      if (fn is! Map) _bad('tool.function');
      if (fn['name'] is! String || (fn['name'] as String).isEmpty) {
        _bad('function.name');
      }
      if (fn['description'] is! String) _bad('function.description');
      final params = fn['parameters'];
      if (params is! Map) _bad('function.parameters');
      if (params['type'] != 'object') _bad('parameters.type');
      if (params['properties'] is! Map) _bad('parameters.properties');
      if (params['required'] is! List) _bad('parameters.required');
      for (final entry in (params['properties'] as Map).entries) {
        final schema = entry.value;
        if (schema is! Map || schema['type'] is! String) {
          _bad('property ${entry.key} sin type');
        }
      }
    }
    // Contrato de secuencia: cada tool_call del assistant debe tener su
    // mensaje role:"tool" con el mismo id (y solo entonces).
    final pending = <String>{};
    for (final message in messages.whereType<Map>()) {
      final calls = message['tool_calls'];
      if (message['role'] == 'assistant' && calls is List) {
        for (final call in calls) {
          pending.add(call['id'] as String);
        }
      }
      if (message['role'] == 'tool') {
        final id = message['tool_call_id'] as String?;
        if (id == null || !pending.remove(id)) {
          _bad('tool result sin assistant tool_calls ($id)');
        }
        if (message['content'] is! String) _bad('tool content');
      }
    }
  }

  Map<String, dynamic> _advance(Map<String, dynamic> body) {
    Map<String, dynamic> call(String id, String name, Map args) => {
      'choices': [
        {
          'index': 0,
          'message': {
            'role': 'assistant',
            'content': null,
            'tool_calls': [
              {
                'id': id,
                'type': 'function',
                'function': {'name': name, 'arguments': jsonEncode(args)},
              },
            ],
          },
          'finish_reason': 'tool_calls',
        },
      ],
    };

    final last = (body['messages'] as List).last as Map;
    switch (state++) {
      case 0:
        return call('call_1', 'project_state', {});
      case 1:
        if (last['role'] != 'tool' || last['tool_call_id'] != 'call_1') {
          _bad('falta el resultado de call_1');
        }
        // GLM manda seeds fijas en la práctica: la seed es ahora un DIAL de
        // variación (determinista por petición), no un modo repetición.
        return call('call_2', 'compose', {
          'prompt': 'trap oscuro',
          'style': 'trap',
          'seed': 7,
        });
      case 2:
        if (last['role'] != 'tool' || last['tool_call_id'] != 'call_2') {
          _bad('falta el resultado de call_2');
        }
        final content = last['content'] as String;
        if (content.length > 4000) {
          _bad('el plan completo viajó al modelo (${content.length})');
        }
        final decoded = jsonDecode(content) as Map<String, dynamic>;
        planId = decoded['plan_id'] as String?;
        if (planId == null || planId!.isEmpty) _bad('compose sin plan_id');
        return call('call_3', 'apply_plan', {'plan_id': planId!});
      default:
        if (last['role'] != 'tool' || last['tool_call_id'] != 'call_3') {
          _bad('falta el resultado de call_3');
        }
        return {
          'choices': [
            {
              'index': 0,
              'message': {'role': 'assistant', 'content': 'Listo.'},
              'finish_reason': 'stop',
            },
          ],
        };
    }
  }
}

class _WireBrain implements AgentBrain {
  final List<String> applied = [];

  @override
  Future<Map<String, dynamic>> projectContext() async => {
    'tempo_bpm': 140,
    'key': 'A minor',
    'has_material': false,
    'beats_per_bar': 4,
    'tracks': const [],
  };

  @override
  Future<Map<String, dynamic>> applyPlan(String planJson) async {
    applied.add(planJson);
    return {'revision': 7};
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
  Future<Map<String, dynamic>> mixState() async => {'state': 2};

  @override
  Future<Map<String, dynamic>> mixApply({
    String? issueId,
    String? movesJson,
  }) async => {'revision': 3};

  @override
  Future<Map<String, dynamic>> command(
    String cmd,
    Map<String, dynamic> params,
  ) async => {'cmd': cmd};
}

String _planJson() => jsonEncode({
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
});

void main() {
  test('wire OpenAI estricto + secuencia de tool_calls + plan_id', () async {
    final provider = _StrictProvider(_planJson());
    await provider.start();
    addTearDown(provider.close);

    final brain = _WireBrain();
    final store = PlanStore();
    final tools = defaultTools(
      projectContext: brain.projectContext,
      compose: (request) async {
        expect(request.prompt, 'trap oscuro');
        expect(request.style, 'trap');
        expect(request.seed, 7);
        return ComposeOutcome(
          summary: 'Trap en La menor',
          planJson: _planJson(),
          meta: {'estilo': 'trap'},
        );
      },
      planStore: store,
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
    );

    final debugEvents = <Map<String, dynamic>>[];
    final loop = AgentLoop(
      config: AgentConfig(
        baseUrl: 'http://127.0.0.1:${provider.port}/v1',
        model: 'strict',
        apiKey: 'x',
        maxTokens: 512,
      ),
      tools: tools,
      onDebugEvent: debugEvents.add,
    );

    final turn = await loop.run([AgentMessage.user('trap oscuro y aplícalo')]);

    expect(turn.finalText, 'Listo.');
    expect(turn.toolEvents.map((e) => e.$1), [
      'project_state',
      'compose',
      'apply_plan',
    ]);
    expect(provider.state, 4, reason: 'secuencia completa');
    expect(provider.planId, isNotNull);
    expect(brain.applied, hasLength(1));
    expect(jsonDecode(brain.applied.single), contains('tracks'));
    expect(provider.requests, hasLength(4));

    // Eventos de depuración: reconstruyen el turno completo.
    final types = debugEvents.map((e) => e['type']).toList();
    expect(types.where((t) => t == 'llm_response'), hasLength(4));
    expect(types.where((t) => t == 'tool_calls'), hasLength(3));
    expect(types.where((t) => t == 'tool_result'), hasLength(3));
    expect(debugEvents.last['type'], 'turn_end');
    final toolResults =
        debugEvents
            .where((e) => e['type'] == 'tool_result')
            .map((e) => e['name'])
            .toList();
    expect(toolResults, ['project_state', 'compose', 'apply_plan']);
    final composeResult = debugEvents.firstWhere(
      (e) => e['type'] == 'tool_result' && e['name'] == 'compose',
    );
    expect((composeResult['result'] as String), contains('plan_id'));
  });
}
