// Bass generator: style-aware low end that follows the harmonic plan —
// always chord tones (root / fifth / octave), never mud in the low register.
library;

import '../../knowledge/instruments.dart';
import '../rng.dart';
import '../planner.dart';
import 'drums.dart' show GeneratedNote;

List<GeneratedNote> generateBass(PlannedSection section, CompositionPlan plan, Rng rng) {
  final notes = <GeneratedNote>[];
  if (!section.roles.contains(InstrumentRole.bass)) return notes;
  final bassStyle = plan.style.bassStyle;
  final profile = plan.casting[InstrumentRole.bass]?.profile;
  final low = profile?.sweetLow ?? bassStyle.lowMidi;
  final high = profile?.highMidi ?? bassStyle.highMidi;

  for (var bar = 0; bar < section.bars; bar++) {
    final chord = section.chords[bar];
    final base = bar * 4.0;
    final root = _bassPitch(chord.rootPc, low, high);
    final fifth = _bassPitch((chord.rootPc + 7) % 12, low, high);
    final octave = _bassPitch(chord.rootPc, low + 12, high + 12 < 64 ? high : high);

    switch (bassStyle.kind) {
      case 'offbeat8':
        // House: steady offbeat eighths.
        for (final onset in const [0.5, 1.5, 2.5, 3.5]) {
          notes.add(_note(root, base + onset, 0.4, 0.85, rng, plan));
        }
        break;
      case 'sub808':
        // Trap/reggaetón: long notes, syncopated entries, occasional slide.
        final entries = section.intensity > 0.6
            ? const [0.0, 1.5, 2.5]
            : const [0.0, 2.5];
        for (var i = 0; i < entries.length; i++) {
          final isLast = i == entries.length - 1;
          final pitch = i == 0 ? root : (rng.chance(0.3) ? octave : root);
          notes.add(_note(
            pitch,
            base + entries[i],
            isLast ? 1.25 : 1.4,
            isLast ? 0.9 : 1.0,
            rng,
            plan,
          ));
        }
        break;
      case 'syncopated16':
        // Funk/RnB: syncopated 16th pockets on root/fifth/octave.
        const grid = [0.0, 0.75, 1.5, 2.25, 3.0, 3.5];
        for (var i = 0; i < grid.length; i++) {
          if (i > 0 && rng.chance(1 - bassStyle.density)) continue;
          final pitch = switch (i % 3) {
            0 => root,
            1 => octave,
            _ => fifth,
          };
          notes.add(_note(pitch, base + grid[i], 0.45, i == 0 ? 1.0 : 0.8, rng, plan));
        }
        break;
      case 'tumbao':
        // Latin: anticipated "and of 2" and "4", classic montanté.
        notes.add(_note(root, base + 1.5, 0.7, 0.9, rng, plan));
        notes.add(_note(fifth, base + 3.0, 0.45, 0.85, rng, plan));
        notes.add(_note(root, base + 3.5, 0.5, 0.95, rng, plan));
        break;
      case 'longNotes':
        // Cinematic pedal: one strong note per chord.
        notes.add(_note(root, base, 3.9, 0.9, rng, plan));
        break;
      case 'roots8ths':
      default:
        // Pop/rock/folk: eighth-note roots with fifth pickups.
        const onsets = [0.0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5];
        for (var i = 0; i < onsets.length; i++) {
          if (i > 0 && rng.chance(1 - bassStyle.density)) continue;
          final isPickup = onsets[i] == 3.5 && rng.chance(0.35);
          notes.add(_note(
            isPickup ? fifth : root,
            base + onsets[i],
            bassStyle.noteLengthBeats.clamp(0.3, 1.0),
            i == 0 ? 0.95 : 0.75,
            rng,
            plan,
          ));
        }
        break;
    }
  }
  return _dedupe(notes);
}

int _bassPitch(int pc, int low, int high) {
  var pitch = pc;
  while (pitch < low) {
    pitch += 12;
  }
  while (pitch > high) {
    pitch -= 12;
  }
  return pitch;
}

GeneratedNote _note(int pitch, double start, double length, double velocity, Rng rng, CompositionPlan plan) {
  return GeneratedNote(
    pitch: pitch,
    startBeat: start,
    lengthBeats: length,
    velocity: Rng.clamp01(velocity + rng.jitter(0.04 * plan.style.humanize)),
  );
}

/// Removes exact duplicates (same pitch and start). Overlapping same-pitch
/// notes are legitimate re-articulations only when separated, so legitimate
/// eighth-note repeats survive; true overlaps get truncated to the onset of
/// the next note (sustained, not lost).
List<GeneratedNote> _dedupe(List<GeneratedNote> notes) {
  final sorted = List<GeneratedNote>.of(notes)
    ..sort((a, b) => a.startBeat.compareTo(b.startBeat));
  final out = <GeneratedNote>[];
  for (final note in sorted) {
    // Exact duplicate (same pitch and onset): drop.
    final exact = out.indexWhere((n) =>
        n.pitch == note.pitch && (n.startBeat - note.startBeat).abs() < 1e-6);
    if (exact >= 0) continue;
    // Same pitch overlapping the previous one: truncate the previous so the
    // re-articulation is preserved (both notes survive).
    final prevIndex = out.indexWhere((n) =>
        n.pitch == note.pitch && n.startBeat < note.startBeat && n.endBeat > note.startBeat + 1e-6);
    if (prevIndex >= 0) {
      final prev = out[prevIndex];
      out[prevIndex] = GeneratedNote(
        pitch: prev.pitch,
        startBeat: prev.startBeat,
        lengthBeats: (note.startBeat - prev.startBeat - 0.02).clamp(0.05, 8),
        velocity: prev.velocity,
      );
    }
    out.add(note);
  }
  return out;
}
