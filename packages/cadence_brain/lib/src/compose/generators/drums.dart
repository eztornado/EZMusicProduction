// Drum generator: expands style patterns across a section, adds crashes on
// section starts, fills on section ends, swing and humanization — always on
// the General MIDI drum map the app's drum instruments understand.
library;

import '../../knowledge/instruments.dart';
import '../../knowledge/styles.dart';
import '../../knowledge/theory.dart';
import '../rng.dart';
import '../planner.dart';

/// Generates the drum notes for one section (section-relative beats).
List<GeneratedNote> generateDrums(PlannedSection section, CompositionPlan plan, Rng rng) {
  final style = plan.style;
  final notes = <GeneratedNote>[];
  final bpb = 4.0;
  final active = section.roles.contains(InstrumentRole.drums);
  if (!active) return notes;

  // A base groove per section; vary every other bar for life. Learned
  // preferences bias which grooves are picked.
  final learned = plan.learned;
  double weightOf(DrumPattern p) =>
      p.weight * (learned?.drumWeight(p.id) ?? 1.0);
  final pattern = rng.pickWeighted(style.drumPatterns, weightOf) ??
      style.drumPatterns.first;
  final fillAtEnd = sectionEndsWithFill(section.section.kind);
  final crashAtStart = sectionStartsWithCrash(section.section.kind) && section.intensity >= 0.5;

  for (var bar = 0; bar < section.bars; bar++) {
    final isLastBar = bar == section.bars - 1;
    final activePattern = bar.isOdd && style.drumPatterns.length > 1
        ? rng.pickWeighted(style.drumPatterns, weightOf) ?? pattern
        : pattern;

    if (isLastBar && fillAtEnd && section.intensity >= 0.4) {
      notes.addAll(_fillBar(bar, bpb, plan, rng));
      continue;
    }

    activePattern.hits.forEach((drum, steps) {
      final accent = activePattern.accents[drum] ?? _defaultAccent(drum);
      for (final step in steps) {
        var onset = bar * bpb + step * 0.25;
        // Drop some hats in low-intensity sections to keep space.
        if (section.intensity < 0.35 &&
            drum != Drum.kick &&
            drum != Drum.snare &&
            rng.chance(0.4)) {
          continue;
        }
        final velocity = Rng.clamp01(
          accent + rng.jitter(0.05 + style.humanize * 0.08),
        );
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
      velocity: 0.75 + rng.jitter(0.05),
    ));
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

double _defaultAccent(int drum) => switch (drum) {
      Drum.kick => 0.95,
      Drum.snare => 0.85,
      Drum.clap => 0.8,
      Drum.sideStick => 0.6,
      Drum.closedHat => 0.45,
      Drum.pedalHat => 0.4,
      Drum.openHat => 0.6,
      Drum.crash => 0.75,
      Drum.ride => 0.5,
      _ => 0.5,
    };

/// The last bar of a section: keep the downbeat, then a rising snare/tom
/// ramp into the next section.
List<GeneratedNote> _fillBar(int bar, double bpb, CompositionPlan plan, Rng rng) {
  final notes = <GeneratedNote>[];
  final base = bar * bpb;
  notes.add(GeneratedNote(pitch: Drum.kick, startBeat: base, lengthBeats: 0.25, velocity: 0.95));
  if (plan.style.id == 'rock' || plan.style.id == 'pop' || plan.style.id == 'funk') {
    notes.add(GeneratedNote(pitch: Drum.kick, startBeat: base + 2, lengthBeats: 0.25, velocity: 0.9));
  }
  final ramp = plan.style.id == 'cinematic'
      ? [Drum.lowFloorTom, Drum.lowTom, Drum.highTom]
      : [Drum.snare, Drum.snare, Drum.snare];
  // 8th, then 16ths rising to the bar line.
  final onsets = [base + 2.0, base + 3.0, base + 3.25, base + 3.5, base + 3.75];
  for (var i = 0; i < onsets.length; i++) {
    notes.add(GeneratedNote(
      pitch: i < 2 ? ramp.first : ramp[1 + (i % 2)],
      startBeat: onsets[i],
      lengthBeats: 0.25,
      velocity: 0.5 + i * 0.1,
    ));
  }
  return notes;
}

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
