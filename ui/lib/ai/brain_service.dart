// Brain service for the UI: one place that owns the local MusicBrain, the
// learning store (events + preferences) and the app controller, so the
// dialog stays a thin shell over the same intelligence the MCP server
// exposes.
import 'dart:convert';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:flutter/foundation.dart' show debugPrint;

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

  /// Modo musical pedido por el LLM; si no lo dijo, lo deducimos del ánimo.
  /// null = decidir por estilo/energía.
  bool? _modeFromRequest(AgentComposeRequest request) {
    switch (request.mode) {
      case 'menor':
        return true;
      case 'mayor':
        return false;
    }
    final mood = '${request.mood ?? ''} ${request.prompt}'.toLowerCase();
    final dark = RegExp(
        r'triste|oscuro|sombr|melancol|nostalg|intimo|íntimo|emotiv|calmad|'
        r'relajant|delicad|suave|nostálgico');
    final bright = RegExp(
        r'epico|épico|triunf|brillante|alegre|feliz|festivo|energic|'
        r'victorios|celeste|hype');
    if (dark.hasMatch(mood)) return true;
    if (bright.hasMatch(mood)) return false;
    return null;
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

  /// Ejecuta una tarea del brain para el agente: request estructurado
  /// (prompt verbatim + overrides) → resumen humano + plan JSON completo.
  /// El plan NO viaja de vuelta al modelo: lo guarda el PlanStore de las
  /// tools y se aplica por plan_id. Lanza [ControllerException] si el engine
  /// no está vinculado o el plan no valida.
  Future<ComposeOutcome> runForAgent(AgentComposeRequest request) async {
    final controller = this.controller;
    if (controller == null) {
      throw const ControllerException('disconnected',
          'sin engine vinculado — abre un proyecto primero');
    }
    final context = await controller.projectContext();
    final project = contextToProjectState(context);
    final options = CompositionOptions(
      // La seed del modelo NO debe congelar la pieza: los logs mostraban la
      // misma armonía una y otra vez con seed 7. Se mezcla con el tiempo para
      // que cada petición sea una versión nueva.
      seed: _variationSeed(request.seed),
      forceStyleId: request.style,
      forceKey: _parseSpanishKey(request.key),
      forceTempo: request.bpm,
      forceBars: request.bars,
      // Armonía dictada por el usuario/referencia (acordes exactos).
      forceProgressionRoman:
          request.chords.isEmpty ? null : request.chords.join('-'),
      // Estructura investigada de la referencia.
      forceSections: _sectionsFromRequest(request.structure),
      // Motivo melódico investigado: el motor compone la melodía a partir
      // de él (no elige una celda genérica del estilo).
      melodyIdea: request.melody,
      // La instrumentación investigada es la lista completa: no se añaden
      // cellos/flautas/pads del estilo ni se cambian timbres al azar.
      strictInstruments: request.instruments.isNotEmpty,
      preferMinor: _modeFromRequest(request),
      extraInstruments: request.instruments,
      energyOverride: request.energy == null
          ? null
          : (request.energy! * 2 - 1).clamp(-1.0, 1.0),
      preferences: preferences,
    );
    final result = switch (request.task) {
      'extend' => brain.extend(request.prompt, project, options: options),
      'complement' =>
        brain.complement(request.prompt, project, options: options),
      'fix' => brain.fix(request.prompt, project),
      _ => brain.compose(request.prompt, project, options: options),
    };
    if (!result.isValid) {
      throw ControllerException('invalid_plan', result.errors.join('; '));
    }
    store.recordGeneration(
      planId: result.planId,
      prompt: request.prompt,
      styleId: result.composition.style.id,
      task: request.task,
      seed: request.seed ?? 0,
      notes: result.plan.totalNotes,
      tracks: result.plan.tracks.length,
      progression: result.composition.progressionRoman,
    );
    return ComposeOutcome(
      summary: result.plan.summary.isEmpty ? result.digest : result.plan.summary,
      planJson: result.plan.toJsonString(),
      meta: {
        'estilo': result.composition.style.id,
        'tonalidad': result.analysis.key.key.name(spanish: true),
        'tempo': result.composition.tempoBpm.round(),
        'progresion': result.composition.progressionRoman,
        'estructura': result.composition.sections
            .map((s) => '${s.section.kind} ${s.bars}')
            .join(' · '),
        'melodia': result.composition.melodyIdea == null
            ? 'generada por estilo'
            : 'motivo del prompt '
                '(${result.composition.melodyIdea!.degrees.length} notas, '
                '${result.composition.melodyIdea!.register})',
        'pistas': result.plan.tracks.length,
        'notas': result.plan.totalNotes,
        if (result.warnings.isNotEmpty) 'avisos': result.warnings.join(' '),
      },
    );
  }

  /// Interpreta 'La menor', 're menor', 'A minor', 'sol# mayor'…
  Key? _parseSpanishKey(String? input) {
    if (input == null) return null;
    final match = RegExp(
      r'^(do|re|mi|fa|sol|la|si|[a-g])([#b]?)\s*(mayor|major|menor|minor)$',
      caseSensitive: false,
    ).firstMatch(input.trim().toLowerCase());
    if (match == null) return null;
    const spanish = {
      'do': 'C', 're': 'D', 'mi': 'E', 'fa': 'F',
      'sol': 'G', 'la': 'A', 'si': 'B',
    };
    final letter = spanish[match.group(1)!] ?? match.group(1)!.toUpperCase();
    final mode = match.group(3)!.toLowerCase();
    final minor = mode == 'menor' || mode == 'minor';
    return parseKey('$letter${match.group(2) ?? ''} ${minor ? 'minor' : 'major'}');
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

/// Mezcla la seed del modelo con el tiempo: mantiene el gesto de "variación"
/// pero nunca reproduce la misma pieza/armonía entre peticiones.
int? _variationSeed(int? seed) {
  if (seed == null) return null;
  return (seed * 1000003) ^ DateTime.now().microsecondsSinceEpoch;
}

/// Estructura investigada {tipo, compases} → secciones del plan.
List<SectionPlan>? _sectionsFromRequest(List<Map<String, dynamic>> raw) {
  if (raw.isEmpty) return null;
  const intensities = <String, double>{
    'intro': 0.3,
    'verse': 0.5,
    'preChorus': 0.62,
    'chorus': 0.82,
    'bridge': 0.5,
    'hook': 0.86,
    'drop': 0.92,
    'climax': 0.95,
    'outro': 0.3,
    'breakdown': 0.35,
    'build': 0.65,
    'solo': 0.72,
    'theme': 0.6,
    'development': 0.7,
    'coda': 0.3,
  };
  final sections = <SectionPlan>[];
  for (final item in raw.take(24)) {
    final kind = _normalizeSectionKind(
      (item['tipo'] ?? item['kind'] ?? '').toString(),
    );
    if (kind == null) continue;
    final rawBars = item['compases'] ?? item['bars'];
    final bars = rawBars is num
        ? rawBars.toInt()
        : int.tryParse('${rawBars ?? ''}') ?? 0;
    if (bars < 1) continue;
    sections.add(
      SectionPlan(kind, bars.clamp(1, 64), intensities[kind] ?? 0.6),
    );
  }
  return sections.isEmpty ? null : sections;
}

String? _normalizeSectionKind(String raw) {
  final text = raw
      .toLowerCase()
      .replaceAll(' ', '')
      .replaceAll('-', '')
      .replaceAll('_', '');
  return switch (text) {
    'intro' || 'introduccion' || 'introduction' => 'intro',
    'verse' || 'estrofa' || 'verso' => 'verse',
    'prechorus' || 'pre' || 'preestribillo' => 'preChorus',
    'chorus' || 'estribillo' || 'refrain' => 'chorus',
    'bridge' || 'puente' => 'bridge',
    'hook' || 'gancho' => 'hook',
    'drop' || 'caida' => 'drop',
    'climax' || 'climaxfinal' => 'climax',
    'outro' || 'final' || 'coda' => text == 'coda' ? 'coda' : 'outro',
    'breakdown' || 'break' => 'breakdown',
    'build' || 'subida' => 'build',
    'solo' => 'solo',
    'theme' || 'tema' => 'theme',
    'development' || 'desarrollo' => 'development',
    _ => null,
  };
}
