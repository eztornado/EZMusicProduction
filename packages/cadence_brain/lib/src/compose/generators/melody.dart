// Melody generator: motif-based, singable lines — a rhythmic-intervallic
// cell that is developed by sequence, inversion, fragmentation and
// call-response, anchored to chord tones on strong beats and snapped to the
// key scale. This is the "composer's ear" of the brain, as code.
library;

import '../../knowledge/instruments.dart';
import '../../knowledge/styles.dart';
import '../../knowledge/theory.dart';
import '../rng.dart';
import '../planner.dart';
import 'drums.dart' show GeneratedNote;

/// Rhythmic cells (in beats within one 2-beat or 4-beat phrase half).
const _phraseRhythms = [
  [0.0, 1.0, 2.0, 3.0],
  [0.0, 0.5, 1.5, 2.0, 3.0],
  [0.0, 1.0, 1.5, 3.0],
  [0.0, 2.0, 2.5, 3.0],
  [0.0, 0.75, 1.5, 2.0, 3.0],
  [0.0, 1.0, 2.0],
  [0.0, 1.5, 2.0, 3.0, 3.5],
];

/// Contour archetypes as scale-degree movements per note slot.
List<int> _contourSteps(String archetype, int slots, Rng rng) {
  final steps = <int>[];
  switch (archetype) {
    case 'rising':
      for (var i = 0; i < slots; i++) {
        steps.add(i.isEven ? 1 : 0);
      }
      break;
    case 'falling':
      for (var i = 0; i < slots; i++) {
        steps.add(i.isEven ? -1 : 0);
      }
      break;
    case 'arch':
      final half = slots ~/ 2;
      for (var i = 0; i < slots; i++) {
        steps.add(i < half ? 1 : -1);
      }
      break;
    case 'riff':
      for (var i = 0; i < slots; i++) {
        steps.add(switch (i % 4) { 0 => 0, 1 => 1, 2 => 0, _ => -1 });
      }
      break;
    case 'call':
      for (var i = 0; i < slots; i++) {
        steps.add(switch (i % 4) { 0 => 2, 1 => -1, 2 => 1, _ => -2 });
      }
      break;
    default:
      for (var i = 0; i < slots; i++) {
        steps.add(rng.chance(0.5) ? 1 : -1);
      }
  }
  return steps;
}

List<GeneratedNote> generateMelody(PlannedSection section, CompositionPlan plan, Rng rng) {
  final notes = <GeneratedNote>[];
  if (!section.roles.contains(InstrumentRole.melody)) return notes;
  final melodyStyle = plan.style.melodyStyle;
  final scale = scalePitchClasses(plan.key.tonicPc, plan.key.triadBasis);
  final archetype = rng.pick(melodyStyle.contours);

  // Motif rhythm for the whole section (developed per phrase).
  final motifRhythm = List<double>.of(rng.pick(_phraseRhythms));
  // Density thins or thickens the cell.
  if (melodyStyle.density < 0.4 && motifRhythm.length > 2) {
    motifRhythm.removeLast();
  }
  if (melodyStyle.density > 0.6 && rng.chance(0.5) && motifRhythm.last < 3.5) {
    motifRhythm.add(3.5);
  }

  // Walking degree pointer: starts on a chord tone degree of the section's
  // first chord, stays inside the scale, snaps on strong beats.
  var degree = _degreeOfNearestChordTone(section.chords.first, plan.key, melodyStyle);

  for (var phrase = 0; phrase < (section.bars * 2).floor(); phrase++) {
    final phraseBase = phrase * 2.0;
    final chord = section.chords[(phraseBase ~/ 4).clamp(0, section.chords.length - 1).toInt()];
    final isStrongPhrase = phrase % 4 == 0;
    final isAnswer = phrase.isOdd; // call-response: answer phrases rest more

    final rhythm = List<double>.of(motifRhythm);
    // Development: sequence transposes, answers fragment.
    if (phrase % 2 == 1 && rng.chance(0.5 + plan.style.melodyStyle.syncopation * 0.3)) {
      rhythm.removeLast();
    }

    final steps = _contourSteps(archetype, rhythm.length, rng);
    final sequenceShift = isStrongPhrase ? 0 : rng.pick(const [0, 0, 1, -1, 2]);

    for (var i = 0; i < rhythm.length; i++) {
      final onset = phraseBase + rhythm[i];
      final strongBeat = (rhythm[i] % 1.0) == 0;
      // Move by contour, biased to steps (singable).
      degree += steps[i] + (rng.chance(0.25) ? rng.pick(const [1, -1]) : 0);
      degree = degree.clamp(-7, 14);

      var pitch = _pitchForDegree(plan.key, degree, melodyStyle.lowMidi, melodyStyle.highMidi);
      // Chord-tone anchoring on strong beats; scale snap everywhere.
      if (strongBeat && !chord.containsPitch(pitch)) {
        pitch = _nearestChordTone(pitch, chord, scale);
      }
      if (!scale.contains(pitchClass(pitch))) {
        pitch = snapPitchToScale(pitch, plan.key.tonicPc, plan.key.triadBasis);
      }

      // Phrase ends breathe: shorten toward the last note, resolve down.
      final isPhraseEnd = i == rhythm.length - 1;
      final length = isPhraseEnd
          ? (isAnswer ? 1.0 : 0.75)
          : 0.45 + rng.jitter(0.05);

      final nextOnset = i + 1 < rhythm.length ? phraseBase + rhythm[i + 1] : phraseBase + 2.0;
      final safeLength = (nextOnset - onset - 0.02).clamp(0.15, length);

      final velocity = (0.7 + (isStrongPhrase ? 0.05 : 0) + (i == 0 ? 0.05 : 0) + rng.jitter(0.06))
          .clamp(0.4, 0.95);

      notes.add(GeneratedNote(
        pitch: pitch,
        startBeat: onset + sequenceShift * 0.0, // sequence shifts pitch, not time
        lengthBeats: safeLength,
        velocity: velocity,
      ));
    }
  }

  return _resolveOverlaps(_dedupeSort(notes));
}

int _degreeOfNearestChordTone(Chord chord, Key key, MelodyStyle style) {
  final scale = scalePitchClasses(key.tonicPc, key.triadBasis);
  for (var pitch = style.lowMidi; pitch <= style.highMidi; pitch++) {
    if (chord.containsPitch(pitch) && scale.contains(pitchClass(pitch))) {
      // Convert pitch to a scale degree relative to the tonic.
      return ((pitch - key.tonicPc) ~/ 1) % 7 + ((pitch - key.tonicPc) ~/ 12) * 7;
    }
  }
  return 0;
}

/// Scale degree (diatonic index, may span octaves) -> MIDI pitch in window.
int _pitchForDegree(Key key, int degree, int low, int high) {
  final intervals = scaleIntervals(key.triadBasis);
  final octave = degree >= 0 ? degree ~/ intervals.length : (degree + 1) ~/ intervals.length - 1;
  final index = degree - octave * intervals.length;
  final semis = key.tonicPc + intervals[index] + octave * 12;
  var pitch = semis + 60;
  // Fold into the comfortable window.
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
