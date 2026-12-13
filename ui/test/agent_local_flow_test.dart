// Agente local end-to-end SIN LLM: las tools del copiloto contra el engine
// real (C ABI). Cubre el camino completo que el modelo ejecutaría:
// compose → plan_id → apply_plan, project_state/catalog bajo el límite,
// y los comandos de bajo nivel (tempo, instrumento, mezclador, FX).
//
// Requiere CADENCE_ENGINE_DYLIB (o la dylib en build-engine/).
import 'dart:convert';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:cadence_ui/ai/agent_service.dart';
import 'package:cadence_ui/engine/engine_service.dart';
import 'package:flutter_test/flutter_test.dart';

String? _resolveDylib() {
  final env = Platform.environment['CADENCE_ENGINE_DYLIB'];
  if (env != null && File(env).existsSync()) return env;
  for (final candidate in [
    '../build-engine/engine/libcadence_engine.dylib',
    '../build-engine/engine/libcadence_engine.so',
  ]) {
    if (File(candidate).existsSync()) return File(candidate).absolute.path;
  }
  return null;
}

AgentTool _tool(List<AgentTool> tools, String name) =>
    tools.firstWhere((t) => t.name == name);

void main() {
  test('agente local: compose→apply por plan_id + comandos', () async {
    final dylib = _resolveDylib();
    if (dylib == null) {
      // ignore: avoid_print
      print('SKIP: sin dylib — compila el engine para este test');
      return;
    }
    final service = EngineService(dylibPath: dylib);
    addTearDown(service.dispose);
    expect(service.newEmptyProject(), isNull);

    final agent = AgentService.instance(service);
    agent.aiSettings = const AiSettingsSnapshot(
      baseUrl: 'http://127.0.0.1:1/v1', // sin LLM: no se usa en este test
      model: 'test',
      apiKey: '',
    );
    final tools = agent.buildTools();

    // ---- project_state y catalog caben COMPLETOS en el límite del bucle --
    final state = await _tool(tools, 'project_state').call({});
    expect(state.length, lessThan(kMaxToolResultChars),
        reason: 'project_state debe viajar entero (antes se truncaba a 12k)');
    expect(jsonDecode(state), containsPair('has_material', false));
    final catalog = await _tool(tools, 'catalog').call({});
    expect(catalog.length, lessThan(kMaxToolResultChars));
    final catalogDecoded = jsonDecode(catalog) as Map<String, dynamic>;
    expect((catalogDecoded['ezsynth_presets'] as List), isNotEmpty);

    // ---- compose → resumen corto + plan_id (nunca el plan entero) --------
    final composed = await _tool(tools, 'compose').call({
      'prompt': 'trap oscuro con 808',
      'style': 'trap',
      'seed': 7,
    });
    expect(composed.length, lessThan(3000),
        reason: 'el resultado de compose es un RESUMEN + plan_id');
    final composedDecoded = jsonDecode(composed) as Map<String, dynamic>;
    expect(composedDecoded['ok'], true);
    final planId = composedDecoded['plan_id'] as String;
    expect(planId, isNotEmpty);
    expect((composedDecoded['pistas'] as num).toInt(), greaterThanOrEqualTo(3));

    // ---- apply_plan por plan_id ------------------------------------------
    final before = service.engine.projectRevision;
    final applied =
        jsonDecode(await _tool(tools, 'apply_plan').call({'plan_id': planId}))
            as Map<String, dynamic>;
    expect((applied['revision'] as num).toInt(), greaterThan(before));
    expect(service.engine.trackCount, greaterThanOrEqualTo(3),
        reason: 'el plan aplicó pistas reales');
    // El snapshot de UI (timeline/mixer) debe reflejar lo aplicado: el
    // agente muta por bindings directos y DEBE refrescar EngineService.
    expect(service.snapshot.tracks.length, greaterThanOrEqualTo(3),
        reason: 'la UI ve las pistas del agente (bug timeline vacía)');

    // ---- apply_plan con plan_id desconocido → error claro ----------------
    final missing =
        await _tool(tools, 'apply_plan').call({'plan_id': 'plan-999'});
    expect(missing, contains('ERROR'));

    // ---- comandos de bajo nivel ------------------------------------------
    final tempo = jsonDecode(await _tool(tools, 'engine_command')
        .call({'cmd': 'transport.tempo', 'params': {'bpm': 100}}))
        as Map<String, dynamic>;
    expect((tempo['tempoBpm'] as num).toDouble(), 100);
    expect(service.engine.tempoBpm, 100);

    final trackId = service.engine.trackIdAt(0);
    final setInstrument = jsonDecode(await _tool(tools, 'engine_command').call({
      'cmd': 'track.set_instrument',
      'params': {'track_id': trackId, 'instrument': 'gm:4'},
    })) as Map<String, dynamic>;
    expect(setInstrument['instrument'], 'gm:4');

    final mixer = jsonDecode(await _tool(tools, 'engine_command').call({
      'cmd': 'mixer.set_track',
      'params': {'track_id': trackId, 'volume_db': -6.0, 'pan': 0.25},
    })) as Map<String, dynamic>;
    expect((mixer['applied'] as List), containsAll(['volume', 'pan']));
    expect(service.engine.trackVolume(trackId), closeTo(0.5, 0.01));

    // fx.add con un efecto instalado real (el primero del catálogo).
    if (service.engine.pluginCount > 0) {
      final plugin = service.engine.pluginNameAt(0);
      final fx = jsonDecode(await _tool(tools, 'engine_command').call({
        'cmd': 'fx.add',
        'params': {'track_id': trackId, 'plugin': plugin},
      })) as Map<String, dynamic>;
      expect(fx['plugin'], plugin);
      expect(service.engine.trackFxCount(trackId) > 0 ||
          service.engine.trackFxUidAt(trackId, 0).isNotEmpty, isTrue);
    }

    // ---- el comando desconocido sigue siendo un error útil ---------------
    final unknown = await _tool(tools, 'engine_command')
        .call({'cmd': 'launch.missiles', 'params': {}});
    expect(unknown, contains('unknown_command'));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
