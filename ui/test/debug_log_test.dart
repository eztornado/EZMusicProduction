// El modo debug registra los prompts enviados y recibidos por Arreglo IA.
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cadence_ui/debug/debug_log.dart';
import 'package:cadence_ui/debug/debug_settings.dart';

void main() {
  late Directory tempDir;
  late File settingsFile;
  late File logFile;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('cadence_debug_log');
    settingsFile = File('${tempDir.path}/ui_settings.json');
    logFile = File('${tempDir.path}/debug.log');
    DebugSettings.overrideFile(settingsFile);
    DebugLog.overrideFile(logFile);
    DebugSettings.save(enabled: true);
  });

  tearDown(() {
    DebugSettings.save(enabled: false);
    DebugSettings.overrideFile(null);
    DebugLog.resetForTest();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('con el modo debug apagado no se escribe nada', () {
    DebugSettings.save(enabled: false);
    DebugLog.write('ia', 'no debería aparecer');
    expect(logFile.existsSync(), isFalse);
  });

  test('captura debugPrint con el modo debug activo', () {
    DebugLog.configure();
    debugPrint('mensaje de consola');
    expect(logFile.readAsStringSync(), contains('mensaje de consola'));
  });

}
