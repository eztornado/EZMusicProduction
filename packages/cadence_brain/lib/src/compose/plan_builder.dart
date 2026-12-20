// Plan builder: assembles the generators' output into the engine's
// ArrangementPlan JSON — one track per role, one clip per section, mixing
// starting points from instrument knowledge, everything within the engine's
// validated envelope.
library;

import '../knowledge/instruments.dart';
import '../knowledge/theory.dart';
import '../world/plan.dart';
import 'generators/bass.dart';
import 'generators/chords.dart';
import 'generators/drums.dart';
import 'generators/melody.dart';
import 'planner.dart';
import 'rng.dart';

const List<InstrumentRole> _trackOrder = [
  InstrumentRole.drums,
  InstrumentRole.bass,
  InstrumentRole.chords,
  InstrumentRole.arp,
  InstrumentRole.melody,
  InstrumentRole.pad,
  InstrumentRole.strings,
  InstrumentRole.brass,
  InstrumentRole.woodwinds,
  InstrumentRole.percussion,
  InstrumentRole.texture,
  InstrumentRole.fx,
];

String roleLabelEs(InstrumentRole role) => switch (role) {
      InstrumentRole.drums => 'Batería',
      InstrumentRole.bass => 'Bajo',
      InstrumentRole.chords => 'Acordes',
      InstrumentRole.arp => 'Arpegio',
      InstrumentRole.melody => 'Melodía',
      InstrumentRole.pad => 'Pad',
      InstrumentRole.strings => 'Cuerdas',
      InstrumentRole.brass => 'Metales',
      InstrumentRole.woodwinds => 'Vientos',
      InstrumentRole.percussion => 'Percusión',
      InstrumentRole.texture => 'Textura',
      InstrumentRole.fx => 'FX',
      InstrumentRole.other => 'Pista',
    };

/// The engine's role vocabulary (ai_arranger.cpp).
String roleToken(InstrumentRole role) => switch (role) {
      InstrumentRole.drums => 'drums',
      InstrumentRole.bass => 'bass',
      InstrumentRole.chords => 'chords',
      InstrumentRole.arp => 'arp',
      InstrumentRole.melody => 'melody',
      InstrumentRole.pad => 'pad',
      InstrumentRole.strings => 'strings',
      InstrumentRole.brass => 'brass',
      InstrumentRole.woodwinds => 'woodwinds',
      InstrumentRole.percussion => 'percussion',
      InstrumentRole.texture => 'texture',
      InstrumentRole.fx => 'fx',
      InstrumentRole.other => 'texture',
    };

double _volumeFor(InstrumentRole role, ResolvedInstrument? resolved) {
  final bias = resolved?.profile.gainDbBias ?? -6;
  // Role balance nudges (keep the lead forward, glue the rest).
  final nudge = switch (role) {
    InstrumentRole.melody => 1.0,
    InstrumentRole.drums => 0.0,
    InstrumentRole.bass => 1.0,
    InstrumentRole.chords => -1.0,
    _ => -2.0,
  };
  return (bias + nudge).clamp(-30, 6).toDouble();
}

double _panFor(InstrumentRole role, ResolvedInstrument? resolved) {
  final bias = resolved?.profile.panBias ?? 0;
  return bias.clamp(-0.8, 0.8).toDouble();
}

/// Builds the final plan. Deterministic given plan + seed.
ArrangementPlan buildArrangementPlan(CompositionPlan composition, int seed) {
  final rng = Rng(seed ^ 0x5DEECE66D);
  final out = ArrangementPlan(
    title: _title(composition),
    summary: _summary(composition),
    tempoBpm: composition.tempoBpm,
  );

  final roles = <InstrumentRole>{};
  for (final section in composition.sections) {
    roles.addAll(section.roles);
  }
  final ordered = _trackOrder.where(roles.contains).toList();

  for (final role in ordered) {
    final resolved = composition.casting[role];
    final track = PlanTrack(
      role: roleToken(role),
      instrument: resolved?.token ?? '',
      instrumentName: resolved?.label ?? '',
      name: '${roleLabelEs(role)} · ${resolved?.label ?? ''}'.trim(),
      color: _trackOrder.indexOf(role),
      hasVolume: true,
      volumeDb: _volumeFor(role, resolved),
      hasPan: resolved != null && resolved.profile.panBias != 0,
      pan: _panFor(role, resolved),
    );

    for (final section in composition.sections) {
      if (!section.roles.contains(role)) continue;
      List<GeneratedNote> notes;
      switch (role) {
        case InstrumentRole.drums:
          notes = generateDrums(section, composition, rng);
          break;
        case InstrumentRole.bass:
          notes = generateBass(section, composition, rng);
          break;
        case InstrumentRole.chords:
        case InstrumentRole.pad:
        case InstrumentRole.strings:
        case InstrumentRole.arp:
          notes = generateChords(section, composition, rng, role: role);
          break;
        case InstrumentRole.melody:
          notes = generateMelody(section, composition, rng);
          break;
        case InstrumentRole.texture:
          notes = generateTexture(section, composition, rng);
          break;
        case InstrumentRole.fx:
          notes = generateFx(section, composition, rng);
          break;
        case InstrumentRole.percussion:
          // Latin/percussive layers reuse the drum grid lightly.
          notes = generateDrums(section, composition, rng)
              .where((n) => n.pitch >= 54) // shakers, congas, timbales…
              .toList();
          break;
        case InstrumentRole.brass:
        case InstrumentRole.woodwinds:
          notes = _generateSectionAccents(section, composition, rng, role);
          break;
        case InstrumentRole.other:
          continue;
      }
      if (notes.isEmpty) continue;
      final clip = PlanClip(
        startBeat: section.startBeat,
        lengthBeats: section.lengthBeats,
      );
      for (final note in notes) {
        final start = note.startBeat.clamp(0, section.lengthBeats - 0.05).toDouble();
        final maxLen = (section.lengthBeats - start).clamp(0.01, 64).toDouble();
        clip.notes.add(PlanNote(
          pitch: note.pitch.clamp(0, 127),
          startBeat: start,
          lengthBeats: note.lengthBeats.clamp(0.01, maxLen),
          velocity: note.velocity.clamp(0.01, 1),
        ));
      }
      // The engine extends clips to the last note; mirror that here so the
      // local validator sees exactly what the engine will build.
      for (final note in clip.notes) {
        final end = note.startBeat + note.lengthBeats;
        if (end > clip.lengthBeats) clip.lengthBeats = end;
      }
      track.clips.add(clip);
    }
    if (track.clips.isNotEmpty) out.tracks.add(track);
  }
  return out;
}

/// Brass/woodwinds: harmonised section accents (orchestral hits or answers).
List<GeneratedNote> _generateSectionAccents(
  PlannedSection section,
  CompositionPlan plan,
  Rng rng,
  InstrumentRole role,
) {
  final notes = <GeneratedNote>[];
  final profile = plan.casting[role]?.profile;
  final low = profile?.sweetLow ?? 52;
  final high = profile?.sweetHigh ?? 84;
  final harmonyPerBar = <List<int>>[];
  List<int>? previous;
  for (var bar = 0; bar < section.bars; bar++) {
    final voicing = voiceChord(
      section.chords[bar],
      lowMidi: low,
      highMidi: high,
      voices: role == InstrumentRole.brass ? 3 : 2,
      previous: previous,
    );
    previous = voicing;
    harmonyPerBar.add(voicing);
  }
  if (role == InstrumentRole.brass) {
    // Long swells at high intensity, stabs at medium.
    for (var bar = 0; bar < section.bars; bar++) {
      if (section.intensity >= 0.75) {
        for (final pitch in harmonyPerBar[bar]) {
          notes.add(GeneratedNote(pitch: pitch, startBeat: bar * 4.0, lengthBeats: 3.6, velocity: 0.8));
        }
      } else if (rng.chance(0.6)) {
        for (final pitch in harmonyPerBar[bar]) {
          notes.add(GeneratedNote(pitch: pitch, startBeat: bar * 4.0 + 2.0, lengthBeats: 1.0, velocity: 0.7));
        }
      }
    }
  } else {
    // Woodwinds: sparse answers echoing the melody register.
    for (var bar = 0; bar < section.bars; bar++) {
      if (!rng.chance(0.5)) continue;
      final tone = harmonyPerBar[bar].last;
      notes.add(GeneratedNote(pitch: tone, startBeat: bar * 4.0 + 2.5, lengthBeats: 1.2, velocity: 0.6));
      if (rng.chance(0.4)) {
        notes.add(GeneratedNote(
          pitch: tone + (rng.chance(0.5) ? 2 : -2),
          startBeat: bar * 4.0 + 3.5,
          lengthBeats: 0.4,
          velocity: 0.55,
        ));
      }
    }
  }
  return notes;
}

String _title(CompositionPlan composition) {
  final styleNames = {
    'pop': 'Pop', 'rock': 'Rock', 'edm': 'Electrónica', 'trap': 'Trap',
    'reggaeton': 'Reggaetón', 'lofi': 'Lo-Fi', 'rnb': 'R&B', 'folk': 'Acústico',
    'cinematic': 'Cinemática', 'latin': 'Latina', 'funk': 'Funk',
    'synthwave': 'Synthwave',
  };
  final core = composition.sections.isNotEmpty
      ? composition.sections
          .map((s) => _shortKind(s.section.kind))
          .where((k) => k.isNotEmpty)
          .take(4)
          .join('-')
      : 'tema';
  return '${styleNames[composition.style.id] ?? composition.style.name} · ${composition.key.name(spanish: true)} · $core';
}

String _shortKind(String kind) => switch (kind) {
      'intro' => 'Intro',
      'verse' => 'Verso',
      'preChorus' => 'Pre',
      'chorus' => 'Coro',
      'bridge' => 'Puente',
      'hook' => 'Hook',
      'drop' => 'Drop',
      'build' => 'Build',
      'breakdown' => 'Break',
      'solo' => 'Solo',
      'outro' => 'Outro',
      'theme' => 'Tema',
      'development' => 'Desarrollo',
      'climax' => 'Clímax',
      'coda' => 'Coda',
      _ => '',
    };

String _summary(CompositionPlan composition) {
  final roman = composition.sections.isNotEmpty
      ? composition.sections.first.chords.map((c) => c.symbol).join(' | ')
      : '';
  return '${composition.style.nameEs} a ${composition.tempoBpm.round()} bpm en '
      '${composition.key.name(spanish: true)}. Forma: ${composition.form.id} '
      '(${composition.totalBars} compases). Progresión: $roman. '
      'Instrumentos: ${composition.casting.values.map((i) => i.label).take(6).join(', ')}.';
}
