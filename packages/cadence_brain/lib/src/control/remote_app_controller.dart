// Remote controller: drives a running EZMusicProduction over the engine's
// WebSocket protocol (ws://host:47823, 6-digit pairing code). This is the
// substrate the MCP server uses to control the app from outside — and how
// the brain "takes control of the whole application".
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_controller.dart';

class RemoteConfig {
  const RemoteConfig({
    required this.host,
    required this.token,
    this.port = 47823,
    this.clientName = 'Cadence Brain',
    this.timeout = const Duration(seconds: 60),
  });

  final String host;
  final int port;
  final String token;
  final String clientName;
  final Duration timeout;
}

/// WebSocket-based [CommandController]. One connection, correlated requests,
/// push events surfaced on [events].
class RemoteAppController implements CommandController {
  RemoteAppController(this.config);

  final RemoteConfig config;
  WebSocket? _socket;
  int _nextId = 1;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  bool _authenticated = false;

  /// Broadcast stream of push events (project/transport/meters).
  Stream<Map<String, dynamic>> get events => _events.stream;
  bool get isConnected => _socket != null && _authenticated;

  Future<void> connect() async {
    if (isConnected) return;
    final socket = await WebSocket.connect(
      'ws://${config.host}:${config.port}/',
    );
    _socket = socket;
    socket.listen(
      (data) => _onMessage(data as String),
      onDone: _onDone,
      onError: (Object error) => _onDone(),
    );
    // Hello with the pairing code. On failure, close the socket so a later
    // connect() starts clean instead of leaking the half-open connection.
    try {
      final welcome = await command('hello', {
        'token': config.token,
        'client': {'name': config.clientName},
      });
      _authenticated = welcome['protocol'] != null || welcome.isNotEmpty;
    } on Object {
      _authenticated = false;
      _pending.clear();
      await socket.close().catchError((_) {});
      if (identical(_socket, socket)) _socket = null;
      rethrow;
    }
  }

  void _onMessage(String text) {
    Map<String, dynamic> message;
    try {
      message = jsonDecode(text) as Map<String, dynamic>;
    } on FormatException {
      return;
    }
    final id = message['id'];
    if (id is int && _pending.containsKey(id)) {
      final completer = _pending.remove(id)!;
      final ok = message['ok'] == true;
      if (ok) {
        completer.complete(
          (message['result'] as Map?)?.cast<String, dynamic>() ??
              <String, dynamic>{},
        );
      } else {
        final error = (message['error'] as Map?)?.cast<String, dynamic>() ?? {};
        completer.completeError(
          ControllerException(
            error['code']?.toString() ?? 'unknown',
            error['message']?.toString() ?? 'unknown error',
          ),
        );
      }
      return;
    }
    if (message['event'] != null) {
      _events.add(message);
    }
  }

  void _onDone() {
    _authenticated = false;
    for (final completer in _pending.values) {
      completer.completeError(
        const ControllerException('disconnected', 'the connection was closed'),
      );
    }
    _pending.clear();
    _socket = null;
  }

  @override
  Future<Map<String, dynamic>> command(
    String cmd,
    Map<String, dynamic> params,
  ) async {
    final socket = _socket;
    if (socket == null) {
      throw const ControllerException('disconnected', 'not connected');
    }
    final id = _nextId++;
    final frame = <String, dynamic>{'v': 1, 'id': id, 'cmd': cmd, ...params};
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    try {
      socket.add(jsonEncode(frame));
    } on Object {
      _pending.remove(id);
      throw const ControllerException('disconnected', 'send failed');
    }
    return completer.future.timeout(
      config.timeout,
      onTimeout: () {
        _pending.remove(id);
        throw ControllerException('timeout', 'command $cmd timed out');
      },
    );
  }

  // ---- AppController -------------------------------------------------------

  @override
  Future<Map<String, dynamic>> projectContext({
    int trackId = -1,
    double anchor = 0,
    int bars = 16,
  }) => command('project.context', {
    'trackId': trackId,
    'anchor': anchor,
    'bars': bars,
  }).then(
    (result) => (result['context'] as Map?)?.cast<String, dynamic>() ?? {},
  );

  @override
  Future<Map<String, dynamic>> applyArrangementPlan(String planJson) =>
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
  }) => command('mix.analyze', {
    'prompt': prompt,
    'targetLufs': targetLufs,
    'truePeak': truePeak,
    'profile': profile,
    'masterOnly': masterOnly,
    'maxIssues': maxIssues,
    // Perfiles de mezcla por estilo (roles en dB absolutos y guardas).
    // El engine los aplica ANTES de interpretar el prompt.
    if (roleBalanceDb != null && roleBalanceDb.isNotEmpty)
      'roles': [
        for (final entry in roleBalanceDb.entries)
          {'role': entry.key, 'db': entry.value},
      ],
    if (gentle != null) 'gentle': gentle,
    if (allowEq != null) 'allowEq': allowEq,
    if (allowDynamics != null) 'allowDynamics': allowDynamics,
  });

  @override
  Future<Map<String, dynamic>> mixState() => command('mix.poll', {});

  @override
  Future<Map<String, dynamic>> mixApply({String? issueId, String? movesJson}) =>
      command('mix.apply', {
        if (issueId != null) 'issueId': issueId,
        if (movesJson != null) 'moves': movesJson,
      });

  @override
  Future<Map<String, dynamic>> projectState() => command('state.get', {});

  @override
  Future<Map<String, dynamic>> setTempo(double bpm) =>
      command('transport.tempo', {'bpm': bpm});

  @override
  Future<Map<String, dynamic>> addTrack(
    String name, {
    int colorIndex = 0,
    bool instrument = true,
  }) => command('track.add', {
    'name': name,
    'colorIndex': colorIndex,
    'type': instrument ? 'instrument' : 'audio',
  });

  @override
  Future<void> close() async {
    _authenticated = false;
    await _socket?.close();
    _socket = null;
    await _events.close();
  }
}
