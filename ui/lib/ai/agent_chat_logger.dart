/// Registro persistente del chat del agente y sus herramientas (solo modo
/// debug): `~/Library/Cadence/brain/agent_chat.jsonl`.
///
/// JSONL con una entrada por evento (turno, respuesta del LLM, llamada y
/// resultado de cada tool, errores) para poder reconstruir y depurar un
/// fallo después de que haya pasado. Rota a .1 al pasar de 8 MB. Nunca
/// registra la API key: solo modelo y endpoint.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../app_paths.dart';
import '../debug/debug_settings.dart';

class AgentChatLogger {
  AgentChatLogger._();

  static const int _maxBytes = 8 * 1024 * 1024;
  static File? _override;
  static File? _file;
  static String? _sessionId;

  @visibleForTesting
  static void overrideFile(File? f) {
    _override = f;
    _file = null;
  }

  static File get file {
    if (_override != null) return _override!;
    _file ??= cadenceConfigFile('brain/agent_chat.jsonl');
    return _file!;
  }

  /// Identifica la sesión (arranque de app) dentro del fichero acumulativo.
  static String get sessionId {
    _sessionId ??= DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[-:.]'), '')
        .substring(0, 15);
    return _sessionId!;
  }

  /// Escribe un evento JSONL. Silencioso si el modo debug está apagado o si
  /// el disco falla: el registro nunca debe tumbar la app.
  static void log(Map<String, dynamic> event) {
    if (!DebugSettings.enabled) return;
    try {
      final line = jsonEncode({
        'ts': DateTime.now().toIso8601String(),
        'session': sessionId,
        ...event,
      });
      final f = file;
      f.parent.createSync(recursive: true);
      _rotateIfNeeded(f);
      f.writeAsStringSync(
        '$line\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // Ignorar errores de disco.
    }
  }

  /// Convenience: registra el inicio de un turno con la petición del usuario
  /// y la configuración del LLM (SIN la API key).
  static void logTurnStart({
    required String userText,
    required String model,
    required String baseUrl,
    required int maxTokens,
  }) {
    log({
      'type': 'turn_start',
      'user': userText,
      'model': model,
      'endpoint': baseUrl,
      'max_tokens': maxTokens,
    });
  }

  static void logError(String where, Object error) {
    log({'type': 'error', 'where': where, 'error': '$error'});
  }

  /// Tamaño total del registro (bytes), 0 si no existe.
  static int get size {
    try {
      final f = file;
      var total = f.existsSync() ? f.lengthSync() : 0;
      final old = File('${f.path}.1');
      if (old.existsSync()) total += old.lengthSync();
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// Borra el registro (rotación incluida).
  static void clear() {
    try {
      final f = file;
      if (f.existsSync()) f.writeAsStringSync('', flush: true);
      final old = File('${f.path}.1');
      if (old.existsSync()) old.deleteSync();
    } catch (_) {
      // Ignorar errores de disco.
    }
  }

  static void _rotateIfNeeded(File f) {
    try {
      if (!f.existsSync() || f.lengthSync() <= _maxBytes) return;
      final previous = File('${f.path}.1');
      if (previous.existsSync()) previous.deleteSync();
      f.renameSync(previous.path);
    } catch (_) {
      // Si no se puede rotar, se sigue escribiendo en el mismo fichero.
    }
  }
}
