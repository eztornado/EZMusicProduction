// Registro persistente del chat del agente (solo modo debug):
// escribe JSONL solo con debug activado, rota a .1 y se puede borrar.
import 'dart:convert';
import 'dart:io';

import 'package:cadence_ui/ai/agent_chat_logger.dart';
import 'package:cadence_ui/debug/debug_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final dir =
        Directory.systemTemp.createTempSync('agent_chat_logger_test');
    addTearDown(() {
      dir.deleteSync(recursive: true);
      DebugSettings.overrideFile(null);
      AgentChatLogger.overrideFile(null);
    });
    AgentChatLogger.overrideFile(File('${dir.path}/brain/agent_chat.jsonl'));
    DebugSettings.overrideFile(File('${dir.path}/ui_settings.json'));
    DebugSettings.enabled = false;
  });

  test('sin modo debug no escribe nada', () {
    AgentChatLogger.log({'type': 'tool_result', 'name': 'compose'});
    expect(AgentChatLogger.file.existsSync(), isFalse);
  });

  test('con modo debug escribe JSONL con ts y session', () {
    DebugSettings.enabled = true;
    AgentChatLogger.logTurnStart(
      userText: 'compón algo',
      model: 'glm-5.3-flash',
      baseUrl: 'https://example.invalid/v1',
      maxTokens: 1024,
    );
    AgentChatLogger.log({
      'type': 'tool_result',
      'name': 'compose',
      'result': '{"plan_id":"p1"}',
    });

    final text = AgentChatLogger.file.readAsStringSync();
    final lines =
        text.trim().split('\n').map((l) => jsonDecode(l) as Map).toList();
    expect(lines, hasLength(2));
    expect(lines[0]['type'], 'turn_start');
    expect(lines[0]['user'], 'compón algo');
    expect(lines[0]['model'], 'glm-5.3-flash');
    expect(lines[0]['endpoint'], 'https://example.invalid/v1');
    expect(jsonEncode(lines), isNot(contains('sk-')), reason: 'sin API key');
    expect(lines[1]['name'], 'compose');
    expect(lines[0]['ts'], isA<String>());
    expect(lines[0]['session'], isA<String>());
  });

  test('clear vacía el registro', () {
    DebugSettings.enabled = true;
    AgentChatLogger.log({'type': 'turn_start'});
    expect(AgentChatLogger.size, greaterThan(0));
    AgentChatLogger.clear();
    expect(AgentChatLogger.size, 0);
  });
}
