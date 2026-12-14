// The MusicBrain orchestrator: prompt in, engine-ready arrangement out —
// compose from scratch, continue the timeline, layer missing roles, or
// repair what is already there. Deterministic and fully local.
library;

import '../corpus/corpus.dart';
import '../knowledge/instruments.dart';
import '../knowledge/styles.dart';
import '../knowledge/theory.dart';
import '../world/analyzer.dart';
import '../world/plan.dart';
import '../world/project_state.dart';
import 'intent.dart';
import 'plan_builder.dart';
import 'planner.dart';
import 'rng.dart';

class BrainResult {
  const BrainResult({
    required this.task,
    required this.intent,
    required this.composition,
    required this.plan,
    required this.analysis,
    required this.warnings,
    this.startBeat = 0,
    this.requiresClearTracks = const [],
    this.planId = '',
    this.corpusInspiration,
  });

  final BrainTask task;
  final Intent intent;

  /// The full decision sheet (key, tempo, form, harmony, casting).
  final CompositionPlan composition;
  final ArrangementPlan plan;
  final AnalysisResult analysis;
  final List<String> warnings;

  /// Timeline position where the new material begins (extends start later).
  final double startBeat;

  /// MIDI track ids whose content must be cleared before applying the plan
  /// (fix mode replaces notes; the control layer deletes first, then applies).
  final List<int> requiresClearTracks;

  /// Stable id for recording outcomes in the event store.
  final String planId;

  /// The corpus entry that inspired this composition, if any.
  final CorpusEntry? corpusInspiration;

  bool get isValid => plan.validate().isEmpty;
  List<String> get errors => plan.validate();

  /// Tempo the composition was planned at (project tempo for extend).
  double get compositionTempo => composition.tempoBpm;

  String get digest => intent.digest();
}

class MusicBrain {
  const MusicBrain({
    this.defaultOptions = const CompositionOptions(),
    this.useCorpus = true,
  });

  final CompositionOptions defaultOptions;

  /// When true, fresh compositions draw inspiration from the internal
  /// reference corpus (retrieval by style/tempo/mood).
  final bool useCorpus;

  // -------------------------------------------------------------------------

  BrainResult compose(
    String prompt,
    ProjectState project, {
    CompositionOptions? options,
  }) {
    final opts = _withCorpus(prompt, options ?? defaultOptions, project);
    final intent = interpretIntent(
      prompt,
      projectHasMaterial: project.hasMaterial,
    );
    final composition = planComposition(intent, project, opts);
    final corpusEntry = opts.corpusEntry;
    return _finish(
      BrainTask.compose,
      intent,
      composition,
      opts,
      corpusEntry: corpusEntry,
    );
  }

  /// Merges corpus retrieval into the options: the top match for the
  /// prompt's style becomes the inspiration (form + progression + key).
  CompositionOptions _withCorpus(
    String prompt,
    CompositionOptions opts,
    ProjectState project,
  ) {
    if (!useCorpus || opts.corpusEntry != null) return opts;
    final intent = interpretIntent(
      prompt,
      projectHasMaterial: project.hasMaterial,
    );
    final styleId = opts.forceStyleId ?? intent.style.id;
    final matches = retrieveFromCorpus(
      CorpusQuery(
        styleId: styleId,
        tempoBpm: intent.tempoHint,
        energy: intent.energyBias,
        moodTags: intent.structureHints,
      ),
    );
    if (matches.isEmpty) return opts;
    // El corpus es INSPIRACIÓN, no plantilla: antes forzaba SIEMPRE el
    // top-1 (misma forma + misma progresión en cada generación = todo
    // salía igual). Ahora rota entre las candidatas y solo fuerza la
    // mitad de las veces; el resto cae al pool del estilo (que rota por
    // seed). Sin seed explícita el resultado es un tiro nuevo cada vez.
    final rng = Rng(opts.seed ?? DateTime.now().microsecondsSinceEpoch);
    final pool = matches.length.clamp(1, 4);
    final entry = matches[rng.nextInt(pool)].entry;
    if (rng.next() >= 0.5) {
      return opts; // cae al pool del estilo con TODOS los overrides intactos
    }
    return CompositionOptions(
      seed: opts.seed,
      forceStyleId: opts.forceStyleId,
      forceFormId: opts.forceFormId ?? entry.formId,
      forceProgressionRoman:
          opts.forceProgressionRoman ?? entry.progressionRoman,
      forceTempo: opts.forceTempo,
      preferMinor: opts.preferMinor,
      densityBias: opts.densityBias,
      allowedStyles: opts.allowedStyles,
      extraInstruments: opts.extraInstruments,
      energyOverride: opts.energyOverride,
      preferences: opts.preferences,
      corpusEntry: entry,
    );
  }

  BrainResult extend(
    String prompt,
    ProjectState project, {
    CompositionOptions? options,
  }) {
    final opts = options ?? defaultOptions;
    final intent = interpretIntent(prompt, projectHasMaterial: true);
    if (!project.hasMaterial) {
      return compose(prompt, project, options: opts);
    }
    final composition = planContinuation(intent, project, opts);
    final result = _finish(BrainTask.extend, intent, composition, opts);
    return BrainResult(
      task: BrainTask.extend,
      intent: intent,
      composition: result.composition,
      plan: result.plan,
      analysis: result.analysis,
      warnings: result.warnings,
      startBeat: continuationStartBeat(project),
      planId: result.planId,
      corpusInspiration: result.corpusInspiration,
    );
  }

  BrainResult complement(
    String prompt,
    ProjectState project, {
    CompositionOptions? options,
  }) {
    final opts = options ?? defaultOptions;
    final intent = interpretIntent(prompt, projectHasMaterial: true);
    if (!project.hasMaterial) {
      return compose(prompt, project, options: opts);
    }
    final composition = planComplement(intent, project, opts);
    return _finish(BrainTask.complement, intent, composition, opts);
  }

  /// Repairs the existing MIDI material in place: folds pitches into each
  /// instrument's range, snaps tonal tracks to the key, drops broken notes
  /// and clamps velocities. Drums are only sanity-checked. The result reuses
  /// the original track ids; the caller must clear those tracks first
  /// ([BrainResult.requiresClearTracks]).
  BrainResult fix(
    String prompt,
    ProjectState project, {
    CompositionOptions? options,
  }) {
    final intent = interpretIntent(prompt, projectHasMaterial: true);
    final analyzed = analyzeProject(project);
    final key = analyzed.key.key;

    final out = ArrangementPlan(
      title: 'Corrección · ${project.projectName}',
      summary: _fixSummary(analyzed),
    );
    final cleared = <int>[];
    var fixedNotes = 0;
    var removedNotes = 0;

    // FIX DIRIGIDO: si el usuario/LLM pide instrumentos concretos («mejora
    // la línea de piano»), solo se corrigen esas pistas. En proyectos con
    // muchas pistas el plan entero supera el límite del engine (16) y el
    // fix entero era imposible.
    final wanted =
        (options?.extraInstruments ?? const [])
            .map((e) => e.trim().toLowerCase())
            .where((e) => e.isNotEmpty)
            .toList();
    const kMaxPlanTracks = 14; // el engine corta en 16; margen para adds

    var includedTracks = 0;
    var filteredOut = 0;
    for (final track in project.tracks) {
      // Tracks without a real id can never be applied: skip them before
      // counting so fixedNotes/removedNotes reflect only what is applied.
      if (!track.isMidi || track.clips.isEmpty || track.trackId <= 0) continue;
      final resolvedToken = resolveInstrumentToken(
        track.instrument.isNotEmpty ? track.instrument : track.name,
      );
      final role = resolvedToken?.profile.role;
      final isDrums =
          role == InstrumentRole.drums || role == InstrumentRole.percussion;
      final profile = resolvedToken?.profile;

      // Filtro por instrumentos pedidos (nombre, token o rol).
      if (wanted.isNotEmpty) {
        final hay =
            '${track.name} ${track.instrument} ${resolvedToken?.label ?? ''}'
                .toLowerCase();
        final nameOk = wanted.any(hay.contains);
        if (!nameOk) {
          filteredOut++;
          continue;
        }
      }
      if (includedTracks >= kMaxPlanTracks) {
        filteredOut++;
        continue;
      }
      includedTracks++;

      final planTrack = PlanTrack(
        trackId: track.trackId > 0 ? track.trackId : -1,
        name: track.name,
        role: track.role,
        instrument: track.instrument,
        instrumentName: resolvedToken?.label ?? '',
      );
      for (final clip in track.clips) {
        final planClip = PlanClip(
          startBeat: clip.startBeat,
          lengthBeats: clip.lengthBeats > 0 ? clip.lengthBeats : 0.01,
        );
        // Transform with absolute positions, then re-relativize.
        final fixed = <PlannedNote>[];
        final seen = <String>{};
        final absolute =
            clip.notes
                .map(
                  (n) => PlannedNote(
                    pitch: n.pitch,
                    startBeat: clip.startBeat + n.startBeat,
                    lengthBeats: n.lengthBeats,
                    velocity: n.velocity,
                  ),
                )
                .toList()
              ..sort((a, b) => a.startBeat.compareTo(b.startBeat));

        PlannedNote? previous;
        for (var i = 0; i < absolute.length; i++) {
          final note = absolute[i];
          // Broken notes: non-positive length or inaudible velocity.
          if (note.lengthBeats <= 0 || note.velocity <= 0.005) {
            removedNotes++;
            continue;
          }
          var pitch = note.pitch;
          if (isDrums) {
            if (pitch < 35 || pitch > 81) {
              // Snap to the closest sensible drum.
              pitch = pitch < 35 ? 36 : 42;
            }
          } else {
            // Fold register into the instrument, snap tonal tracks to the key.
            if (profile != null) pitch = profile.fitPitch(pitch);
            pitch = snapPitchToScale(pitch, key.tonicPc, key.triadBasis);
          }
          final velocity = note.velocity.clamp(0.05, 1.0);
          // Duplicate same start+pitch.
          final tick = (note.startBeat * 480).round();
          final dedupeKey = '$pitch@$tick';
          if (seen.contains(dedupeKey)) {
            removedNotes++;
            continue;
          }
          seen.add(dedupeKey);
          var length = note.lengthBeats.clamp(0.01, 64).toDouble();
          // Monophonic sanity for lead voices: don't overlap yourself.
          if (previous != null &&
              previous.pitch == pitch &&
              note.startBeat < previous.endBeat) {
            length = (previous.startBeat +
                    previous.lengthBeats -
                    note.startBeat)
                .clamp(0.0, length);
            if (length <= 0.01) {
              removedNotes++;
              continue;
            }
          }
          final fixedNote = PlannedNote(
            pitch: pitch,
            startBeat: note.startBeat,
            lengthBeats: length,
            velocity: velocity,
          );
          fixed.add(fixedNote);
          previous = fixedNote;
          if (fixedNote.pitch != note.pitch ||
              (fixedNote.velocity - note.velocity).abs() > 0.01) {
            fixedNotes++;
          }
        }
        // Re-relativize into the clip.
        for (final note in fixed) {
          planClip.notes.add(
            PlanNote(
              pitch: note.pitch,
              startBeat: (note.startBeat - clip.startBeat).clamp(0, kMaxBeat),
              lengthBeats: note.lengthBeats,
              velocity: note.velocity,
            ),
          );
          final end = note.startBeat - clip.startBeat + note.lengthBeats;
          if (end > planClip.lengthBeats) planClip.lengthBeats = end;
        }
        planTrack.clips.add(planClip);
      }
      if (planTrack.clips.isNotEmpty && planTrack.trackId > 0) {
        out.tracks.add(planTrack);
        out.clearTracks.add(planTrack.trackId);
        cleared.add(planTrack.trackId);
      }
    }

    final analysis = analyzePlannedNotes(
      out.tracks.expand(out.absoluteNotes).toList(),
      knownKey: key,
      beatsPerBar: project.beatsPerBar.toDouble(),
    );
    final warnings = <String>[
      if (removedNotes > 0) '$removedNotes notas rotas eliminadas',
      if (fixedNotes > 0)
        '$fixedNotes notas ajustadas (registro/tonalidad/velocity)',
      if (cleared.isNotEmpty)
        'Las pistas ${cleared.join(', ')} se reemplazan (misma entrada de undo)',
      if (wanted.isNotEmpty && cleared.isEmpty)
        'Ninguna pista MIDI coincide con ${wanted.join(', ')}: no hay nada '
            'que corregir con ese filtro',
      if (filteredOut > 0)
        '$filteredOut pistas fuera del alcance del fix (filtro o límite de '
            '$kMaxPlanTracks pistas)',
    ];
    return BrainResult(
      task: BrainTask.fix,
      intent: intent,
      composition: CompositionPlan(
        intent: intent,
        style: styleById('pop')!,
        key: key,
        tempoBpm: project.tempoBpm,
        form: const FormTemplate('fix', [SectionPlan('verse', 8, 0.5)]),
        sections: const [],
        harmonicBars: const [],
        casting: const {},
        swing: 0,
        humanize: 0,
        bars: 0,
      ),
      plan: out,
      analysis: analysis,
      warnings: warnings,
      requiresClearTracks: cleared,
    );
  }

  // -------------------------------------------------------------------------

  BrainResult _finish(
    BrainTask task,
    Intent intent,
    CompositionPlan composition,
    CompositionOptions opts, {
    CorpusEntry? corpusEntry,
  }) {
    // SIN seed explícita cada composición es un tiro nuevo (time-seed): el
    // hash del prompt hacía que el mismo texto produjera SIEMPRE la misma
    // música. La seed del usuario sigue siendo determinista.
    final seed = opts.seed ?? DateTime.now().microsecondsSinceEpoch;
    final plan = buildArrangementPlan(composition, seed);
    final notes = <PlannedNote>[];
    final byRole = <String, List<PlannedNote>>{};
    for (final track in plan.tracks) {
      final trackNotes = plan.absoluteNotes(track);
      notes.addAll(trackNotes);
      byRole[track.role] = trackNotes;
    }
    final analysis = analyzePlannedNotes(
      notes,
      knownKey: composition.key,
      beatsPerBar: 4,
      notesByRole: byRole,
    );

    final warnings = <String>[
      if (intent.styleConfidence == 0)
        'No reconocí el estilo en el prompt; usando ${composition.style.nameEs}. '
            'Puedes decir el estilo (pop, trap, lofi, épica…) o elegirlo en la UI.',
      if (intent.styleConfidence > 0 && intent.styleConfidence < 0.5)
        'Estilo poco claro; alternativas: ${intent.styleAlternatives.map((s) => s.nameEs).join(', ')}.',
    ];
    return BrainResult(
      task: task,
      intent: intent,
      composition: composition,
      plan: plan,
      analysis: analysis,
      warnings: warnings,
      planId: '${composition.style.id}-$seed-${plan.totalNotes}',
      corpusInspiration: corpusEntry,
    );
  }

  String _fixSummary(AnalysisResult analyzed) =>
      'Tonalidad ${analyzed.key.key.name(spanish: true)}; '
      '${analyzed.totalNotes} notas analizadas.';
}
