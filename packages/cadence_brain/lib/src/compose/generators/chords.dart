// Chords/arps/pads generator: voicings with voice leading between bars and
// rhythm figures per style — sustained pads, pushy pop eighths, offbeat
// stabs, motor arps, montuno, cinematic swells. Chord tones only.
library;

import '../../knowledge/instruments.dart';
import '../../knowledge/theory.dart';
import '../rng.dart';
import '../planner.dart';
import 'drums.dart' show GeneratedNote;

List<GeneratedNote> generateChords(
  PlannedSection section,
  CompositionPlan plan,
  Rng rng, {
  InstrumentRole role = InstrumentRole.chords,
}) {
  final notes = <GeneratedNote>[];
  if (!section.roles.contains(role)) return notes;
  final isPadRole = role == InstrumentRole.pad;
  final isArpRole = role == InstrumentRole.arp;
  final styleKind = isArpRole
      ? (plan.style.id == 'synthwave' || plan.style.id == 'edm' ? 'arp16' : 'arp8')
      : isPadRole
          ? 'sustain'
          : plan.style.chordStyle.kind;
  final voiceRole = isArpRole ? InstrumentRole.arp : (isPadRole ? InstrumentRole.pad : InstrumentRole.chords);
  final profile = plan.casting[voiceRole]?.profile;
  final low = (profile?.sweetLow ?? 55);
  final high = (profile?.sweetHigh ?? 84);
  final voices = isPadRole ? (plan.style.chordStyle.voices + 1) : plan.style.chordStyle.voices;

  List<int> previous = const [];
  for (var bar = 0; bar < section.bars; bar++) {
    final chord = section.chords[bar];
    final base = bar * 4.0;
    final voicing = voiceChord(
      chord,
      lowMidi: low,
      highMidi: high,
      voices: voices,
      previous: previous.isEmpty ? null : previous,
    );
    previous = voicing;

    switch (styleKind) {
      case 'stabs':
        const hits = [0.5, 1.5, 3.0, 3.5];
        for (final onset in hits) {
          if (section.intensity < 0.4 && onset != 0.5 && rng.chance(0.5)) continue;
          _chordHit(notes, voicing, base + onset, 0.28, onset == 0.5 ? 0.85 : 0.7, rng, plan);
        }
        break;
      case 'arp16':
      case 'arp8':
        final step = styleKind == 'arp16' ? 0.25 : 0.5;
        final length = styleKind == 'arp16' ? 0.22 : 0.45;
        final cycle = _arpCycle(chord, voicing, plan.style.chordStyle.arpUp);
        var i = 0;
        for (var onset = 0.0; onset < 4.0 - 1e-6; onset += step, i++) {
          notes.add(GeneratedNote(
            pitch: cycle[i % cycle.length],
            startBeat: base + onset,
            lengthBeats: length,
            velocity: Rng.clamp01(0.6 + rng.jitter(0.08)),
          ));
        }
        break;
      case 'montuno':
        // Guajeo aligned with the 3-2 clave.
        const onsets = [0.0, 1.5, 2.0, 3.0, 3.5];
        for (final onset in onsets) {
          _chordHit(notes, voicing, base + onset, 0.3, onset == 0.0 ? 0.85 : 0.7, rng, plan);
        }
        break;
      case 'swells':
        // Cinematic: two half-bar swells with a velocity arch.
        _chordHit(notes, voicing, base, 2.0, 0.6, rng, plan);
        _chordHit(notes, voicing, base + 2, 2.0, 0.75, rng, plan);
        break;
      case 'sustain':
        // Pads/ballads: one held chord per bar.
        _chordHit(notes, voicing, base, 3.9, 0.65, rng, plan);
        break;
      case 'rhythmic8ths':
      default:
        // Pop keys: pushes on 1, 2, 3 and a light 8th pickup.
        const onsets = [0.0, 1.0, 2.0, 2.5, 3.0];
        for (final onset in onsets) {
          if (onset == 2.5 && rng.chance(1 - plan.style.chordStyle.density)) continue;
          _chordHit(notes, voicing, base + onset, 0.55, onset == 0.0 ? 0.85 : 0.65, rng, plan);
        }
        break;
    }
  }
  return notes;
}

void _chordHit(
  List<GeneratedNote> notes,
  List<int> voicing,
  double start,
  double length,
  double velocity,
  Rng rng,
  CompositionPlan plan,
) {
  for (final pitch in voicing) {
    notes.add(GeneratedNote(
      pitch: pitch,
      startBeat: start,
      lengthBeats: length,
      velocity: Rng.clamp01(velocity + rng.jitter(0.05)),
    ));
  }
}

/// Ascending chord-tone cycle for arpeggios (root, 5th, 3rd, octave…).
List<int> _arpCycle(Chord chord, List<int> voicing, bool up) {
  final pcs = chord.pitchClasses.toList();
  final cycle = <int>[];
  // Walk voicing pitches in order (already chord tones in register), then
  // append the root an octave up for sparkle.
  final ordered = up ? voicing : voicing.reversed.toList();
  cycle.addAll(ordered);
  if (voicing.isNotEmpty) cycle.add(voicing.first + 12);
  // Guard against empty voicing.
  if (cycle.isEmpty) {
    final root = 60 + pcs.first;
    cycle.addAll([root, root + 4, root + 7]);
  }
  return cycle;
}

/// Texture tracks: sparse sparkle notes high in the register (cinematic
/// shimmers, ambient layers).
List<GeneratedNote> generateTexture(PlannedSection section, CompositionPlan plan, Rng rng) {
  final notes = <GeneratedNote>[];
  if (!section.roles.contains(InstrumentRole.texture)) {
    return notes;
  }
  for (var bar = 0; bar < section.bars; bar++) {
    if (!rng.chance(0.5)) continue;
    final chord = section.chords[bar];
    final tone = chord.pitchClasses.first;
    notes.add(GeneratedNote(
      pitch: 84 + tone % 5 * 2,
      startBeat: bar * 4.0 + rng.pick([0.0, 2.0]),
      lengthBeats: 2,
      velocity: 0.4 + rng.jitter(0.05),
    ));
  }
  return notes;
}

/// FX tracks: one riser/sweep per section start — a different layer than
/// the texture sparkles, not a copy of them.
List<GeneratedNote> generateFx(PlannedSection section, CompositionPlan plan, Rng rng) {
  final notes = <GeneratedNote>[];
  if (!section.roles.contains(InstrumentRole.fx)) {
    return notes;
  }
  notes.add(GeneratedNote(
    pitch: rng.pick([72, 79, 84]),
    startBeat: 0,
    lengthBeats: (section.bars * 4.0 * 0.75).clamp(1.0, 16),
    velocity: 0.45,
  ));
  return notes;
}
