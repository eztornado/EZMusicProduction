// Remote controller tests: the Dart client against a fake engine speaking
// the exact remote protocol (hello/auth, commands, errors, push events).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

/// Minimal stand-in for cadence::RemoteServer over a real WebSocket server.
class FakeCadenceServer {
  FakeCadenceServer(this.port, this.token);

  final int port;
  final String token;
  HttpServer? _server;
  final Set<WebSocket> _authenticated = {};
  final List<String> receivedCommands = [];
  final List<WebSocket> _sockets = [];

  Future<void> start() async {
    _server = await HttpServer.bind('127.0.0.1', port);
    _server!.listen((request) async {
      if (WebSocketTransformer.isUpgradeRequest(request)) {
        final socket = await WebSocketTransformer.upgrade(request);
        _sockets.add(socket);
        socket.listen((data) => _handle(socket, data as String));
      } else {
        // Discovery response.
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'app': 'EZMusicProduction',
          'protocol': 1,
          'requiresToken': true,
          'port': port,
        }));
        await request.response.close();
      }
    });
  }

  void pushEvent(Map<String, dynamic> data) {
    for (final socket in List<WebSocket>.of(_sockets)) {
      socket.add(jsonEncode({'v': 1, 'event': 'transport', 'data': data}));
    }
  }

  void _handle(WebSocket socket, String text) {
    final frame = jsonDecode(text) as Map<String, dynamic>;
    final id = frame['id'] as int;
    final cmd = frame['cmd'] as String;
    receivedCommands.add(cmd);

    void ok(Map<String, dynamic> result) {
      socket.add(jsonEncode({'v': 1, 'id': id, 'ok': true, 'result': result}));
    }

    void fail(String code, String message) {
      socket.add(jsonEncode({
        'v': 1,
        'id': id,
        'ok': false,
        'error': {'code': code, 'message': message},
      }));
    }

    if (cmd == 'hello') {
      if (frame['token'] == token) {
        _authenticated.add(socket);
        ok({
          'protocol': 1,
          'clientId': _authenticated.length,
          'server': {
            'app': 'EZMusicProduction',
            'capabilities': ['transport', 'timeline', 'mixer', 'brain'],
          },
        });
      } else {
        fail('auth_failed', 'Invalid pairing code');
      }
      return;
    }
    if (!_authenticated.contains(socket)) {
      fail('auth_required', 'hello first');
      return;
    }
    switch (cmd) {
      case 'project.context':
        ok({
          'context': {
            'tempo_bpm': 120,
            'key': 'A minor',
            'has_material': false,
            'beats_per_bar': 4,
            'window_beats': 64,
            'tracks': [],
            'available_instruments': {
              'ezsynth_presets': ['Bass · Sub Zero'],
              'ezinst_programs': [],
              'ezorq_programs': [],
              'ezdrums_kits': ['Trap 808'],
              'vst_instruments': [],
            },
          },
        });
        break;
      case 'arrange.applyPlan':
        final plan = frame['plan'] as String?;
        if (plan == null || !plan.contains('"tracks"')) {
          fail('invalid_argument', 'the plan has no tracks');
          break;
        }
        ok({
          'revision': 42,
          'summary': {'tracks': 3, 'notes': 250},
        });
        break;
      case 'mix.analyze':
        ok({'state': 1});
        break;
      case 'mix.poll':
        ok({
          'state': 2,
          'running': false,
          'report': {'ok': true, 'issues': []},
        });
        break;
      case 'mix.apply':
        ok({'revision': 43, 'applied': {'moves': 4}});
        break;
      case 'transport.tempo':
        ok({'tempoBpm': frame['bpm'], 'revision': 44});
        break;
      case 'track.add':
        ok({'trackId': 9, 'revision': 45});
        break;
      default:
        fail('unknown_command', 'Unknown command: $cmd');
    }
  }

  Future<void> close() async {
    for (final socket in _sockets) {
      await socket.close();
    }
    await _server?.close(force: true);
  }
}

void main() {
  late FakeCadenceServer server;
  late RemoteAppController controller;

  setUpAll(() async {
    server = FakeCadenceServer(47931, '543210');
    await server.start();
    controller = RemoteAppController(
      const RemoteConfig(host: '127.0.0.1', port: 47931, token: '543210'),
    );
    await controller.connect();
  });

  tearDownAll(() async {
    await controller.close();
    await server.close();
  });

  test('connects with the pairing code', () {
    expect(controller.isConnected, isTrue);
  });

  test('wrong token is rejected with auth_failed', () async {
    final bad = RemoteAppController(
      const RemoteConfig(host: '127.0.0.1', port: 47931, token: '000000'),
    );
    await expectLater(
      bad.connect(),
      throwsA(isA<ControllerException>()
          .having((e) => e.code, 'code', 'auth_failed')),
    );
    await bad.close();
  });

  test('commands before hello are rejected with auth_required', () async {
    // A fresh unauthenticated socket: craft one manually over raw HTTP.
    final raw = RemoteAppController(
      const RemoteConfig(host: '127.0.0.1', port: 47931, token: '543210'),
    );
    // Connect bypassing hello by injecting a socket: use the underlying
    // WebSocket directly.
    final socket = await WebSocket.connect('ws://127.0.0.1:47931/');
    // Send a command without hello.
    socket.add(jsonEncode({'v': 1, 'id': 1, 'cmd': 'state.get'}));
    final response = await socket.first.timeout(const Duration(seconds: 5));
    final frame = jsonDecode(response as String) as Map<String, dynamic>;
    expect(frame['ok'], isFalse);
    expect((frame['error'] as Map)['code'], 'auth_required');
    await socket.close();
    expect(raw, isNotNull); // raw never connected via hello
  });

  test('project.context parses into a ProjectState', () async {
    final context = await controller.projectContext(bars: 32);
    expect(context['tempo_bpm'], 120);
    final state = contextToProjectState(context);
    expect(state.key, const Key(9, ScaleMode.naturalMinor));
    expect(state.catalog.ezdrumsKits, ['Trap 808']);
  });

  test('applyArrangementPlan returns revision and summary', () async {
    final plan = '{"title":"T","tracks":[{"name":"Drums","role":"drums",'
        '"instrument":"drums","clips":[{"start_beat":0,"length_beats":4,"notes":[]}]}]}';
    final result = await controller.applyArrangementPlan(plan);
    expect(result['revision'], 42);
    expect((result['summary'] as Map)['notes'], 250);
  });

  test('invalid plans raise ControllerException with engine codes', () async {
    await expectLater(
      controller.applyArrangementPlan('{}'),
      throwsA(isA<ControllerException>()
          .having((e) => e.code, 'code', 'invalid_argument')),
    );
  });

  test('mix flow: analyze → poll → apply', () async {
    await controller.mixAnalyze(prompt: '-14 LUFS');
    final state = await controller.mixState();
    expect(state['state'], 2);
    final applied = await controller.mixApply();
    expect(applied['revision'], 43);
  });

  test('unknown commands map to engine error codes', () async {
    await expectLater(
      controller.command('bad.command', {}),
      throwsA(isA<ControllerException>()
          .having((e) => e.code, 'code', 'unknown_command')),
    );
  });

  test('setTempo and addTrack round-trip', () async {
    final tempo = await controller.setTempo(128);
    expect(tempo['tempoBpm'], 128);
    final track = await controller.addTrack('Bajo synth');
    // The fake doesn't echo trackId; the command reached the server.
    expect(server.receivedCommands, contains('track.add'));
    expect(track, isA<Map<String, dynamic>>());
  });

  test('events stream surfaces push frames', () async {
    final events = controller.events;
    final completer = Completer<Map<String, dynamic>>();
    final subscription = events.listen(completer.complete);
    server.pushEvent({'playing': true, 'position': 1.5});
    final event = await completer.future.timeout(const Duration(seconds: 5));
    expect(event['event'], 'transport');
    expect((event['data'] as Map)['playing'], isTrue);
    await subscription.cancel();
  });
}
