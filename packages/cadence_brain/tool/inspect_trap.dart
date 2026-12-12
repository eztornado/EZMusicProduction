import 'package:cadence_brain/cadence_brain.dart';

void main() {
  final brain = const MusicBrain(useCorpus: false);
  final result = brain.compose('trap oscuro con 808', ProjectState.empty(),
      options: const CompositionOptions(seed: 77, forceStyleId: 'trap'));
  print('== ${result.digest}');
  print('progresión: ${result.composition.progressionRoman}');
  final hook = result.composition.sections
      .firstWhere((s) => s.section.kind == 'hook', orElse: () => result.composition.sections.first);
  print('sección: ${hook.section.kind} bars=${hook.bars} roles=${hook.roles.map(roleToken).join(",")}');
  for (final track in result.plan.tracks) {
    final notes = result.plan.absoluteNotes(track).where((n) => n.startBeat < 16).toList();
    print('\n[${track.role}] ${track.instrumentName} — notas primeros 4 compases: ${notes.length}');
    final sb = StringBuffer();
    for (final n in notes.take(28)) {
      sb.write('${n.pitch}@${n.startBeat.toStringAsFixed(2)}(${n.lengthBeats.toStringAsFixed(2)},v=${(n.velocity * 100).round()}) ');
    }
    print(sb);
  }
}
