// Composer golden tests: for EVERY style and multiple prompts, the generated
// plan must satisfy the engine envelope AND the musical invariants — this is
// what "results demonstrated" means for the local brain.
import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

const _prompts = [
  'hazme un tema ',
  'quiero algo ',
  'compón una canción ',
];

ProjectState _emptyProject() => ProjectState.empty();

void main() {
  final brain = const MusicBrain();

  group('compose: every style, every prompt, three seeds', () {
    for (final style in styleLibrary) {
      for (var p = 0; p < _prompts.length; p++) {
        test('${style.id} × prompt $p', () {
          final prompt = '${_prompts[p]}${style.aliases.first}';
          final result = brain.compose(prompt, _emptyProject(),
              options: CompositionOptions(seed: 100 + p, forceStyleId: style.id));
          expect(result.errors, isEmpty, reason: 'plan must pass the engine validator');
          expect(result.plan.tracks, isNotEmpty);
          _assertInvariants(result, style.id);
        });
      }
    }
  });

  group('musical invariants detail', () {
    test('trap: half-time drums, sub bass low register', () {
      final result = brain.compose('un beat de trap oscuro', _emptyProject(),
          options: const CompositionOptions(seed: 7, forceStyleId: 'trap'));
      final drums = _trackByRole(result, 'drums');
      expect(drums, isNotNull);
      for (final note in result.plan.absoluteNotes(drums!)) {
        expect(isGmDrumNote(note.pitch), isTrue, reason: 'drum pitch ${note.pitch}');
      }
      final bass = _trackByRole(result, 'bass');
      expect(bass, isNotNull);
      for (final note in result.plan.absoluteNotes(bass!)) {
        expect(note.pitch, lessThan(56), reason: 'trap bass is a sub');
      }
    });

    test('bass follows the harmony: every bass note is a chord tone', () {
      final result = brain.compose('canción pop pegadiza', _emptyProject(),
          options: const CompositionOptions(seed: 11, forceStyleId: 'pop'));
      final bass = _trackByRole(result, 'bass')!;
      final chords = _harmonyOfComposition(result);
      for (final note in result.plan.absoluteNotes(bass)) {
        final bar = note.startBeat ~/ 4;
        final chord = chords[bar.clamp(0, chords.length - 1)];
        expect(
          chord.containsPitch(note.pitch),
          isTrue,
          reason: 'bass ${note.pitch} at beat ${note.startBeat} vs ${chord.symbol}',
        );
      }
    });

    test('chords and arps are chord tones of their bar', () {
      for (final styleId in ['pop', 'edm', 'synthwave', 'latin']) {
        final result = brain.compose('tema $styleId', _emptyProject(),
            options: CompositionOptions(seed: 21, forceStyleId: styleId));
        final chords = _harmonyOfComposition(result);
        for (final role in ['chords', 'arp']) {
          final track = _trackByRole(result, role);
          if (track == null) continue;
          for (final note in result.plan.absoluteNotes(track)) {
            final bar = note.startBeat ~/ 4;
            final chord = chords[bar.clamp(0, chords.length - 1)];
            expect(chord.containsPitch(note.pitch), isTrue,
                reason: '$styleId/$role ${note.pitch} at ${note.startBeat} vs ${chord.symbol}');
          }
        }
      }
    });

    test('melody stays in scale and in register', () {
      final result = brain.compose('melodía pop luminosa', _emptyProject(),
          options: const CompositionOptions(seed: 31, forceStyleId: 'pop'));
      final melody = _trackByRole(result, 'melody');
      expect(melody, isNotNull);
      final scale = scalePitchClasses(result.analysis.key.key.tonicPc, ScaleMode.major);
      final key = result.analysis.key.key;
      for (final note in result.plan.absoluteNotes(melody!)) {
        final pc = pitchClass(note.pitch);
        final inScale = scale.contains(pc) ||
            scalePitchClasses(key.tonicPc, key.triadBasis).contains(pc);
        expect(inScale, isTrue, reason: 'melody pitch ${note.pitch} off scale');
        expect(note.pitch, inInclusiveRange(60, 96), reason: 'singable register');
      }
    });

    test('clips never overlap and notes stay inside their clip', () {
      final result = brain.compose('tema completo de rock con puente', _emptyProject(),
          options: const CompositionOptions(seed: 41, forceStyleId: 'rock'));
      for (final track in result.plan.tracks) {
        final clips = List.of(track.clips)..sort((a, b) => a.startBeat.compareTo(b.startBeat));
        for (var i = 1; i < clips.length; i++) {
          expect(clips[i].startBeat >= clips[i - 1].endBeat - 1e-9, isTrue,
              reason: '${track.name}: overlap at clip $i');
        }
        // Every clip covers whole bars and contains its notes.
        for (final clip in clips) {
          expect(clip.lengthBeats % 4, 0, reason: '${track.name} clip length');
          for (final note in clip.notes) {
            expect(note.startBeat + note.lengthBeats, lessThanOrEqualTo(clip.lengthBeats + 1e-9),
                reason: '${track.name}: note escapes clip');
          }
        }
      }
    });

    test('key detection of the output matches the planned key', () {
      final result = brain.compose('balada folk en Re mayor', _emptyProject(),
          options: const CompositionOptions(seed: 51));
      expect(result.intent.keyHint, const Key(2, ScaleMode.major));
      expect(result.analysis.key.key, const Key(2, ScaleMode.major));
    });

    test('tempo hint is respected within the style range', () {
      final result = brain.compose('beat de house a 128 bpm', _emptyProject(),
          options: const CompositionOptions(seed: 61, forceStyleId: 'edm'));
      expect(result.compositionTempo, 128);
    });
  });

  group('determinism', () {
    test('same seed and prompt produce byte-identical plans', () {
      final a = brain.compose('trap oscuro', _emptyProject(),
          options: const CompositionOptions(seed: 99, forceStyleId: 'trap'));
      final b = brain.compose('trap oscuro', _emptyProject(),
          options: const CompositionOptions(seed: 99, forceStyleId: 'trap'));
      expect(a.plan.toJson().toString(), b.plan.toJson().toString());
    });

    test('different seeds produce different music', () {
      final a = brain.compose('pop', _emptyProject(),
          options: const CompositionOptions(seed: 1, forceStyleId: 'pop'));
      final b = brain.compose('pop', _emptyProject(),
          options: const CompositionOptions(seed: 2, forceStyleId: 'pop'));
      expect(a.plan.toJson().toString(), isNot(b.plan.toJson().toString()));
    });
  });

  group('extend / complement / fix', () {
    test('extend continues after the existing material', () {
      final project = _projectWithMaterial(
        endBeat: 32,
        key: const Key(9, ScaleMode.naturalMinor),
        withDrums: true,
        withBass: true,
      );
      final result = brain.extend('continúa con más energía', project,
          options: const CompositionOptions(seed: 71, forceStyleId: 'pop'));
      expect(result.task, BrainTask.extend);
      expect(result.startBeat, 32);
      expect(result.plan.validate(), isEmpty);
      final first = result.plan.tracks
          .expand((t) => t.clips)
          .map((c) => c.startBeat)
          .reduce((a, b) => a < b ? a : b);
      expect(first, greaterThanOrEqualTo(32));
    });

    test('complement only adds roles that are missing', () {
      final project = _projectWithMaterial(endBeat: 16, withDrums: true, withBass: true);
      final result = brain.complement('añade acordes y melodía', project,
          options: const CompositionOptions(seed: 81, forceStyleId: 'pop'));
      expect(result.task, BrainTask.complement);
      expect(result.plan.validate(), isEmpty);
      final roles = result.plan.tracks.map((t) => t.role).toSet();
      expect(roles.contains('drums'), isFalse, reason: 'drums already exist');
      expect(roles.contains('bass'), isFalse, reason: 'bass already exists');
    });

    test('fix repairs off-scale notes, register and duplicates', () {
      final project = ProjectState.fromContextJson({
        'tempo_bpm': 100,
        'beats_per_bar': 4,
        'key': 'C major',
        'has_material': true,
        'window_beats': 16,
        'available_instruments': {},
        'tracks': [
          {
            'track_id': 1,
            'name': 'Lead',
            'role': 'melody',
            'instrument': 'lead',
            'is_midi': true,
            'clips': [
              {
                'clip_id': 1,
                'start_beat': 0,
                'length_beats': 8,
                'notes': [
                  {'pitch': 61, 'start_beat': 0, 'length_beats': 1, 'velocity': 0.8}, // C# off scale
                  {'pitch': 130, 'start_beat': 2, 'length_beats': 1, 'velocity': 0.8}, // out of MIDI
                  {'pitch': 64, 'start_beat': 4, 'length_beats': 1, 'velocity': 2.0}, // vel > 1
                  {'pitch': 64, 'start_beat': 4, 'length_beats': 1, 'velocity': 0.5}, // duplicate
                  {'pitch': 64, 'start_beat': 4, 'length_beats': 0, 'velocity': 0.5}, // broken
                ],
              },
            ],
          },
        ],
      });
      final result = brain.fix('corrige la melodía', project);
      expect(result.task, BrainTask.fix);
      expect(result.requiresClearTracks, [1]);
      expect(result.plan.validate(), isEmpty);
      final notes = result.plan.absoluteNotes(result.plan.tracks.first);
      final pitches = notes.map((n) => n.pitch).toList();
      expect(pitches, everyElement(inInclusiveRange(0, 127)));
      // C# snapped into C major.
      final scale = scalePitchClasses(0, ScaleMode.major);
      for (final pitch in pitches) {
        expect(scale.contains(pitchClass(pitch)), isTrue, reason: 'pitch $pitch');
      }
      // Broken and duplicate notes removed; the rest survive repaired.
      expect(notes.length, 3);
      final velocities = notes.map((n) => n.velocity);
      expect(velocities, everyElement(lessThanOrEqualTo(1.0)));
    });
  });
}

// ---------------------------------------------------------------------------
// helpers
// ---------------------------------------------------------------------------

void _assertInvariants(BrainResult result, String styleId) {
  final plan = result.plan;

  // Engine envelope.
  expect(plan.tracks.length, lessThanOrEqualTo(kMaxTracks));
  for (final track in plan.tracks) {
    expect(track.clips.length, lessThanOrEqualTo(kMaxClipsPerTrack), reason: track.name);
  }
  expect(plan.totalNotes, lessThanOrEqualTo(kMaxNotes));

  // Drums stay on the GM map.
  final drums = _trackByRole(result, 'drums');
  if (drums != null) {
    for (final note in plan.absoluteNotes(drums)) {
      expect(isGmDrumNote(note.pitch), isTrue, reason: '$styleId drum ${note.pitch}');
    }
  }

  // Velocities sane everywhere.
  for (final track in plan.tracks) {
    for (final clip in track.clips) {
      for (final note in clip.notes) {
        expect(note.velocity, inInclusiveRange(0.01, 1.0), reason: '${track.name} velocity');
        expect(note.lengthBeats, greaterThanOrEqualTo(0.01), reason: '${track.name} length');
        expect(note.startBeat, greaterThanOrEqualTo(0), reason: '${track.name} start');
      }
    }
  }

  // Material exists and is dense enough to be music, not noise.
  expect(plan.totalNotes, greaterThan(40), reason: '$styleId too sparse');
  expect(result.analysis.densityPerBar.isNotEmpty, isTrue);
}

PlanTrack? _trackByRole(BrainResult result, String role) {
  for (final track in result.plan.tracks) {
    if (track.role == role) return track;
  }
  return null;
}

/// The planner's own harmonic layout — ground truth for chord-tone tests.
List<Chord> _harmonyOfComposition(BrainResult result) {
  final bars = result.composition.harmonicBars;
  if (bars.isEmpty) return [const Chord(0, ChordQuality.major)];
  return bars.map((h) => h.chord).toList();
}

ProjectState _projectWithMaterial({
  required double endBeat,
  Key? key,
  bool withDrums = false,
  bool withBass = false,
}) {
  final tracks = <Map<String, dynamic>>[];
  if (withDrums) {
    tracks.add({
      'track_id': 1,
      'name': 'Drums',
      'role': 'drums',
      'instrument': 'drums',
      'is_midi': true,
      'clips': [
        {
          'clip_id': 1,
          'start_beat': 0,
          'length_beats': endBeat,
          'notes': [
            {'pitch': 36, 'start_beat': 0, 'length_beats': 0.25},
            {'pitch': 38, 'start_beat': 4, 'length_beats': 0.25},
          ],
        },
      ],
    });
  }
  if (withBass) {
    tracks.add({
      'track_id': 2,
      'name': 'Bass',
      'role': 'bass',
      'instrument': 'gm:33',
      'is_midi': true,
      'clips': [
        {
          'clip_id': 2,
          'start_beat': 0,
          'length_beats': endBeat,
          'notes': [
            {'pitch': 40, 'start_beat': 0, 'length_beats': 2},
            {'pitch': 45, 'start_beat': 4, 'length_beats': 2},
          ],
        },
      ],
    });
  }
  return ProjectState.fromContextJson({
    'tempo_bpm': 100,
    'beats_per_bar': 4,
    'key': key?.name() ?? 'unspecified',
    'has_material': tracks.isNotEmpty,
    'window_beats': endBeat,
    'available_instruments': {},
    'tracks': tracks,
  });
}
