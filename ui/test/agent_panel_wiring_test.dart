// Regresión del shell: el botón "Brain" debe RENDERIZAR el AgentChatPanel.
// Se rompió en producción: el botón toggleaba `_agentPanelOpen` pero el
// panel nunca se montó en el árbol (ningún widget test lo cubría).
//
// ¿Por qué un test de fuente y no testWidgets? HomePage arranca un
// Timer.periodic de vida de aplicación (ControllerService), que el binding
// de tests reporta como timer pendiente y hace fallar cualquier
// pumpWidget del shell completo.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('el botón Brain cablea AgentChatPanel en el shell', () {
    final source = File('lib/main.dart').readAsStringSync();

    expect(source.contains('import agent_chat_panel') ||
        source.contains("ui/agent_chat_panel.dart"), isTrue,
        reason: 'main.dart debe importar el panel del agente');

    // El flag del botón se usa para renderizar el overlay.
    final flagUses = 'agentPanelOpen'.allMatches(source).length;
    expect(flagUses, greaterThanOrEqualTo(3),
        reason: 'declaración + toggle del botón + condición del overlay '
            '(había $flagUses referencias)');

    // Y la condición abre el panel de verdad: `if (_agentPanelOpen)` seguido
    // del overlay con AgentChatPanel (no un flag muerto).
    final openIdx = source.indexOf('if (_agentPanelOpen)');
    expect(openIdx, greaterThanOrEqualTo(0),
        reason: 'falta el overlay condicionado a _agentPanelOpen');
    final window = source.substring(
        openIdx, (openIdx + 400).clamp(0, source.length));
    expect(window.contains('AgentChatPanel('), isTrue,
        reason: 'el overlay debe montar AgentChatPanel');
    expect(window.contains('Positioned('), isTrue,
        reason: 'el panel es un overlay flotante (Positioned)');
  });
}
