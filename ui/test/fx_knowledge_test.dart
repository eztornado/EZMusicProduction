// Regresión F2/F3: efectos en el catálogo de la IA + control de parámetros.
//
// - catalog (aiContextJson → available_instruments) debe exponer los
//   built-ins EZ con sus parámetros REALES (ids, defectos) y los efectos
//   VST externos por nombre.
// - fx.params / fx.set_param deben leer y ajustar un parámetro REAL del
//   plugin vivo en el slot.
//
// Requiere CADENCE_ENGINE_DYLIB (o la dylib en build-engine/).
import 'dart:convert';
import 'dart:io';

import 'package:cadence_ui/ai/local_app_controller.dart';
import 'package:cadence_ui/engine/engine_service.dart';
import 'package:flutter_test/flutter_test.dart';

const _seedPlan = '{"tracks":[{"name":"Bajo","role":"bass",'
    '"instrument":"ezsynth:Bass · Sub Zero","clips":[{"start_beat":0,'
    '"length_beats":8,"notes":[{"pitch":36,"start_beat":0,'
    '"length_beats":2},{"pitch":33,"start_beat":4,"length_beats":2}]}]}]}';

void main() {
  test('catálogo expone efectos y fx.set_param ajusta de verdad', () async {
    final dylib = Platform.environment['CADENCE_ENGINE_DYLIB'];
    if (dylib == null || !File(dylib).existsSync()) {
      // ignore: avoid_print
      print('SKIP: sin dylib');
      return;
    }
    final service = EngineService(dylibPath: dylib);
    addTearDown(service.dispose);
    expect(service.newEmptyProject(), isNull);
    expect(service.engine.applyAiArrangement(_seedPlan), isTrue);
    final controller = LocalAppController(service.engine);
    final trackId = service.engine.trackIdAt(0);

    // ---- F2: el catálogo de IA incluye efectos --------------------------
    final context =
        jsonDecode(service.aiContextJson()) as Map<String, dynamic>;
    final available = context['available_instruments'] as Map<String, dynamic>;
    final builtinFx = available['builtin_fx'] as List;
    expect(builtinFx, isNotEmpty, reason: 'los built-ins EZ deben aparecer');
    final reverb = builtinFx
        .cast<Map>()
        .firstWhere((f) => (f['name'] as String).contains('Reverb'));
    final params = (reverb['params'] as List).cast<Map>();
    expect(params, isNotEmpty,
        reason: 'EZ Reverb debe exponer sus parámetros con ids');
    expect(params.first['id'], isNotEmpty);
    expect(params.first['default'], isA<num>());
    expect(available['vst_effects'], isA<List>(),
        reason: 'los VST de efecto se listan por nombre (puede ser vacío)');

    // ---- Insertar EZ Reverb en la pista ---------------------------------
    var reverbIndex = -1;
    for (var i = 0; i < service.engine.pluginCount; i++) {
      if (service.engine.pluginNameAt(i) == 'EZ Reverb') {
        reverbIndex = i;
        break;
      }
    }
    expect(reverbIndex, greaterThanOrEqualTo(0),
        reason: 'EZ Reverb está en la lista del host');
    expect(service.engine.trackAddFx(trackId, reverbIndex), 0);

    // ---- F3: fx.params devuelve los valores actuales --------------------
    final listed =
        await controller.command('fx.params', {'track_id': trackId, 'slot': 0});
    final listedParams = (listed['params'] as List).cast<Map>();
    expect(listedParams, isNotEmpty);
    final firstParamId = listedParams.first['id'] as String;
    final defaultValue = (listedParams.first['valor'] as num).toDouble();

    // ---- fx.set_param ajusta el parámetro REAL --------------------------
    final target = defaultValue >= 0.5 ? 0.15 : 0.85;
    final result = await controller.command('fx.set_param', {
      'track_id': trackId,
      'slot': 0,
      'param_id': firstParamId,
      'value': target,
    });
    final param = result['param'] as Map<String, dynamic>;
    expect((param['valor'] as num).toDouble(), closeTo(target, 0.01),
        reason: 'el ajuste debe reflejar el valor pedido');
    expect((param['texto'] as String), isNotEmpty);

    // Leer de nuevo con fx.params: el cambio persiste en el plugin vivo.
    final after =
        await controller.command('fx.params', {'track_id': trackId, 'slot': 0});
    final changed = (after['params'] as List)
        .cast<Map>()
        .firstWhere((p) => p['id'] == firstParamId);
    expect((changed['valor'] as num).toDouble(), closeTo(target, 0.01));

    // Rechaza valores fuera de rango.
    expect(
        () => controller.command('fx.set_param', {
              'track_id': trackId,
              'slot': 0,
              'param_id': firstParamId,
              'value': 4.2,
            }),
        throwsA(anything));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
