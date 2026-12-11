// Pattern extraction: turns projects (and plans) into features the learning
// layer can count and weight — harmonic progressions in Roman numerals,
// 16-step drum onset grids, density, roles.
library;

import '../knowledge/instruments.dart';
import '../knowledge/theory.dart';
import '../world/analyzer.dart';
import '../world/plan.dart';
import '../world/project_state.dart';

class ProjectFeatures {
  ProjectFeatures({
    required this.progressionRoman,
    required this.drumGrid, // drum pitch -> 16 onset step counters (per bar)
    required this.averageDensity,
    required this.roles,
    required this.tempoBpm,
    required this.totalNotes,
  });

  /// Repeating progression, e.g. `i-VI-III-VII` (collapsed repetitions).
  final String progressionRoman;

  /// onset histogram: drum pitch -> step -> count across the project.
  final Map<int, List<int>> drumGrid;

  final double averageDensity;
  final Set<String> roles;
  final double tempoBpm;
  final int totalNotes;

  Map<String, dynamic> toJson() => {
        'progressionRoman': progressionRoman,
        'drumGrid': drumGrid.map((k, v) => MapEntry('$k', v)),
        'averageDensity': averageDensity,
        'roles': roles.toList(),
        'tempoBpm': tempoBpm,
        'totalNotes': totalNotes,
      };

  static ProjectFeatures fromJson(Map<String, dynamic> json) => ProjectFeatures(
        progressionRoman: json['progressionRoman'] as String? ?? '',
        drumGrid: ((json['drumGrid'] as Map?) ?? {}).map(
          (k, v) => MapEntry(int.parse('$k'), (v as List).map((e) => (e as num).toInt()).toList()),
        ),
        averageDensity: (json['averageDensity'] as num?)?.toDouble() ?? 0,
        roles: ((json['roles'] as List?) ?? []).map((e) => '$e').toSet(),
        tempoBpm: (json['tempoBpm'] as num?)?.toDouble() ?? 120,
        totalNotes: (json['totalNotes'] as num?)?.toInt() ?? 0,
      );
}

/// Extracts features from a project (user material or brain output).
ProjectFeatures extractFeatures(ProjectState project, {AnalysisResult? precomputed}) {
  final analysis = precomputed ?? analyzeProject(project);
  final features = ProjectFeatures(
    progressionRoman: analysis.progressionRoman(analysis.key.key),
    drumGrid: _drumGrid(project),
    averageDensity: analysis.densityPerBar.isEmpty
        ? 0
        : analysis.densityPerBar.reduce((a, b) => a + b) / analysis.densityPerBar.length,
    roles: analysis.roleCoverage.keys.toSet(),
    tempoBpm: project.tempoBpm,
    totalNotes: analysis.totalNotes,
  );
  return features;
}

/// Extracts features from an arrangement plan (what the brain produced).
ProjectFeatures extractFeaturesFromPlan(ArrangementPlan plan, {Key? knownKey}) {
  final notes = <PlannedNote>[];
  final byRole = <String, List<PlannedNote>>{};
  final drumGrid = <int, List<int>>{};
  for (final track in plan.tracks) {
    final trackNotes = plan.absoluteNotes(track);
    notes.addAll(trackNotes);
    byRole[track.role] = trackNotes;
    if (track.role == 'drums') {
      for (final note in trackNotes) {
        final step = ((note.startBeat % 4) * 4).round().clamp(0, 15);
        (drumGrid[note.pitch] ??= List<int>.filled(16, 0))[step]++;
      }
    }
  }
  final analysis = analyzePlannedNotes(
    notes,
    knownKey: knownKey,
    beatsPerBar: 4,
    notesByRole: byRole,
  );
  return ProjectFeatures(
    progressionRoman: analysis.progressionRoman(analysis.key.key),
    drumGrid: drumGrid,
    averageDensity: analysis.densityPerBar.isEmpty
        ? 0
        : analysis.densityPerBar.reduce((a, b) => a + b) / analysis.densityPerBar.length,
    roles: byRole.keys.toSet(),
    tempoBpm: 0,
    totalNotes: notes.length,
  );
}

Map<int, List<int>> _drumGrid(ProjectState project) {
  final grid = <int, List<int>>{};
  for (final track in project.tracks) {
    if (!track.isMidi) continue;
    final roleIsDrums = track.role == 'drums' || track.role == 'percussion';
    final resolved = resolveInstrumentToken(
      track.instrument.isNotEmpty ? track.instrument : track.name,
    );
    final byInstrument = resolved?.profile.role == InstrumentRole.drums ||
        resolved?.profile.role == InstrumentRole.percussion;
    if (!roleIsDrums && !byInstrument) continue;
    for (final note in track.absoluteNotes()) {
      final step = ((note.startBeat % 4) * 4).round().clamp(0, 15);
      (grid[note.pitch] ??= List<int>.filled(16, 0))[step]++;
    }
  }
  return grid;
}
