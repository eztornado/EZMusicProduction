// Preference model: learned weights that bias future compositions toward
// what the user actually keeps. Simple, auditable arithmetic over counts —
// no black boxes: every weight is a number in a JSON file.
library;

import 'dart:convert';
import 'dart:io';

import 'events.dart';

/// Learned biases for one style (or global when styleId == '*').
class StylePreferences {
  StylePreferences({Map<String, double>? progressions, Map<String, double>? drumPatterns})
      : progressions = progressions ?? {},
        drumPatterns = drumPatterns ?? {};

  /// Learned multiplier per progression roman (1.0 = neutral).
  final Map<String, double> progressions;

  /// Learned multiplier per drum pattern id (1.0 = neutral).
  final Map<String, double> drumPatterns;

  double progressionWeight(String roman) =>
      (progressions[roman] ?? 1.0).clamp(0.05, 8.0);

  double drumWeight(String patternId) =>
      (drumPatterns[patternId] ?? 1.0).clamp(0.05, 8.0);

  Map<String, dynamic> toJson() => {
        'progressions': progressions,
        'drumPatterns': drumPatterns,
      };

  static StylePreferences fromJson(Map<String, dynamic> json) => StylePreferences(
        progressions: ((json['progressions'] as Map?) ?? {})
            .map((k, v) => MapEntry('$k', (v as num).toDouble())),
        drumPatterns: ((json['drumPatterns'] as Map?) ?? {})
            .map((k, v) => MapEntry('$k', (v as num).toDouble())),
      );
}

/// The whole model, persisted as `<dir>/preferences.json`.
class PreferenceModel {
  PreferenceModel({Map<String, StylePreferences>? byStyle}) : byStyle = byStyle ?? {};

  /// styleId -> learned preferences.
  final Map<String, StylePreferences> byStyle;

  /// Global learned density bias (-1 sparse … +1 dense), from outcomes.
  double densityBias = 0;

  /// Read-only lookup: does NOT insert empty entries (keeps preferences.json
  /// small). reinforce/penalize are the only writers.
  /// Shared empty instance for read-only lookups: keeps preferences.json
  /// free of empty style entries.
  static final StylePreferences _empty = StylePreferences();

  /// Read-only lookup: never mutates [byStyle].
  StylePreferences forStyle(String styleId) => byStyle[styleId] ?? _empty;

  /// Writable lookup: creates the entry (only writers use this).
  StylePreferences _writable(String styleId) =>
      byStyle[styleId] ??= StylePreferences();

  // --- updates ---------------------------------------------------------------

  /// A generation the user ACCEPTED strengthens its choices.
  void reinforce({
    required String styleId,
    String? progressionRoman,
    List<String> drumPatternIds = const [],
  }) {
    final prefs = _writable(styleId);
    if (progressionRoman != null) {
      prefs.progressions[progressionRoman] =
          (prefs.progressions[progressionRoman] ?? 1.0) + 0.6;
    }
    for (final pattern in drumPatternIds) {
      prefs.drumPatterns[pattern] = (prefs.drumPatterns[pattern] ?? 1.0) + 0.4;
    }
    densityBias = (densityBias + 0.05).clamp(-1, 1);
  }

  /// A REJECTED generation weakens its choices (never below the floor).
  void penalize({
    required String styleId,
    String? progressionRoman,
    List<String> drumPatternIds = const [],
  }) {
    final prefs = _writable(styleId);
    if (progressionRoman != null) {
      prefs.progressions[progressionRoman] =
          (prefs.progressions[progressionRoman] ?? 1.0) - 0.4;
    }
    for (final pattern in drumPatternIds) {
      prefs.drumPatterns[pattern] = (prefs.drumPatterns[pattern] ?? 1.0) - 0.3;
    }
    densityBias = (densityBias - 0.05).clamp(-1, 1);
  }

  // --- persistence -----------------------------------------------------------

  Map<String, dynamic> toJson() => {
        'byStyle': byStyle.map((k, v) => MapEntry(k, v.toJson())),
        'densityBias': densityBias,
      };

  void saveTo(String directory) {
    final dir = Directory(directory);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    File('$directory/preferences.json').writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(toJson()),
    );
  }

  static PreferenceModel loadFrom(String directory) {
    final file = File('$directory/preferences.json');
    if (!file.existsSync()) return PreferenceModel();
    try {
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final model = PreferenceModel(
        byStyle: ((json['byStyle'] as Map?) ?? {}).map(
          (k, v) => MapEntry('$k', StylePreferences.fromJson((v as Map).cast<String, dynamic>())),
        ),
      );
      model.densityBias = (json['densityBias'] as num?)?.toDouble() ?? 0;
      return model;
    } on FormatException {
      return PreferenceModel();
    }
  }
}

/// Replays the outcomes stored in an event store and updates the model.
/// Returns how many outcomes were applied.
int learnFromEvents(PreferenceModel model, String eventsDirectory) {
  final store = EventStore(eventsDirectory);
  var applied = 0;
  final generations = <String, Map<String, dynamic>>{};
  for (final event in store.loadAll()) {
    if (event.type == BrainEventType.generation) {
      generations[event.payload['planId'] as String? ?? ''] = event.payload;
    }
    if (event.type == BrainEventType.outcome) {
      final planId = event.payload['planId'] as String? ?? '';
      final generation = generations[planId];
      if (generation == null) continue;
      final styleId = generation['styleId'] as String? ?? 'pop';
      final outcome = event.payload['outcome'] as String? ?? 'accepted';
      final progression = generation['progression'] as String?;
      final patterns =
          (event.payload['patternIds'] as List? ?? const []).map((e) => '$e').toList();
      if (outcome == 'accepted') {
        model.reinforce(
          styleId: styleId,
          progressionRoman: progression,
          drumPatternIds: patterns,
        );
      } else if (outcome == 'rejected') {
        model.penalize(
          styleId: styleId,
          progressionRoman: progression,
          drumPatternIds: patterns,
        );
      }
      applied++;
    }
  }
  return applied;
}
