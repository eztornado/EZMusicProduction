// MusicVAE real: mel_4bar con los modelos instalados en la máquina.
// Salta si los modelos no están (CI sin modelos).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cadence_ui/engine/cadence_bindings.dart';

bool _modelsInstalled() {
  final home = Platform.environment['HOME'] ?? '';
  final candidates = [
    '$home/Music/EZMusicProduction/AI Models/mel_4bar_med_lokl',
    '${Directory.current.path}/../AI Models/mel_4bar_med_lokl',
  ];
  for (final c in candidates) {
    if (Directory(c).existsSync()) return true;
  }
  return false;
}

void main() {
  late CadenceEngine engine;

  setUpAll(() {
    engine = CadenceEngine();
  });

  tearDownAll(() => engine.dispose());

  test('MusicVAE melody: carga el modelo, genera y aplica', () async {
    if (!_modelsInstalled()) {
      // ignore: avoid_print
      print('SKIP: modelos Magenta no instalados');
      return;
    }
    expect(engine.newProject(48000), CadenceResult.ok);
    final track = engine.addTrack('Lead', 0, type: 1);
    expect(track, greaterThan(0));

    final started = engine.startAiGeneration(
      trackId: track,
      anchorSeconds: 0,
      mode: 0, // melody
      bars: 4,
      temperature: 0.9,
      seed: 1234,
      replaceClip: true,
      harmonize: true,
      useModel: true,
    );
    expect(started, isTrue, reason: engine.lastError);

    // Poll hasta ready (la inferencia MusicVAE tarda segundos).
    var state = 0;
    for (var i = 0; i < 600 && state != 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      state = engine.aiGenerationState;
    }
    expect(state, 2, reason: 'la generación MusicVAE no llegó a ready');

    expect(engine.aiResultOk, isTrue, reason: engine.aiResultString(0));
    expect(engine.aiResultString(1), contains('MusicVAE'));
    final noteCount = engine.aiResultNoteCount;
    expect(noteCount, greaterThan(10), reason: 'una melodía de 4 bars con notas');
    // ignore: avoid_print
    print('MusicVAE: $noteCount notas · key ${engine.aiResultString(2)} · '
        'provider ${engine.aiResultString(1)}');

    // Aplica como una entrada de undo.
    final clipId = engine.applyAiGeneration();
    expect(clipId, greaterThan(0));
    final revision = engine.projectRevision;
    expect(revision, greaterThan(0));
    expect(engine.undo(), isTrue);
    expect(engine.redo(), isTrue);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
