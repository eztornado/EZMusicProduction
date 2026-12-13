// Theory kernel tests: note names, scales, chords, Roman numerals, key
// detection, voice leading and rhythm utilities.
import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

void main() {
  group('note names', () {
    test('parses English and Spanish names', () {
      expect(parseNoteName('C4'), 60);
      expect(parseNoteName('c#4'), 61);
      expect(parseNoteName('Bb2'), 46);
      expect(parseNoteName('F#-1'), 6);
      expect(parseNoteName('Do4'), 60);
      expect(parseNoteName('Sol#3'), 56);
      expect(parseNoteName('Lab2'), 44);
      expect(parseNoteName('Si4'), 71);
      expect(parseNoteName('Hola'), isNull);
      expect(parseNoteName('C'), isNull); // octave required
    });

    test('round-trips names', () {
      for (var midi = 12; midi < 108; midi++) {
        expect(parseNoteName(noteName(midi)), midi);
        expect(parseNoteName(noteName(midi, spanish: true)), midi);
      }
    });

    test('prefers flats when asked', () {
      expect(noteName(61, preferFlats: true), 'Db4');
      expect(noteName(61), 'C#4');
      expect(noteName(70, preferFlats: true), 'Bb4');
      expect(noteName(75, preferFlats: true), 'Eb5');
      expect(noteName(35, preferFlats: true), 'B1'); // no Cb
      expect(noteName(64, preferFlats: true), 'E4'); // no Fb
      expect(noteName(69, spanish: true), 'La4');
    });

    test('pitch classes', () {
      expect(pitchClass(60), 0);
      expect(pitchClass(61), 1);
      expect(pitchClass(-3), 9);
      expect(pitchClassName(9), 'A');
    });
  });

  group('scales', () {
    test('intervals', () {
      expect(scaleIntervals(ScaleMode.major), [0, 2, 4, 5, 7, 9, 11]);
      expect(scaleIntervals(ScaleMode.naturalMinor), [0, 2, 3, 5, 7, 8, 10]);
      expect(scaleIntervals(ScaleMode.harmonicMinor), [0, 2, 3, 5, 7, 8, 11]);
      expect(scaleIntervals(ScaleMode.blues), [0, 3, 5, 6, 7, 10]);
    });

    test('pitch classes and membership', () {
      final cMajor = scalePitchClasses(0, ScaleMode.major);
      expect(cMajor, {0, 2, 4, 5, 7, 9, 11});
      expect(pitchInScale(64, 0, ScaleMode.major), isTrue); // E
      expect(pitchInScale(66, 0, ScaleMode.major), isFalse); // F#
    });

    test('snaps to nearest scale pitch', () {
      expect(snapPitchToScale(66, 0, ScaleMode.major), 65); // F# -> F (tie prefers lower)
      expect(snapPitchToScale(61, 0, ScaleMode.major), 60); // C# -> C
      expect(snapPitchToScale(64, 0, ScaleMode.major), 64); // E stays
      expect(snapPitchToScale(61, 9, ScaleMode.major), 61); // C# is in A major
    });
  });

  group('chords', () {
    test('qualities and pitch classes', () {
      expect(chordPitchClasses(0, ChordQuality.major), {0, 4, 7});
      expect(chordPitchClasses(9, ChordQuality.minor), {9, 0, 4}); // Am
      expect(chordPitchClasses(0, ChordQuality.dominant7), {0, 4, 7, 10});
    });

    test('parses absolute symbols', () {
      expect(parseChordSymbol('C'), const Chord(0, ChordQuality.major));
      expect(parseChordSymbol('Am'), const Chord(9, ChordQuality.minor));
      expect(parseChordSymbol('G7'), const Chord(7, ChordQuality.dominant7));
      expect(parseChordSymbol('Bbmaj7'), const Chord(10, ChordQuality.major7));
      expect(parseChordSymbol('C#m7b5'), const Chord(1, ChordQuality.halfDiminished));
      expect(parseChordSymbol('Dsus4'), const Chord(2, ChordQuality.sus4));
      expect(parseChordSymbol('Eadd9'), const Chord(4, ChordQuality.add9));
      expect(parseChordSymbol('F6'), const Chord(5, ChordQuality.major6));
      expect(parseChordSymbol('Xyz'), isNull);
    });

    test('symbols round-trip', () {
      for (final quality in ChordQuality.values) {
        final chord = Chord(0, quality);
        expect(parseChordSymbol(chord.symbol), chord, reason: chord.symbol);
      }
    });

    test('containsPitch by pitch class', () {
      const c = Chord(0, ChordQuality.major);
      expect(c.containsPitch(60), isTrue);
      expect(c.containsPitch(64), isTrue);
      expect(c.containsPitch(67), isTrue);
      expect(c.containsPitch(65), isFalse);
    });
  });

  group('Roman numerals', () {
    test('major key', () {
      const cMajor = Key(0, ScaleMode.major);
      expect(romanToChord('I', cMajor), const Chord(0, ChordQuality.major));
      expect(romanToChord('ii', cMajor), const Chord(2, ChordQuality.minor));
      expect(romanToChord('V7', cMajor), const Chord(7, ChordQuality.dominant7));
      expect(romanToChord('vii', cMajor), const Chord(11, ChordQuality.diminished));
      expect(romanToChord('bVII', cMajor), const Chord(10, ChordQuality.major));
      expect(romanToChord('IV', cMajor), const Chord(5, ChordQuality.major));
      expect(romanToChord('vi', cMajor), const Chord(9, ChordQuality.minor));
    });

    test('minor key with raised leading tone', () {
      const aMinor = Key(9, ScaleMode.naturalMinor);
      expect(romanToChord('i', aMinor), const Chord(9, ChordQuality.minor));
      expect(romanToChord('VI', aMinor), const Chord(5, ChordQuality.major)); // F
      expect(romanToChord('III', aMinor), const Chord(0, ChordQuality.major)); // C
      expect(romanToChord('VII', aMinor), const Chord(7, ChordQuality.major)); // G
      expect(romanToChord('v', aMinor), const Chord(4, ChordQuality.minor)); // Em
      expect(romanToChord('V7', aMinor), const Chord(4, ChordQuality.dominant7)); // E7
      expect(romanToChord('iv', aMinor), const Chord(2, ChordQuality.minor)); // Dm
      expect(romanToChord('iidim', aMinor), const Chord(11, ChordQuality.diminished)); // Bdim? no: ii in Am = B
    });

    test('V7 in minor is the dominant seventh on scale degree 5', () {
      const dMinor = Key(2, ScaleMode.naturalMinor);
      // degree 5 of natural minor = A; raised → major triad, +7 → A7.
      expect(romanToChord('V7', dMinor), const Chord(9, ChordQuality.dominant7));
    });

    test('chordToRoman matches common degrees', () {
      const cMajor = Key(0, ScaleMode.major);
      expect(chordToRoman(const Chord(7, ChordQuality.dominant7), cMajor), 'V7');
      expect(chordToRoman(const Chord(9, ChordQuality.minor), cMajor), 'vi');
      expect(chordToRoman(const Chord(10, ChordQuality.major), cMajor), 'bVII');
    });

    test('parses progressions', () {
      const aMinor = Key(9, ScaleMode.naturalMinor);
      final chords = parseProgression('i-VI-III-VII', aMinor);
      expect(chords.map((c) => c.symbol), ['Am', 'F', 'C', 'G']);
      final withBars = parseProgression('i | VI | III | VII', aMinor);
      expect(withBars, chords);
      final absolute = parseProgression('Am | F | C | G', aMinor);
      expect(absolute, chords);
      expect(parseProgression('garbage-xx', aMinor), isEmpty);
    });
  });

  group('note names vs Spanish solfège (Kody #3 regression)', () {
    test('English letters are never shadowed by Spanish syllables', () {
      // 'd4' does not start with 'do': single letter + digit never forms a
      // Spanish syllable, so English names must parse by their letter.
      expect(parseNoteName('D4'), 62);
      expect(parseNoteName('E4'), 64);
      expect(parseNoteName('A4'), 69);
      expect(parseNoteName('G4'), 67);
      expect(parseNoteName('G#4'), 68);
      expect(parseNoteName('Bb2'), 46);
      expect(parseNoteName('Ab2'), 44);
    });

    test('Spanish names still work', () {
      expect(parseNoteName('Do4'), 60);
      expect(parseNoteName('Sol#3'), 56);
      expect(parseNoteName('Lab2'), 44);
    });
  });

  group('minor-key borrowed chords (regresión Kody ronda musical)', () {
    test('bIII en menor = grado diatónico del paralelo mayor bajado', () {
      // 'i-bIII-VII' en Dm = Dm F C (no Dm E C — bug clásico).
      const dMinor = Key(2, ScaleMode.naturalMinor);
      expect(romanToChord('bIII', dMinor), const Chord(5, ChordQuality.major));
      expect(parseProgression('i-bIII-VII', dMinor).map((c) => c.symbol),
          ['Dm', 'F', 'C']);
    });

    test('bVI en menor = Bb en Dm / F en Am (convención bVI=bVI)', () {
      const dMinor = Key(2, ScaleMode.naturalMinor);
      expect(romanToChord('bVI', dMinor), const Chord(10, ChordQuality.major));
      const aMinor = Key(9, ScaleMode.naturalMinor);
      expect(romanToChord('bVI', aMinor), const Chord(5, ChordQuality.major));
      // VI sin b = diatónico también (ambas convenciones coinciden).
      expect(romanToChord('VI', aMinor), const Chord(5, ChordQuality.major));
    });

    test('bVII coincide con VII diatónico en menor', () {
      const aMinor = Key(9, ScaleMode.naturalMinor);
      expect(romanToChord('bVII', aMinor), const Chord(7, ChordQuality.major));
      expect(romanToChord('VII', aMinor), const Chord(7, ChordQuality.major));
    });

    test('i, iv, v siguen diatónicos en menor', () {
      const eMinor = Key(4, ScaleMode.naturalMinor);
      expect(romanToChord('i', eMinor), const Chord(4, ChordQuality.minor));
      expect(romanToChord('iv', eMinor), const Chord(9, ChordQuality.minor));
      expect(romanToChord('v', eMinor), const Chord(11, ChordQuality.minor));
    });

    test('mayor no cambia: bVII = Bb en C', () {
      const cMajor = Key(0, ScaleMode.major);
      expect(romanToChord('bVII', cMajor), const Chord(10, ChordQuality.major));
    });
  });

  group('key detection', () {
    test('detects C major from weights', () {
      final weights = <int, double>{};
      for (final pc in [0, 2, 4, 5, 7, 9, 11]) {
        weights[pc] = 1;
      }
      weights[0] = 3; // tonic emphasis
      final detected = detectKey(weights);
      expect(detected.key.tonicPc, 0);
      expect(detected.key.mode, ScaleMode.major);
      expect(detected.confidence, greaterThan(0));
    });

    test('detects A minor', () {
      final weights = <int, double>{};
      for (final pc in [9, 11, 0, 2, 4, 5, 7]) {
        weights[pc] = 1;
      }
      weights[9] = 3;
      final detected = detectKey(weights);
      expect(detected.key.tonicPc, 9);
      expect(detected.key.mode, ScaleMode.naturalMinor);
    });

    test('agrees with the engine on a simple melody', () {
      // Twinkle: C C G G A A G — strongly C major.
      final weights = <int, double>{0: 4, 7: 3, 9: 2, 4: 1, 5: 1};
      expect(detectKey(weights).key.name(), 'C major');
    });
  });

  group('key parsing', () {
    test('EN and ES labels', () {
      expect(parseKey('D minor'), const Key(2, ScaleMode.naturalMinor));
      expect(parseKey('Bb major'), const Key(10, ScaleMode.major));
      expect(parseKey('sol menor'), const Key(7, ScaleMode.naturalMinor));
      expect(parseKey('Do mayor'), const Key(0, ScaleMode.major));
      expect(parseKey('F#m'), const Key(6, ScaleMode.naturalMinor));
      expect(parseKey('nonsense'), isNull);
    });

    test('relatives', () {
      const aMinor = Key(9, ScaleMode.naturalMinor);
      expect(aMinor.relativeMajor, const Key(0, ScaleMode.major));
      expect(const Key(0, ScaleMode.major).relativeMinor, aMinor);
      expect(aMinor.triadBasis, ScaleMode.naturalMinor);
    });
  });

  group('voice leading', () {
    test('voices a chord in range with root in bass', () {
      const g = Chord(7, ChordQuality.major);
      final voicing = voiceChord(g, lowMidi: 55, highMidi: 79, voices: 3);
      expect(voicing, everyElement(inInclusiveRange(55, 79)));
      expect(pitchClass(voicing.first), 7);
      expect(voicing.toSet().length, 3);
      for (final n in voicing) {
        expect(g.containsPitch(n), isTrue);
      }
    });

    test('stays close to the previous voicing', () {
      const c = Chord(0, ChordQuality.major);
      const a = Chord(9, ChordQuality.minor);
      final first = voiceChord(c, lowMidi: 55, highMidi: 79, voices: 3);
      final second = voiceChord(a, lowMidi: 55, highMidi: 79, voices: 3, previous: first);
      for (var i = 0; i < 3; i++) {
        expect((second[i] - first[i]).abs(), lessThanOrEqualTo(7));
      }
    });

    test('root stays strictly in the bass with unsorted previous voicing '
        '(Kody #4)', () {
      // The previous voicing's first voice is NOT the lowest: the naive
      // replacement targeted out[0] and could duplicate the root.
      const aMinor = Chord(9, ChordQuality.minor);
      final voicing = voiceChord(aMinor,
          lowMidi: 55, highMidi: 79, voices: 3, previous: const [74, 66, 60]);
      expect(pitchClass(voicing.first), 9, reason: 'root A in the bass');
      expect(voicing.toSet().length, voicing.length, reason: 'no duplicate pitches');
      expect(voicing, everyElement(inInclusiveRange(55, 79)));
      for (final pitch in voicing) {
        expect(aMinor.containsPitch(pitch), isTrue);
      }
    });

    test('root picks the octave nearest the previous bass, not the first '
        'in range (Kody #4)', () {
      const cMajor = Chord(0, ChordQuality.major);
      final voicing = voiceChord(cMajor,
          lowMidi: 45, highMidi: 79, voices: 3, previous: const [60, 64, 67]);
      expect(pitchClass(voicing.first), 0);
      // Nearest root octave to the previous bass (60) is 60, not 48.
      expect(voicing.first, 60);
    });

    test('no-root-fits edge case inserts a new bass instead of breaking the '
        'contract (Kody #4)', () {
      // Voices cramped just above the range floor: no root octave fits
      // strictly below the second voice, so a bass voice is added.
      const aMinor = Chord(9, ChordQuality.minor);
      final voicing = voiceChord(aMinor,
          lowMidi: 55, highMidi: 79, voices: 3, previous: const [55, 56, 74]);
      expect(pitchClass(voicing.first), 9, reason: 'contract holds');
      expect(voicing.first, lessThan(voicing[1]), reason: 'root is the bass');
      expect(voicing, everyElement(inInclusiveRange(43, 79)));
    });

    test('parallel detector', () {
      // C-G to D-A = parallel fifths.
      expect(hasParallelFifthsOrOctaves([60, 67], [62, 69]), isTrue);
      // C-E to E-G is fine.
      expect(hasParallelFifthsOrOctaves([60, 64], [64, 67]), isFalse);
    });
  });

  group('rhythm', () {
    test('swings offbeat eighths', () {
      final straight = [0.0, 0.5, 1.0, 1.5];
      final swung = applySwing(straight, grid: 0.5, ratio: 0.62);
      expect(swung[0], 0.0);
      expect(swung[1], closeTo(0.56, 1e-9));
      expect(swung[2], 1.0);
      expect(swung[3], closeTo(1.56, 1e-9));
    });

    test('euclidean rhythm distributes pulses', () {
      final tresillo = euclideanRhythm(16, 3);
      expect(tresillo, containsAll([0]));
      expect(tresillo.length, 3);
      expect(euclideanRhythm(16, 4), [0, 4, 8, 12]);
      expect(euclideanRhythm(16, 0), isEmpty);
    });
  });

  group('GM drum map', () {
    test('core notes are recognised', () {
      expect(isGmDrumNote(36), isTrue);
      expect(isGmDrumNote(38), isTrue);
      expect(isGmDrumNote(42), isTrue);
      expect(isGmDrumNote(46), isTrue);
      expect(isGmDrumNote(60), isTrue); // bongo hi is in range
      expect(isGmDrumNote(20), isFalse);
      expect(isGmDrumNote(100), isFalse);
      expect(gmDrumNames[36], 'Kick');
    });
  });

  group('register folding', () {
    test('folds and snaps', () {
      expect(foldPitchToRegister(90, 48, 84), 78);
      expect(foldPitchToRegister(30, 48, 84), 54);
      expect(foldPitchToRegister(60, 60, 60), 60);
    });
  });
}
