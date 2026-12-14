// Regresión: fix en proyectos grandes peta («the plan has 34 tracks; the
// maximum is 16»). Con instrumentos pedidos («mejora la línea de piano»)
// el plan debe limitarse a esas pistas y nunca superar el límite del engine.
import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

ProjectState _bigProject({int midiTracks = 20}) {
  final tracks = <Map<String, dynamic>>[];
  for (var i = 0; i < midiTracks; i++) {
    tracks.add({
      'track_id': i + 1,
      'name': i == 5 ? 'Piano principal' : 'Pista $i',
      'type': 1,
      'role': i == 5 ? 'melody' : 'texture',
      'instrument': i == 5 ? 'ezsynth:Keys · Grand Piano' : 'ezsynth:Pad · Air',
      'volume_db': 0,
      'pan': 0,
      'clips': [
        {
          'clip_id': 100 + i,
          'start_beat': 0,
          'length_beats': 8,
          'note_count': 4,
          'notes': [
            {'pitch': 60 + (i % 5), 'start_beat': 0, 'length_beats': 1},
            {'pitch': 64, 'start_beat': 2, 'length_beats': 1},
          ],
        },
      ],
    });
  }
  return ProjectState.fromContextJson({
    'tempo_bpm': 120,
    'beats_per_bar': 4,
    'key': 'unspecified',
    'has_material': true,
    'tracks': tracks,
  });
}

void main() {
  final brain = const MusicBrain();

  test('fix con instrumentos pedido solo corrige esas pistas', () {
    final result = brain.fix(
      'mejora la línea de piano',
      _bigProject(),
      options: const CompositionOptions(extraInstruments: ['piano']),
    );
    expect(
      result.plan.tracks.length,
      1,
      reason: 'solo la pista de piano debe entrar en el plan',
    );
    expect(result.plan.tracks.first.name, 'Piano principal');
    expect(result.warnings.join(' '), isNot(contains('Ninguna pista')));
  });

  test('fix sin filtro respeta el límite del engine (≤16 pistas)', () {
    final result = brain.fix('corrige el proyecto entero', _bigProject());
    expect(
      result.plan.tracks.length,
      lessThanOrEqualTo(14),
      reason: 'el engine corta en 16: margen para adds',
    );
  });
}
