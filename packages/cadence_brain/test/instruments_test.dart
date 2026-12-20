// Instrument knowledge tests: GM/EZSynth2/EZOrchestra/EZDrums profiles and
// catalog resolution against the engine's real identifiers.
import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

void main() {
  group('GM profiles', () {
    test('exact programs', () {
      expect(gmProfile(0).display, 'Acoustic Grand Piano');
      expect(gmProfile(40).role, InstrumentRole.melody); // violin
      expect(gmProfile(40).lowMidi, 55);
      expect(gmProfile(33).role, InstrumentRole.bass);
      expect(gmProfile(73).lowMidi, 60); // flute
    });

    test('family fallback', () {
      expect(gmProfile(84).role, InstrumentRole.melody); // synth lead family
      expect(gmProfile(115).id, 'gm-perc'); // percussive family
      expect(gmProfile(118).role, InstrumentRole.percussion); // synth drum
      expect(gmProfile(120).role, InstrumentRole.fx); // sound effects family
      expect(gmProfile(-1).display, gmProfile(0).display);
      expect(gmProfile(200).display, gmProfile(0).display);
    });

    test('ranges are sane', () {
      for (final program in _gmSample) {
        final p = gmProfile(program);
        expect(p.lowMidi, lessThan(p.highMidi), reason: 'program $program');
        expect(p.lowMidi, inInclusiveRange(20, 74), reason: 'program $program');
        expect(p.freqLowHz, lessThan(p.freqHighHz));
      }
    });
  });

  group('EZSynth2 categories', () {
    test('category prefix drives the role', () {
      expect(ezsynthProfile('Bass · Sub Zero')!.role, InstrumentRole.bass);
      expect(ezsynthProfile('Lead · Plucky Sky')!.role, InstrumentRole.melody);
      expect(ezsynthProfile('Pad · Dream Cloud')!.role, InstrumentRole.pad);
      expect(ezsynthProfile('Pluck · Kalimbox')!.role, InstrumentRole.arp);
      expect(ezsynthProfile('Texture · Noise Rain')!.role, InstrumentRole.texture);
      expect(ezsynthProfile('Unknown thing'), isNull);
    });

    test('all engine categories are known', () {
      const engineCategories = [
        'Bass', 'Lead', 'Pad', 'Keys', 'Pluck', 'Arp', 'Perc', 'Texture',
        'Strings', 'Brass', 'Horn', 'Hybrid', 'MPE',
      ];
      for (final c in engineCategories) {
        expect(ezsynthProfile('$c · Test'), isNotNull, reason: c);
      }
      expect(ezsynthCategories.length, greaterThanOrEqualTo(13));
    });
  });

  group('EZOrchestra', () {
    test('real program names resolve', () {
      expect(ezorqProfile('violin')!.role, InstrumentRole.melody);
      expect(ezorqProfile('cello')!.lowMidi, 36);
      expect(ezorqProfile('basses')!.role, InstrumentRole.bass);
      expect(ezorqProfile('bass clarinet')!.lowMidi, 46);
      expect(ezorqProfile('e horn'), isNotNull);
      expect(ezorqProfile('Oboe')!.role, InstrumentRole.melody); // case-insensitive
      expect(ezorqProfile('theremin'), isNull);
    });

    test('string ensemble tokens resolve', () {
      expect(ezorqProfile('viola'), isNotNull);
      expect(ezorqProfile('trumpet')!.role, InstrumentRole.melody);
      expect(ezorqProfile('trombone')!.role, InstrumentRole.brass);
    });
  });

  group('EZDrums kits', () {
    test('all synthesized kits known', () {
      const kits = ['808 Clásica', '909', 'Acústica', 'LoFi', 'Trap 808',
          'SynthWave', 'Jazz', 'Latina'];
      for (final kit in kits) {
        expect(ezdrumsKitProfile(kit), isNotNull, reason: kit);
      }
      expect(ezdrumsKitProfile('trap 808'), isNotNull); // case-insensitive
      expect(ezdrumsKitProfile('Metal ML'), isNull);
    });

    test('trap style biases to the trap kit', () {
      expect(ezdrumsKitProfile('Trap 808')!.styles, contains('trap'));
      expect(ezdrumsKitProfile('Latina')!.styles, containsAll(['reggaeton', 'latin']));
    });
  });

  group('resolveRequestedInstrument prefers the main variant', () {
    final catalog = InstrumentCatalog(
      ezsynthPresets: const [],
      gmPrograms: const ['Acoustic Grand Piano'],
      ezorqPrograms: const [
        'Cuerdas_Cellos_St',
        'Cuerdas_Cellos_Vibrato',
        'Cuerdas_Violins_St',
        'Cuerdas_Violins_Vibrato',
        'Metal_Bass_Trombone_Harmon',
        'Metal_Trombone_Sustain',
        'Metal_Trumpet_2_Harmon',
        'Metal_Trumpet_Harmon',
        'Metal_trumpet_Vibrato',
        'Viento_Bass_Clarinet_Longs',
        'Viento_Bb_Clarinet_Longs',
        'Viento_Piccolo_St',
        'Viento_Piccolo_Sustain',
      ],
      ezdrumsKits: const [],
      vstInstruments: const [],
    );

    test('trumpet does not resolve to the 2nd / harmon-mute patch', () {
      final r = resolveRequestedInstrument(catalog, 'trompeta')!;
      expect(r.token, 'ezorq:Metal_trumpet_Vibrato');
    });

    test('cello skips the synthetic short program', () {
      final r = resolveRequestedInstrument(catalog, 'chelo')!;
      expect(r.token, 'ezorq:Cuerdas_Cellos_Vibrato');
    });

    test('trombone is not the bass trombone with harmon mute', () {
      final r = resolveRequestedInstrument(catalog, 'trombón')!;
      expect(r.token, 'ezorq:Metal_Trombone_Sustain');
    });

    test('clarinet is the Bb clarinet, not the bass clarinet', () {
      final r = resolveRequestedInstrument(catalog, 'clarinete')!;
      expect(r.token, 'ezorq:Viento_Bb_Clarinet_Longs');
    });

    test('piccolo skips the synthetic short program', () {
      final r = resolveRequestedInstrument(catalog, 'piccolo')!;
      expect(r.token, 'ezorq:Viento_Piccolo_Sustain');
    });

    test('an explicit muted request still finds the mute', () {
      final r = resolveRequestedInstrument(catalog, 'trumpet harmon mute')!;
      expect(r.token, contains('Harmon'));
    });
  });

  group('catalog resolution', () {
    test('plain tokens', () {
      final drums = resolveInstrumentToken('drums')!;
      expect(drums.profile.role, InstrumentRole.drums);
      expect(resolveInstrumentToken('sub')!.profile.lowMidi, 24);
      expect(resolveInstrumentToken('acid')!.profile.role, InstrumentRole.bass);
    });

    test('gm tokens', () {
      final violin = resolveInstrumentToken('gm:40')!;
      expect(violin.profile.display, 'Violin');
      expect(resolveInstrumentToken('gm:abc'), isNull);
    });

    test('ezsynth tokens', () {
      final bass = resolveInstrumentToken('ezsynth:Bass · Sub Zero')!;
      expect(bass.profile.role, InstrumentRole.bass);
      expect(resolveInstrumentToken('ezsynth:Nonsense'), isNull);
    });

    test('ezorq tokens', () {
      expect(resolveInstrumentToken('ezorq:cello')!.profile.lowMidi, 36);
      expect(resolveInstrumentToken('ezorq:flute')!.profile.role, InstrumentRole.melody);
    });

    test('vst and human names get best-effort profiles', () {
      expect(resolveInstrumentToken('vst:abc123'), isNotNull);
      final spanish = resolveInstrumentToken('Bajo eléctrico')!;
      expect(spanish.profile.role, InstrumentRole.bass);
      expect(resolveInstrumentToken('Cuerdas sinfónicas')!.profile.role, InstrumentRole.strings);
    });
  });

  group('pickInstrument', () {
    final catalog = InstrumentCatalog(
      ezsynthPresets: ['Bass · Acid Line', 'Lead · Plucky Sky', 'Pad · Dream Cloud', 'Pluck · Kalimbox'],
      gmPrograms: const [],
      ezorqPrograms: const ['violin', 'flute'],
      ezdrumsKits: const ['Trap 808'],
      vstInstruments: const [],
    );

    test('drums always resolve to the drum kit token', () {
      expect(pickInstrument(catalog, InstrumentRole.drums)!.token, 'drums');
    });

    test('ezorq strings never inherit a wrong-role profile (Kody #1)', () {
      // When an EZOrchestra program resolves, it must carry the matching
      // profile; unknown names fall through to the GM fallback instead of
      // borrowing e.g. the woodwind profile.
      final catalog = InstrumentCatalog(
        ezsynthPresets: const [],
        gmPrograms: const [],
        ezorqPrograms: const ['violin'],
        ezdrumsKits: const [],
        vstInstruments: const [],
      );
      final resolved = pickInstrument(catalog, InstrumentRole.strings)!;
      expect(resolved.token, 'ezorq:violin');
      expect(resolved.profile.role, InstrumentRole.melody); // violin profile
      expect(resolved.profile.id, 'ezorq-violin');
    });

    test('bass prefers EZSynth presets, sub for trap', () {
      expect(pickInstrument(catalog, InstrumentRole.bass)!.token, 'ezsynth:Bass · Acid Line');
      final trapBass = pickInstrument(catalog, InstrumentRole.bass, styleId: 'trap')!;
      expect(trapBass.token, 'sub');
      expect(trapBass.profile.lowMidi, 24);
    });

    test('pads prefer pad presets, strings can use EZOrchestra', () {
      expect(pickInstrument(catalog, InstrumentRole.pad)!.token, 'ezsynth:Pad · Dream Cloud');
      expect(pickInstrument(catalog, InstrumentRole.strings)!.token, 'ezorq:violin');
      expect(pickInstrument(catalog, InstrumentRole.melody)!.token, 'ezsynth:Lead · Plucky Sky');
      // Without an EZSynth lead, the melody falls back to EZOrchestra.
      final noLead = InstrumentCatalog(
        ezsynthPresets: ['Pad · Dream Cloud'],
        gmPrograms: const [],
        ezorqPrograms: const ['violin', 'flute'],
        ezdrumsKits: const [],
        vstInstruments: const [],
      );
      expect(pickInstrument(noLead, InstrumentRole.melody)!.token, 'ezorq:flute');
    });

    test('falls back to GM programs', () {
      final empty = InstrumentCatalog(
        ezsynthPresets: const [],
        gmPrograms: const [],
        ezorqPrograms: const [],
        ezdrumsKits: const [],
        vstInstruments: const [],
      );
      expect(pickInstrument(empty, InstrumentRole.chords)!.token, 'gm:0');
      expect(pickInstrument(empty, InstrumentRole.bass, preferredGmProgram: 38)!.token, 'gm:38');
      expect(pickInstrument(empty, InstrumentRole.brass)!.token, 'gm:60');
    });
  });
}

const _gmSample = [
  0, 4, 25, 27, 30, 33, 34, 38, 40, 42, 43, 45, 48, 52, 56, 57, 60, 65, 68,
  70, 71, 72, 73, 80, 81, 88, 89, 98, 118, 119, 47, 90, 27, 5, 44, 12, 61,
];
