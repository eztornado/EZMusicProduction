import 'package:cadence_brain/cadence_brain.dart';

void main() {
  final brain = const MusicBrain(useCorpus: false);
  final result = brain.compose('trap oscuro con 808', ProjectState.empty(),
      options: const CompositionOptions(seed: 77, forceStyleId: 'trap'));
  print('key: ${result.composition.key.name()}');
  print('progresión: ${result.composition.progressionRoman}');
  for (final s in result.composition.sections) {
    print('sección ${s.section.kind} (si=${result.composition.sections.indexOf(s)}) bars=${s.startBar}..${s.startBar + s.bars - 1} intensity=${s.intensity}');
    print('  chords: ${s.chords.map((c) => c.symbol).join(" ")}');
  }
  final bass = result.plan.tracks.firstWhere((t) => t.role == 'bass');
  print('bass notes (primeros 24):');
  for (final n in result.plan.absoluteNotes(bass).take(24)) {
    final bar = (n.startBeat / 4).floor();
    print('  bar$bar: ${n.pitch} (${pitchClass(n.pitch)}) @${n.startBeat}');
  }
}
