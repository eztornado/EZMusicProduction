// Style library tests: integrity of the data that drives composition.
import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

void main() {
  const sectionKinds = {
    'intro', 'verse', 'preChorus', 'chorus', 'bridge', 'hook', 'drop',
    'build', 'breakdown', 'solo', 'outro', 'theme', 'development', 'climax',
    'coda',
  };

  group('library integrity', () {
    test('12 styles with unique ids and names', () {
      expect(styleLibrary, hasLength(12));
      final ids = styleLibrary.map((s) => s.id).toSet();
      expect(ids, hasLength(styleLibrary.length));
    });

    test('required styles exist', () {
      const ids = ['pop', 'rock', 'edm', 'trap', 'reggaeton', 'lofi', 'rnb',
          'folk', 'cinematic', 'latin', 'funk', 'synthwave'];
      for (final id in ids) {
        expect(styleById(id), isNotNull, reason: id);
      }
    });

    test('every style has progressions, patterns and forms', () {
      for (final style in styleLibrary) {
        expect(style.progressions, hasLength(greaterThanOrEqualTo(3)), reason: style.id);
        expect(style.drumPatterns, hasLength(greaterThanOrEqualTo(1)), reason: style.id);
        expect(style.forms, hasLength(greaterThanOrEqualTo(1)), reason: style.id);
        expect(style.modes, isNotEmpty, reason: style.id);
        expect(style.fallbackGm[InstrumentRole.bass], isNotNull, reason: style.id);
        expect(style.toneProfile, isIn(['pop', 'electronic', 'hiphop', 'rock', 'acoustic', 'orchestral']),
            reason: style.id);
        expect(style.swing, inInclusiveRange(0, 1), reason: style.id);
        expect(style.humanize, inInclusiveRange(0, 1), reason: style.id);
        expect(style.tempo.preferred, inInclusiveRange(style.tempo.min, style.tempo.max), reason: style.id);
      }
    });

    test('progressions parse into chords for every declared mode', () {
      for (final style in styleLibrary) {
        for (final mode in style.modes) {
          for (var tonic = 0; tonic < 12; tonic += 3) {
            final key = Key(tonic, mode);
            for (final option in style.progressions) {
              final chords = parseProgression(option.roman, key);
              expect(chords, hasLength(greaterThanOrEqualTo(2)),
                  reason: '${style.id} ${option.roman} in ${key.name()}');
              for (final chord in chords) {
                expect(chord.pitchClasses, hasLength(greaterThanOrEqualTo(2)),
                    reason: '${style.id} ${option.roman} -> ${chord.symbol}');
              }
            }
          }
        }
      }
    });

    test('drum grooves only use valid GM notes, steps and velocities', () {
      for (final style in styleLibrary) {
        for (final pattern in style.drumPatterns) {
          expect(pattern.bars, inInclusiveRange(1, 4),
              reason: '${style.id}/${pattern.id} bars');
          final totalSteps = pattern.bars * pattern.stepsPerBar;
          pattern.hits.forEach((note, steps) {
            expect(isGmDrumNote(note), isTrue, reason: '${style.id}/${pattern.id} note $note');
            expect(gmDrumNames.containsKey(note), isTrue,
                reason: '${style.id}/${pattern.id} note $note unlabeled');
            for (final step in steps) {
              expect(step, inInclusiveRange(0, totalSteps - 1),
                  reason: '${style.id}/${pattern.id} step $step');
            }
            expect(steps.toSet(), hasLength(steps.length),
                reason: '${style.id}/${pattern.id} duplicate steps');
          });
          // Velocity shapes: values sane, steps inside the groove.
          pattern.vel.forEach((note, shape) {
            expect(pattern.hits.containsKey(note), isTrue,
                reason: '${style.id}/${pattern.id} vel without hits');
            shape.forEach((step, velocity) {
              expect(step, inInclusiveRange(-1, totalSteps - 1),
                  reason: '${style.id}/${pattern.id} vel step $step');
              expect(velocity, inInclusiveRange(0.05, 1.0),
                  reason: '${style.id}/${pattern.id} velocity $velocity');
            });
          });
        }
      }
    });

    test('multi-bar grooves exist for groove-critical styles (Kody user report)', () {
      // Un solo compás en loop = groove muerto: los estilos con identidad
      // rítmica fuerte llevan grooves de 2+ compases con variación interna.
      for (final styleId in ['trap', 'edm', 'rock', 'funk', 'reggaeton', 'synthwave']) {
        final style = styleById(styleId)!;
        expect(style.drumPatterns.any((p) => p.bars >= 2), isTrue,
            reason: '$styleId necesita un groove multi-compás');
      }
    });

    test('grooves have real accent structure, not flat noise', () {
      // Cada groove debe tener velocity shapes explícitos (acento musical),
      // no solo el default — hallazgo del usuario: hats sin acentos.
      for (final style in styleLibrary) {
        for (final pattern in style.drumPatterns) {
          if (pattern.hits.isEmpty) continue;
          expect(pattern.vel, isNotEmpty,
              reason: '${style.id}/${pattern.id} sin velocity shapes');
        }
      }
    });

    test('forms are made of known sections with positive bars and sane intensity', () {
      for (final style in styleLibrary) {
        for (final form in style.forms) {
          expect(form.sections, hasLength(greaterThanOrEqualTo(3)), reason: '${style.id}/${form.id}');
          for (final section in form.sections) {
            expect(section.bars, greaterThan(0), reason: '${style.id}/${form.id}/${section.kind}');
            expect(section.bars % 2, 0, reason: '${style.id}/${form.id}/${section.kind} odd bars');
            expect(section.intensity, inInclusiveRange(0, 1),
                reason: '${style.id}/${form.id}/${section.kind}');
            expect(sectionKinds.contains(section.kind), isTrue,
                reason: '${style.id}/${form.id}/${section.kind}');
          }
        }
      }
    });

    test('EZDrums kit bias points to real kits', () {
      for (final style in styleLibrary) {
        final kit = ezdrumsKitProfile(style.drumKit);
        expect(kit, isNotNull, reason: style.id);
        expect(kit!.styles, contains(style.id), reason: style.id);
      }
    });

    test('role plans cover the four core roles at low intensity', () {
      for (final style in styleLibrary) {
        for (final role in [InstrumentRole.drums, InstrumentRole.bass, InstrumentRole.chords]) {
          expect(style.wantsRole(role, 0.5), isTrue, reason: '${style.id} missing $role');
        }
        expect(style.wantsRole(InstrumentRole.melody, 1.0), isTrue, reason: style.id);
      }
    });
  });

  group('style matching', () {
    test('recognises explicit styles', () {
      expect(matchStyles('quiero un beat de trap oscuro').first.style.id, 'trap');
      expect(matchStyles('a catchy pop song for the radio').first.style.id, 'pop');
      expect(matchStyles('banda sonora épica de trailer').first.style.id, 'cinematic');
      expect(matchStyles('algo relajante para estudiar').first.style.id, 'lofi');
      expect(matchStyles('reggaetón para bailar').first.style.id, 'reggaeton');
    });

    test('ranked and deterministic', () {
      final matches = matchStyles('un beat de trap estilo 808 con sintetizadores retro synthwave');
      expect(matches, isNotEmpty);
      expect(matches.first.score, greaterThanOrEqualTo(matches.last.score));
      final again = matchStyles('un beat de trap estilo 808 con sintetizadores retro synthwave');
      expect(matches.map((m) => m.style.id), again.map((m) => m.style.id));
    });

    test('short aliases never match inside longer words (Kody #2)', () {
      // 'son' (latin) must not fire inside 'song'; 'beat' must not fire
      // inside 'beats'/'beatbox' in an otherwise unrelated prompt.
      final matches = matchStyles('a catchy pop song for the radio');
      expect(matches.map((m) => m.style.id), everyElement(isNot('latin')));
      final beats = matchStyles('playlist de canciones alegres');
      expect(beats.map((m) => m.style.id), everyElement(isNot('trap')));
    });

    test('long aliases still match derived words', () {
      final matches = matchStyles('quiero un reguetonero pegado');
      expect(matches.map((m) => m.style.id), contains('reggaeton'));
    });

    test('short aliases match with punctuation at the end', () {
      expect(matchStyles('¡hazme un trap!').first.style.id, 'trap');
    });

    test('plurals and derived forms (Kody round 2 edge cases)', () {
      // Plural 's' allowed for >=4-char aliases.
      expect(matchStyles('hazme unos beats').first.style.id, 'trap');
      // 'song' sigue sin disparar latin ('son' exact-only).
      final song = matchStyles('a catchy pop song');
      expect(song.map((m) => m.style.id), everyElement(isNot('latin')));
      // Sufijo libre <=4 para alias >=7.
      expect(matchStyles('quiero un reguetonero pegado').first.style.id,
          'reggaeton');
      // Alias explícitos para derivadas comunes.
      expect(matchStyles('suena a rapero').first.style.id, 'trap');
      expect(matchStyles('vibes de folklore').first.style.id, 'folk');
    });

    test('aliases with punctuation and digits (Kody round 2)', () {
      expect(matchStyles('un tema hip-hop oscuro').first.style.id, 'trap');
      expect(matchStyles('algo de r&b tranquilo').first.style.id, 'rnb');
      expect(matchStyles('808s pesados').first.style.id, 'trap');
      expect(matchStyles('vibes 80s retro').first.style.id, 'synthwave');
    });

    test('accent folding on aliases (Kody round 2 note)', () {
      expect(matchStyles('algo épico para una escena').first.style.id,
          'cinematic');
      expect(matchStyles('algo epico para una escena').first.style.id,
          'cinematic');
    });

    test('unknown text returns empty, not a guess', () {
      expect(matchStyles('hazme algo bonito'), isEmpty);
    });
  });

  group('drum pattern content', () {
    test('the dembow is a real 3-3-2 dembow', () {
      final reggaeton = styleById('reggaeton')!;
      final dembow = reggaeton.patternById('dembow');
      final kicksPerBar = dembow.hits[Drum.kick]!.map((s) => s % 16).toSet().toList()..sort();
      final snaresPerBar = dembow.hits[Drum.snare]!.map((s) => s % 16).toSet().toList()..sort();
      expect(kicksPerBar, [0, 8]);
      expect(snaresPerBar, [3, 6, 11, 14]);
    });

    test('house has offbeat open hats', () {
      final house = styleById('edm')!;
      final four = house.patternById('house_four');
      final kicksPerBar = four.hits[Drum.kick]!.map((s) => s % 16).toSet().toList()..sort();
      final openPerBar = four.hits[Drum.openHat]!.map((s) => s % 16).toSet().toList()..sort();
      expect(kicksPerBar, [0, 4, 8, 12]);
      expect(openPerBar, [2, 6, 10, 14]);
    });

    test('salsa clave is the 3-2 son clave', () {
      final latin = styleById('latin')!;
      final tumbao = latin.patternById('salsa_tumbao');
      // Clave son 3-2 real: lado 3 en el compás 1, lado 2 en el compás 2.
      final clavePerBar = tumbao.hits[Drum.sideStick]!
          .map((s) => s % 16)
          .toSet();
      expect(clavePerBar, containsAll([0, 3, 6]));
      expect(tumbao.hits[Drum.sideStick]!.where((s) => s < 16).toSet(), [0, 3, 6]);
      expect(tumbao.hits[Drum.sideStick]!.where((s) => s >= 16).toSet(), [26, 30]);
    });

    test('trap is half-time with syncopated kick', () {
      final trap = styleById('trap')!;
      final basic = trap.patternById('trap_clasico');
      final snaresPerBar = basic.hits[Drum.snare]!.map((s) => s % 16).toSet().toList()..sort();
      final kicksPerBar = basic.hits[Drum.kick]!.map((s) => s % 16).toSet().toList()..sort();
      expect(snaresPerBar, [8]); // beat 3 only (half-time)
      expect(kicksPerBar, [0, 10]); // beat 1 y "and" del 3
    });
  });

  group('lofi harmony', () {
    test('progressions carry sevenths', () {
      final lofi = styleById('lofi')!;
      const key = Key(0, ScaleMode.major); // C major
      final chords = parseProgression(lofi.progressions.first.roman, key);
      expect(chords.map((c) => c.quality),
          containsAll([ChordQuality.major7, ChordQuality.minor7, ChordQuality.dominant7]));
    });
  });
}
