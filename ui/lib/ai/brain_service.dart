// Brain service for the UI: one place that owns the local MusicBrain, the
// learning store (events + preferences) and the app controller, so the
// dialog stays a thin shell over the same intelligence the MCP server
// exposes.
import 'dart:convert';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:flutter/foundation.dart';

import '../app_paths.dart';
import 'local_app_controller.dart';

class BrainService {
  BrainService._({
    required this.brain,
    required this.store,
    required this.preferences,
    required this.directory,
  });

  final MusicBrain brain;
  final EventStore store;
  final PreferenceModel preferences;
  final String directory;
  LocalAppController? controller;

  static BrainService? _instance;
  static String? _directoryOverride;

  /// Tests: point the learning store at a temp directory before first use.
  static void overrideDirectory(String? directory) => _directoryOverride = directory;

  /// Tests: forget the singleton.
  static void reset() => _instance = null;

  /// Lazily creates the service bound to the engine handle.
  static BrainService instance(dynamic engine) {
    final existing = _instance;
    if (existing != null) {
      existing.attach(engine);
      return existing;
    }
    final directory = _directoryOverride ??
        '${cadenceConfigDirectory().path}${Platform.pathSeparator}brain';
    final brainService = BrainService._(
      brain: MusicBrain(useCorpus: true),
      store: EventStore(directory),
      preferences: PreferenceModel.loadFrom(directory),
      directory: directory,
    );
    brainService.attach(engine);
    _instance = brainService;
    return brainService;
  }

  void attach(dynamic engine) {
    // Re-bind when the engine changes: controllers are bound to one engine,
    // and run()/apply() must operate on the project the user sees.
    final address = (engine as dynamic).handleAddress as int;
    final current = controller;
    if (current == null || current.engineHandleAddress != address) {
      controller?.close();
      controller = LocalAppController(engine);
    }
  }

  /// Runs a brain task against the live project and returns the result.
  /// Throws [ControllerException] when the engine rejects something.
  Future<BrainResult> run(
    BrainTask task,
    String prompt, {
    int? seed,
    String? styleId,
    double anchorSeconds = 0,
  }) async {
    final controller = this.controller!;
    final context = await controller.projectContext(
      trackId: -1,
      anchor: anchorSeconds,
      bars: 16,
    );
    final project = contextToProjectState(context);
    final options = CompositionOptions(
      seed: seed,
      forceStyleId: styleId,
      preferences: preferences,
    );
    final result = switch (task) {
      BrainTask.extend => brain.extend(prompt, project, options: options),
      BrainTask.complement => brain.complement(prompt, project, options: options),
      BrainTask.fix => brain.fix(prompt, project),
      _ => brain.compose(prompt, project, options: options),
    };
    if (!result.isValid) {
      throw ControllerException('invalid_plan', result.errors.join('; '));
    }
    store.recordGeneration(
      planId: result.planId,
      prompt: prompt,
      styleId: result.composition.style.id,
      task: task.name,
      seed: seed ?? 0,
      notes: result.plan.totalNotes,
      tracks: result.plan.tracks.length,
      progression: result.composition.progressionRoman,
    );
    return result;
  }

  /// Applies a result through the engine. Fix mode travels inside the plan
  /// itself (`clear_tracks`), so the engine erases the replaced clips in the
  /// SAME undo entry — one undo restores everything.
  Future<Map<String, dynamic>> apply(BrainResult result) async {
    final controller = this.controller!;
    if (!result.isValid) {
      throw ControllerException('invalid_plan', result.errors.join('; '));
    }
    return controller.applyArrangementPlan(result.plan.toJsonString());
  }

  /// Records the user's verdict and updates learned preferences.
  void recordFeedback(BrainResult result, bool accepted,
      {List<String> editedRoles = const []}) {
    store.recordOutcome(
      planId: result.planId,
      outcome: accepted ? 'accepted' : 'rejected',
      editedRoles: editedRoles,
    );
    if (accepted) {
      preferences.reinforce(
        styleId: result.composition.style.id,
        progressionRoman: result.composition.progressionRoman,
        drumPatternIds: result.corpusInspiration?.drumPatternIds ?? const [],
      );
    } else {
      preferences.penalize(
        styleId: result.composition.style.id,
        progressionRoman: result.composition.progressionRoman,
        drumPatternIds: result.corpusInspiration?.drumPatternIds ?? const [],
      );
    }
    try {
      preferences.saveTo(directory);
    } catch (error) {
      debugPrint('brain: no se pudieron guardar preferencias: $error');
    }
  }

  /// Extrae el track id de melodía del summary devuelto por apply().
  int? melodyTrackIdFromSummary(Map<String, dynamic> summary) {
    final tracks = (summary['tracks'] as List?) ?? const [];
    for (final track in tracks.whereType<Map>()) {
      final role = track['role']?.toString();
      if (role == 'melody') {
        return (track['track_id'] as num?)?.toInt();
      }
    }
    return null;
  }

  /// Ejecuta una tarea del brain y devuelve "summary + plan JSON" para que
  /// el agente LLM la presente o la aplique con apply_plan.
  Future<String> runForAgent(String prompt, String task, {int? seed}) async {
    final controller = this.controller;
    if (controller == null) {
      return 'ERROR: sin engine vinculado — abre un proyecto primero';
    }
    final context = await controller.projectContext();
    final project = contextToProjectState(context);
    final options = seed != null ? CompositionOptions(seed: seed) : null;
    final result = switch (task) {
      'extend' => brain.extend(prompt, project, options: options),
      'complement' => brain.complement(prompt, project, options: options),
      'fix' => brain.fix(prompt, project),
      _ => brain.compose(prompt, project, options: options),
    };
    if (!result.isValid) {
      return 'ERROR de validación: ${result.errors.join('; ')}';
    }
    return jsonEncode({
      'summary': result.plan.summary.isEmpty ? result.digest : result.plan.summary,
      'key': result.analysis.key.key.name(),
      'tempo': result.composition.tempoBpm.round(),
      'progresion': result.composition.progressionRoman,
      'tracks': result.plan.tracks.length,
      'notes': result.plan.totalNotes,
      'plan': result.plan.toJson(),
    });
  }

  /// Diagnostics for the settings panel.
  String statsText() {
    final total = store.generations().length;
    final outcomes = store.outcomes();
    final accepted = outcomes
        .where((e) => e.payload['outcome'] == 'accepted')
        .length;
    return 'gen: $total · veredictos: ${outcomes.length} (👍 $accepted)';
  }

  /// Dumps the learned weights as compact JSON (settings panel).
  String preferencesJson() =>
      const JsonEncoder.withIndent('  ').convert(preferences.toJson());
}
