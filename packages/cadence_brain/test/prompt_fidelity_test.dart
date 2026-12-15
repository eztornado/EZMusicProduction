// Fidelidad al prompt: lo que el LLM investiga y pide debe LLEGAR al motor.
//
// Regresiones cubiertas:
//  - compose reenvía mood/modo/instrumentos/energía/chords/estructura/melody
//    (antes el schema los declaraba pero se perdían en run()).
//  - la estructura investigada sustituye a la forma del estilo.
//  - los acordes dictados se respetan literalmente.
//  - el motivo melódico compone la melodía (empieza en el grado pedido y
//    sigue el ritmo pedido); motivos distintos → melodías distintas.
//  - la generación libre no repite armonías (variedad real).
import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

List<AgentTool> _tools({
  void Function(AgentComposeRequest request)? capture,
  bool research = false,
}) {
  return defaultTools(
    projectContext: () async => {'has_material': false},
    compose: (request) async {
      capture?.call(request);
      return ComposeOutcome(summary: 's', planJson: '{}');
    },
    planStore: PlanStore(),
    applyPlan: (_) async => {},
    mixAnalyze: ({prompt = '', targetLufs = -14}) async => {},
    mixState: () async => {},
    mixApply: ({issueId, movesJson}) async => {},
    engineCommand: (_, __) async => {},
    webSearch: (query) async => {'query': query, 'results': const []},
    webFetch: (url) async => {'url': url, 'text': ''},
    researchReference:
        research ? (reference) async => {'reference': reference} : null,
  );
}

void main() {
  group('compose tool → motor', () {
    test('reenvía todos los campos del prompt (mood, modo, instrumentos, '
        'energía, acordes, estructura y motivo)', () async {
      AgentComposeRequest? captured;
      final tools = _tools(capture: (request) => captured = request);
      final compose = tools.firstWhere((tool) => tool.name == 'compose');

      await compose.run({
        'prompt': 'piano íntimo estilo Made in Abyss',
        'mood': 'íntimo, nostálgico, orquestal delicado',
        'modo': 'menor',
        'instrumentos': ['piano', 'cuerdas suaves'],
        'energia': 0.3,
        'chords': ['i', 'VI', 'III', 'VII'],
        'estructura': [
          {'tipo': 'intro', 'compases': 4},
          {'tipo': 'verse', 'compases': 8},
        ],
        'melody': {
          'motivo': [0, 2, 4, 2, 0],
          'ritmo': [1, 1, 2, 2, 2],
          'registro': 'agudo',
          'caracter': 'nostálgico',
        },
      });

      expect(captured, isNotNull);
      expect(captured!.mood, 'íntimo, nostálgico, orquestal delicado');
      expect(captured!.mode, 'menor');
      expect(captured!.instruments, ['piano', 'cuerdas suaves']);
      expect(captured!.energy, 0.3);
      expect(captured!.chords, ['i', 'VI', 'III', 'VII']);
      expect(captured!.structure, hasLength(2));
      expect(captured!.structure.first['tipo'], 'intro');
      expect(captured!.melody, isNotNull);
      expect(captured!.melody!.degrees, [0, 2, 4, 2, 0]);
      expect(captured!.melody!.rhythm, [1, 1, 2, 2, 2]);
      expect(captured!.melody!.register, 'agudo');
    });

    test('melody acepta grados y traduce alturas MIDI si el modelo se lía', () {
      expect(
        MelodyIdea.fromJson({
          'motivo': [0, 2, 4, 2],
        })!.degrees,
        [0, 2, 4, 2],
      );
      // 64, 67, 72 = E, G, C → grados aproximados 2, 4, 6.
      expect(
        MelodyIdea.fromJson({
          'motivo': [64, 67, 72],
        })!.degrees,
        [2, 4, 6],
      );
    });

    test('research_reference y web_fetch solo se exponen si hay closures', () {
      expect(
        _tools(research: true).map((t) => t.name),
        containsAll(['research_reference', 'web_fetch', 'web_search']),
      );
      final without = defaultTools(
        projectContext: () async => {'has_material': false},
        compose: (_) async => ComposeOutcome(summary: 's', planJson: '{}'),
        planStore: PlanStore(),
        applyPlan: (_) async => {},
        mixAnalyze: ({prompt = '', targetLufs = -14}) async => {},
        mixState: () async => {},
        mixApply: ({issueId, movesJson}) async => {},
        engineCommand: (_, __) async => {},
      );
      expect(without.map((t) => t.name), isNot(contains('research_reference')));
      expect(without.map((t) => t.name), isNot(contains('web_fetch')));
    });
  });

  group('«una sola pista»', () {
    const brain = MusicBrain();
    test('piano solo produce exactamente una pista melódica', () {
      final result = brain.compose(
        'una sola pista de piano solo, melodía nostálgica',
        ProjectState.empty(),
        options: const CompositionOptions(seed: 7, forceStyleId: 'pop'),
      );
      expect(result.plan.tracks, hasLength(1));
      expect(result.plan.tracks.single.role, 'melody');
      expect(
        '${result.plan.tracks.single.instrument} '
        '${result.plan.tracks.single.instrumentName}',
        contains('piano'),
      );
    });
  });

  group('estructura y acordes investigados', () {
    const brain = MusicBrain();
    final empty = ProjectState.empty();

    test('la estructura del prompt manda sobre la forma del estilo', () {
      final result = brain.compose(
        'intro y estrofa',
        empty,
        options: const CompositionOptions(
          seed: 3,
          forceStyleId: 'pop',
          forceSections: [
            SectionPlan('intro', 4, 0.3),
            SectionPlan('verse', 8, 0.5),
          ],
        ),
      );
      expect(result.composition.form.sections.map((s) => s.kind).toList(), [
        'intro',
        'verse',
      ]);
      expect(result.composition.bars, 12);
    });

    test('los acordes dictados se respetan literalmente', () {
      final result = brain.compose(
        'progresión Em Am D G',
        empty,
        options: const CompositionOptions(
          seed: 3,
          forceStyleId: 'pop',
          forceProgressionRoman: 'Em-Am-D-G',
        ),
      );
      expect(result.composition.progressionRoman, 'Em-Am-D-G');
      expect(
        result.composition.harmonicBars
            .take(4)
            .map((h) => h.chord.symbol)
            .toList(),
        ['Em', 'Am', 'D', 'G'],
      );
    });
  });

  group('motivo melódico → melodía compuesta', () {
    const brain = MusicBrain();
    final empty = ProjectState.empty();

    PlanTrack melodyTrack(BrainResult result) {
      return result.plan.tracks.firstWhere((track) => track.role == 'melody');
    }

    List<PlanNote> firstNotes(BrainResult result, {int count = 8}) {
      final track = melodyTrack(result);
      // Solo el primer clip (primera sección): los beats de los clips son
      // relativos a su sección, no absolutos.
      final clip = track.clips.reduce(
        (a, b) => a.startBeat <= b.startBeat ? a : b,
      );
      final notes = List<PlanNote>.of(clip.notes)
        ..sort((a, b) => a.startBeat.compareTo(b.startBeat));
      return notes.take(count).toList();
    }

    test('la melodía empieza en el grado pedido y sigue el ritmo pedido', () {
      // Motivo que empieza en la tónica: la primera nota debe ser la tónica.
      final fromTonic = brain.compose(
        'melodía',
        empty,
        options: const CompositionOptions(
          seed: 5,
          forceStyleId: 'pop',
          forceSections: [
            SectionPlan('verse', 8, 0.5),
            SectionPlan('chorus', 8, 0.8),
          ],
          melodyIdea: MelodyIdea(
            degrees: [0, 2, 4, 2, 0, 4, 2, 0],
            rhythm: [1, 1, 1, 1, 1, 1, 1, 1],
          ),
        ),
      );
      final notes = firstNotes(fromTonic);
      expect(notes, isNotEmpty);
      final tonicPc = fromTonic.composition.key.tonicPc;
      expect(notes.first.pitch % 12, tonicPc);
      // Ritmo pedido (1 tiempo por nota, frase de 8 beats → 1.0 de separación).
      for (var i = 1; i < notes.length; i++) {
        expect(
          (notes[i].startBeat - notes[i - 1].startBeat),
          closeTo(1.0, 0.01),
        );
      }
    });

    test('motivos distintos producen melodías distintas', () {
      final up = brain.compose(
        'melodía',
        empty,
        options: const CompositionOptions(
          seed: 5,
          forceStyleId: 'pop',
          forceSections: [SectionPlan('verse', 8, 0.5)],
          melodyIdea: MelodyIdea(degrees: [0, 1, 2, 3, 4]),
        ),
      );
      final down = brain.compose(
        'melodía',
        empty,
        options: const CompositionOptions(
          seed: 5,
          forceStyleId: 'pop',
          forceSections: [SectionPlan('verse', 8, 0.5)],
          melodyIdea: MelodyIdea(degrees: [4, 3, 2, 1, 0]),
        ),
      );
      final upNotes = firstNotes(up, count: 5);
      final downNotes = firstNotes(down, count: 5);
      expect(
        upNotes.map((n) => n.pitch).toList(),
        isNot(downNotes.map((n) => n.pitch).toList()),
      );
      // Contorno ascendente vs descendente (permite anclajes de acorde).
      expect(upNotes.last.pitch, greaterThanOrEqualTo(upNotes.first.pitch));
      expect(downNotes.last.pitch, lessThanOrEqualTo(downNotes.first.pitch));
    });

    test('sin motivo, la melodía sigue generándose por estilo', () {
      final result = brain.compose(
        'melodía pop',
        empty,
        options: const CompositionOptions(seed: 5, forceStyleId: 'pop'),
      );
      expect(melodyTrack(result).clips.expand((c) => c.notes), isNotEmpty);
    });
  });

  test('generación libre: la armonía no se repite entre peticiones', () {
    const brain = MusicBrain();
    final romans = <String>[];
    for (var i = 0; i < 40; i++) {
      final result = brain.compose(
        'intro orquestal íntima',
        ProjectState.empty(),
        options: const CompositionOptions(forceStyleId: 'cinematic'),
      );
      romans.add(result.composition.progressionRoman);
    }
    final distinct = romans.toSet();
    expect(
      distinct.length,
      greaterThanOrEqualTo(30),
      reason:
          '40 generaciones libres deben dar armonías distintas '
          '(salieron ${distinct.length}): $romans',
    );
  });
}
