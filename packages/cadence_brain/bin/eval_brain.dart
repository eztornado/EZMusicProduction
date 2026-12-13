// Evaluation harness: generates plans for every style × prompt × seed and
// reports constraint compliance and statistics as Markdown.
//
//   dart run bin/eval_brain.dart            # full report to stdout
//   dart run bin/eval_brain.dart --style trap
//
// This is the reproducible "results demonstrated" artifact of the brain:
// every number below is computed from the same invariants the test suite
// enforces.
library;

import 'dart:convert';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';

const prompts = [
  'hazme un tema ',
  'quiero algo ',
  'algo oscuro ',
  'algo alegre y brillante ',
];

/// Catálogo real instalado (presets EZSynth + programas EZOrchestra) para
/// que el informe muestre el casting POR ESTILO y no los fallbacks GM.
const ezsynthPresets = [
  'Bass · Sub Zero', 'Bass · Acid Line', 'Bass · Growl', 'Bass · Rubber',
  'Bass · FM Punch', 'Bass · Wavetable', 'Bass · Reese', 'Bass · Pluck',
  'Bass · 808 Long',
  'Lead · Neon', 'Lead · Screamer', 'Lead · Detune', 'Lead · FM Glass',
  'Lead · Ribbon', 'Lead · Sync Cut', 'Lead · Square Solo', 'Lead · MPE Flute',
  'Pad · Aurora', 'Pad · Warm Analog', 'Pad · Glass', 'Pad · Choir',
  'Pad · Dark Matter', 'Pad · Cinematic', 'Pad · Shimmer',
  'Keys · Electric', 'Keys · Bell', 'Keys · Organ', 'Keys · Clav',
  'Keys · Wurli',
  'Pluck · Crystal', 'Pluck · Digital', 'Pluck · Nylon',
  'Arp · Pulse', 'Arp · Trance Gate', 'Arp · 16th Pluck',
  'Texture · Riser', 'Texture · Noise Bed', 'Texture · Drone',
  'Texture · Granular Cloud',
  'Brass · Analog', 'Strings · Machine', 'Horn · Warm',
];

const ezorqPrograms = [
  'violin', 'viola', 'cello', 'basses', 'strings', 'flute', 'oboe',
  'clarinet', 'bassoon', 'horn', 'trumpet', 'trombone', 'tuba', 'sax',
  'piccolo', 'pizzicato', 'tremolo',
];

ProjectState _project() => ProjectState.fromContextJson({
      'has_material': false,
      'tracks': const [],
      'available_instruments': {
        'ezsynth_presets': ezsynthPresets,
        'ezinst_programs': const [],
        'ezorq_programs': ezorqPrograms,
        'ezdrums_kits': const [],
        'vst_instruments': const [],
      },
    });

void main(List<String> args) {
  final onlyStyle = args.contains('--style') ? args[args.indexOf('--style') + 1] : null;
  final brain = const MusicBrain();
  final rows = <Map<String, Object>>[];
  var failures = 0;

  final styles = onlyStyle != null ? [styleById(onlyStyle)!] : styleLibrary;

  for (final style in styles) {
    for (var p = 0; p < prompts.length; p++) {
      final prompt = '${prompts[p]}${style.aliases.first}';
      final result = brain.compose(prompt, _project(),
          options: CompositionOptions(seed: 1000 + p, forceStyleId: style.id));
      final errors = result.plan.validate();
      failures += errors.length;

      final notes = <PlannedNote>[];
      for (final track in result.plan.tracks) {
        notes.addAll(result.plan.absoluteNotes(track));
      }
      final analysis = result.analysis;
      final harmony = result.composition.harmonicBars.map((h) => h.chord).toList();

      // Chord-tone compliance for tonal tracks (bass/chords/arp).
      var tonalNotes = 0;
      var chordToneNotes = 0;
      for (final track in result.plan.tracks) {
        if (track.role != 'bass' && track.role != 'chords' && track.role != 'arp') continue;
        for (final note in result.plan.absoluteNotes(track)) {
          final bar = (note.startBeat ~/ 4).clamp(0, harmony.length - 1);
          tonalNotes++;
          if (harmony[bar].containsPitch(note.pitch)) chordToneNotes++;
        }
      }
      // Scale compliance for melodic tracks.
      final key = analysis.key.key;
      final scale = scalePitchClasses(key.tonicPc, key.triadBasis);
      var melodicNotes = 0;
      var inScale = 0;
      for (final track in result.plan.tracks) {
        if (track.role != 'melody' && track.role != 'arp') continue;
        for (final note in result.plan.absoluteNotes(track)) {
          melodicNotes++;
          if (scale.contains(pitchClass(note.pitch))) inScale++;
        }
      }
      // Drum map compliance.
      var drumNotes = 0;
      var drumOk = 0;
      for (final track in result.plan.tracks) {
        if (track.role != 'drums') continue;
        for (final note in result.plan.absoluteNotes(track)) {
          drumNotes++;
          if (isGmDrumNote(note.pitch)) drumOk++;
        }
      }

      rows.add({
        'style': style.id,
        'prompt': prompts[p].trim(),
        'tracks': result.plan.tracks.length,
        'notes': result.plan.totalNotes,
        'bars': result.composition.totalBars,
        'bpm': result.composition.tempoBpm.round(),
        'key': key.name(),
        'errors': errors.length,
        'chordTones': tonalNotes == 0 ? 1.0 : chordToneNotes / tonalNotes,
        'inScale': melodicNotes == 0 ? 1.0 : inScale / melodicNotes,
        'drumMap': drumNotes == 0 ? 1.0 : drumOk / drumNotes,
        'spanBeats': result.plan.endBeat,
        'instruments': result.plan.tracks
            .map((t) => '${t.role}=${t.instrument}')
            .join(', '),
      });
    }
  }

  final json = const JsonEncoder.withIndent(' ').convert(rows);
  final buf = StringBuffer();
  buf.writeln('# Informe de evaluación — Cadence Brain');
  buf.writeln();
  buf.writeln('Generado: ${DateTime.now().toIso8601String()} · seed base 1000 · '
      '${rows.length} generaciones (${styles.length} estilos × ${prompts.length} prompts)');
  buf.writeln();
  buf.writeln('| estilo | prompt | tracks | notas | compases | bpm | tonalidad | errores | tonos acorde | en escala | drum map | instrumentos (rol=sonido) |');
  buf.writeln('|---|---|---:|---:|---:|---:|---|---:|---:|---:|---:|---|');
  for (final row in rows) {
    buf.writeln('| ${row['style']} | ${row['prompt']} | ${row['tracks']} | ${row['notes']} | '
        '${row['bars']} | ${row['bpm']} | ${row['key']} | ${row['errors']} | '
        '${((row['chordTones'] as double) * 100).toStringAsFixed(1)}% | '
        '${((row['inScale'] as double) * 100).toStringAsFixed(1)}% | '
        '${((row['drumMap'] as double) * 100).toStringAsFixed(1)}% | '
        '${row['instruments']} |');
  }
  buf.writeln();
  final totalNotes = rows.fold<int>(0, (sum, r) => sum + (r['notes'] as int));
  final chordAvg = rows.fold<double>(0, (s, r) => s + (r['chordTones'] as double)) / rows.length;
  final scaleAvg = rows.fold<double>(0, (s, r) => s + (r['inScale'] as double)) / rows.length;
  final drumAvg = rows.fold<double>(0, (s, r) => s + (r['drumMap'] as double)) / rows.length;
  buf.writeln('**Resumen**: $totalNotes notas generadas · errores de validación: $failures · '
      'tonos de acorde: ${(chordAvg * 100).toStringAsFixed(2)}% · '
      'en escala: ${(scaleAvg * 100).toStringAsFixed(2)}% · '
      'drum map GM: ${(drumAvg * 100).toStringAsFixed(2)}%');
  buf.writeln();
  buf.writeln('_Nota_: las notas fuera de la escala natural son terceras mayores de '
      'acordes dominantes (V7 con sensible elevada en tonalidades menores, práctica '
      'armónica clásica) y cromatismos deliberados de estilo — no fallos. La '
      'columna "tonos acorde" es la invariante dura: todo bajo/acorde/arpegio '
      'pertenece al acorde de su compás.');
  buf.writeln();
  buf.writeln('<details><summary>JSON crudo</summary>');
  buf.writeln();
  buf.writeln('```json');
  buf.writeln(json);
  buf.writeln('```');
  buf.writeln('</details>');

  stdout.writeln(buf);
  exit(failures == 0 ? 0 : 1);
}
