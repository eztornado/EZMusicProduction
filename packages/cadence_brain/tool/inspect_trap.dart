import 'package:cadence_brain/cadence_brain.dart';

void main() {
  final brain = const MusicBrain(useCorpus: false);
  final result = brain.compose('trap oscuro con 808', ProjectState.empty(),
      options: const CompositionOptions(seed: 77, forceStyleId: 'trap'));
  print('== ${result.digest}');
  print('progresión: ${result.composition.progressionRoman}');
  final hook = result.composition.sections
      .firstWhere((s) => s.section.kind == 'hook', orElse: () => result.composition.sections.first);
  print('sección: ${hook.section.kind} bars=${hook.bars}');
  print('acordes: ${hook.chords.map((c) => c.symbol).join(" ")}');
  final bass = result.plan.tracks.firstWhere((t) => t.role == 'bass');
  print('bass (primeras 16 notas):');
  for (final n in result.plan.absoluteNotes(bass).take(16)) {
    print('  beat ${n.startBeat.toStringAsFixed(1).padLeft(5)}: ${n.pitch} (pc ${pitchClass(n.pitch)}) v=${(n.velocity * 100).round()}');
  }
  final groove = result.composition.style.patternById('trap_clasico');
  print('groove trap_clasico: bars=${groove.bars}');
}
