// Event store: append-only JSONL of everything the brain should remember —
// generations, outcomes and user edits. Local file, user-owned, private.
library;

import 'dart:io';

import 'dart:convert';

enum BrainEventType { generation, outcome, edit }

class BrainEvent {
  const BrainEvent({
    required this.timestamp,
    required this.type,
    required this.payload,
  });

  final DateTime timestamp;
  final BrainEventType type;
  final Map<String, dynamic> payload;

  Map<String, dynamic> toJson() => {
        'ts': timestamp.toIso8601String(),
        'type': type.name,
        ...payload,
      };

  static BrainEvent fromJson(Map<String, dynamic> json) {
    final rawTs = json['ts'];
    return BrainEvent(
      timestamp:
          rawTs is String ? (DateTime.tryParse(rawTs) ?? DateTime.now()) : DateTime.now(),
      type: BrainEventType.values.firstWhere(
        (t) => t.name == json['type'],
        orElse: () => BrainEventType.generation,
      ),
      payload: Map<String, dynamic>.of(json)..remove('ts')..remove('type'),
    );
  }
}

/// Append-only store backed by `<dir>/events.jsonl`.
class EventStore {
  EventStore(this.directory);

  final String directory;
  File? _file;

  File get file {
    final dir = Directory(directory);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return _file ??= File('$directory/events.jsonl');
  }

  void append(BrainEventType type, Map<String, dynamic> payload) {
    final event = BrainEvent(timestamp: DateTime.now(), type: type, payload: payload);
    file.writeAsStringSync('${jsonEncode(event.toJson())}\n',
        mode: FileMode.append, flush: true);
  }

  /// Loads all events (most recent last).
  List<BrainEvent> loadAll() {
    if (!file.existsSync()) return const [];
    final events = <BrainEvent>[];
    for (final line in file.readAsLinesSync()) {
      if (line.trim().isEmpty) continue;
      try {
        events.add(BrainEvent.fromJson(jsonDecode(line) as Map<String, dynamic>));
      } on FormatException {
        // Skip corrupted lines; the store stays usable.
      } on TypeError {
        // Valid JSON with wrong field types: skip too.
      } catch (_) {
        // Anything else malformed: skip.
      }
    }
    return events;
  }

  List<BrainEvent> generations() =>
      loadAll().where((e) => e.type == BrainEventType.generation).toList();

  List<BrainEvent> outcomes() =>
      loadAll().where((e) => e.type == BrainEventType.outcome).toList();

  /// Convenience: record a generation.
  void recordGeneration({
    required String planId,
    required String prompt,
    required String styleId,
    required String task,
    required int seed,
    required int notes,
    required int tracks,
    required String progression,
  }) =>
      append(BrainEventType.generation, {
        'planId': planId,
        'prompt': prompt,
        'styleId': styleId,
        'task': task,
        'seed': seed,
        'notes': notes,
        'tracks': tracks,
        'progression': progression,
      });

  /// Convenience: record the user's verdict on a generation.
  /// [outcome]: accepted | rejected | partial. [editedRoles] lists roles the
  /// user modified afterwards. [patternIds] carries the grooves the plan
  /// used, so groove preferences get reinforced/penalized on replay.
  void recordOutcome({
    required String planId,
    required String outcome,
    List<String> editedRoles = const [],
    List<String> patternIds = const [],
    String? comment,
  }) =>
      append(BrainEventType.outcome, {
        'planId': planId,
        'outcome': outcome,
        if (editedRoles.isNotEmpty) 'editedRoles': editedRoles,
        if (patternIds.isNotEmpty) 'patternIds': patternIds,
        if (comment != null) 'comment': comment,
      });
}
