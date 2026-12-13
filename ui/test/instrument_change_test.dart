// Regresión: track.set_instrument debe cambiar el instrumento DE VERDAD al
// reutilizar una pista por track_id. El engine antiguo ignoraba
// planned.instrument en la rama de reutilización (el comando respondía éxito
// y el sonido no cambiaba).
//
// Requiere CADENCE_ENGINE_DYLIB (o la dylib en build-engine/).
import 'dart:convert';
import 'dart:io';

import 'package:cadence_ui/ai/local_app_controller.dart';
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

const _seedPlan = '{"tracks":['
    '{"name":"Drums","role":"drums","instrument":"drums","clips":[{"start_beat":0,"length_beats":8,"notes":['
    '{"pitch":36,"start_beat":0,"length_beats":0.25},'
    '{"pitch":38,"start_beat":4,"length_beats":0.25}]}]},'
    '{"name":"Bajo","role":"bass","instrument":"ezsynth:Bass · Sub Zero",'
    '"clips":[{"start_beat":0,"length_beats":8,"notes":['
    '{"pitch":36,"start_beat":0,"length_beats":2},'
    '{"pitch":33,"start_beat":4,"length_beats":2}]}]}'
    ']}';

void main() {
  test('reutilizar pista por track_id SÍ cambia el instrumento', () async {
    final dylib = _resolveDylib();
    if (dylib == null) {
      // ignore: avoid_print
      print('SKIP: sin dylib');
      return;
    }
    final service = EngineService(dylibPath: dylib);
    addTearDown(service.dispose);
    expect(service.newEmptyProject(), isNull);
    expect(service.engine.applyAiArrangement(_seedPlan), isTrue);

    final controller = LocalAppController(service.engine);
    final drums = service.engine.trackIdAt(0);

    final result = await controller.command('track.set_instrument', {
      'track_id': drums,
      'instrument': 'gm:33',
    });
    expect(result['trackId'], drums);

    final context =
        jsonDecode(service.aiContextJson()) as Map<String, dynamic>;
    final track =
        (context['tracks'] as List).cast<Map>().firstWhere(
              (t) => t['track_id'] == drums,
            );
    expect((track['instrument_uid'] as String).toLowerCase(),
        contains('ezinst'), reason: 'debe haber cambiado a EZInstruments');
    expect(track['instrument'], 'EZInstruments');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
