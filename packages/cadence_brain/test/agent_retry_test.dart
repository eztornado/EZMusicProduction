import 'dart:convert';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

/// Réplica del fallo real del 15/12/2026: mientras un VST externo cargaba
/// (~96s), el socket keep-alive con el proveedor expiró; el siguiente
/// request reutilizó la conexión muerta y el turno murió con
/// «Connection closed before full header». El cliente debe reintentar con
/// conexión nueva y recuperarse.
void main() {
  late ServerSocket server;
  late int droppedRequests;

  setUp(() async {
    droppedRequests = 0;
    server = await ServerSocket.bind('127.0.0.1', 0);
    server.listen((socket) {
      socket.listen((data) {
        // Las dos primeras peticiones mueren como el socket keep-alive
        // estropeado: aceptadas, pero cortadas sin responder cabeceras.
        if (droppedRequests < 2) {
          droppedRequests++;
          socket.destroy();
          return;
        }
        final body = utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': 'OK'},
              },
            ],
          }),
        );
        socket.add(
          utf8.encode(
            'HTTP/1.1 200 OK\r\n'
            'Content-Type: application/json\r\n'
            'Content-Length: ${body.length}\r\n'
            'Connection: close\r\n\r\n',
          ),
        );
        socket.add(body);
        socket.flush().then((_) => socket.destroy());
      });
    });
  });

  tearDown(() async {
    await server.close();
  });

  AgentConfig config() => AgentConfig(
        baseUrl: 'http://127.0.0.1:${server.port}',
        model: 'test-model',
        apiKey: 'k',
        timeoutSeconds: 10,
      );

  test('reintenta ante conexión cerrada y recupera la respuesta', () async {
    final client = HttpClient();
    final retries = <Map<String, dynamic>>[];
    final result = await postChatWithRetry(
      client,
      config(),
      {'model': 'test-model', 'messages': const []},
      onDebugEvent: retries.add,
    );
    client.close(force: true);
    expect(droppedRequests, 2); // falló dos veces…
    expect((result['choices'] as List).first['message']['content'], 'OK');
    expect(retries.where((e) => e['type'] == 'llm_retry'), isNotEmpty);
  });

  test('HTTP 401 no se reintenta (fallo no transitorio)', () async {
    final killer = await ServerSocket.bind('127.0.0.1', 0);
    killer.listen((socket) {
      socket.listen((data) {
        final body = utf8.encode('{"error":"bad key"}');
        socket.add(
          utf8.encode(
            'HTTP/1.1 401 Unauthorized\r\n'
            'Content-Type: application/json\r\n'
            'Content-Length: ${body.length}\r\n'
            'Connection: close\r\n\r\n',
          ),
        );
        socket.add(body);
        socket.flush().then((_) => socket.destroy());
      });
    });
    final client = HttpClient();
    final events = <Map<String, dynamic>>[];
    await expectLater(
      postChatWithRetry(
        client,
        AgentConfig(
          baseUrl: 'http://127.0.0.1:${killer.port}',
          model: 'm',
          apiKey: 'k',
        ),
        {'messages': const []},
        onDebugEvent: events.add,
      ),
      throwsA(isA<AgentException>()),
    );
    client.close(force: true);
    await killer.close();
    // Sin ningún evento de reintento: el fallo se lanzó a la primera.
    expect(events.where((e) => e['type'] == 'llm_retry'), isEmpty);
  });
}
