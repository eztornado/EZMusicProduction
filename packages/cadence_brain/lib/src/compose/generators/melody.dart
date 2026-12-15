// Melody generator: phrase-based, question/answer structure.
//
// Each style carries crafted 2-bar phrase cells — a rhythm plus CUMULATIVE
// scale-degree movements (the walk continues from where the previous note
// landed). Phrases alternate statement (question) and answer (resolving
// ending); question cells are picked with variety (never the same twice in
// a row), later phrases sequence the material up or down, and hook/climax
// sections lift the register an octave. Strong beats anchor to chord tones
// only when the snap is small (≤2 semitones) so the contour survives;
// consecutive repeated pitches are broken by a scale-step move. The last
// note of a resolving phrase lands on the next chord's root or third.
library;

import '../../knowledge/instruments.dart';
import '../../knowledge/theory.dart';
import '../melody_idea.dart';
import '../rng.dart';
import '../planner.dart';
import 'drums.dart' show GeneratedNote;

/// A crafted 2-bar phrase cell.
///
/// `onsets` are beats within the phrase (0..8); `steps` are scale-degree
/// MOVEMENTS applied cumulatively from the phrase's running degree;
/// `lengths` the note durations. `resolve` marks answer phrases whose last
/// note targets the next chord's root or third.
class MelodyCell {
  const MelodyCell(
    this.id, {
    required this.onsets,
    required this.steps,
    required this.lengths,
    this.resolve = false,
    this.lift = 0,
  });

  final String id;
  final List<double> onsets;
  final List<int> steps;
  final List<double> lengths;
  final bool resolve;
  final int lift;
}

/// Crafted phrase cells per style: two question/answer pairs with the
/// character of the genre (q2/a2 add rhythmic or contour contrast so a
/// 64-bar section does not loop the same 2 bars). Generic cells cover
/// unlisted styles.
const Map<String, List<MelodyCell>> _cellsByStyle = {
  'pop': [
    MelodyCell(
      'pop_q1',
      onsets: [0, 1, 2, 4, 5, 6],
      steps: [0, 1, 1, -1, -1, -2],
      lengths: [1, 0.9, 1.4, 1, 0.9, 1.4],
    ),
    MelodyCell(
      'pop_a1',
      onsets: [0, 1, 2, 4, 5, 6],
      steps: [-2, -1, 0, 1, 0, -1],
      lengths: [1, 0.9, 1.4, 1, 0.9, 1.4],
      resolve: true,
    ),
    MelodyCell(
      'pop_q2',
      onsets: [0, 1, 2, 3, 4.5, 6],
      steps: [2, 1, 0, -1, 0, -1],
      lengths: [1, 0.9, 0.9, 1.4, 0.9, 1.4],
    ),
    MelodyCell(
      'pop_a2',
      onsets: [0, 1.5, 3, 4, 5.5, 6.5],
      steps: [1, 0, -1, -2, 0, -2],
      lengths: [1.2, 0.9, 1, 0.9, 0.7, 1.5],
      resolve: true,
    ),
  ],
  'rock': [
    MelodyCell(
      'rock_q1',
      onsets: [0, 0.5, 2, 3, 4, 6],
      steps: [0, 0, 3, 2, 0, -1],
      lengths: [0.5, 1.4, 1, 0.9, 1.4, 1.4],
    ),
    MelodyCell(
      'rock_a1',
      onsets: [0, 0.5, 2, 4, 5, 6],
      steps: [-1, -1, -2, -1, 0, -2],
      lengths: [0.5, 1.4, 1, 0.9, 0.9, 1.4],
      resolve: true,
    ),
    MelodyCell(
      'rock_q2',
      onsets: [0, 2, 3, 4, 5, 6],
      steps: [3, 2, 1, 0, 1, 0],
      lengths: [2, 1, 0.9, 0.9, 0.9, 1.4],
    ),
    MelodyCell(
      'rock_a2',
      onsets: [0, 0.5, 2, 4, 6],
      steps: [1, 0, -1, 0, -2],
      lengths: [0.5, 1.4, 1.4, 1.8, 2],
      resolve: true,
    ),
  ],
  'trap': [
    MelodyCell(
      'trap_q1',
      onsets: [0, 1.5, 3, 4.5, 6, 7],
      steps: [2, -1, 1, 0, -2, 1],
      lengths: [1.2, 0.9, 1.2, 0.9, 1.2, 0.6],
    ),
    MelodyCell(
      'trap_a1',
      onsets: [0, 1.5, 3, 6],
      steps: [1, 0, -2, -3],
      lengths: [1.5, 1.2, 2.4, 1.2],
      resolve: true,
    ),
    MelodyCell(
      'trap_q2',
      onsets: [0, 0.75, 3, 4.5, 7],
      steps: [1, 1, 2, 0, 1],
      lengths: [1.2, 0.6, 1.2, 1.2, 0.6],
    ),
    MelodyCell(
      'trap_a2',
      onsets: [0, 1.5, 3, 4.5, 6],
      steps: [-1, 0, -1, -2, -3],
      lengths: [1.2, 1.2, 0.9, 0.9, 1.8],
      resolve: true,
    ),
  ],
  'edm': [
    MelodyCell(
      'edm_q1',
      onsets: [0, 0.5, 2, 2.5, 4, 4.5, 6],
      steps: [0, 1, 2, 1, 0, 1, 2],
      lengths: [0.45, 0.45, 1.2, 0.45, 0.45, 0.45, 1.2],
    ),
    MelodyCell(
      'edm_a1',
      onsets: [0, 0.5, 2, 2.5, 4, 4.5, 6],
      steps: [-1, 0, 1, 0, -1, -2, -3],
      lengths: [0.45, 0.45, 1.2, 0.45, 0.45, 0.45, 1.2],
      resolve: true,
    ),
    MelodyCell(
      'edm_q2',
      onsets: [0, 0.5, 1, 2, 4, 6, 7],
      steps: [2, 1, 0, 1, 2, 1, 0],
      lengths: [0.45, 0.45, 0.9, 1.4, 1.4, 0.9, 1],
    ),
    MelodyCell(
      'edm_a2',
      onsets: [0, 2, 4, 4.5, 6],
      steps: [0, -1, -2, 0, -3],
      lengths: [1.4, 1.4, 0.45, 0.45, 1.6],
      resolve: true,
    ),
  ],
  'reggaeton': [
    MelodyCell(
      'rgtn_q1',
      onsets: [0, 1, 2, 3, 4, 5, 6, 7],
      steps: [0, 1, 0, -1, 0, 1, 0, -1],
      lengths: [0.85, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85],
    ),
    MelodyCell(
      'rgtn_a1',
      onsets: [0, 1, 2, 4, 6, 7],
      steps: [1, 0, -1, 0, 1, -2],
      lengths: [0.85, 0.85, 1.4, 0.85, 0.85, 1.2],
      resolve: true,
    ),
    MelodyCell(
      'rgtn_q2',
      onsets: [0, 1, 2, 3, 4, 5, 6, 7],
      steps: [2, 1, 0, 1, 0, -1, -2, 0],
      lengths: [0.85, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85],
    ),
    MelodyCell(
      'rgtn_a2',
      onsets: [0, 2, 4, 5, 6, 7],
      steps: [1, 0, -1, 0, -1, -2],
      lengths: [1.4, 1.4, 0.85, 0.85, 0.85, 1.2],
      resolve: true,
    ),
  ],
  'lofi': [
    MelodyCell(
      'lofi_q1',
      onsets: [0, 1.5, 3, 5, 6.5],
      steps: [0, 2, 1, -1, 0],
      lengths: [1.4, 1.2, 1.6, 1.2, 1.4],
    ),
    MelodyCell(
      'lofi_a1',
      onsets: [0, 2, 4, 6],
      steps: [1, -1, 0, -2],
      lengths: [1.8, 1.6, 1.8, 1.6],
      resolve: true,
    ),
    MelodyCell(
      'lofi_q2',
      onsets: [0, 1.5, 3, 4.5, 6],
      steps: [1, 1, 0, -1, -1],
      lengths: [1.2, 1.4, 1.2, 1.4, 1.6],
    ),
    MelodyCell(
      'lofi_a2',
      onsets: [0, 2, 4, 6],
      steps: [0, 1, -1, -1],
      lengths: [1.8, 1.4, 1.8, 2],
      resolve: true,
    ),
  ],
  'rnb': [
    MelodyCell(
      'rnb_q1',
      onsets: [0, 0.75, 1.5, 3, 4, 5.5, 7],
      steps: [0, 1, 1, -1, 0, 2, -1],
      lengths: [0.7, 0.7, 1.2, 0.9, 1.2, 0.7, 0.9],
    ),
    MelodyCell(
      'rnb_a1',
      onsets: [0, 0.75, 2, 3.5, 5, 6.5],
      steps: [-1, 0, 1, 0, -1, -2],
      lengths: [0.7, 1.2, 0.9, 1.2, 0.9, 1.2],
      resolve: true,
    ),
    MelodyCell(
      'rnb_q2',
      onsets: [0, 1.5, 3, 4.5, 6, 7],
      steps: [1, 0, 2, 0, -1, 1],
      lengths: [1.2, 1.2, 1, 1, 0.7, 1],
    ),
    MelodyCell(
      'rnb_a2',
      onsets: [0, 2, 3.5, 5, 6.5],
      steps: [1, -1, 0, -1, -3],
      lengths: [1.4, 1.2, 1.2, 1.2, 1.5],
      resolve: true,
    ),
  ],
  'folk': [
    MelodyCell(
      'folk_q1',
      onsets: [0, 1, 2, 3, 4, 5, 6, 7],
      steps: [0, 1, 1, 0, 1, 0, -1, 0],
      lengths: [0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 1.2],
    ),
    MelodyCell(
      'folk_a1',
      onsets: [0, 1, 2, 3, 4, 6, 7],
      steps: [1, 1, 0, -1, 0, 1, -2],
      lengths: [0.9, 0.9, 0.9, 0.9, 1.4, 0.9, 1.2],
      resolve: true,
    ),
    MelodyCell(
      'folk_q2',
      onsets: [0, 1, 2, 4, 5, 6],
      steps: [2, 1, 0, 1, 0, -1],
      lengths: [0.9, 0.9, 1.4, 0.9, 0.9, 1.4],
    ),
    MelodyCell(
      'folk_a2',
      onsets: [0, 2, 3, 4, 6],
      steps: [1, 0, -1, 0, -2],
      lengths: [1.4, 1, 0.9, 1.4, 2],
      resolve: true,
    ),
  ],
  'cinematic': [
    MelodyCell('cine_q1', onsets: [0, 4], steps: [0, 2], lengths: [4, 4]),
    MelodyCell(
      'cine_a1',
      onsets: [0, 4],
      steps: [-1, -1],
      lengths: [4, 4],
      resolve: true,
    ),
    MelodyCell(
      'cine_q2',
      onsets: [0, 3, 4],
      steps: [2, 0, 1],
      lengths: [3, 1, 4],
    ),
    MelodyCell(
      'cine_a2',
      onsets: [0, 4, 6],
      steps: [1, -1, -2],
      lengths: [4, 1.5, 2],
      resolve: true,
    ),
  ],
  'latin': [
    MelodyCell(
      'latin_q1',
      onsets: [0, 1, 1.5, 3, 4, 5, 5.5, 7],
      steps: [0, 1, 0, 2, 0, 1, 0, -1],
      lengths: [0.9, 0.45, 0.9, 0.9, 0.9, 0.45, 0.9, 0.9],
    ),
    MelodyCell(
      'latin_a1',
      onsets: [0, 1, 1.5, 3, 4, 6],
      steps: [-1, 0, 1, 0, -1, -2],
      lengths: [0.9, 0.45, 1.4, 0.9, 0.9, 1.2],
      resolve: true,
    ),
    MelodyCell(
      'latin_q2',
      onsets: [0, 1, 2, 3, 5, 6, 7],
      steps: [2, 1, 0, 1, 0, 1, 0],
      lengths: [0.9, 0.9, 0.9, 1.4, 0.9, 0.9, 1],
    ),
    MelodyCell(
      'latin_a2',
      onsets: [0, 1, 3, 4, 6, 7],
      steps: [-1, 0, -1, 0, -2, -3],
      lengths: [0.9, 1.4, 0.9, 1.4, 0.9, 1.2],
      resolve: true,
    ),
  ],
  'funk': [
    MelodyCell(
      'funk_q1',
      onsets: [0, 0.75, 1.5, 3, 4, 4.75, 6],
      steps: [0, 1, 0, 2, 0, -1, 0],
      lengths: [0.7, 0.45, 0.9, 0.9, 0.7, 0.45, 1.2],
    ),
    MelodyCell(
      'funk_a1',
      onsets: [0, 0.75, 2, 3, 4.5, 6],
      steps: [-1, 0, 1, 0, -1, -2],
      lengths: [0.7, 0.45, 0.9, 0.9, 0.9, 1.2],
      resolve: true,
    ),
    MelodyCell(
      'funk_q2',
      onsets: [0, 0.5, 1.5, 3, 4.5, 5.5, 7],
      steps: [1, 1, 0, 2, 1, 0, -1],
      lengths: [0.5, 0.9, 1.2, 1, 0.9, 0.9, 1],
    ),
    MelodyCell(
      'funk_a2',
      onsets: [0, 1, 2.5, 4, 6],
      steps: [-1, 0, -1, 1, -3],
      lengths: [0.9, 1.2, 1.2, 1.4, 1.6],
      resolve: true,
    ),
  ],
  'synthwave': [
    MelodyCell(
      'synth_q1',
      onsets: [0, 1, 2, 3, 4, 5, 6, 7],
      steps: [0, 1, 2, 3, 2, 1, 0, -1],
      lengths: [0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9],
    ),
    MelodyCell(
      'synth_a1',
      onsets: [0, 2, 4, 6],
      steps: [1, 0, -1, -2],
      lengths: [1.8, 1.8, 1.8, 1.8],
      resolve: true,
    ),
    MelodyCell(
      'synth_q2',
      onsets: [0, 1, 2, 4, 5, 6, 7],
      steps: [2, 1, 0, 1, 0, -1, -2],
      lengths: [0.9, 0.9, 1.4, 0.9, 0.9, 0.9, 1],
    ),
    MelodyCell(
      'synth_a2',
      onsets: [0, 2, 4, 6],
      steps: [-1, 0, 1, -3],
      lengths: [1.8, 1.8, 1.4, 2],
      resolve: true,
    ),
  ],
};

const List<MelodyCell> _genericCells = [
  MelodyCell(
    'generic_q1',
    onsets: [0, 1, 2, 4, 5, 6],
    steps: [0, 1, 1, -1, 0, -1],
    lengths: [1, 0.9, 1.4, 1, 0.9, 1.4],
  ),
  MelodyCell(
    'generic_a1',
    onsets: [0, 1, 2, 4, 6],
    steps: [1, 1, 0, -1, -2],
    lengths: [1, 0.9, 1.4, 1.4, 1.2],
    resolve: true,
  ),
  MelodyCell(
    'generic_q2',
    onsets: [0, 1.5, 3, 4.5, 6],
    steps: [2, 1, 0, -1, -1],
    lengths: [1.2, 1.2, 1.4, 1.2, 1.4],
  ),
  MelodyCell(
    'generic_a2',
    onsets: [0, 2, 4, 6],
    steps: [1, -1, 0, -2],
    lengths: [1.6, 1.6, 1.6, 1.6],
    resolve: true,
  ),
];

List<MelodyCell> _cellsFor(CompositionPlan plan) =>
    _cellsByStyle[plan.style.id] ?? _genericCells;

List<GeneratedNote> generateMelody(
  PlannedSection section,
  CompositionPlan plan,
  Rng rng,
) {
  final notes = <GeneratedNote>[];
  if (!section.roles.contains(InstrumentRole.melody)) return notes;
  // El prompt manda: si el LLM ha investigado y diseñado un motivo, la
  // melodía SE COMPONE a partir de él (no se elige una celda del estilo).
  final idea = plan.melodyIdea;
  if (idea != null && idea.isValid) {
    return _generateFromMotif(section, plan, rng, idea);
  }
  final melodyStyle = plan.style.melodyStyle;
  final tonicPc = plan.key.tonicPc;
  final scale = scalePitchClasses(tonicPc, plan.key.triadBasis);

  final cells = _cellsFor(plan);
  final questions = cells.where((c) => !c.resolve).toList();
  final answers = cells.where((c) => c.resolve).toList();

  // Register emphasis: hook/climax/drop sections sit higher (arrangement
  // energy), and later phrases sequence the material ±2 scale degrees.
  final sectionLift = switch (section.section.kind) {
    'hook' || 'climax' || 'drop' => 2,
    'bridge' => -1,
    _ => 0,
  };
  final isSparseStyle = melodyStyle.density < 0.35;

  MelodyCell? lastQuestion;
  var degree = 0; // running scale-degree (cumulative walk)
  var prevPitch = -1;
  var prevPrevPitch = -1;

  final phrases = (section.bars / 2).floor().clamp(1, 16);
  for (var phrase = 0; phrase < phrases; phrase++) {
    // Cada celda ocupa 2 compases (8 beats): la frase AVANZA 8 beats.
    // (El generador original avanzaba 2 beats y comprimía/solapaba todas
    // las frases en el primer compás y medio de la sección.)
    final phraseBase = phrase * 8.0;
    final chord =
        section.chords[(phrase * 2).clamp(0, section.chords.length - 1)];
    final nextChord =
        section.chords[(phrase * 2 + 1).clamp(0, section.chords.length - 1)];
    final isAnswer = phrase.isOdd;

    // Pick a cell: variety for questions (never the same twice running);
    // answers alternate their own pool.
    final cell =
        isAnswer
            ? (answers.isNotEmpty
                ? answers[rng.nextInt(answers.length)]
                : questions.first)
            : () {
              var pick = questions[rng.nextInt(questions.length)];
              var guard = 0;
              while (identical(pick, lastQuestion) &&
                  questions.length > 1 &&
                  guard++ < 4) {
                pick = questions[rng.nextInt(questions.length)];
              }
              return pick;
            }();
    if (!isAnswer) lastQuestion = cell;

    final sequenceLift = switch (phrase) {
      0 || 1 => 0,
      2 || 3 => rng.chance(0.5) ? 2 : -2,
      _ => rng.pick(const [0, 2, -2]),
    };
    final lift = sectionLift + sequenceLift;

    var take = cell.onsets.length;
    if (isSparseStyle && rng.chance(0.5)) {
      take = (take * 0.7).floor().clamp(2, cell.onsets.length);
    }
    // Rhythmic variation: occasionally drop one non-first onset so phrases
    // breathe differently instead of looping identical rhythms.
    final dropIndex =
        (!isSparseStyle && take > 3 && rng.chance(0.3))
            ? 1 + rng.nextInt(take - 1)
            : -1;

    // The walk drifts back toward the center so long sections stay singable.
    if (degree.abs() > 4) degree = degree ~/ 2;

    var written = 0;
    for (var i = 0; i < take; i++) {
      if (i == dropIndex) continue;
      final onset = phraseBase + cell.onsets[i];
      final strongBeat = (cell.onsets[i] % 1.0) == 0;
      final isPhraseEnd = written == take - 1 - (dropIndex >= 0 ? 1 : 0);

      degree += cell.steps[i.clamp(0, cell.steps.length - 1)];
      var pitch = _pitchForDegree(
        plan.key,
        degree + lift + cell.lift,
        melodyStyle.lowMidi,
        melodyStyle.highMidi,
      );

      // First note of the phrase and strong beats anchor to chord tones,
      // but only when the snap is small: forcing a far tone flattens the
      // contour into repeated notes.
      if ((i == 0 || strongBeat) && !chord.containsPitch(pitch)) {
        final snapped = _nearestChordTone(pitch, chord, scale);
        if ((snapped - pitch).abs() <= 2) pitch = snapped;
      }
      if (!scale.contains(pitchClass(pitch))) {
        pitch = snapPitchToScale(pitch, tonicPc, plan.key.triadBasis);
      }
      // Repeated-pitch guard: when the movement intended motion but the
      // snapping collapsed onto the previous note, step along the scale.
      if (pitch == prevPitch &&
          cell.steps[i.clamp(0, cell.steps.length - 1)] != 0) {
        pitch = _scaleNeighbor(pitch, plan.key, up: rng.chance(0.6));
      }
      // Resolving phrases land their last note on the NEXT chord's root or
      // third (real harmonic resolution into the following bar).
      if (isPhraseEnd && cell.resolve) {
        final target = _nearestChordTone(pitch, nextChord, scale);
        if (target != prevPitch) pitch = target;
      }
      // Never three identical notes in a row: a third repeat always steps
      // along the scale (intentional repeats stay at most two).
      if (pitch == prevPitch && prevPitch == prevPrevPitch) {
        pitch = _scaleNeighbor(pitch, plan.key, up: rng.chance(0.6));
      }

      final nextOnset =
          i + 1 < take
              ? phraseBase + cell.onsets[i + 1]
              : phraseBase + 8.0; // fin de la frase de 2 compases
      var length = cell.lengths[i.clamp(0, cell.lengths.length - 1)];
      // Phrase ends breathe; answers end longer (call/response shape).
      if (isPhraseEnd) length = isAnswer ? 1.6 : 1.1;
      final safeLength = (nextOnset - onset - 0.02).clamp(0.15, length);

      final velocity = (0.62 +
              0.22 * section.intensity +
              (phrase == 0 ? 0.05 : 0) +
              rng.jitter(0.05))
          .clamp(0.45, 0.95);

      notes.add(
        GeneratedNote(
          pitch: pitch,
          startBeat: onset,
          lengthBeats: safeLength,
          velocity: velocity,
        ),
      );
      prevPrevPitch = prevPitch;
      prevPitch = pitch;
      written++;
    }
  }

  // Motif identity: lift the HOOK/climax sections by an octave (register
  // contrast between sections is how arrangements build energy).
  if (section.intensity >= 0.9) {
    for (var i = 0; i < notes.length; i++) {
      final n = notes[i];
      if (n.pitch < melodyStyle.highMidi - 5) {
        notes[i] = GeneratedNote(
          pitch: n.pitch + 12,
          startBeat: n.startBeat,
          lengthBeats: n.lengthBeats,
          velocity: (n.velocity + 0.06).clamp(0.3, 0.98),
        );
      }
    }
  }

  return _resolveOverlaps(_dedupeSort(notes));
}

/// Composición melódica a partir del motivo del prompt.
///
/// El motivo es el ADN (grados + ritmo + registro). Se desarrolla con
/// estructura de pregunta/respuesta: declaración, respuesta que resuelve,
/// secuencia transportada y variación rítmica/retrógrada, manteniendo la
/// identidad del motivo. Los tiempos fuertes se anclan al acorde cuando el
/// anclaje es cercano (≤2 semitonos) para no deformar el contorno.
List<GeneratedNote> _generateFromMotif(
  PlannedSection section,
  CompositionPlan plan,
  Rng rng,
  MelodyIdea idea,
) {
  final notes = <GeneratedNote>[];
  final key = plan.key;
  final scale = scalePitchClasses(key.tonicPc, key.triadBasis);
  final low = idea.lowMidi;
  final high = idea.highMidi;
  final density = idea.density ?? plan.style.melodyStyle.density;
  final sectionLift = switch (section.section.kind) {
    'hook' || 'climax' || 'drop' => 2,
    'bridge' => -1,
    _ => 0,
  };
  final phrases = (section.bars / 2).floor().clamp(1, 16);
  var prevPitch = -1;
  var prevPrevPitch = -1;
  final motif = idea.degrees;

  for (var phrase = 0; phrase < phrases; phrase++) {
    final phraseBase = phrase * 8.0;
    final isAnswer = phrase.isOdd;
    final chord =
        section.chords[(phrase * 2).clamp(0, section.chords.length - 1)];
    final nextChord =
        section.chords[(phrase * 2 + 1).clamp(0, section.chords.length - 1)];

    // Desarrollo del motivo en ciclos de 4 frases.
    var degrees = List<int>.of(motif);
    var rhythm =
        idea.rhythm.isNotEmpty ? List<double>.of(idea.rhythm) : <double>[];
    switch (phrase % 4) {
      case 1:
        // Respuesta: a veces invierte el contorno (misma identidad, otra
        // cara) y siempre resuelve la última nota al acorde siguiente.
        if (rng.chance(0.25)) {
          degrees = degrees.map((d) => -d).toList();
        }
        break;
      case 2:
        // Secuencia: transporta el motivo ±2 grados (desarrollo clásico).
        final lift = rng.chance(0.5) ? 2 : -2;
        degrees = degrees.map((d) => d + lift).toList();
        break;
      case 3:
        // Variación: retrógrada o aumentación rítmica.
        if (rng.chance(0.4)) {
          degrees = degrees.reversed.toList();
        }
        if (rhythm.isNotEmpty) {
          rhythm = rhythm.map((r) => r * 1.5).toList();
        }
        break;
    }

    // Ritmo: el del motivo normalizado a la frase de 2 compases (8 beats).
    final onsets = <double>[];
    final lengths = <double>[];
    if (rhythm.isEmpty) {
      final step = 8.0 / degrees.length;
      for (var i = 0; i < degrees.length; i++) {
        onsets.add(i * step);
        lengths.add(step);
      }
    } else {
      var total = rhythm.fold<double>(0, (a, b) => a + b);
      if (total <= 0) total = 1;
      final factor = 8.0 / total;
      var t = 0.0;
      for (var i = 0; i < degrees.length; i++) {
        final len = (rhythm.length > i ? rhythm[i] : rhythm.last) * factor;
        onsets.add(t);
        lengths.add(len);
        t += len;
      }
    }

    for (var i = 0; i < degrees.length; i++) {
      // Respiración: una idea con densidad baja espacia la línea.
      if (i > 0 && density < 0.45 && rng.chance(0.28)) continue;
      var pitch = _pitchForDegree(key, degrees[i] + sectionLift, low, high);
      final strongBeat = (onsets[i] % 1.0) == 0;
      if (strongBeat && !chord.containsPitch(pitch)) {
        final snapped = _nearestChordTone(pitch, chord, scale);
        // Solo ancla si el tono del acorde es diatónico: un acorde prestado
        // (bIII, bVI…) no debe deformar el motivo con cromatismos.
        if ((snapped - pitch).abs() <= 2 &&
            scale.contains(pitchClass(snapped))) {
          pitch = snapped;
        }
      }
      if (!scale.contains(pitchClass(pitch))) {
        pitch = snapPitchToScale(pitch, key.tonicPc, key.triadBasis);
      }
      if (pitch == prevPitch && prevPitch == prevPrevPitch) {
        pitch = _scaleNeighbor(pitch, key, up: rng.chance(0.6));
      }
      final isLast = i == degrees.length - 1;
      if (isLast && isAnswer) {
        final target = _nearestChordTone(pitch, nextChord, scale);
        if (target != prevPitch) pitch = target;
      }
      final start = phraseBase + onsets[i];
      final nextOnset =
          i + 1 < degrees.length
              ? phraseBase + onsets[i + 1]
              : phraseBase + 8.0;
      final length = (nextOnset - start - 0.03).clamp(0.12, lengths[i]);
      final velocity = (0.62 +
              0.22 * section.intensity +
              (phrase == 0 ? 0.05 : 0) +
              rng.jitter(0.05))
          .clamp(0.45, 0.95);
      notes.add(
        GeneratedNote(
          pitch: pitch,
          startBeat: start,
          lengthBeats: length,
          velocity: velocity,
        ),
      );
      prevPrevPitch = prevPitch;
      prevPitch = pitch;
    }
  }

  // Contraste de registro en el clímax (la melodía sube, no se duplica).
  if (section.intensity >= 0.9) {
    for (var i = 0; i < notes.length; i++) {
      final n = notes[i];
      if (n.pitch < high - 5) {
        notes[i] = GeneratedNote(
          pitch: n.pitch + 12,
          startBeat: n.startBeat,
          lengthBeats: n.lengthBeats,
          velocity: (n.velocity + 0.06).clamp(0.3, 0.98),
        );
      }
    }
  }
  return _resolveOverlaps(_dedupeSort(notes));
}

/// Scale degree (diatonic index, may span octaves) -> MIDI pitch in window.
int _pitchForDegree(Key key, int degree, int low, int high) {
  final intervals = scaleIntervals(key.triadBasis);
  final octave =
      degree >= 0
          ? degree ~/ intervals.length
          : (degree + 1) ~/ intervals.length - 1;
  final index = degree - octave * intervals.length;
  final semis = key.tonicPc + intervals[index] + octave * 12;
  var pitch = semis + 60;
  while (pitch < low) {
    pitch += 12;
  }
  while (pitch > high) {
    pitch -= 12;
  }
  return pitch;
}

int _nearestChordTone(int pitch, Chord chord, Set<int> scale) {
  var best = pitch;
  var bestDist = 1 << 30;
  for (var candidate = pitch - 4; candidate <= pitch + 4; candidate++) {
    if (!chord.containsPitch(candidate)) continue;
    final dist = (candidate - pitch).abs();
    if (dist < bestDist) {
      bestDist = dist;
      best = candidate;
    }
  }
  return best;
}

/// Nearest in-scale pitch ±1–2 semitones (used to break repeated notes).
int _scaleNeighbor(int pitch, Key key, {required bool up}) {
  for (var d = 1; d <= 2; d++) {
    final candidate = up ? pitch + d : pitch - d;
    if (scalePitchClasses(
      key.tonicPc,
      key.triadBasis,
    ).contains(pitchClass(candidate))) {
      return candidate;
    }
  }
  return pitch;
}

List<GeneratedNote> _dedupeSort(List<GeneratedNote> notes) {
  final sorted = List<GeneratedNote>.of(notes)
    ..sort((a, b) => a.startBeat.compareTo(b.startBeat));
  final out = <GeneratedNote>[];
  for (final note in sorted) {
    final clash = out.indexWhere((n) => note.startBeat < n.endBeat - 1e-6);
    if (clash >= 0) continue;
    out.add(note);
  }
  return out;
}

/// Ends overlapping notes just before the next onset (monophonic lead).
List<GeneratedNote> _resolveOverlaps(List<GeneratedNote> notes) {
  for (var i = 0; i < notes.length - 1; i++) {
    final next = notes[i + 1];
    if (notes[i].endBeat > next.startBeat) {
      notes[i] = GeneratedNote(
        pitch: notes[i].pitch,
        startBeat: notes[i].startBeat,
        lengthBeats: (next.startBeat - notes[i].startBeat - 0.02).clamp(0.1, 8),
        velocity: notes[i].velocity,
      );
    }
  }
  return notes;
}
