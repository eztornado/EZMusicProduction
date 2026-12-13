// World-model tests: plan validation mirrors the engine, project state
// parsing and musical analysis behave on real-shaped context JSON.
import 'dart:convert';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

void main() {
  group('plan validation (engine parity)', () {
    test('accepts the same plan the engine test uses', () {
      final plan = ArrangementPlan.fromJson({
        'title': 'Test arrangement',
        'tracks': [
          {
            'name': 'Drums',
            'role': 'drums',
            'instrument': 'drums',
            'clips': [
              {
                'start_beat': 0,
                'length_beats': 16,
                'notes': [
                  {'pitch': 36, 'start_beat': 0, 'length_beats': 0.25, 'velocity': 0.9},
                  {'pitch': 38, 'start_beat': 4, 'length_beats': 0.25, 'velocity': 90},
                ],
              },
            ],
          },
          {
            'track_id': 7,
            'name': 'Keys',
            'role': 'chords',
            'instrument': 'keys',
            'clips': [
              {
                'start_beat': 0,
                'length_beats': 8,
                'notes': [
                  {'pitch': 'C4', 'start_beat': 0},
                  {'pitch': 'E4', 'start_beat': 1},
                  {'pitch': 'G4', 'start_beat': 2},
                ],
              },
            ],
          },
        ],
      });
      expect(plan.validate(), isEmpty);
      expect(plan.totalNotes, 5);
      expect(plan.tracks[1].trackId, 7);
      expect(plan.tracks[1].clips.first.notes.first.pitch, 60); // C4
      // MIDI-style velocity 90 becomes 90/127.
      expect(plan.tracks[0].clips.first.notes[1].velocity, closeTo(0.708, 0.01));
    });

    test('rejects out-of-range pitch with the engine message', () {
      final plan = ArrangementPlan.fromJson({
        'tracks': [
          {
            'name': 'X',
            'clips': [
              {
                'start_beat': 0,
                'length_beats': 4,
                'notes': [
                  {'pitch': 128, 'start_beat': 0},
                ],
              },
            ],
          },
        ],
      });
      expect(plan.validate(), hasLength(1));
      expect(plan.validate().first, contains('outside 0..127'));
    });

    test('rejects clip without notes array', () {
      final plan = ArrangementPlan.fromJson({
        'tracks': [
          {
            'name': 'X',
            'clips': [
              {'start_beat': 0, 'length_beats': 4},
            ],
          },
        ],
      });
      expect(plan.validate(), hasLength(1));
      expect(plan.validate().first, contains('no notes array'));
    });

    test('clip length extends to the last note, like the engine', () {
      final plan = ArrangementPlan.fromJson({
        'tracks': [
          {
            'name': 'X',
            'clips': [
              {
                'start_beat': 8,
                'notes': [
                  {'pitch': 60, 'start_beat': 0, 'length_beats': 2},
                  {'pitch': 64, 'start_beat': 4, 'length_beats': 1},
                ],
              },
            ],
          },
        ],
      });
      expect(plan.validate(), isEmpty);
      expect(plan.tracks.first.clips.first.lengthBeats, 5);
      expect(plan.tracks.first.endBeat, 13);
    });

    test('enforces limits: tracks, clips, notes', () {
      final manyTracks = ArrangementPlan(
        title: 'too many',
        tracks: List.generate(17, (i) => PlanTrack(name: 'T$i', clips: [PlanClip(lengthBeats: 4, notes: [])])),
      );
      expect(manyTracks.validate(), hasLength(1));
      expect(manyTracks.validate().first, contains('maximum is 16'));

      final manyClips = ArrangementPlan(
        tracks: [
          PlanTrack(
            name: 'X',
            clips: List.generate(17, (i) => PlanClip(startBeat: i * 4.0, lengthBeats: 4, notes: [])),
          ),
        ],
      );
      expect(manyClips.validate(), isNotEmpty);

      final manyNotes = ArrangementPlan(
        tracks: [
          PlanTrack(
            name: 'X',
            clips: [
              PlanClip(
                lengthBeats: 16,
                notes: List.generate(kMaxNotes + 1, (i) => PlanNote(pitch: 60)),
              ),
            ],
          ),
        ],
      );
      expect(manyNotes.validate(), isNotEmpty);
    });

    test('clear_tracks tolera entradas no numéricas (Kody PR12)', () {
      final plan = ArrangementPlan.fromJson({
        'clear_tracks': [1, '2', 'abc', null, 3.0, -5],
        'tracks': [
          {
            'name': 'X',
            'clips': [
              {'start_beat': 0, 'length_beats': 4, 'notes': []},
            ],
          },
        ],
      });
      expect(plan.validate(), isEmpty);
      // 1 num ✓, '2' string numérica ✓, 'abc' ✗, null ✗, 3.0 ✓, -5 ✗
      expect(plan.clearTracks, [1, 2, 3]);
    });

    test('unwraps plan/arrangement wrappers', () {
      final wrapped = ArrangementPlan.fromJson({
        'plan': {
          'tracks': [
            {
              'name': 'X',
              'clips': [
                {'start_beat': 0, 'length_beats': 4, 'notes': []},
              ],
            },
          ],
        },
      });
      expect(wrapped.validate(), isEmpty);
      expect(wrapped.tracks, hasLength(1));
    });

    test('round-trips through JSON text', () {
      final plan = ArrangementPlan.fromJson({
        'title': 'T',
        'tracks': [
          {
            'name': 'Bass',
            'role': 'bass',
            'instrument': 'gm:33',
            'clips': [
              {
                'start_beat': 0,
                'length_beats': 8,
                'notes': [
                  {'pitch': 40, 'start_beat': 0, 'length_beats': 1, 'velocity': 0.9},
                  {'pitch': 45, 'start_beat': 4, 'length_beats': 1, 'velocity': 0.8},
                ],
              },
            ],
          },
        ],
      });
      final json = jsonEncode(plan.toJson());
      final reparsed = ArrangementPlan.fromJson(jsonDecode(json) as Map<String, dynamic>);
      expect(reparsed.validate(), isEmpty);
      expect(reparsed.totalNotes, 2);
      expect(reparsed.tracks.first.instrument, 'gm:33');
    });

    test('absoluteNotes flattens clips', () {
      final track = PlanTrack(
        name: 'X',
        clips: [
          PlanClip(
            startBeat: 16,
            lengthBeats: 4,
            notes: [PlanNote(pitch: 60, startBeat: 2, lengthBeats: 1)],
          ),
        ],
      );
      final plan = ArrangementPlan(tracks: [track]);
      final notes = plan.absoluteNotes(track);
      expect(notes.single.startBeat, 18);
    });
  });

  group('project state', () {
    final context = {
      'project_name': 'Demo',
      'tempo_bpm': 96,
      'time_signature_numerator': 4,
      'time_signature_denominator': 4,
      'beats_per_bar': 4,
      'window_start_beat': 0,
      'window_beats': 16,
      'has_material': true,
      'key': 'A minor',
      'selected_track_id': 3,
      'analysis': {
        'has_material': true,
        'density_per_beat': 1.4,
        'median_pitch': 64,
        'chord_line': 'Am | F | C | G',
        'chords': [
          {'bar': 0, 'symbol': 'Am', 'root': 9},
          {'bar': 1, 'symbol': 'F', 'root': 5},
          {'bar': 2, 'symbol': 'C', 'root': 0},
          {'bar': 3, 'symbol': 'G', 'root': 7},
        ],
      },
      'available_instruments': {
        'ezsynth_presets': ['Bass · Sub Zero'],
        'ezinst_programs': List.filled(128, 'x'),
        'ezorq_programs': ['cello'],
        'ezdrums_kits': ['Trap 808'],
        'vst_instruments': [
          {'token': 'vst:x', 'name': 'Serum', 'manufacturer': 'Xfer', 'format': 'VST3'},
        ],
      },
      'tracks': [
        {
          'track_id': 3,
          'name': 'Keys',
          'role': 'chords',
          'instrument': 'keys',
          'is_midi': true,
          'clips': [
            {
              'clip_id': 1,
              'start_beat': 0,
              'length_beats': 8,
              'notes': [
                {'pitch': 57, 'start_beat': 0, 'length_beats': 2},
                {'pitch': 60, 'start_beat': 2, 'length_beats': 2},
              ],
            },
            {
              'clip_id': 2,
              'start_beat': 16,
              'length_beats': 8,
              'notes': [
                {'pitch': 64, 'start_beat': 0, 'length_beats': 2},
              ],
            },
          ],
        },
        {
          'track_id': 4,
          'name': 'Audio 1',
          'is_midi': false,
          'clips': [],
        },
      ],
    };

    test('parses the engine context JSON', () {
      final state = ProjectState.fromContextJson(context);
      expect(state.tempoBpm, 96);
      expect(state.beatsPerBar, 4);
      expect(state.key, const Key(9, ScaleMode.naturalMinor));
      expect(state.hasMaterial, isTrue);
      expect(state.tracks, hasLength(2));
      expect(state.totalNotes, 3);
      expect(state.catalog.ezdrumsKits, ['Trap 808']);
      expect(state.catalog.gmPrograms, hasLength(128));
      expect(state.lastMaterialBeat, 24);
      expect(state.windowBeats, 16);
    });

    test('chord spans follow the window', () {
      final state = ProjectState.fromContextJson(context);
      expect(state.chordSpans, hasLength(4));
      expect(state.chordSpans[1].symbol, 'F');
      expect(state.chordSpans[1].startBeat, 4);
      expect(state.chordAt(5)?.symbol, 'F');
      expect(state.chordAt(14)?.symbol, 'G');
      expect(state.chordAt(999)?.symbol, 'G'); // carries the last chord
    });

    test('chord_line fallback parses bar by bar', () {
      final json = Map<String, dynamic>.of(context);
      final analysis = Map<String, dynamic>.of(context['analysis'] as Map<String, dynamic>)
        ..remove('chords');
      json['analysis'] = analysis;
      final state = ProjectState.fromContextJson(json);
      expect(state.chordSpans.map((s) => s.symbol), ['Am', 'F', 'C', 'G']);
    });

    test('empty project without key', () {
      final state = ProjectState.fromContextJson({
        'tempo_bpm': 120,
        'key': 'unspecified',
        'tracks': [],
        'available_instruments': {},
      });
      expect(state.key, isNull);
      expect(state.hasMaterial, isFalse);
      expect(state.totalNotes, 0);
    });

    test('tracksForRole matches declared roles and instruments', () {
      final state = ProjectState.fromContextJson(context);
      expect(state.tracksForRole('chords').single.trackId, 3);
      expect(state.tracksForRole('drums'), isEmpty);
    });
  });

  group('analyzer', () {
    test('detects C major from a melody', () {
      const melody = [72, 74, 76, 77, 79, 76, 72];
      final notes = <PlannedNote>[
        for (var i = 0; i < melody.length; i++)
          PlannedNote(pitch: melody[i], startBeat: i * 2, lengthBeats: 2, velocity: 0.8),
      ];
      final result = analyzePlannedNotes(notes, knownKey: null, beatsPerBar: 4);
      expect(result.key.key.tonicPc, 0);
      expect(result.key.key.mode, ScaleMode.major);
    });

    test('extracts an Am-F-C-G chord progression', () {
      // One chord per bar: Am (57,60,64), F (53,57,60), C (48,52,55), G (55,59,62).
      const chords = [
        [57, 60, 64],
        [53, 57, 60],
        [48, 52, 55],
        [55, 59, 62],
      ];
      final notes = <PlannedNote>[];
      for (var bar = 0; bar < 4; bar++) {
        for (final pitch in chords[bar]) {
          notes.add(PlannedNote(pitch: pitch, startBeat: bar * 4, lengthBeats: 4, velocity: 0.7));
        }
      }
      final result = analyzePlannedNotes(notes, knownKey: null, beatsPerBar: 4);
      expect(result.chordSpans.map((c) => c.symbol).toList(), ['Am', 'F', 'C', 'G']);
      // Key: A minor (the loop starts and ends on Am).
      expect(result.key.key.tonicPc, anyOf(9, 5)); // Am or F-family, minor won
    });

    test('respects a known key while flagging disagreement', () {
      final notes = <PlannedNote>[
        PlannedNote(pitch: 64, startBeat: 0, lengthBeats: 4), // E
        PlannedNote(pitch: 67, startBeat: 4, lengthBeats: 4), // G
        PlannedNote(pitch: 71, startBeat: 8, lengthBeats: 4), // B
        PlannedNote(pitch: 72, startBeat: 12, lengthBeats: 4), // C
      ];
      final result = analyzePlannedNotes(
        notes,
        knownKey: const Key(2, ScaleMode.naturalMinor),
        beatsPerBar: 4,
      );
      // The provided key is authoritative for writing; detection is exposed
      // so the fixer can notice contradictions (E minor vs D minor).
      expect(result.key.key, const Key(2, ScaleMode.naturalMinor));
      expect(result.detected.key.tonicPc, 4);
      expect(result.keyDisagrees, isTrue);
    });

    test('detection fills the void when no key is known', () {
      final notes = <PlannedNote>[
        PlannedNote(pitch: 64, startBeat: 0, lengthBeats: 4), // E
        PlannedNote(pitch: 67, startBeat: 4, lengthBeats: 4), // G
        PlannedNote(pitch: 71, startBeat: 8, lengthBeats: 4), // B
        PlannedNote(pitch: 72, startBeat: 12, lengthBeats: 4), // C
      ];
      final result = analyzePlannedNotes(notes, knownKey: null, beatsPerBar: 4);
      expect(result.key.key.tonicPc, 4); // E minor
      expect(result.key.confidence, greaterThan(0.2));
    });

    test('register and density stats', () {
      final notes = <PlannedNote>[
        PlannedNote(pitch: 36, startBeat: 0, lengthBeats: 1),
        PlannedNote(pitch: 60, startBeat: 1, lengthBeats: 1),
        PlannedNote(pitch: 84, startBeat: 2, lengthBeats: 1),
      ];
      final result = analyzePlannedNotes(notes, knownKey: null);
      expect(result.lowestPitch, 36);
      expect(result.highestPitch, 84);
      expect(result.medianPitch, inInclusiveRange(36, 84));
      expect(result.totalNotes, 3);
      expect(result.densityPerBar.first, 3);
    });

    test('analyzeProject over a parsed state', () {
      final state = ProjectState.fromContextJson(_materialContext());
      final result = analyzeProject(state);
      expect(result.totalNotes, greaterThan(0));
      expect(result.chordSpans, isNotEmpty);
      expect(result.detected.confidence, greaterThan(0));
    });
  });
}

Map<String, dynamic> _materialContext() => {
      'tempo_bpm': 100,
      'beats_per_bar': 4,
      'key': 'C major',
      'has_material': true,
      'window_start_beat': 0,
      'window_beats': 16,
      'available_instruments': {},
      'tracks': [
        {
          'track_id': 1,
          'name': 'Melody',
          'role': 'melody',
          'instrument': 'lead',
          'is_midi': true,
          'clips': [
            {
              'clip_id': 1,
              'start_beat': 0,
              'length_beats': 16,
              'notes': [
                {'pitch': 72, 'start_beat': 0, 'length_beats': 2},
                {'pitch': 74, 'start_beat': 2, 'length_beats': 2},
                {'pitch': 76, 'start_beat': 4, 'length_beats': 2},
                {'pitch': 77, 'start_beat': 6, 'length_beats': 2},
                {'pitch': 79, 'start_beat': 8, 'length_beats': 2},
                {'pitch': 76, 'start_beat': 10, 'length_beats': 2},
                {'pitch': 72, 'start_beat': 12, 'length_beats': 2},
                {'pitch': 67, 'start_beat': 14, 'length_beats': 2},
              ],
            },
          ],
        },
        {
          'track_id': 2,
          'name': 'Bass',
          'role': 'bass',
          'instrument': 'gm:33',
          'is_midi': true,
          'clips': [
            {
              'clip_id': 2,
              'start_beat': 0,
              'length_beats': 16,
              'notes': [
                {'pitch': 36, 'start_beat': 0, 'length_beats': 4},
                {'pitch': 41, 'start_beat': 4, 'length_beats': 4},
                {'pitch': 36, 'start_beat': 8, 'length_beats': 4},
                {'pitch': 43, 'start_beat': 12, 'length_beats': 4},
              ],
            },
          ],
        },
      ],
    };
