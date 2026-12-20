// Intent interpretation: a deterministic, rule-based ES/EN reader that turns
// a short prompt into musical decisions. No model, no network — vocabulary
// matching with scored evidence and explicit confidence, so the UI can show
// what was understood and let the user adjust it.
library;

import '../knowledge/instruments.dart';
import '../knowledge/styles.dart';
import '../knowledge/theory.dart';

enum BrainTask { compose, extend, complement, fix, mix }

class Intent {
  Intent({
    required this.task,
    required this.style,
    required this.styleConfidence,
    required this.styleAlternatives,
    required this.styleEvidence,
    this.tempoHint,
    this.keyHint,
    this.energyBias = 0,
    this.barsHint,
    this.requestedRoles = const [],
    this.excludedRoles = const [],
    this.requestedInstruments = const [],
    this.structureHints = const [],
    this.prompt,
    this.soloMode = false,
    this.instrumentsOnly = false,
  });

  final BrainTask task;
  final StyleDef style;
  final double styleConfidence; // 0..1 (evidence vs vocabulary)
  final List<StyleDef> styleAlternatives;
  final List<String> styleEvidence;

  /// Explicit tempo if the prompt says so (e.g. "140 bpm", "lento").
  final double? tempoHint;

  /// Explicit key if the prompt says so.
  final Key? keyHint;

  /// -1 sad/dark … +1 bright/happy. Shifts mode and register decisions.
  final double energyBias;

  /// Requested total bars, when the prompt says so.
  final int? barsHint;

  /// Roles the prompt explicitly asks for.
  final List<InstrumentRole> requestedRoles;

  /// Roles the prompt excludes ("sin batería").
  final List<InstrumentRole> excludedRoles;

  /// Free-text instruments the prompt names ("con piano y flauta").
  final List<String> requestedInstruments;

  /// Raw hints about form ("con puente", "solo el intro", "beat de 8 compases").
  final List<String> structureHints;

  /// "una sola pista", "piano solo", "solo piano": el plan debe tener
  /// exactamente una pista (la línea instrumental protagonista).
  final bool soloMode;

  /// «sin otros instrumentos», «solo pianos»: la instrumentación pedida es
  /// la lista COMPLETA; no se añaden roles del estilo (ni VSTs al azar).
  final bool instrumentsOnly;

  /// Copia el intent con overrides del LLM (ánimo/instrumentos/energía que
  /// el modelo traduce de referencias culturales que el parser local no
  /// conoce: artistas, bandas sonoras, subgéneros…).
  Intent copyWith({double? energyBias, List<String>? requestedInstruments}) =>
      Intent(
        task: task,
        style: style,
        styleConfidence: styleConfidence,
        styleAlternatives: styleAlternatives,
        styleEvidence: styleEvidence,
        tempoHint: tempoHint,
        keyHint: keyHint,
        energyBias: energyBias ?? this.energyBias,
        barsHint: barsHint,
        requestedRoles: requestedRoles,
        excludedRoles: excludedRoles,
        requestedInstruments: requestedInstruments ?? this.requestedInstruments,
        structureHints: structureHints,
        prompt: prompt,
        soloMode: soloMode,
        instrumentsOnly: instrumentsOnly,
      );

  final String? prompt;

  /// Short human-readable digest (also surfaces in the UI and the plan).
  String digest() {
    final parts = <String>[
      switch (task) {
        BrainTask.compose => 'Componer',
        BrainTask.extend => 'Ampliar',
        BrainTask.complement => 'Completar',
        BrainTask.fix => 'Corregir',
        BrainTask.mix => 'Mezclar',
      },
      style.nameEs,
      if (tempoHint != null) '${tempoHint!.round()} bpm',
      if (keyHint != null) 'en ${keyHint!.name(spanish: true)}',
      if (barsHint != null) '$barsHint compases',
      if (requestedRoles.isNotEmpty)
        'roles: ${requestedRoles.map(roleNameEs).join(', ')}',
      if (excludedRoles.isNotEmpty)
        'sin ${excludedRoles.map(roleNameEs).join(', ')}',
    ];
    return parts.join(' · ');
  }
}

String roleNameEs(InstrumentRole role) => switch (role) {
  InstrumentRole.drums => 'batería',
  InstrumentRole.percussion => 'percusión',
  InstrumentRole.bass => 'bajo',
  InstrumentRole.chords => 'acordes',
  InstrumentRole.pad => 'pad',
  InstrumentRole.melody => 'melodía',
  InstrumentRole.arp => 'arpegio',
  InstrumentRole.texture => 'textura',
  InstrumentRole.fx => 'FX',
  InstrumentRole.strings => 'cuerdas',
  InstrumentRole.brass => 'metales',
  InstrumentRole.woodwinds => 'vientos',
  InstrumentRole.other => 'otros',
};

/// Interprets a prompt. The [projectHasMaterial] flag switches the default
/// task: a prompt over an empty project composes; over material it extends
/// unless the prompt asks for fixing/mixing explicitly.
Intent interpretIntent(String prompt, {bool projectHasMaterial = false}) {
  // La puntuación se convierte en espacio: «sin cuerdas, sin flauta» debe
  // detectar las exclusiones (antes la coma rompía el límite de palabra).
  final text =
      ' ${foldAccents(prompt.toLowerCase()).replaceAll(RegExp(r'[,.;:!?()\[\]{}"“”«»—–]'), ' ')} ';
  final evidence = <String>[];

  // ---- task ------------------------------------------------------------
  var task = projectHasMaterial ? BrainTask.extend : BrainTask.compose;
  if (_hasAny(text, [
    'compón',
    'compon',
    'crea',
    'hazme',
    'genera',
    'escribe',
    'compose',
    'create',
    'make',
    'generate',
    'write',
    'nueva cancion',
    'new song',
    'nuevo tema',
    'desde cero',
    'from scratch',
  ])) {
    task = BrainTask.compose;
    evidence.add('task:compose');
  }
  if (_hasAny(text, [
    'corrige',
    'arregla',
    'fix',
    'repair',
    'fuera de tonalidad',
    'desafina',
    'no cuadra',
  ])) {
    task = BrainTask.fix;
    evidence.add('task:fix');
  }
  if (_hasAny(text, ['mezcla', 'mix', 'nivel', 'masteriza'])) {
    task = BrainTask.mix;
    evidence.add('task:mix');
  }
  if (_hasAny(text, [
    'completa',
    'añade',
    'agrega',
    'falta',
    'complete',
    'add',
    'complementa',
  ])) {
    task = projectHasMaterial ? BrainTask.complement : BrainTask.compose;
    evidence.add('task:complement');
  }
  if (_hasAny(text, [
    'continua',
    'sigue',
    'amplia',
    'alarga',
    'extend',
    'continue',
    'mas compases',
    'otra seccion',
    'seguir',
  ])) {
    task = BrainTask.extend;
    evidence.add('task:extend');
  }

  // ---- style -----------------------------------------------------------
  final matches = matchStyles(prompt);
  StyleDef? style;
  var confidence = 0.0;
  if (matches.isNotEmpty) {
    style = matches.first.style;
    confidence = (matches.first.score / 4).clamp(0.25, 1.0);
    evidence.addAll(matches.first.matchedAliases.map((a) => 'style:$a'));
  }

  // ---- tempo -----------------------------------------------------------
  double? tempo;
  final bpm = RegExp(r'(\d{2,3})\s*(bpm|pulsos)').firstMatch(text);
  if (bpm != null) {
    tempo = double.tryParse(bpm.group(1)!);
    evidence.add('tempo:${bpm.group(1)}');
  } else if (_hasAny(text, ['lento', 'tranquilo', 'slow', 'calm', 'pausado'])) {
    tempo = null; // bias below via energy instead
  }

  // ---- key -------------------------------------------------------------
  Key? key;
  final keyMatch = RegExp(
    r'(?:en |in )?(do|re|mi|fa|sol|la|si|[a-g])\s*([#b])?\s*(mayor|major|menor|minor)\b',
  ).firstMatch(text);
  if (keyMatch != null) {
    final letter = keyMatch.group(1)!;
    final accidental = keyMatch.group(2) ?? '';
    final modeWord = keyMatch.group(3)!;
    final minor = modeWord == 'menor' || modeWord == 'minor';
    final candidate = '$letter$accidental ${minor ? 'minor' : 'major'}';
    key = parseKey(candidate);
    if (key != null) evidence.add('key:$candidate');
  }

  // ---- energy ----------------------------------------------------------
  var energy = 0.0;
  if (_hasAny(text, [
    'alegre',
    'feliz',
    'happy',
    'energico',
    'energético',
    'fiesta',
    'positivo',
    'brillante',
    'upbeat',
    'epico',
    'épico',
    'epica',
    'épica',
    'grandiosa',
  ])) {
    energy += 0.5;
    evidence.add('energy:+');
  }
  if (_hasAny(text, [
    'triste',
    'sad',
    'oscuro',
    'dark',
    'melancolico',
    'melancólico',
    'calmo',
    'chill',
    'relajado',
    'nostalgico',
    'nostálgico',
    'intimo',
    'íntimo',
  ])) {
    energy -= 0.5;
    evidence.add('energy:-');
  }

  // ---- bars ------------------------------------------------------------
  int? bars;
  final barsMatch = RegExp(
    r'(\d{1,3})\s*(compases|bars|compas)',
  ).firstMatch(text);
  if (barsMatch != null) {
    bars = int.tryParse(barsMatch.group(1)!)?.clamp(4, 128);
    evidence.add('bars:$bars');
  }

  // ---- roles -----------------------------------------------------------
  final requested = <InstrumentRole>[];
  final excluded = <InstrumentRole>[];

  for (final entry
      in const {
        InstrumentRole.drums: [
          'bateria',
          'batería',
          'drums',
          'beat ',
          'percusion',
        ],
        InstrumentRole.bass: ['bajo', 'bass', '808', 'sub'],
        InstrumentRole.chords: [
          'acordes',
          'acorde',
          'piano',
          'guitarra',
          'keys',
          'teclado',
          'guitar',
        ],
        InstrumentRole.melody: [
          'melodia',
          'melodía',
          'melody',
          'lead ',
          'tema principal',
        ],
        InstrumentRole.pad: ['pad', 'pads', 'colchon', 'ambient'],
        InstrumentRole.arp: ['arpegio', 'arp ', 'arpegios'],
        InstrumentRole.strings: [
          'cuerdas',
          'strings',
          'violin',
          'violines',
          'orquesta',
        ],
        InstrumentRole.brass: [
          'metales',
          'brass',
          'trompeta',
          'trompetas',
          'vientos metal',
        ],
        InstrumentRole.woodwinds: [
          'vientos',
          'woodwind',
          'flauta',
          'flute',
          'clarinete',
        ],
        InstrumentRole.fx: ['efectos', 'fx ', 'riser', 'sweep'],
      }.entries) {
    for (final token in entry.value) {
      final hit = RegExp(' $token[a-z]* ').hasMatch(text);
      if (!hit) continue;
      // Exclusion windows: "sin batería", "no drums", "without piano".
      final excluded_ = RegExp(
        '(sin |no |without |nada de )$token',
      ).hasMatch(text);
      if (excluded_) {
        if (!excluded.contains(entry.key)) excluded.add(entry.key);
      } else if (!requested.contains(entry.key)) {
        requested.add(entry.key);
      }
      break;
    }
  }

  final instruments = <String>[];
  for (final m in RegExp(
    ' (piano|rhodes|organo|guitarra|flauta|violines?|cellos?|'
    'trompetas?|sax|sintetizador|synth|campanas|marimba)[a-z]* ',
  ).allMatches(text)) {
    instruments.add(m.group(1)!.trim());
  }

  // ---- structure -------------------------------------------------------
  final structure = <String>[];
  if (_hasAny(text, ['puente', 'bridge'])) structure.add('bridge');
  if (_hasAny(text, ['intro', 'introduccion'])) structure.add('intro');
  if (_hasAny(text, ['outro', 'final ', 'coda'])) structure.add('outro');
  if (_hasAny(text, ['drop'])) structure.add('drop');
  if (_hasAny(text, ['climax', 'clímax'])) structure.add('climax');
  if (_hasAny(text, ['solo instrumental', 'instrumental'])) {
    structure.add('instrumental');
  }

  final soloMode = _detectSoloMode(text);
  final instrumentsOnly = _detectInstrumentsOnly(text);
  return Intent(
    task: task,
    style: style ?? styleById('pop')!,
    styleConfidence: matches.isEmpty ? 0 : confidence,
    styleAlternatives: matches.skip(1).take(3).map((m) => m.style).toList(),
    styleEvidence: evidence,
    tempoHint: tempo,
    keyHint: key,
    energyBias: energy.clamp(-1, 1),
    barsHint: bars,
    requestedRoles: requested,
    excludedRoles: excluded,
    requestedInstruments: instruments,
    structureHints: structure,
    prompt: prompt,
    soloMode: soloMode,
    instrumentsOnly: instrumentsOnly,
  );
}

/// «sin otros instrumentos», «solo pianos»…: restringe el plan a lo pedido.
bool _detectInstrumentsOnly(String text) => RegExp(
  r'sin otros instrumentos|sin ningun otro instrumento|'
  r'ningun otro instrumento|only (?:these )?instruments|'
  r'solo (?:pianos?|cuerdas?|violines?|violas?|cellos?|guitarras?|sintes?|'
  r'synths?|flautas?|metales|vientos|bateria)\b',
  caseSensitive: false,
).hasMatch(text);

/// "una sola pista", "piano solo", "only piano"… (instrumento protagonista
/// único). No confunde "solo" temporal ("solo el intro") porque exige
/// instrumento o «pista».
bool _detectSoloMode(String text) {
  final solo = RegExp(
    r'una sola pista|una unica pista|single track|only one track|'
    r'\b(?:solo|only|just)\s+(?:de\s+|a\s+)?(?:piano|guitarra|guitar|'
    r'violin|violín|viola|voz|voice|arpa|harp|flauta|flute|chelo|cello|'
    r'saxo|sax|sintetizador|synth)\b|'
    r'\b(?:piano|guitarra|guitar|violin|violín|voz|voice|arpa|harp|flauta|'
    r'flute|chelo|cello|saxo|sax)\s+(?:solo|only)\b',
    caseSensitive: false,
  );
  return solo.hasMatch(foldAccents(text).toLowerCase());
}

bool _hasAny(String text, List<String> words) {
  for (final word in words) {
    if (text.contains(' ${foldAccents(word)}') ||
        RegExp(' ${RegExp.escape(foldAccents(word))}[a-z]* ').hasMatch(text)) {
      return true;
    }
  }
  return false;
}
