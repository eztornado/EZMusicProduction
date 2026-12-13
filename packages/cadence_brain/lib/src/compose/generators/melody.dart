// Melody generator: phrase-based, question/answer structure.
//
// Each style carries crafted 2-bar phrase cells — a rhythm plus a contour of
// scale-degree movements with a defined character. Phrases alternate
// statement (question) and answer (same rhythm, resolving ending), and
// later phrases sequence the material up or down. Strong beats anchor to
// chord tones; everything snaps to the scale; the last note of a resolving
// phrase lands on the chord root or third. This replaces the old random
// contour walk that produced mechanically-correct but lifeless lines.
library;

import '../../knowledge/instruments.dart';
import '../../knowledge/theory.dart';
import '../rng.dart';
import '../planner.dart';
import 'drums.dart' show GeneratedNote;

/// A crafted 2-bar phrase cell.
///
/// `onsets` are beats within the phrase (0..8); `steps` are scale-degree
/// movements applied cumulatively from the phrase's starting degree;
/// `lengths` the note durations. `resolve` marks answer phrases whose last
/// note targets the chord root or third.
class MelodyCell {
  const MelodyCell(
    this.id, {
    required this.onsets,
    required this.steps,
    required this.lengths,
    this.resolve = false,
    this.lift = 0,
  });

  final String id;
  final List<double> onsets;
  final List<int> steps;
  final List<double> lengths;
  final bool resolve;
  final int lift;
}

/// Crafted phrase cells per style: [question, answer] pairs with the
/// character of the genre. Fallback generic cells cover unlisted styles.
const Map<String, List<MelodyCell>> _cellsByStyle = {
  'pop': [
    MelodyCell('pop_q1', onsets: [0, 1, 2, 4, 5, 6], steps: [0, 1, 1, -1, 0, -2],
        lengths: [1, 0.9, 1.4, 1, 0.9, 1.4]),
    MelodyCell('pop_a1', onsets: [0, 1, 2, 4, 5, 6], steps: [0, 1, 2, 1, 0, -1],
        lengths: [1, 0.9, 1.4, 1, 0.9, 1.4], resolve: true),
    MelodyCell('pop_q2', onsets: [0, 1, 2, 3, 4, 6], steps: [2, 0, -1, 0, 1, -1],
        lengths: [1, 0.9, 0.9, 1.4, 1, 1.4]),
  ],
  'rock': [
    MelodyCell('rock_q1', onsets: [0, 0.5, 2, 3, 4, 6], steps: [0, 0, 3, 0, -1, 0],
        lengths: [0.5, 1.4, 1, 0.9, 1.4, 1.4]),
    MelodyCell('rock_a1', onsets: [0, 0.5, 2, 4, 5, 6], steps: [3, 0, -2, 0, -1, -2],
        lengths: [0.5, 1.4, 1, 0.9, 0.9, 1.4], resolve: true),
  ],
  'trap': [
    MelodyCell('trap_q1', onsets: [0, 1.5, 3, 4.5, 6, 7], steps: [2, -1, 1, 0, -2, 1],
        lengths: [1.2, 0.9, 1.2, 0.9, 1.2, 0.6]),
    MelodyCell('trap_a1', onsets: [0, 1.5, 3, 6], steps: [3, -1, 0, -3],
        lengths: [1.5, 1.2, 2.4, 1.2], resolve: true),
    MelodyCell('trap_q2', onsets: [0, 0.75, 3, 4.5, 7], steps: [1, -1, 2, 0, 1],
        lengths: [1.2, 0.6, 1.2, 1.2, 0.6]),
  ],
  'edm': [
    MelodyCell('edm_q1', onsets: [0, 0.5, 2, 2.5, 4, 4.5, 6],
        steps: [0, 1, 2, 1, 0, 1, 2], lengths: [0.45, 0.45, 1.2, 0.45, 0.45, 0.45, 1.2]),
    MelodyCell('edm_a1', onsets: [0, 0.5, 2, 2.5, 4, 4.5, 6],
        steps: [2, 1, 0, -1, 0, -2, -1], lengths: [0.45, 0.45, 1.2, 0.45, 0.45, 0.45, 1.2],
        resolve: true),
  ],
  'reggaeton': [
    MelodyCell('rgtn_q1', onsets: [0, 1, 2, 3, 4, 5, 6, 7],
        steps: [0, 1, 0, -1, 0, 1, 0, -1], lengths: [0.85, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85]),
    MelodyCell('rgtn_a1', onsets: [0, 1, 2, 4, 6, 7], steps: [2, 0, -1, 0, 1, -1],
        lengths: [0.85, 0.85, 1.4, 0.85, 0.85, 1.2], resolve: true),
  ],
  'lofi': [
    MelodyCell('lofi_q1', onsets: [0, 1.5, 3, 5, 6.5], steps: [0, 2, 1, -1, 0],
        lengths: [1.4, 1.2, 1.6, 1.2, 1.4]),
    MelodyCell('lofi_a1', onsets: [0, 2, 4, 6], steps: [2, -1, 0, -1],
        lengths: [1.8, 1.6, 1.8, 1.6], resolve: true),
  ],
  'rnb': [
    MelodyCell('rnb_q1', onsets: [0, 0.75, 1.5, 3, 4, 5.5, 7],
        steps: [0, 1, 1, -1, 0, 2, -1], lengths: [0.7, 0.7, 1.2, 0.9, 1.2, 0.7, 0.9]),
    MelodyCell('rnb_a1', onsets: [0, 0.75, 2, 3.5, 5, 6.5], steps: [2, 0, -1, 1, 0, -1],
        lengths: [0.7, 1.2, 0.9, 1.2, 0.9, 1.2], resolve: true),
  ],
  'folk': [
    MelodyCell('folk_q1', onsets: [0, 1, 2, 3, 4, 5, 6, 7],
        steps: [0, 1, 1, 0, 1, 0, -1, 0], lengths: [0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 1.2]),
    MelodyCell('folk_a1', onsets: [0, 1, 2, 3, 4, 6, 7], steps: [1, 1, 0, -1, 0, 1, -2],
        lengths: [0.9, 0.9, 0.9, 0.9, 1.4, 0.9, 1.2], resolve: true),
  ],
  'cinematic': [
    MelodyCell('cine_q1', onsets: [0, 4], steps: [0, 2], lengths: [4, 4]),
    MelodyCell('cine_a1', onsets: [0, 4], steps: [2, -1], lengths: [4, 4], resolve: true),
    MelodyCell('cine_q2', onsets: [0, 4], steps: [2, 2], lengths: [4, 4]),
  ],
  'latin': [
    MelodyCell('latin_q1', onsets: [0, 1, 1.5, 3, 4, 5, 5.5, 7],
        steps: [0, 1, 0, 2, 0, 1, 0, -1], lengths: [0.9, 0.45, 0.9, 0.9, 0.9, 0.45, 0.9, 0.9]),
    MelodyCell('latin_a1', onsets: [0, 1, 1.5, 3, 4, 6], steps: [2, 0, -1, 0, 1, -1],
        lengths: [0.9, 0.45, 1.4, 0.9, 0.9, 1.2], resolve: true),
  ],
  'funk': [
    MelodyCell('funk_q1', onsets: [0, 0.75, 1.5, 3, 4, 4.75, 6], steps: [0, 1, 0, 2, 0, -1, 0],
        lengths: [0.7, 0.45, 0.9, 0.9, 0.7, 0.45, 1.2]),
    MelodyCell('funk_a1', onsets: [0, 0.75, 2, 3, 4.5, 6], steps: [2, -1, 0, 1, 0, -2],
        lengths: [0.7, 0.45, 0.9, 0.9, 0.9, 1.2], resolve: true),
  ],
  'synthwave': [
    MelodyCell('synth_q1', onsets: [0, 1, 2, 3, 4, 5, 6, 7], steps: [0, 1, 2, 3, 2, 1, 0, -1],
        lengths: [0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9]),
    MelodyCell('synth_a1', onsets: [0, 2, 4, 6], steps: [3, 1, 0, -1],
        lengths: [1.8, 1.8, 1.8, 1.8], resolve: true),
  ],
};

const List<MelodyCell> _genericCells = [
  MelodyCell('generic_q', onsets: [0, 1, 2, 4, 5, 6], steps: [0, 1, 1, -1, 0, -1],
      lengths: [1, 0.9, 1.4, 1, 0.9, 1.4]),
  MelodyCell('generic_a', onsets: [0, 1, 2, 4, 6], steps: [1, 1, 0, -1, -2],
      lengths: [1, 0.9, 1.4, 1.4, 1.2], resolve: true),
];

List<MelodyCell> _cellsFor(CompositionPlan plan) =>
    _cellsByStyle[plan.style.id] ?? _genericCells;

List<GeneratedNote> generateMelody(PlannedSection section, CompositionPlan plan, Rng rng) {
  final notes = <GeneratedNote>[];
  if (!section.roles.contains(InstrumentRole.melody)) return notes;
  final melodyStyle = plan.style.melodyStyle;
  final tonicPc = plan.key.tonicPc;
  final scale = scalePitchClasses(tonicPc, plan.key.triadBasis);

  final cells = _cellsFor(plan);
  // Phrase 0 = question, phrase 1 = answer, phrase 2 = question (variant
  // lifted), phrase 3 = answer...; sequence lifts alternate +/- after the
  // first pair for development.
  for (var phrase = 0; phrase < (section.bars * 2).floor(); phrase++) {
    final phraseBase = phrase * 2.0;
    final chord = section.chords[(phraseBase ~/ 4).clamp(0, section.chords.length - 1).toInt()];
    final isAnswer = phrase.isOdd;
    final cell = isAnswer && cells.length > 1
        ? cells[1 % cells.length]
        : cells[0 % cells.length];
    final sequenceLift = switch (phrase) {
      0 || 1 => 0,
      2 || 3 => rng.chance(0.5) ? 2 : -2,
      _ => rng.pick(const [0, 2, -2]),
    };

    final take = melodyStyle.density < 0.35
        ? (cell.onsets.length * 0.7).floor().clamp(2, cell.onsets.length)
        : cell.onsets.length;

    for (var i = 0; i < take; i++) {
      final onset = phraseBase + cell.onsets[i];
      final strongBeat = (cell.onsets[i] % 1.0) == 0;
      final isPhraseEnd = i == take - 1;

      // Degree walk within the cell.
      final targetDegree = cell.lift + sequenceLift;
      var pitch = _pitchForDegree(plan.key, cell.steps[i] + targetDegree,
          melodyStyle.lowMidi, melodyStyle.highMidi);
      // First note of the phrase and strong beats anchor to chord tones.
      if ((i == 0 || strongBeat) && !chord.containsPitch(pitch)) {
        pitch = _nearestChordTone(pitch, chord, scale);
      }
      if (!scale.contains(pitchClass(pitch))) {
        pitch = snapPitchToScale(pitch, tonicPc, plan.key.triadBasis);
      }

      // Resolving phrases land their last note on the chord root or third.
      if (isPhraseEnd && cell.resolve) {
        final rootPitch = _nearestChordTone(pitch, chord, scale);
        pitch = rootPitch;
      }

      final nextOnset = i + 1 < take
          ? phraseBase + cell.onsets[i + 1]
          : phraseBase + 2.0;
      var length = cell.lengths[i.clamp(0, cell.lengths.length - 1)];
      // Phrase ends breathe; answers end longer (call/response shape).
      if (isPhraseEnd) length = isAnswer ? 1.6 : 1.1;
      final safeLength = (nextOnset - onset - 0.02).clamp(0.15, length);

      final velocity = (0.72 + (phrase == 0 ? 0.05 : 0) + rng.jitter(0.05))
          .clamp(0.45, 0.95);

      notes.add(GeneratedNote(
        pitch: pitch,
        startBeat: onset,
        lengthBeats: safeLength,
        velocity: velocity,
      ));
    }
  }

  // Motif identity: lift the HOOK/climax sections by an octave (register
  // contrast between sections is how arrangements build energy).
  if (section.intensity >= 0.9) {
    for (var i = 0; i < notes.length; i++) {
      final n = notes[i];
      if (n.pitch < melodyStyle.highMidi - 5) {
        notes[i] = GeneratedNote(
          pitch: n.pitch + 12,
          startBeat: n.startBeat,
          lengthBeats: n.lengthBeats,
          velocity: (n.velocity + 0.06).clamp(0.3, 0.98),
        );
      }
    }
  }

  return _resolveOverlaps(_dedupeSort(notes));
}

/// Scale degree (diatonic index, may span octaves) -> MIDI pitch in window.
int _pitchForDegree(Key key, int degree, int low, int high) {
  final intervals = scaleIntervals(key.triadBasis);
  final octave = degree >= 0 ? degree ~/ intervals.length : (degree + 1) ~/ intervals.length - 1;
  final index = degree - octave * intervals.length;
  final semis = key.tonicPc + intervals[index] + octave * 12;
  var pitch = semis + 60;
  while (pitch < low) {
    pitch += 12;
  }
  while (pitch > high) {
    pitch -= 12;
  }
  return pitch;
}

int _nearestChordTone(int pitch, Chord chord, Set<int> scale) {
  var best = pitch;
  var bestDist = 1 << 30;
  for (var candidate = pitch - 4; candidate <= pitch + 4; candidate++) {
    if (!chord.containsPitch(candidate)) continue;
    final dist = (candidate - pitch).abs();
    if (dist < bestDist) {
      bestDist = dist;
      best = candidate;
    }
  }
  return best;
}

List<GeneratedNote> _dedupeSort(List<GeneratedNote> notes) {
  final sorted = List<GeneratedNote>.of(notes)
    ..sort((a, b) => a.startBeat.compareTo(b.startBeat));
  final out = <GeneratedNote>[];
  for (final note in sorted) {
    final clash = out.indexWhere((n) => note.startBeat < n.endBeat - 1e-6);
    if (clash >= 0) continue;
    out.add(note);
  }
  return out;
}

/// Ends overlapping notes just before the next onset (monophonic lead).
List<GeneratedNote> _resolveOverlaps(List<GeneratedNote> notes) {
  for (var i = 0; i < notes.length - 1; i++) {
    final next = notes[i + 1];
    if (notes[i].endBeat > next.startBeat) {
      notes[i] = GeneratedNote(
        pitch: notes[i].pitch,
        startBeat: notes[i].startBeat,
        lengthBeats: (next.startBeat - notes[i].startBeat - 0.02).clamp(0.1, 8),
        velocity: notes[i].velocity,
      );
    }
  }
  return notes;
}
