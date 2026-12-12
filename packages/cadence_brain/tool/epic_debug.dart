import 'package:cadence_brain/cadence_brain.dart';

void main() {
  final brain = const MusicBrain(useCorpus: true);
  final result = brain.compose('intro orquestal épica', ProjectState.empty(),
      options: const CompositionOptions(seed: 3));
  print('estilo: ${result.composition.style.id} (confianza ${result.intent.styleConfidence})');
  print('energy: ${result.intent.energyBias}');
  print('tracks: ${result.plan.tracks.map((t) => t.role).join(", ")}');
  print('forma: ${result.composition.form.id}');
  for (final s in result.composition.sections) {
    print('  ${s.section.kind} (${s.bars} bars, i=${s.intensity.toStringAsFixed(2)}): ${s.roles.map((r) => r.name).join(", ")}');
  }
  final melody = result.plan.tracks.where((t) => t.role == 'melody');
  for (final t in melody) {
    print('melody notes: ${t.noteCount} primeras: ${result.plan.absoluteNotes(t).take(6).map((n) => n.pitch).join(",")}');
  }
}
