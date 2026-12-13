// Drum generator: renders hand-written multi-bar grooves with musical
// dynamics — accent structure from the groove, phrase crescendo toward the
// next section, intensity-driven velocity, per-style section-end fills,
// swing on the hat family. One groove per section (never mixed bar-by-bar).
library;

import '../../knowledge/instruments.dart';
import '../../knowledge/theory.dart';
import '../../knowledge/styles.dart';
import '../rng.dart';
import '../planner.dart';

/// Generates the drum notes for one section (section-relative beats).
List<GeneratedNote> generateDrums(PlannedSection section, CompositionPlan plan, Rng rng) {
  final notes = <GeneratedNote>[];
  final style = plan.style;
  if (!section.roles.contains(InstrumentRole.drums)) return notes;

  final learned = plan.learned;
  double weightOf(DrumPattern p) => p.weight * (learned?.drumWeight(p.id) ?? 1.0);
  final groove = rng.pickWeighted(style.drumPatterns, weightOf) ?? style.drumPatterns.first;

  final hasFill = sectionEndsWithFill(section.section.kind) && section.intensity >= 0.4;
  final crashAtStart = sectionStartsWithCrash(section.section.kind) && section.intensity >= 0.5;

  final bars = section.bars;
  for (var bar = 0; bar < bars; bar++) {
    // This bar renders ONLY its slice of the groove: a 2-bar groove over an
    // 8-bar section repeats every 2 bars — never re-emitted whole per bar
    // (that duplicated hits and ran past the section).
    final grooveBar = bar % groove.bars;
    final grooveStepBase = grooveBar * 16;
    final sectionStepBase = bar * 16;
    final isLastBar = bar == bars - 1;
    final useFill = isLastBar && hasFill;

    // Intensity curve: sparse sections start softer and open up across the
    // section; dense sections stay at full power from the first bar.
    final ramp = switch (section.section.kind) {
      'build' || 'development' || 'preChorus' => 0.25,
      'intro' || 'breakdown' => 0.15,
      _ => 0.05,
    };
    final barIntensity = (section.intensity + ramp * (bar / bars)).clamp(0.05, 1.0);
    // Dynamic floor: quieter sections play softer overall.
    final dynamicScale = (0.55 + 0.45 * barIntensity).clamp(0.4, 1.0);
    // Phrase crescendo into the section end.
    final crescendo = 1.0 + 0.12 * (bar / bars);

    groove.hits.forEach((drum, steps) {
      // Low-intensity sections thin out hats/percussion but keep the backbeat.
      final isBackbeat = drum == Drum.kick || drum == Drum.snare || drum == Drum.clap;
      if (barIntensity < 0.35 && !isBackbeat && drum != Drum.crash && rng.chance(0.45)) {
        return;
      }
      if (useFill && drum != Drum.kick && drum != Drum.crash && drum != Drum.closedHat) {
        return; // the fill replaces most of the last bar
      }
      for (final step in steps) {
        if (step < grooveStepBase || step >= grooveStepBase + 16) continue;
        final stepInBar = step - grooveStepBase;
        // Fills keep the snare/tom ramp; skip groove hits that collide.
        if (useFill && stepInBar >= 12 && drum != Drum.kick) continue;

        final onset = sectionStepBase + stepInBar * 0.25;
        final velocity = groove.velocityFor(drum, step) *
            dynamicScale *
            crescendo *
            (1 + rng.jitter(0.04 + style.humanize * 0.05));
        notes.add(GeneratedNote(
          pitch: drum,
          startBeat: onset,
          lengthBeats: drum == Drum.kick && style.id == 'trap' ? 1.0 : 0.25,
          velocity: velocity.clamp(0.15, 1.0),
        ));
      }
    });
  }

  if (crashAtStart) {
    notes.add(GeneratedNote(
      pitch: Drum.crash,
      startBeat: 0,
      lengthBeats: 1,
      velocity: (0.75 * (0.6 + 0.4 * section.intensity)).clamp(0.3, 0.9),
    ));
  }

  // Section-end fill: replaces the tail of the last bar with a rising
  // gesture that leads into the next section.
  if (hasFill) {
    notes.addAll(styleFill(section, plan, rng));
  }

  return swingHatFamily(notes, style.swing);
}

/// Delays odd 8th positions of the hat/percussion family by the style's
/// swing amount. Kick/snare stay on the grid so the groove keeps its anchor.
List<GeneratedNote> swingHatFamily(List<GeneratedNote> notes, double swing) {
  if (swing <= 0) return notes;
  final ratio = 0.5 + swing * 0.2;
  return notes.map((note) {
    final isHat = note.pitch == Drum.closedHat ||
        note.pitch == Drum.openHat ||
        note.pitch == Drum.pedalHat ||
        note.pitch == Drum.shaker ||
        note.pitch == Drum.maracas;
    if (!isHat) return note;
    final swung = applySwing([note.startBeat], grid: 0.5, ratio: ratio);
    return GeneratedNote(
      pitch: note.pitch,
      startBeat: swung.first,
      lengthBeats: note.lengthBeats,
      velocity: note.velocity,
    );
  }).toList();
}

/// Section-end fill for the current style, replacing the last bar's tail
/// (steps 12..15 of the final bar) with a rising, style-appropriate gesture.
/// Returns notes in ABSOLUTE section beats for the final bar.
List<GeneratedNote> styleFill(PlannedSection section, CompositionPlan plan, Rng rng) {
  final notes = <GeneratedNote>[];
  final base = (section.bars - 1) * 16.0;
  GeneratedNote rising(int pitch, int i) => GeneratedNote(
        pitch: pitch,
        startBeat: base + _fillSteps[i],
        lengthBeats: 0.25,
        velocity: (0.55 + i * 0.1).clamp(0.3, 0.95),
      );
  switch (plan.style.id) {
    case 'cinematic':
      const toms = [Drum.lowFloorTom, Drum.lowTom, Drum.highTom];
      for (var i = 0; i < _fillSteps.length; i++) {
        notes.add(GeneratedNote(
          pitch: toms[i % 3],
          startBeat: base + _fillSteps[i],
          lengthBeats: 0.25,
          velocity: 0.6 + i * 0.08,
        ));
      }
      break;
    case 'latin':
      for (var i = 0; i < _fillSteps.length; i++) {
        notes.add(GeneratedNote(
          pitch: i.isEven ? Drum.congaLo : Drum.congaHi,
          startBeat: base + _fillSteps[i],
          lengthBeats: 0.25,
          velocity: 0.6 + i * 0.07,
        ));
      }
      break;
    case 'lofi':
    case 'rnb':
      for (var i = 0; i < 4; i++) {
        notes.add(GeneratedNote(
          pitch: Drum.closedHat,
          startBeat: base + 3.0 + i * 0.25,
          lengthBeats: 0.25,
          velocity: 0.4 + i * 0.08,
        ));
      }
      break;
    default:
      for (var i = 0; i < _fillSteps.length; i++) {
        notes.add(rising(Drum.snare, i));
      }
  }
  return notes;
}

const _fillSteps = [3.0, 3.25, 3.5, 3.75]; // beats within the last bar

// ---------------------------------------------------------------------------
// Shared note container for all generators (section-relative beats)
// ---------------------------------------------------------------------------

class GeneratedNote {
  const GeneratedNote({
    required this.pitch,
    required this.startBeat,
    required this.lengthBeats,
    required this.velocity,
  });
  final int pitch;
  final double startBeat;
  final double lengthBeats;
  final double velocity;

  double get endBeat => startBeat + lengthBeats;
}
