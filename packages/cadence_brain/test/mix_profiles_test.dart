// Per-style mixing profiles: data coherence, engine-table parity and the
// mix.analyze wire contract (roles + guard flags over the remote protocol).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

void main() {
  group('librería de perfiles por estilo', () {
    test('los 12 estilos tienen perfil coherente', () {
      expect(validateStyleMixProfiles(), isEmpty);
      expect(kStyleMixProfiles.length, 12);
    });

    test('criterio de mastering por estilo', () {
      // Electrónica de club más alta (LUFS menos negativos) que folk.
      expect(
        kStyleMixProfiles['edm']!.lufs,
        greaterThan(kStyleMixProfiles['folk']!.lufs),
      );
      // Material orquestal: suave y SIN dinámica por rol.
      final cine = kStyleMixProfiles['cinematic']!;
      expect(cine.gentle, isTrue);
      expect(cine.allowDynamics, isFalse);
      // Lofi también va suave.
      expect(kStyleMixProfiles['lofi']!.gentle, isTrue);
      // Todos los perfiles dentro de los clamps del engine.
      for (final p in kStyleMixProfiles.values) {
        expect(p.lufs, inInclusiveRange(-40, 0), reason: p.styleId);
        expect(p.truePeakDb, inInclusiveRange(-12, 0), reason: p.styleId);
        expect(
          toneProfileIndex(p.toneProfile),
          inInclusiveRange(0, 5),
          reason: p.styleId,
        );
      }
    });

    test('los deltas se resuelven sobre los defectos del engine', () {
      final trap = kStyleMixProfiles['trap']!;
      expect(
        trap.balanceForRole(MixRole.bass),
        kEngineDefaultRoleBalanceDb[MixRole.bass]! + 2.0,
      );
      // Sin delta → el juicio del engine (no se envía el rol).
      expect(
        trap.balanceForRole(MixRole.vocal),
        kEngineDefaultRoleBalanceDb[MixRole.vocal],
      );
      expect(trap.roleBalanceDb.containsKey(MixRole.vocal), isFalse);
    });
  });

  group('paridad con engine/src/mix_ai.cpp', () {
    final cpp = File('../../engine/src/mix_ai.cpp');
    final header = File('../../engine/src/mix_ai.h');

    test('roleName del engine coincide con MixRole', () {
      if (!cpp.existsSync()) return; // paquete consumido suelto
      final src = cpp.readAsStringSync();
      final fn = src.substring(src.indexOf('const char* roleName(Role role)'));
      final body = fn.substring(0, fn.indexOf('\n}'));
      for (final match in RegExp(
        r'case Role::(\w+):\s*return "(\w+)";',
      ).allMatches(body)) {
        final enumName = match.group(1)!; // p.ej. "Kick"
        final engineName = match.group(2)!; // p.ej. "kick"
        // El nombre Dart replica el roleName del engine (minúsculas).
        final dartName =
            enumName.substring(0, 1).toLowerCase() + enumName.substring(1);
        expect(
          dartName,
          engineName,
          reason: 'MixRole.$dartName debe replicar el roleName del engine',
        );
        expect(MixRole.values.byName(engineName), isNotNull);
      }
    });

    test('roleBalanceDb por defecto del engine coincide con el espejo', () {
      if (!cpp.existsSync()) return;
      final src = cpp.readAsStringSync();
      final fn = src.substring(src.indexOf('float roleBalanceDb(Role role)'));
      final body = fn.substring(0, fn.indexOf('\n}'));
      for (final stmt in body.split(';')) {
        final roles = RegExp(
          r'Role::(\w+)',
        ).allMatches(stmt).map((m) => m.group(1)!);
        final ret = RegExp(r'return (-?[0-9.]+)f').firstMatch(stmt);
        if (ret == null || roles.isEmpty) continue;
        final value = double.parse(ret.group(1)!);
        for (final role in roles) {
          final dartName =
              role.substring(0, 1).toLowerCase() + role.substring(1);
          final dartRole = MixRole.values.byName(dartName);
          expect(
            kEngineDefaultRoleBalanceDb[dartRole],
            value,
            reason: 'defecto de $role desalineado con mix_ai.cpp',
          );
        }
      }
    });

    test('orden del enum ToneProfile coincide con kToneProfileNames', () {
      if (!header.existsSync()) return;
      final src = header.readAsStringSync();
      final start = src.indexOf('enum class ToneProfile');
      final body = src.substring(start, src.indexOf('};', start));
      // Identificadores separados por coma dentro del cuerpo del enum.
      final enumBody = body.substring(body.indexOf('{') + 1);
      final enumNames =
          enumBody
              .split(',')
              .map((t) => RegExp(r'^\s*(\w+)').firstMatch(t)?.group(1))
              .whereType<String>()
              .toList();
      final lowered = [
        for (final n in enumNames)
          n.substring(0, 1).toLowerCase() + n.substring(1),
      ];
      expect(lowered, kToneProfileNames);
    });
  });

  group('payload mix.analyze', () {
    test('baseline trap: objetivos, tono, roles y guardas', () {
      final payload = buildMixRequestForStyle('trap', prompt: 'cachas').payload;
      expect(payload['prompt'], 'cachas');
      expect(payload['targetLufs'], -9);
      expect(payload['truePeak'], -0.8);
      expect(payload['profile'], 2); // hiphop
      expect(payload['gentle'], isFalse);
      expect(payload['allowEq'], isTrue);
      expect(payload['allowDynamics'], isTrue);
      final roles = (payload['roles'] as List).cast<Map<String, dynamic>>();
      final bass = roles.firstWhere((r) => r['role'] == 'bass');
      expect(bass['db'], closeTo(-1.0 + 2.0, 1e-9)); // defecto -1 + delta 2
      expect(roles.any((r) => r['role'] == 'vocal'), isFalse);
    });

    test('lo explícito gana al perfil; sin estilo no hay roles ni guardas', () {
      final explicit = buildMixRequestForStyle('trap', targetLufs: -20).payload;
      expect(explicit['targetLufs'], -20);
      // Pero la curva tonal y los roles del estilo siguen aplicando.
      expect(explicit['profile'], 2);

      final plain = buildMixRequest(prompt: 'x').payload;
      expect(plain['targetLufs'], -14);
      expect(plain['profile'], -1);
      expect(plain.containsKey('roles'), isFalse);
      expect(plain.containsKey('gentle'), isFalse);
    });

    test('mixAnalyzeForStyle con id desconocido lanza ArgumentError', () {
      final controller = _NoopController();
      expect(
        () => mixAnalyzeForStyle(controller, 'no-existe'),
        throwsArgumentError,
      );
      // Y con un estilo válido llega al controlador con el perfil resuelto.
      expect(
        mixAnalyzeForStyle(controller, 'lofi').then(
          (_) => controller.mixAnalyzeCalls,
        ),
        completion(1),
      );
    });
  });

  group('tool mix_analyze del agente', () {
    test('resuelve el estilo en los parámetros del controlador', () async {
      Map<String, dynamic>? captured;
      final tools = defaultTools(
        projectContext: () async => {'has_material': false},
        compose: (_) async => ComposeOutcome(summary: 's', planJson: '{}'),
        planStore: PlanStore(),
        applyPlan: (_) async => {},
        mixAnalyze: ({
          String prompt = '',
          double targetLufs = -14,
          double truePeak = -1,
          int profile = -1,
          bool masterOnly = false,
          Map<String, double>? roleBalanceDb,
          bool? gentle,
          bool? allowEq,
          bool? allowDynamics,
        }) async {
          captured = {
            'prompt': prompt,
            'targetLufs': targetLufs,
            'truePeak': truePeak,
            'profile': profile,
            'roles': roleBalanceDb,
            'gentle': gentle,
          };
          return {'state': 1};
        },
        mixState: () async => {'state': 2},
        mixApply: ({issueId, movesJson}) async => {'revision': 3},
        engineCommand: (_, __) async => {},
      );
      final tool = tools.firstWhere((t) => t.name == 'mix_analyze');
      final out = await tool.run({'style': 'cinematic'});
      expect(out, contains('state'));
      expect(captured!['targetLufs'], -18);
      expect(captured!['profile'], 5); // orchestral
      expect(captured!['gentle'], isTrue);
      final roles = captured!['roles'] as Map<String, double>;
      expect(roles['strings'], closeTo(-7.0 + 2.0, 1e-9));

      // Sin estilo: defectos del engine, sin roles.
      await tool.run({});
      expect(captured!['targetLufs'], -14);
      expect(captured!['roles'], isNull);
      expect(captured!['gentle'], isNull);
    });

    test('estilo desconocido devuelve error legible', () async {
      final tools = defaultTools(
        projectContext: () async => {'has_material': false},
        compose: (_) async => ComposeOutcome(summary: 's', planJson: '{}'),
        planStore: PlanStore(),
        applyPlan: (_) async => {},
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
        mixState: () async => {'state': 2},
        mixApply: ({issueId, movesJson}) async => {'revision': 3},
        engineCommand: (_, __) async => {},
      );
      final tool = tools.firstWhere((t) => t.name == 'mix_analyze');
      final out = await tool.run({'style': 'chiptune'});
      expect(out, startsWith('ERROR'));
      expect(out, contains('pop')); // lista los estilos disponibles
    });
  });

  group('protocolo remoto', () {
    late FakeEngineServer server;
    late RemoteAppController controller;

    setUp(() async {
      server = FakeEngineServer(47943, '543210');
      await server.start();
      controller = RemoteAppController(
        const RemoteConfig(host: '127.0.0.1', port: 47943, token: '543210'),
      );
      await controller.connect();
    });

    tearDown(() async {
      await controller.close();
      await server.close();
    });

    test('mix.analyze transporta roles y guardas de estilo', () async {
      await controller.mixAnalyze(
        prompt: '',
        targetLufs: -9,
        truePeak: -0.8,
        profile: 2,
        roleBalanceDb: const {'bass': 1.0, 'kick': 2.0},
        gentle: false,
        allowEq: true,
        allowDynamics: true,
      );
      final frame = server.lastCommand!;
      expect(frame['cmd'], 'mix.analyze');
      // El protocolo remoto aplana los parámetros en el frame.
      expect(frame['targetLufs'], -9);
      final roles = (frame['roles'] as List).cast<Map<String, dynamic>>();
      expect(roles.map((r) => r['role']), containsAll(['bass', 'kick']));
      expect(roles.firstWhere((r) => r['role'] == 'bass')['db'], 1.0);
      expect(roles.firstWhere((r) => r['role'] == 'kick')['db'], 2.0);
      expect(frame['gentle'], isFalse);
      expect(frame['allowEq'], isTrue);
      expect(frame['allowDynamics'], isTrue);
    });

    test('sin estilo no viajan campos de perfil', () async {
      await controller.mixAnalyze();
      final frame = server.lastCommand!;
      expect(frame.containsKey('roles'), isFalse);
      expect(frame.containsKey('gentle'), isFalse);
      expect(frame.containsKey('allowEq'), isFalse);
      expect(frame.containsKey('allowDynamics'), isFalse);
    });
  });
}

/// Minimal stand-in for cadence::RemoteServer: records mix.analyze frames.
class FakeEngineServer {
  FakeEngineServer(this.port, this.token);

  final int port;
  final String token;
  HttpServer? _server;
  Map<String, dynamic>? lastCommand;

  Future<void> start() async {
    _server = await HttpServer.bind('127.0.0.1', port);
    _server!.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'app': 'EZMusicProduction',
            'protocol': 1,
            'requiresToken': true,
            'port': port,
          }),
        );
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((data) {
        final frame = jsonDecode(data as String) as Map<String, dynamic>;
        final id = frame['id'] as int;
        if (frame['cmd'] == 'hello') {
          if (frame['token'] == token) {
            socket.add(
              jsonEncode({
                'v': 1,
                'id': id,
                'ok': true,
                'result': {
                  'protocol': 1,
                  'clientId': 1,
                  'server': {
                    'app': 'EZMusicProduction',
                    'capabilities': ['mixer'],
                  },
                },
              }),
            );
          } else {
            socket.add(
              jsonEncode({
                'v': 1,
                'id': id,
                'ok': false,
                'error': {'code': 'auth_failed', 'message': 'no'},
              }),
            );
          }
          return;
        }
        lastCommand = frame;
        socket.add(
          jsonEncode({
            'v': 1,
            'id': id,
            'ok': true,
            'result': {'state': 1},
          }),
        );
      });
    });
  }

  Future<void> close() async {
    await _server?.close(force: true);
  }
}

/// Controlador mínimo para ejercitar los helpers top-level de estilo.
class _NoopController implements AppController {
  int mixAnalyzeCalls = 0;

  @override
  Future<Map<String, dynamic>> projectContext({
    int trackId = -1,
    double anchor = 0,
    int bars = 16,
  }) async => {};

  @override
  Future<Map<String, dynamic>> applyArrangementPlan(String planJson) async =>
      {};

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
  }) async {
    mixAnalyzeCalls++;
    return {'state': 1};
  }

  @override
  Future<Map<String, dynamic>> mixState() async => {};

  @override
  Future<Map<String, dynamic>> mixApply({String? issueId, String? movesJson}) async =>
      {};

  @override
  Future<Map<String, dynamic>> projectState() async => {};

  @override
  Future<Map<String, dynamic>> setTempo(double bpm) async => {};

  @override
  Future<Map<String, dynamic>> addTrack(
    String name, {
    int colorIndex = 0,
    bool instrument = true,
  }) async => {};

  @override
  Future<void> close() async {}
}
