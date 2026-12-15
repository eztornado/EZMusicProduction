// Corpus retrieval + learning tests: the demonstrable improvement loop.
// After accepted/rejected outcomes, the generator's decisions shift — with
// fixed seeds, deterministically.
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

void main() {
  final brain = const MusicBrain();

  /// Brain without corpus inspiration: pure style+preferences statistics.
  final brainNoCorpus = const MusicBrain(useCorpus: false);

  group('corpus retrieval', () {
    test('style dominates the ranking', () {
      final matches = retrieveFromCorpus(const CorpusQuery(styleId: 'trap'));
      expect(matches, isNotEmpty);
      for (final match in matches) {
        expect(match.entry.styleId, 'trap');
      }
      expect(matches.map((m) => m.entry.id).toSet().length, matches.length);
    });

    test('tempo and mood refine within a style', () {
      final matches = retrieveFromCorpus(const CorpusQuery(
        styleId: 'cinematic',
        tempoBpm: 70,
        moodTags: ['epic'],
      ));
      expect(matches.first.entry.id, 'cinematic-last-light');
    });

    test('lofi rainy query matches the rainy entry', () {
      final matches = retrieveFromCorpus(const CorpusQuery(
        styleId: 'lofi',
        moodTags: ['rainy', 'chill'],
        energy: -0.4,
      ));
      expect(matches.first.entry.id, 'lofi-rainy-window');
    });

    test('mode preference filters keys', () {
      final matches = retrieveFromCorpus(const CorpusQuery(styleId: 'pop', isMinor: true));
      expect(matches.first.entry.isMinor, isTrue);
    });
  });

  group('corpus influence on composition', () {
    test('compose can draw inspiration from the corpus (probabilistic)', () {
      // El corpus inspira FORMA y clave, pero la armonía siempre se genera
      // nueva (antes forzaba una de las pocas progresiones del corpus y todo
      // salía con la misma armonía). En 16 seeds debe aparecer inspiración.
      var withInspiration = 0;
      for (var seed = 1; seed <= 16; seed++) {
        final result = brain.compose('un beat de trap oscuro',
            ProjectState.empty(),
            options: CompositionOptions(seed: seed, forceStyleId: 'trap'));
        final inspiration = result.corpusInspiration;
        if (inspiration == null) continue;
        withInspiration++;
        expect(inspiration.styleId, 'trap');
        expect(result.composition.form.id, inspiration.formId);
        expect(result.composition.progressionRoman, isNotEmpty);
      }
      expect(withInspiration, greaterThanOrEqualTo(1),
          reason: 'el corpus influye en alguna de las 16 seeds');
    });

    test('explicit options override the corpus', () {
      final result = brain.compose('trap oscuro', ProjectState.empty(),
          options: const CompositionOptions(
            seed: 5,
            forceStyleId: 'trap',
            forceProgressionRoman: 'i-iv-VI-V',
            forceFormId: 'trap_song',
          ));
      expect(result.composition.progressionRoman, 'i-iv-VI-V');
    });

    test('corpus never overrides an existing project key', () {
      final project = ProjectState.fromContextJson({
        'tempo_bpm': 90,
        'key': 'C major',
        'has_material': true,
        'available_instruments': {},
        'tracks': [
          {
            'track_id': 1,
            'name': 'Piano',
            'instrument': 'piano',
            'is_midi': true,
            'clips': [
              {
                'clip_id': 1,
                'start_beat': 0,
                'length_beats': 4,
                'notes': [
                  {'pitch': 60, 'start_beat': 0, 'length_beats': 4},
                ],
              },
            ],
          },
        ],
      });
      final result = brain.compose('pop con más energía', project,
          options: const CompositionOptions(seed: 9));
      expect(result.composition.key.tonicPc, 0); // C kept
    });
  });

  group('learning loop (demonstrated)', () {
    test('accepted generations shift progression choice', () {
      const styleId = 'trap';
      // Baseline: la gramática generativa produce armonías distintas.
      var baselineChosen = 0;
      final baselineDistinct = <String>{};
      for (var seed = 1; seed <= 200; seed++) {
        final result = brainNoCorpus.compose('trap', ProjectState.empty(),
            options: CompositionOptions(
              seed: seed,
              forceStyleId: styleId,
            ));
        baselineDistinct.add(result.composition.progressionRoman);
        if (result.composition.progressionRoman == 'i-VI') baselineChosen++;
      }
      expect(baselineDistinct.length, greaterThan(120),
          reason: 'la armonía debe variar de verdad entre generaciones');

      // Learn: user accepts 'i-VI' ten times → ancla con probabilidad tope 45%.
      final model = PreferenceModel();
      for (var i = 0; i < 10; i++) {
        model.reinforce(styleId: styleId, progressionRoman: 'i-VI');
      }
      var learnedChosen = 0;
      for (var seed = 1; seed <= 200; seed++) {
        final result = brainNoCorpus.compose('trap', ProjectState.empty(),
            options: CompositionOptions(
              seed: seed,
              forceStyleId: styleId,
              preferences: model,
            ));
        if (result.composition.progressionRoman == 'i-VI') learnedChosen++;
      }
      expect(learnedChosen, greaterThan(baselineChosen + 40),
          reason: 'el ancla aprendida debe notarse sin dominar '
              '($baselineChosen → $learnedChosen)');
      expect(learnedChosen, lessThan(140),
          reason: 'el aprendizaje no puede volver a convertir la salida '
              'en una plantilla');
    });

    test('rejected generations suppress a progression', () {
      const styleId = 'edm';
      final model = PreferenceModel();
      for (var i = 0; i < 6; i++) {
        model.penalize(styleId: styleId, progressionRoman: 'i-VI-III-VII');
      }
      // Weight 1 - 6*0.4 = -1.4 → floored at 0.05.
      var chosen = 0;
      for (var seed = 1; seed <= 200; seed++) {
        final result = brainNoCorpus.compose('edm', ProjectState.empty(),
            options: CompositionOptions(
              seed: seed,
              forceStyleId: styleId,
              preferences: model,
            ));
        if (result.composition.progressionRoman == 'i-VI-III-VII') chosen++;
      }
      expect(chosen, lessThan(20), reason: 'penalized progression must almost vanish');
    });

    test('learned drum groove bias shifts patterns', () {
      final model = PreferenceModel();
      for (var i = 0; i < 8; i++) {
        model.reinforce(styleId: 'lofi', drumPatternIds: ['lofi_lazy']);
      }
      var lazy = 0;
      for (var seed = 1; seed <= 100; seed++) {
        final result = brainNoCorpus.compose('lofi chill', ProjectState.empty(),
            options: CompositionOptions(
              seed: seed,
              forceStyleId: 'lofi',
              preferences: model,
            ));
        final drums = result.plan.tracks.firstWhere((t) => t.role == 'drums');
        final plan = result.plan;
        // lofi_lazy lleva open hats; lofi_boombap no tiene ninguno.
        final notes = plan.absoluteNotes(drums);
        final opens = notes.where((n) => n.pitch == Drum.openHat).length;
        if (opens > 0) lazy++;
      }
      expect(lazy, greaterThan(50), reason: 'learned groove should dominate');
    });
  });

  group('event store', () {
    late Directory tempDir;
    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('brain_events_test');
    });
    tearDown(() {
      tempDir.deleteSync(recursive: true);
    });

    test('round-trips generations and outcomes', () {
      final store = EventStore(tempDir.path);
      store.recordGeneration(
        planId: 'trap-7-1895',
        prompt: 'trap oscuro',
        styleId: 'trap',
        task: 'compose',
        seed: 7,
        notes: 1895,
        tracks: 7,
        progression: 'i-bIII-VII',
      );
      store.recordOutcome(planId: 'trap-7-1895', outcome: 'accepted');
      store.recordOutcome(planId: 'trap-7-1895', outcome: 'partial', editedRoles: ['melody']);

      final events = EventStore(tempDir.path).loadAll();
      expect(events, hasLength(3));
      expect(events.first.type, BrainEventType.generation);
      expect(events.first.payload['styleId'], 'trap');
      expect(events[1].payload['outcome'], 'accepted');
      expect(events[2].payload['editedRoles'], ['melody']);
    });

    test('learnFromEvents replays outcomes into the model', () {
      final store = EventStore(tempDir.path);
      store.recordGeneration(
        planId: 'trap-1-100',
        prompt: 'trap',
        styleId: 'trap',
        task: 'compose',
        seed: 1,
        notes: 100,
        tracks: 5,
        progression: 'i-VI',
      );
      store.recordOutcome(planId: 'trap-1-100', outcome: 'accepted');
      final model = PreferenceModel();
      final applied = learnFromEvents(model, tempDir.path);
      expect(applied, 1);
      expect(model.forStyle('trap').progressions['i-VI'], closeTo(1.6, 1e-9));
    });

    test('preferences persist', () {
      final model = PreferenceModel();
      model.reinforce(styleId: 'pop', progressionRoman: 'I-V-vi-IV');
      model.densityBias = 0.3;
      model.saveTo(tempDir.path);
      final loaded = PreferenceModel.loadFrom(tempDir.path);
      expect(loaded.forStyle('pop').progressions['I-V-vi-IV'], closeTo(1.6, 1e-9));
      expect(loaded.densityBias, 0.3);
    });
  });

  group('pattern extraction', () {
    test('extracts progression roman and drum grid from a project', () {
      final project = ProjectState.fromContextJson({
        'tempo_bpm': 94,
        'beats_per_bar': 4,
        'key': 'A minor',
        'has_material': true,
        'window_beats': 16,
        'available_instruments': {},
        'tracks': [
          {
            'track_id': 1,
            'name': 'Chords',
            'role': 'chords',
            'instrument': 'keys',
            'is_midi': true,
            'clips': [
              {
                'clip_id': 1,
                'start_beat': 0,
                'length_beats': 16,
                'notes': [
                  // Am | F | C | G, whole bars.
                  {'pitch': 57, 'start_beat': 0, 'length_beats': 4},
                  {'pitch': 60, 'start_beat': 0, 'length_beats': 4},
                  {'pitch': 64, 'start_beat': 0, 'length_beats': 4},
                  {'pitch': 53, 'start_beat': 4, 'length_beats': 4},
                  {'pitch': 57, 'start_beat': 4, 'length_beats': 4},
                  {'pitch': 48, 'start_beat': 8, 'length_beats': 4},
                  {'pitch': 52, 'start_beat': 8, 'length_beats': 4},
                  {'pitch': 55, 'start_beat': 8, 'length_beats': 4},
                  {'pitch': 55, 'start_beat': 12, 'length_beats': 4},
                  {'pitch': 59, 'start_beat': 12, 'length_beats': 4},
                  {'pitch': 62, 'start_beat': 12, 'length_beats': 4},
                ],
              },
            ],
          },
          {
            'track_id': 2,
            'name': 'Drums',
            'role': 'drums',
            'instrument': 'drums',
            'is_midi': true,
            'clips': [
              {
                'clip_id': 2,
                'start_beat': 0,
                'length_beats': 16,
                'notes': [
                  for (var bar = 0; bar < 4; bar++) ...[
                    {'pitch': 36, 'start_beat': bar * 4, 'length_beats': 0.25},
                    {'pitch': 38, 'start_beat': bar * 4 + 4 - 1, 'length_beats': 0.25},
                  ],
                ],
              },
            ],
          },
        ],
      });
      final features = extractFeatures(project);
      expect(features.progressionRoman, contains('VI')); // F = VI in Am
      expect(features.roles, containsAll(['chords', 'drums']));
      expect(features.drumGrid[Drum.kick], isNotNull);
      expect(features.drumGrid[Drum.kick]!.reduce((a, b) => a + b), 4); // 4 bars
      expect(features.totalNotes, greaterThan(10));
    });

    test('extracts features from a brain plan', () {
      final result = brain.compose('reggaetón', ProjectState.empty(),
          options: const CompositionOptions(seed: 3, forceStyleId: 'reggaeton'));
      final features = extractFeaturesFromPlan(result.plan, knownKey: result.composition.key);
      expect(features.totalNotes, result.plan.totalNotes);
      expect(features.roles, contains('drums'));
      expect(features.progressionRoman, isNotEmpty);
      expect(features.drumGrid.isNotEmpty, isTrue);
    });
  });
}
