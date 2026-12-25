// MCP server tests: protocol handshake, tool listing/calls, resources,
// error shapes — plus an end-to-end run of the real stdio binary.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

/// A controller that always fails: proves app tools answer well-formed
/// errors in headless mode.
class NeverController implements CommandController {
  @override
  Future<Map<String, dynamic>> command(
    String cmd,
    Map<String, dynamic> params,
  ) async {
    throw ControllerException('disconnected', 'not connected');
  }

  @override
  Future<Map<String, dynamic>> projectContext({
    int trackId = -1,
    double anchor = 0,
    int bars = 16,
  }) async => command('project.context', {});
  @override
  Future<Map<String, dynamic>> applyArrangementPlan(String planJson) async =>
      command('arrange.applyPlan', {'plan': planJson});
  @override
  Future<Map<String, dynamic>> mixAnalyze({
    String prompt = '',
    double targetLufs = -14,
    double truePeak = -1,
    int profile = -1,
    bool masterOnly = false,
    int maxIssues = 12,
    Map<String, double>? roleBalanceDb,
    bool? gentle,
    bool? allowEq,
    bool? allowDynamics,
  }) async => command('mix.analyze', {});
  @override
  Future<Map<String, dynamic>> mixState() async => command('mix.poll', {});
  @override
  Future<Map<String, dynamic>> mixApply({
    String? issueId,
    String? movesJson,
  }) async => command('mix.apply', {});
  @override
  Future<Map<String, dynamic>> projectState() async => command('state.get', {});
  @override
  Future<Map<String, dynamic>> setTempo(double bpm) async => command('x', {});
  @override
  Future<Map<String, dynamic>> addTrack(
    String name, {
    int colorIndex = 0,
    bool instrument = true,
  }) async => command('x', {});
  @override
  Future<void> close() async {}
}

/// Records applied plans: proves `apply: true` flows through the controller.
class RecordingController extends NeverController {
  final List<String> appliedPlans = [];

  @override
  Future<Map<String, dynamic>> applyArrangementPlan(String planJson) async {
    appliedPlans.add(planJson);
    return {
      'revision': 7,
      'summary': {'tracks': 4, 'notes': 500},
    };
  }

  @override
  Future<Map<String, dynamic>> projectContext({
    int trackId = -1,
    double anchor = 0,
    int bars = 16,
  }) async {
    return {
      'tempo_bpm': 120,
      'key': 'A minor',
      'has_material': true,
      'beats_per_bar': 4,
      'window_beats': 16,
      'available_instruments': {
        'ezsynth_presets': ['Pad · Dream Cloud'],
        'ezinst_programs': List.filled(128, 'x'),
        'ezorq_programs': [],
        'ezdrums_kits': ['Trap 808'],
        'vst_instruments': [],
      },
      'tracks': [
        {
          'track_id': 1,
          'name': 'Drums',
          'role': 'drums',
          'instrument': 'drums',
          'is_midi': true,
          'clips': [
            {
              'clip_id': 1,
              'start_beat': 0,
              'length_beats': 16,
              'notes': [
                {'pitch': 36, 'start_beat': 0, 'length_beats': 0.25},
              ],
            },
          ],
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> projectState() async => {
    'state': {
      'revision': 7,
      'tracks': [
        {
          'id': 1,
          'name': 'Drums',
          'clips': [
            {'id': 11},
          ],
        },
      ],
    },
  };
}

Map<String, dynamic> _request(
  int id,
  String method, [
  Map<String, dynamic>? params,
]) => {
  'jsonrpc': '2.0',
  'id': id,
  'method': method,
  if (params != null) 'params': params,
};

Future<Map<String, dynamic>> _call(
  McpServer server,
  String name,
  Map<String, dynamic> args,
) async {
  final line = await server.handleLineAsync(
    jsonEncode(_request(2, 'tools/call', {'name': name, 'arguments': args})),
  );
  return jsonDecode(line!) as Map<String, dynamic>;
}

void main() {
  group('protocol', () {
    late McpServer server;
    setUp(() {
      server = McpServer(config: const McpServerConfig(useCorpus: false));
    });

    test('initialize handshake', () async {
      final line = await server.handleLineAsync(
        jsonEncode(
          _request(1, 'initialize', {
            'protocolVersion': '2024-11-05',
            'capabilities': {},
            'clientInfo': {'name': 'test', 'version': '0'},
          }),
        ),
      );
      final response = jsonDecode(line!) as Map<String, dynamic>;
      final result = response['result'] as Map<String, dynamic>;
      expect(result['protocolVersion'], '2024-11-05');
      expect((result['serverInfo'] as Map)['name'], 'cadence-brain');
      expect((result['capabilities'] as Map).containsKey('tools'), isTrue);
    });

    test('notifications produce no response', () async {
      final line = await server.handleLineAsync(
        jsonEncode({'jsonrpc': '2.0', 'method': 'notifications/initialized'}),
      );
      expect(line, isNull);
    });

    test('invalid JSON gets a parse error', () async {
      final line = await server.handleLineAsync('{not json');
      final response = jsonDecode(line!) as Map<String, dynamic>;
      expect(response['error']['code'], -32700);
    });

    test('unknown method gets -32601', () async {
      final line = await server.handleLineAsync(
        jsonEncode(_request(9, 'x/unknown')),
      );
      final response = jsonDecode(line!) as Map<String, dynamic>;
      expect(response['error']['code'], -32601);
    });

    test('tools/list includes the full brain + app surface', () async {
      final line = await server.handleLineAsync(
        jsonEncode(_request(3, 'tools/list')),
      );
      final result =
          (jsonDecode(line!) as Map<String, dynamic>)['result']
              as Map<String, dynamic>;
      final names = (result['tools'] as List).map((t) => t['name']).toSet();
      expect(
        names,
        containsAll([
          'compose',
          'extend',
          'complement',
          'fix',
          'project_state',
          'mix_analyze',
          'mix_apply',
          'get_style_info',
        ]),
      );
      final compose = (result['tools'] as List).firstWhere(
        (t) => t['name'] == 'compose',
      );
      expect(
        ((compose['inputSchema'] as Map)['required'] as List),
        contains('prompt'),
      );
    });

    test('resources/list and read (knowledge)', () async {
      final list = await server.handleLineAsync(
        jsonEncode(_request(4, 'resources/list')),
      );
      final resources =
          ((jsonDecode(list!) as Map<String, dynamic>)['result']
                  as Map)['resources']
              as List;
      expect(
        resources.map((r) => r['uri']),
        containsAll(['knowledge://styles', 'knowledge://effects']),
      );

      final read = await server.handleLineAsync(
        jsonEncode(
          _request(5, 'resources/read', {'uri': 'knowledge://styles'}),
        ),
      );
      final contents =
          ((jsonDecode(read!) as Map<String, dynamic>)['result']
                  as Map)['contents']
              as List;
      final text = (contents.first as Map)['text'] as String;
      expect(text, contains('Trap'));
      expect(text, contains('Corpus de referencia'));
    });

    test('unknown resource is a tool error', () async {
      final line = await server.handleLineAsync(
        jsonEncode(_request(6, 'resources/read', {'uri': 'knowledge://nope'})),
      );
      final response = jsonDecode(line!) as Map<String, dynamic>;
      expect((response['result'] as Map)['isError'], isTrue);
    });
  });

  group('tools (headless)', () {
    late McpServer server;
    setUp(() {
      server = McpServer(config: const McpServerConfig(useCorpus: false));
    });

    test('compose works without an app and returns the plan', () async {
      final response = await _call(server, 'compose', {
        'prompt': 'trap oscuro',
        'seed': 5,
        'style': 'trap',
      });
      expect(response['result'], isNotNull);
      final text =
          ((response['result'] as Map)['content'] as List).first['text']
              as String;
      expect(text, contains('Trap'));
      expect(text, contains('planId'));
      // The plan JSON embedded parses as an arrangement plan.
      final jsonStart = text.indexOf('```json') + 7;
      final jsonEnd = text.indexOf('```', jsonStart);
      final planText = text.substring(jsonStart, jsonEnd).trim();
      if (planText.contains('(truncado)')) {
        // Large plans preview truncated; the full plan is exercised by the
        // apply:true test below (RecordingController receives it complete).
        expect(planText, contains('"tracks"'));
      } else {
        final plan = ArrangementPlan.fromJson(
          jsonDecode(planText) as Map<String, dynamic>,
        );
        expect(
          plan.validate(),
          isEmpty,
          reason: 'MCP plan must pass the engine validator',
        );
      }
    });

    test(
      'compose with apply but no app answers a well-formed tool error',
      () async {
        final response = await _call(server, 'compose', {
          'prompt': 'pop',
          'apply': true,
        });
        expect((response['result'] as Map)['isError'], isTrue);
        final text =
            ((response['result'] as Map)['content'] as List).first['text']
                as String;
        expect(text, contains('app_required'));
        expect(text, contains('Control remoto'));
      },
    );

    test('app tools in headless mode answer app_required', () async {
      for (final name in ['project_state', 'mix_analyze', 'mix_apply']) {
        final response = await _call(server, name, {'prompt': '-14'});
        expect(((response['result'] as Map)['isError']), isTrue, reason: name);
      }
    });

    test('get_style_info returns knowledge', () async {
      final response = await _call(server, 'get_style_info', {
        'style': 'reggaeton',
      });
      final text =
          ((response['result'] as Map)['content'] as List).first['text']
              as String;
      expect(text, contains('i-VI-III-VII'));
      expect(text, contains('Dembow'));
    });

    test('bad style names are tool errors', () async {
      final response = await _call(server, 'get_style_info', {
        'style': 'chotis',
      });
      expect((response['result'] as Map)['isError'], isTrue);
    });
  });

  group('tools (with app controller)', () {
    test('compose apply:true flows through the controller', () async {
      final recording = RecordingController();
      final server = McpServer(
        config: const McpServerConfig(useCorpus: false),
        controller: recording,
      );
      final response = await _call(server, 'compose', {
        'prompt': 'rock con energía',
        'seed': 11,
        'apply': true,
      });
      expect(recording.appliedPlans, hasLength(1));
      final plan = ArrangementPlan.fromJson(
        jsonDecode(recording.appliedPlans.first) as Map<String, dynamic>,
      );
      expect(plan.validate(), isEmpty);
      final text =
          ((response['result'] as Map)['content'] as List).first['text']
              as String;
      expect(text, contains('Aplicado a la app'));
      expect(text, contains('revisión: 7'));
    });

    test('project_state reads the live context', () async {
      final server = McpServer(
        config: const McpServerConfig(useCorpus: false),
        controller: RecordingController(),
      );
      final response = await _call(server, 'project_state', {});
      final text =
          ((response['result'] as Map)['content'] as List).first['text']
              as String;
      expect(text, contains('120 bpm'));
      expect(text, contains('La menor'));
    });
  });

  group('stdio binary end-to-end', () {
    test('the real binary speaks MCP on stdio', () async {
      final process = await Process.start(Platform.resolvedExecutable, [
        'run',
        'bin/cadence_mcp.dart',
        '--no-corpus',
      ], workingDirectory: Directory.current.path);
      final lines = <String>[];
      final completer = Completer<void>();
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            lines.add(line);
            if (lines.length >= 3 && !completer.isCompleted) {
              completer.complete();
            }
          });
      final input = [
        jsonEncode(_request(1, 'initialize', {})),
        jsonEncode({'jsonrpc': '2.0', 'method': 'notifications/initialized'}),
        jsonEncode(_request(2, 'tools/list')),
        jsonEncode(_request(3, 'resources/list')),
      ];
      for (final line in input) {
        process.stdin.writeln(line);
      }
      await process.stdin.flush();
      await completer.future.timeout(const Duration(seconds: 150));
      process.kill();

      expect(lines, hasLength(3)); // the notification gets no reply
      final welcome = jsonDecode(lines[0]) as Map<String, dynamic>;
      expect((welcome['result'] as Map)['protocolVersion'], '2024-11-05');
      final tools = jsonDecode(lines[1]) as Map<String, dynamic>;
      expect(((tools['result'] as Map)['tools'] as List), isNotEmpty);
      final resources = jsonDecode(lines[2]) as Map<String, dynamic>;
      expect(((resources['result'] as Map)['resources'] as List), isNotEmpty);
    }, timeout: const Timeout(Duration(minutes: 4)));
  });
}
