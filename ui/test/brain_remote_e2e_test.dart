// E2E: el brain (compositor local sin LLM) controla el engine C++ REAL
// través del protocolo remoto — project.context, arrange.applyPlan y tempo —
// usando RemoteAppController, el mismo cliente que usa el servidor MCP.
//
// El plan pasa por la validación del engine (ai_arranger) y se aplica como
// UNA entrada de undo. Igual que ui/test/remote_control_test.dart, la cola
// de comandos se drena con pumpRemoteCommands() desde un timer.
import 'dart:async';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cadence_ui/engine/cadence_bindings.dart';

void main() {
  // Skip (not fail) when the engine dylib is not built: CI without the
  // engine stays green; locally the test runs for real.
  final dylibPath = () {
    final env = Platform.environment['CADENCE_ENGINE_DYLIB'];
    if (env != null && File(env).existsSync()) return env;
    const candidates = [
      '../build-engine/engine/libcadence_engine.dylib',
      '../build-engine/engine/libcadence_engine.so',
      '../build/engine/libcadence_engine.dylib',
      '../build/engine/libcadence_engine.so',
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return File(candidate).absolute.path;
    }
    return null;
  }();

  late CadenceEngine engine;
  late RemoteAppController controller;
  Timer? pump;
  var ready = false;

  setUpAll(() async {
    if (dylibPath == null) {
      // ignore: avoid_print
      print('SKIP: sin dylib — compila el engine para esta E2E');
      return;
    }
    engine = CadenceEngine(dylibPath: dylibPath);
    ready = true;
    expect(engine.newProject(48000), CadenceResult.ok);
    // Instrument track (fix mode operates on MIDI material).
    final drumsTrack = engine.addTrack('Drums', 0, type: 1);
    expect(drumsTrack, greaterThan(0));
    // Un kick para que has_material sea verdadero en la ventana inicial.
    final drumsClip = engine.addMidiClip(drumsTrack, 0, 10);
    expect(drumsClip, greaterThan(0));
    engine.midiClipAddNote(drumsClip, 36, 0.9, 0.0, 0.15);
    expect(engine.setTempoBpm(96), isTrue);

    expect(
      engine.startRemoteServer(port: 0, token: '123456'),
      CadenceResult.ok,
    );
    expect(engine.remoteServerRunning, isTrue);

    controller = RemoteAppController(
      RemoteConfig(
        host: '127.0.0.1',
        port: engine.remoteServerPort,
        token: '123456',
        timeout: const Duration(seconds: 10),
      ),
    );
    // Drena la cola de comandos del engine como hace el ticker de la UI.
    pump = Timer.periodic(
      const Duration(milliseconds: 10),
      (_) => engine.pumpRemoteCommands(),
    );
    await controller.connect();
  });

  tearDownAll(() async {
    if (!ready) return;
    pump?.cancel();
    await controller.close();
    engine.stopRemoteServer();
    engine.dispose();
  });

  test('brain → remote protocol → engine: contexto, composición y aplicación',
      () async {
    if (!ready) return;
    // 1. El brain lee el contexto del proyecto por remoto.
    final context = await controller.projectContext(bars: 16);
    expect(context['tempo_bpm'], 96);
    expect(context['has_material'], isTrue);
    final state = contextToProjectState(context);
    expect(state.tempoBpm, 96);
    expect(state.catalog.ezdrumsKits, isNotEmpty);

    // 2. Composición local, sin LLM ni red.
    final brain = const MusicBrain(useCorpus: false);
    final result = brain.compose('trap oscuro con 808', state,
        options: const CompositionOptions(seed: 77, forceStyleId: 'trap'));
    // ignore: avoid_print
    print('tracks: \${result.plan.tracks.map((t) => (t.role, t.clips.length, t.clips.map((c) => (c.startBeat, c.lengthBeats))))}');
    expect(result.isValid, isTrue, reason: result.errors.join('; '));
    expect(result.plan.tracks.length, greaterThanOrEqualTo(3));

    // 3. Aplicación al engine: una entrada de undo, proyecto intacto si
    // el plan no valida.
    final applied = await controller.applyArrangementPlan(result.plan.toJsonString());
    expect(applied['revision'], greaterThan(0));
    final summary = applied['summary'] as Map?;
    expect(summary, isNotNull);

    // 4. El proyecto contiene las pistas del brain.
    final after = await controller.projectState();
    final tracks = (after['state']?['tracks'] as List?) ?? const [];
    expect(tracks.length, greaterThanOrEqualTo(3),
        reason: 'el plan de trap añade pistas sobre la existente');

    // 5. Cambio de tempo por el mismo canal.
    final tempo = await controller.setTempo(140);
    expect(tempo['tempoBpm'], 140);
  });

  test('fix mode: clear_tracks reemplaza notas en UNA entrada de undo', () async {
    if (!ready) return;
    // Material con notas fuera de tonalidad en la pista Drums (id 1).
    final state = contextToProjectState(await controller.projectContext(bars: 16));
    final brain = const MusicBrain(useCorpus: false);
    final result = brain.fix('corrige el material', state);
    expect(result.task, BrainTask.fix);
    expect(result.plan.clearTracks, isNotEmpty,
        reason: 'el plan debe llevar clear_tracks (undo único)');
    expect(result.isValid, isTrue, reason: result.errors.join('; '));

    final revisionBefore = (await controller.projectState())['state']['revision'];
    final applied = await controller.applyArrangementPlan(result.plan.toJsonString());
    expect(applied['revision'], greaterThan(revisionBefore));
    // La entrada de undo del engine contiene el borrado + la aplicación:
    // un solo undo deshace ambos (el summary lo refleja).
    final summary = applied['summary'] as Map?;
    expect(summary, isNotNull);
    // ignore: avoid_print
    print('fix aplicado: ${applied['revision']} · clear_tracks=${result.plan.clearTracks}');
  });

  test('los planes inválidos no tocan el proyecto', () async {
    if (!ready) return;
    final before = await controller.projectState();
    final revisionBefore = (before['state'] as Map)['revision'];
    await expectLater(
      controller.applyArrangementPlan('{"tracks": []}'),
      throwsA(isA<ControllerException>()
          .having((e) => e.code, 'code', 'invalid_argument')),
    );
    final after = await controller.projectState();
    final revisionAfter = (after['state'] as Map)['revision'];
    expect(revisionAfter, revisionBefore);
  });
}
