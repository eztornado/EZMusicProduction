// Musical analysis over a ProjectState: key, per-bar chords, density,
// register and role coverage. This is how the brain "listens" to what is
// already in the timeline before composing, extending or fixing.
//
// Ported in spirit from the engine's analysis (ai_generation.cpp): duration
// weighting for key detection, bass emphasis, bar-wise chord scoring — but
// pure Dart and reusable outside the engine.
library;

import '../knowledge/instruments.dart';
import '../knowledge/theory.dart';
import 'plan.dart';
import 'project_state.dart';

class AnalysisResult {
  AnalysisResult({
    required this.key,
    required this.detected,
    required this.chordSpans,
    required this.densityPerBar,
    required this.medianPitch,
    required this.lowestPitch,
    required this.highestPitch,
    required this.lastMaterialBeat,
    required this.totalNotes,
    required this.roleCoverage,
  });

  /// Effective key: the provided/project key when present, else detected.
  final DetectedKey key;

  /// Raw detection over the material, for disagreement diagnostics.
  final DetectedKey detected;

  /// True when the material suggests a different tonic OR mode than [key].
  bool get keyDisagrees => detected.key != key.key;

  final List<ChordSpan> chordSpans;
  final List<double> densityPerBar; // notes per bar index
  final int medianPitch;
  final int lowestPitch;
  final int highestPitch;
  final double lastMaterialBeat;
  final int totalNotes;
  final Map<String, double> roleCoverage; // role -> covered beats

  /// Roman-numeral progression of the analyzed chords, e.g. `i-VI-III-VII`.
  String progressionRoman(Key key) {
    if (chordSpans.isEmpty) return '';
    final out = <String>[];
    Chord? previous;
    for (final span in chordSpans) {
      if (span.chord == previous) continue;
      previous = span.chord;
      out.add(chordToRoman(span.chord, key));
    }
    return out.join('-');
  }
}

/// Analyzes all MIDI material in the project.
AnalysisResult analyzeProject(ProjectState project, {double beatsPerBar = 4}) {
  final bpb = project.beatsPerBar;
  final notes = <NoteState>[];
  final roleNotes = <String, List<NoteState>>{};
  var totalNotes = 0;

  for (final track in project.tracks) {
    if (!track.isMidi) continue;
    final abs = track.absoluteNotes();
    totalNotes += abs.length;
    notes.addAll(abs);
    final role = _roleOfTrack(track);
    (roleNotes[role] ??= []).addAll(abs);
  }

  if (notes.isEmpty) {
    return AnalysisResult(
      key: DetectedKey(project.key ?? const Key(0, ScaleMode.major), 0),
      detected: const DetectedKey(Key(0, ScaleMode.major), 0),
      chordSpans: project.chordSpans,
      densityPerBar: const [],
      medianPitch: 60,
      lowestPitch: 60,
      highestPitch: 60,
      lastMaterialBeat: 0,
      totalNotes: 0,
      roleCoverage: const {},
    );
  }

  // Key detection: duration weights, bass and downbeat emphasis.
  final weights = <int, double>{};
  var lastBeat = 0.0;
  var lowest = 127;
  var highest = 0;
  for (final note in notes) {
    var w = note.lengthBeats;
    if (note.pitch < 48) w *= 1.4; // bass emphasis, like the engine
    final inBar = note.startBeat % bpb;
    if (inBar < 0.01) w *= 1.35; // downbeat emphasis
    weights[pitchClass(note.pitch)] = (weights[pitchClass(note.pitch)] ?? 0) + w;
    lastBeat = note.endBeat > lastBeat ? note.endBeat : lastBeat;
    if (note.pitch < lowest) lowest = note.pitch;
    if (note.pitch > highest) highest = note.pitch;
  }
  final detected = detectKey(weights);
  // The project key (already computed by the engine, possibly from audio
  // chroma) is authoritative; detection fills the void and flags disagreement.
  final key = project.key ?? detected.key;

  // Chord extraction per bar (one pass bucketing, then per-bar scoring).
  final spanBars = (lastBeat / bpb).ceil();
  final barWeights = _weightsPerBar(
    notes
        .map((n) => (startBeat: n.startBeat, endBeat: n.endBeat, pitch: n.pitch)),
    spanBars,
    bpb,
  );
  final chordSpans = <ChordSpan>[];
  Chord? previous;
  for (var bar = 0; bar < spanBars; bar++) {
    final chord = _chordForBar(barWeights[bar]) ?? previous;
    previous = chord;
    if (chord != null) {
      chordSpans.add(ChordSpan(
        bar: bar,
        startBeat: bar * bpb,
        lengthBeats: bpb,
        chord: chord,
      ));
    }
  }

  // Density per bar (from the same buckets: onsets counted once per bar).
  final density = List<double>.filled(spanBars, 0);
  for (final note in notes) {
    final bar = (note.startBeat / bpb).floor();
    if (bar >= 0 && bar < spanBars) density[bar] += 1;
  }

  // Median pitch.
  final pitches = notes.map((n) => n.pitch).toList()..sort();
  final median = pitches[pitches.length ~/ 2];

  // Role coverage in beats.
  final coverage = <String, double>{};
  roleNotes.forEach((role, list) {
    var covered = 0.0;
    for (final note in list) {
      covered += note.lengthBeats.clamp(0, bpb * 2);
    }
    coverage[role] = covered;
  });

  return AnalysisResult(
    key: DetectedKey(key, detected.confidence),
    detected: detected,
    chordSpans: chordSpans,
    densityPerBar: density,
    medianPitch: median,
    lowestPitch: lowest,
    highestPitch: highest,
    lastMaterialBeat: lastBeat,
    totalNotes: totalNotes,
    roleCoverage: coverage,
  );
}

/// Analyzes a set of planned notes (e.g. a candidate plan before applying).
AnalysisResult analyzePlannedNotes(
  List<PlannedNote> notes, {
  required Key? knownKey,
  double beatsPerBar = 4,
  Map<String, List<PlannedNote>>? notesByRole,
}) {
  if (notes.isEmpty) {
    return AnalysisResult(
      key: DetectedKey(knownKey ?? const Key(0, ScaleMode.major), 0),
      detected: const DetectedKey(Key(0, ScaleMode.major), 0),
      chordSpans: [],
      densityPerBar: [],
      medianPitch: 60,
      lowestPitch: 60,
      highestPitch: 60,
      lastMaterialBeat: 0,
      totalNotes: 0,
      roleCoverage: {},
    );
  }
  final weights = <int, double>{};
  var lastBeat = 0.0;
  var lowest = 127;
  var highest = 0;
  for (final note in notes) {
    var w = note.lengthBeats;
    if (note.pitch < 48) w *= 1.4;
    if (note.startBeat % beatsPerBar < 0.01) w *= 1.35;
    final pc = pitchClass(note.pitch);
    weights[pc] = (weights[pc] ?? 0) + w;
    lastBeat = note.endBeat > lastBeat ? note.endBeat : lastBeat;
    if (note.pitch < lowest) lowest = note.pitch;
    if (note.pitch > highest) highest = note.pitch;
  }
  final detected = detectKey(weights);
  final key = knownKey ?? detected.key;

  final spanBars = (lastBeat / beatsPerBar).ceil();
  final barWeights = _weightsPerBar(
    notes.map((n) =>
        (startBeat: n.startBeat, endBeat: n.endBeat, pitch: n.pitch)),
    spanBars,
    beatsPerBar,
  );
  final chordSpans = <ChordSpan>[];
  Chord? previous;
  for (var bar = 0; bar < spanBars; bar++) {
    final chord = _chordForBar(barWeights[bar]) ?? previous;
    previous = chord;
    if (chord != null) {
      chordSpans.add(ChordSpan(bar: bar, startBeat: bar * beatsPerBar, lengthBeats: beatsPerBar, chord: chord));
    }
  }
  final density = List<double>.filled(spanBars, 0);
  for (final note in notes) {
    final bar = (note.startBeat / beatsPerBar).floor();
    if (bar >= 0 && bar < spanBars) density[bar] += 1;
  }
  final pitches = notes.map((n) => n.pitch).toList()..sort();
  final coverage = <String, double>{};
  notesByRole?.forEach((role, list) {
    coverage[role] = list.fold(0.0, (sum, n) => sum + n.lengthBeats);
  });

  return AnalysisResult(
    key: DetectedKey(key, detected.confidence),
    detected: detected,
    chordSpans: chordSpans,
    densityPerBar: density,
    medianPitch: pitches[pitches.length ~/ 2],
    lowestPitch: lowest,
    highestPitch: highest,
    lastMaterialBeat: lastBeat,
    totalNotes: notes.length,
    roleCoverage: coverage,
  );
}

// ---------------------------------------------------------------------------
// internals
// ---------------------------------------------------------------------------

String _roleOfTrack(TrackState track) {
  if (track.role.isNotEmpty) return track.role;
  final resolved = resolveInstrumentToken(
    track.instrument.isNotEmpty ? track.instrument : track.name,
  );
  final roleName = switch (resolved?.profile.role) {
    InstrumentRole.drums => 'drums',
    InstrumentRole.bass => 'bass',
    InstrumentRole.chords => 'chords',
    InstrumentRole.melody => 'melody',
    InstrumentRole.pad => 'pad',
    InstrumentRole.arp => 'arp',
    InstrumentRole.texture => 'texture',
    InstrumentRole.strings => 'strings',
    InstrumentRole.brass => 'brass',
    InstrumentRole.woodwinds => 'woodwinds',
    InstrumentRole.percussion => 'percussion',
    _ => 'other',
  };
  return roleName;
}

/// Root + quality scoring per bar: the pitch classes sounding in the bar
/// weighted by duration score each candidate chord; best wins.
/// Buckets notes by bar in one pass (avoids rescanning everything per bar).
List<Map<int, double>> _weightsPerBar(
  Iterable<({double startBeat, double endBeat, int pitch})> notes,
  int bars,
  double beatsPerBar,
) {
  final buckets = List<Map<int, double>?>.filled(bars, null);
  for (final note in notes) {
    final firstBar = (note.startBeat / beatsPerBar).floor().clamp(0, bars - 1);
    final lastBar = ((note.endBeat - 1e-9) / beatsPerBar).floor().clamp(0, bars - 1);
    for (var bar = firstBar; bar <= lastBar; bar++) {
      final start = bar * beatsPerBar;
      final end = start + beatsPerBar;
      final overlap = (note.endBeat < end ? note.endBeat : end) -
          (note.startBeat > start ? note.startBeat : start);
      if (overlap <= 0) continue;
      final weights = buckets[bar] ??= <int, double>{};
      weights[pitchClass(note.pitch)] =
          (weights[pitchClass(note.pitch)] ?? 0) + overlap;
    }
  }
  return List.generate(bars, (i) => buckets[i] ?? const {});
}

Chord? _chordForBar(Map<int, double> weights) {
  if (weights.isEmpty) return null;
  return _bestChord(weights);
}

Chord _bestChord(Map<int, double> weights) {
  var best = const Chord(0, ChordQuality.major);
  var bestScore = -1.0;
  for (var root = 0; root < 12; root++) {
    for (final quality in const [
      ChordQuality.major,
      ChordQuality.minor,
      ChordQuality.diminished,
    ]) {
      final pcs = chordPitchClasses(root, quality);
      var score = 0.0;
      weights.forEach((pc, w) {
        if (pcs.contains(pc)) score += w * 1.0;
        // Bonus for the root being present and strong.
        if (pc == root) score += w * 0.35;
      });
      // Slight penalty for extra notes outside the chord.
      weights.forEach((pc, w) {
        if (!pcs.contains(pc)) score -= w * 0.15;
      });
      if (score > bestScore) {
        bestScore = score;
        best = Chord(root, quality);
      }
    }
  }
  return best;
}
