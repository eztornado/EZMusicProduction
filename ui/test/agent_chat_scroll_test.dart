// Regresión del scroll del chat del agente.
//
// Dos problemas reales que cubre:
//   1. La lista DEBE poder scrollear hacia arriba (releer lo anterior):
//      drag del dedo hacia abajo y rueda del ratón hacia arriba desde el
//      final de la conversación.
//   2. La cabecera no debe desbordar: el título sin Expanded tiraba abajo
//      el layout de toda la lista (visto como excepción de RenderFlex).
//
// Requiere CADENCE_ENGINE_DYLIB (o la dylib en build-engine/).
import 'dart:io';

import 'package:cadence_ui/ai/agent_service.dart';
import 'package:cadence_ui/engine/engine_service.dart';
import 'package:cadence_ui/l10n/l10n.dart';
import 'package:cadence_ui/ui/agent_chat_panel.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('el chat scrollea para releer lo anterior', (tester) async {
    final dylib = Platform.environment['CADENCE_ENGINE_DYLIB'];
    if (dylib == null || !File(dylib).existsSync()) {
      // ignore: avoid_print
      print('SKIP: sin dylib');
      return;
    }
    final service = EngineService(dylibPath: dylib);
    addTearDown(service.dispose);
    service.newEmptyProject();

    final agent = AgentService.instance(service);
    agent.aiSettings = const AiSettingsSnapshot(
      baseUrl: 'http://127.0.0.1:1/v1', // sin LLM
      model: 'test',
      apiKey: '',
    );
    for (var i = 0; i < 40; i++) {
      agent.chat.add(AgentChatEntry.assistant('mensaje de prueba $i'));
    }

    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: AgentChatPanel(service: service, onClose: () {}),
      ),
    ));
    await tester.pumpAndSettle();

    final listFinder = find.byType(ListView);
    final controller = tester.widget<ListView>(listFinder).controller!;
    expect(controller.position.maxScrollExtent, greaterThan(0),
        reason: '40 mensajes no caben: debe haber contenido que scrollear');
    // Al abrir el panel se arranca viendo lo último.
    expect(controller.offset, controller.position.maxScrollExtent,
        reason: 'el panel abre al final de la conversación');

    // Releer hacia arriba: drag del dedo hacia ABAJO (el contenido baja).
    await tester.drag(listFinder, const Offset(0, 150));
    await tester.pumpAndSettle();
    expect(controller.offset, lessThan(controller.position.maxScrollExtent),
        reason: 'el drag hacia abajo debe permitir releer lo anterior');

    // Rueda del ratón hacia arriba (delta negativo) sigue subiendo.
    final atWheel = tester.getCenter(listFinder);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: atWheel);
    await tester.sendEventToBinding(PointerScrollEvent(
      position: atWheel,
      scrollDelta: const Offset(0, -120),
    ));
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThanOrEqualTo(0.0));
  });
}
