// Casting por estilo + instrumentos pedidos + variedad melódica.
//
// Estas pruebas fijan el comportamiento que el usuario echó en falta:
// que un trap suene a trap y un folk a folk (sonidos distintos por estilo),
// que "con piano y flauta" aterrice en sonidos reales del catálogo, y que
// la melodía no sea el mismo contorno repetido durante todo el tema.
import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

InstrumentCatalog _fullCatalog() => InstrumentCatalog(
      ezsynthPresets: const [
        'Init',
        'Bass · Sub Zero',
        'Bass · Acid Line',
        'Bass · Growl',
        'Bass · Rubber',
        'Bass · FM Punch',
        'Bass · Wavetable',
        'Bass · Pluck',
        'Bass · 808 Long',
        'Lead · Neon',
        'Lead · Screamer',
        'Lead · Detune',
        'Lead · FM Glass',
        'Lead · Ribbon',
        'Lead · Sync Cut',
        'Lead · Square Solo',
        'Lead · MPE Flute',
        'Pad · Aurora',
        'Pad · Warm Analog',
        'Pad · Glass',
        'Pad · Choir',
        'Pad · Dark Matter',
        'Pad · Cinematic',
        'Keys · Electric',
        'Keys · Bell',
        'Keys · Organ',
        'Keys · Clav',
        'Keys · Wurli',
        'Pluck · Crystal',
        'Pluck · Digital',
        'Arp · Pulse',
        'Arp · Trance Gate',
        'Arp · 16th Pluck',
        'Texture · Riser',
        'Texture · Noise Bed',
        'Texture · Drone',
        'Texture · Granular Cloud',
        'Brass · Analog',
        'Strings · Machine',
        'Horn · Warm',
      ],
      gmPrograms: _gmPrograms(),
      ezorqPrograms: const [
        'violin', 'viola', 'cello', 'basses', 'strings', 'flute', 'oboe',
        'clarinet', 'bassoon', 'horn', 'trumpet', 'trombone', 'tuba', 'sax',
      ],
      ezdrumsKits: const ['Trap 808'],
      vstInstruments: const [],
    );

/// Lista GM con nombres reales en su índice (el índice ES el programa).
List<String> _gmPrograms() {
  final names = List<String>.filled(128, '');
  names[0] = 'Acoustic Grand Piano';
  names[4] = 'Electric Piano';
  names[33] = 'Acoustic Bass';
  names[40] = 'Violin';
  names[73] = 'Flute';
  names[118] = 'Synth Drum';
  return names;
}

ProjectState _emptyProject({InstrumentCatalog? catalog}) =>
    ProjectState.fromContextJson({
      'has_material': false,
      'tracks': const [],
      if (catalog != null)
        'available_instruments': {
          'ezsynth_presets': catalog.ezsynthPresets,
          'ezinst_programs': catalog.gmPrograms,
          'ezorq_programs': catalog.ezorqPrograms,
          'ezdrums_kits': catalog.ezdrumsKits,
          'vst_instruments': const [],
        },
    });

PlanTrack? _trackByRole(BrainResult result, String role) {
  for (final track in result.plan.tracks) {
    if (track.role == role) return track;
  }
  return null;
}

void main() {
  final brain = const MusicBrain();
  final catalog = _fullCatalog();

  test('cada estilo elige SUS sonidos, no el mismo sinte para todo', () {
    String instrumentOf(String style, String role) {
      final result = brain.compose('un tema $style', _emptyProject(catalog: catalog),
          options: CompositionOptions(seed: 4242, forceStyleId: style));
      final track = _trackByRole(result, role);
      expect(track, isNotNull, reason: '$style sin pista $role');
      return track!.instrument;
    }

    // Bajos distintos por familia de estilo.
    expect(instrumentOf('pop', 'bass'), 'ezsynth:Bass · Rubber');
    expect(instrumentOf('rock', 'bass'), 'ezsynth:Bass · Growl');
    expect(instrumentOf('edm', 'bass'), 'ezsynth:Bass · Wavetable');
    expect(instrumentOf('trap', 'bass'), 'sub');
    expect(instrumentOf('funk', 'bass'), 'ezsynth:Bass · Rubber');

    // Leads distintos por estilo.
    expect(instrumentOf('pop', 'melody'), 'ezsynth:Lead · Neon');
    expect(instrumentOf('rock', 'melody'), 'ezsynth:Lead · Screamer');
    expect(instrumentOf('trap', 'melody'), 'ezsynth:Lead · Square Solo');
    expect(instrumentOf('synthwave', 'melody'), 'ezsynth:Lead · Detune');

    // Acordes de teclas con carácter por estilo.
    expect(instrumentOf('lofi', 'chords'), 'ezsynth:Keys · Wurli');
    expect(instrumentOf('funk', 'chords'), 'ezsynth:Keys · Clav');
    expect(instrumentOf('trap', 'chords'), 'ezsynth:Keys · Bell');

    // Cinemática va a EZOrchestra (timbre orquestal real), no a sintes.
    expect(instrumentOf('cinematic', 'strings'), startsWith('ezorq:'));
    expect(instrumentOf('cinematic', 'brass'), startsWith('ezorq:'));

    // Cae al fallback de rol cuando el preset no existe en el catálogo.
    final result = brain.compose('tema pop', ProjectState.fromContextJson({
      'has_material': false,
      'tracks': const [],
      'available_instruments': {
        'ezsynth_presets': ['Bass · Acid Line'],
        'ezinst_programs': const [],
        'ezorq_programs': const [],
        'ezdrums_kits': const [],
        'vst_instruments': const [],
      },
    }), options: const CompositionOptions(seed: 7, forceStyleId: 'pop'));
    final bass = _trackByRole(result, 'bass')!;
    expect(bass.instrument, 'ezsynth:Bass · Acid Line',
        reason: 'sin Rubber ni Sub Zero cae al primer preset de bajo');
    // El catálogo pobre no debe romper el casting de pop con catálogo completo.
    expect(
        pickInstrument(catalog, InstrumentRole.bass, styleId: 'pop')!.token,
        'ezsynth:Bass · Rubber');
  });

  test('"con piano y flauta" aterriza en sonidos reales del catálogo', () {
    final result = brain.compose('tema pop con piano y flauta',
        _emptyProject(catalog: catalog),
        options: const CompositionOptions(seed: 11, forceStyleId: 'pop'));
    final chords = _trackByRole(result, 'chords');
    final melody = _trackByRole(result, 'melody');
    expect(chords, isNotNull);
    expect(melody, isNotNull);
    // Piano: GM 0 (Acoustic Grand Piano) para acordes.
    expect(chords!.instrument, anyOf('gm:0', contains('Piano')));
    // Flauta: EZOrchestra flute para la melodía.
    expect(melody!.instrument.toLowerCase(), contains('flute'));
  });

  test('forceKey y forceBars del agente se respetan', () {
    final result = brain.compose('tema', _emptyProject(),
        options: CompositionOptions(
          seed: 3,
          forceStyleId: 'rock',
          forceKey: parseKey('D minor'),
          forceBars: 32,
        ));
    expect(result.analysis.key.key.name(), 'D minor');
    expect(result.plan.tracks, isNotEmpty);
    final lastClipEnd = result.plan.tracks
        .expand((t) => t.clips)
        .fold(0.0, (max, c) => c.startBeat + c.lengthBeats > max ? c.startBeat + c.lengthBeats : max);
    expect(lastClipEnd, greaterThanOrEqualTo(32 * 4 - 4),
        reason: '32 compases ≈ 128 beats de material');
  });

  test('la melodía varía de contorno y no se aplana en notas repetidas', () {
    final result = brain.compose('trap oscuro', _emptyProject(),
        options: const CompositionOptions(seed: 77, forceStyleId: 'trap',
            forceBars: 32));
    final melody = _trackByRole(result, 'melody');
    expect(melody, isNotNull);

    // Frases de 2 compases por posición absoluta.
    final phrases = <int, List<int>>{};
    for (final clip in melody!.clips) {
      for (final note in clip.notes) {
        final abs = clip.startBeat + note.startBeat;
        phrases.putIfAbsent((abs / 8).floor(), () => []).add(note.pitch);
      }
    }
    expect(phrases.length, greaterThanOrEqualTo(8));

    // Contornos distintos: intervalos entre notas consecutivas por frase.
    final contours = <String>{};
    var maxRepeatRun = 0;
    for (final entry in phrases.entries) {
      final pitches = entry.value;
      final intervals = <String>[
        for (var i = 1; i < pitches.length; i++)
          (pitches[i] - pitches[i - 1]).toString(),
      ];
      contours.add(intervals.join(','));
      // Racha máxima de la misma nota consecutiva DENTRO de la frase
      // (entre frases, resolver al tónico y re-anclar es natural).
      var run = 1;
      for (var i = 1; i < pitches.length; i++) {
        if (pitches[i] == pitches[i - 1]) {
          run++;
          if (run > maxRepeatRun) maxRepeatRun = run;
        } else {
          run = 1;
        }
      }
    }
    expect(contours.length, greaterThanOrEqualTo(4),
        reason: 'una sección entera no puede ser el mismo contorno repetido; '
            'obtuvo: $contours');
    expect(maxRepeatRun, lessThanOrEqualTo(2),
        reason: 'no se permiten rachas de 3+ notas idénticas');
  });
}
