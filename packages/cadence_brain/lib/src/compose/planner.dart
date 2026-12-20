// The composition planner: turns an Intent (+ project state, + options that
// later carry corpus retrieval and learned preferences) into a concrete
// musical decision sheet — key, tempo, form, harmonic plan, orchestration —
// that the generators then fill note by note.
library;

import '../corpus/corpus.dart';
import '../knowledge/instruments.dart';
import '../knowledge/styles.dart';
import '../knowledge/theory.dart';
import '../learn/preferences.dart';
import '../world/project_state.dart';
import 'harmony.dart';
import 'intent.dart';
import 'melody_idea.dart';
import 'rng.dart';

/// Knobs the caller (UI, corpus retrieval, learning) can set before
/// planning. All optional; defaults come from style knowledge.
class CompositionOptions {
  const CompositionOptions({
    this.seed,
    this.forceStyleId,
    this.forceFormId,
    this.forceProgressionRoman,
    this.forceTempo,
    this.forceKey,
    this.forceBars,
    this.preferMinor,
    this.densityBias = 0,
    this.allowedStyles,
    this.corpusEntry,
    this.preferences,
    // Overrides del LLM para referencias que el parser local no conoce
    // (artistas, bandas sonoras): instrumentos concretos y energía.
    this.extraInstruments = const [],
    this.energyOverride,
    this.melodyIdea,
    this.forceSections,
    this.strictInstruments = false,
  });

  /// Deterministic seed; null derives one from the prompt.
  final int? seed;

  final String? forceStyleId;
  final String? forceFormId;
  final String? forceProgressionRoman;
  final double? forceTempo;

  /// Tonalidad a forzar (petición explícita del usuario vía el agente).
  final Key? forceKey;

  /// Compases totales a procurar (petición explícita vía el agente).
  final int? forceBars;

  final bool? preferMinor;

  /// -1 sparse … +1 dense; later set by learned preferences.
  final double densityBias;

  /// Restriction set (used by tests and by the UI style picker).
  final List<String>? allowedStyles;

  /// A retrieved corpus entry used as inspiration (form/progression/key).
  final CorpusEntry? corpusEntry;

  /// Instrumentos que el LLM traduce de la referencia del usuario y que se
  /// mezclan con los extraídos del texto. Coinciden con el catálogo real
  /// vía resolveRequestedInstrument.
  final List<String> extraInstruments;

  /// Energía -1..1 que sustituye a la inferida del texto cuando el modelo
  /// aporta una traducción explícita del ánimo.
  final double? energyOverride;

  /// Motivo melódico investigado/diseñado por el LLM para esta petición.
  /// El generador lo convierte en una melodía real y lo desarrolla.
  final MelodyIdea? melodyIdea;

  /// Estructura investigada de la referencia (intro 4, verse 8…). Cuando
  /// viene, sustituye a la forma por defecto del estilo.
  final List<SectionPlan>? forceSections;

  /// La lista de [extraInstruments] es la instrumentación COMPLETA: no se
  /// añaden roles del estilo ni se cambian timbres al azar (VSTs). Lo activa
  /// el agente cuando el modelo traduce la instrumentación real del prompt.
  final bool strictInstruments;

  /// Learned preferences that bias progression and groove choices.
  final PreferenceModel? preferences;

  /// Copia conservando TODOS los campos. El corpus la usa para añadir su
  /// inspiración sin perder investigación del prompt (estructura, acordes,
  /// motivo melódico, tonalidad…).
  CompositionOptions copyWith({
    int? seed,
    String? forceStyleId,
    String? forceFormId,
    String? forceProgressionRoman,
    double? forceTempo,
    Key? forceKey,
    int? forceBars,
    bool? preferMinor,
    double? densityBias,
    List<String>? allowedStyles,
    CorpusEntry? corpusEntry,
    PreferenceModel? preferences,
    List<String>? extraInstruments,
    double? energyOverride,
    MelodyIdea? melodyIdea,
    List<SectionPlan>? forceSections,
    bool? strictInstruments,
  }) => CompositionOptions(
    seed: seed ?? this.seed,
    forceStyleId: forceStyleId ?? this.forceStyleId,
    forceFormId: forceFormId ?? this.forceFormId,
    forceProgressionRoman: forceProgressionRoman ?? this.forceProgressionRoman,
    forceTempo: forceTempo ?? this.forceTempo,
    forceKey: forceKey ?? this.forceKey,
    forceBars: forceBars ?? this.forceBars,
    preferMinor: preferMinor ?? this.preferMinor,
    densityBias: densityBias ?? this.densityBias,
    allowedStyles: allowedStyles ?? this.allowedStyles,
    corpusEntry: corpusEntry ?? this.corpusEntry,
    preferences: preferences ?? this.preferences,
    extraInstruments: extraInstruments ?? this.extraInstruments,
    energyOverride: energyOverride ?? this.energyOverride,
    melodyIdea: melodyIdea ?? this.melodyIdea,
    forceSections: forceSections ?? this.forceSections,
    strictInstruments: strictInstruments ?? this.strictInstruments,
  );
}

/// The chosen progression plus its Roman numeral label (for events, tests
/// and learning).
class ProgressionChoice {
  const ProgressionChoice(this.chords, this.roman);
  final List<Chord> chords;
  final String roman;
}

/// One bar-level decision of the harmonic plan.
class HarmonicBar {
  const HarmonicBar(this.bar, this.chord, this.sectionIndex);
  final int bar;
  final Chord chord;
  final int sectionIndex;
}

class PlannedSection {
  const PlannedSection({
    required this.section,
    required this.startBar,
    required this.bars,
    required this.intensity,
    required this.roles,
    required this.chords,
  });
  final SectionPlan section;
  final int startBar;
  final int bars;
  final double intensity;
  final List<InstrumentRole> roles;
  final List<Chord> chords; // one per bar

  double get startBeat => startBar * 4.0;
  double get lengthBeats => bars * 4.0;
}

/// The full decision sheet.
class CompositionPlan {
  const CompositionPlan({
    required this.intent,
    required this.style,
    required this.key,
    required this.tempoBpm,
    required this.form,
    required this.sections,
    required this.harmonicBars,
    required this.casting,
    required this.swing,
    required this.humanize,
    required this.bars,
    this.learned,
    this.corpusEntryId,
    this.progressionRoman = '',
    this.melodyIdea,
  });

  final Intent intent;
  final StyleDef style;

  /// Learned preferences active for this composition (drum groove bias).
  final StylePreferences? learned;
  final String? corpusEntryId;

  /// Roman-numeral label of the chosen progression (events + learning).
  final String progressionRoman;

  /// Motivo melódico del prompt (null → melodía generada por estilo).
  final MelodyIdea? melodyIdea;
  final Key key;
  final double tempoBpm;
  final FormTemplate form;
  final List<PlannedSection> sections;
  final List<HarmonicBar> harmonicBars;
  final Map<InstrumentRole, ResolvedInstrument> casting;
  final double swing;
  final double humanize;
  final int bars;

  int get totalBars => sections.fold(0, (sum, s) => sum + s.bars);

  Chord chordAtBar(int bar) {
    final entry = harmonicBars.where((h) => h.bar == bar).toList();
    return entry.isNotEmpty ? entry.first.chord : harmonicBars.last.chord;
  }

  PlannedSection? sectionAtBar(int bar) {
    for (final s in sections) {
      if (bar >= s.startBar && bar < s.startBar + s.bars) return s;
    }
    return null;
  }
}

/// Plans the composition. Pure and deterministic: same inputs + options
/// (including seed) always yield the same sheet.
CompositionPlan planComposition(
  Intent intent,
  ProjectState project,
  CompositionOptions options,
) {
  final style =
      options.forceStyleId != null
          ? (styleById(options.forceStyleId!) ?? intent.style)
          : intent.style;
  // Overrides del LLM (traducción de referencias culturales: artistas,
  // bandas sonoras… que el parser local no conoce).
  final effectiveIntent =
      (options.extraInstruments.isNotEmpty || options.energyOverride != null)
          ? intent.copyWith(
            energyBias: options.energyOverride,
            requestedInstruments:
                options.extraInstruments.isNotEmpty
                    ? [
                      ...intent.requestedInstruments,
                      ...options.extraInstruments,
                    ]
                    : null,
          )
          : intent;
  intent = effectiveIntent;
  final rng = Rng(
    // Sin seed explícita, cada generación es un tiro nuevo (el hash del
    // prompt reproducía SIEMPRE la misma armonía para el mismo texto).
    options.seed ?? DateTime.now().microsecondsSinceEpoch,
  );

  // ---- key -------------------------------------------------------------
  final key = _decideKey(intent, project, style, options, rng);

  // ---- tempo -----------------------------------------------------------
  final tempo = _decideTempo(intent, project, style, options, rng);

  // ---- form ------------------------------------------------------------
  final barsTarget =
      options.forceBars ??
      intent.barsHint ??
      (project.hasMaterial ? ((project.lastMaterialBeat / 4).ceil() * 2) : 0);
  final form = _decideForm(style, intent, options, barsTarget, rng);

  // ---- harmonic plan ---------------------------------------------------
  final progressionChoice = _decideProgression(
    style,
    intent,
    options,
    key,
    rng,
  );
  final progression = progressionChoice.chords;
  // Armonía por SECCIÓN: estribillo/puente/hook/drop usan una progresión
  // secundaria generada aparte (antes la MISMA progresión rotaba en
  // todas las secciones y todo sonaba a plantilla).
  final secondary = _pickSecondaryProgression(
    style,
    progressionChoice.roman,
    key,
    rng,
    _energy01(intent),
  );

  // ---- sections --------------------------------------------------------
  // Instrumentación investigada/pedida: manda sobre la plantilla del estilo.
  final strictRoles =
      (options.strictInstruments || intent.instrumentsOnly)
          ? _strictRoles(project, intent, options)
          : null;
  final sections = <PlannedSection>[];
  final harmonicBars = <HarmonicBar>[];
  var bar = 0;
  for (var si = 0; si < form.sections.length; si++) {
    final section = form.sections[si];
    final intensity = (section.intensity + intent.energyBias * 0.15).clamp(
      0.05,
      1.0,
    );
    final roles = _rolesForSection(
      style,
      intent,
      intensity,
      strict: strictRoles,
    );
    // Si el prompt trae un motivo melódico, la melodía suena también en las
    // secciones donde el estilo no la pondría (menos intro/outro).
    if (options.melodyIdea != null &&
        options.melodyIdea!.isValid &&
        section.kind != 'intro' &&
        section.kind != 'outro' &&
        !intent.excludedRoles.contains(InstrumentRole.melody) &&
        !roles.contains(InstrumentRole.melody)) {
      roles.add(InstrumentRole.melody);
    }
    const contrastKinds = {'chorus', 'bridge', 'hook', 'drop', 'preChorus'};
    final sectionProgression =
        (secondary != null && contrastKinds.contains(section.kind))
            ? secondary.chords
            : progression;
    final chords = <Chord>[];
    for (var b = 0; b < section.bars; b++) {
      // Chord rotation: repeat the progression across the section's bars.
      final chord =
          sectionProgression[(b + si * 2) % sectionProgression.length];
      chords.add(chord);
      harmonicBars.add(HarmonicBar(bar + b, chord, si));
    }
    sections.add(
      PlannedSection(
        section: section,
        startBar: bar,
        bars: section.bars,
        intensity: intensity,
        roles: roles,
        chords: chords,
      ),
    );
    bar += section.bars;
  }

  // ---- casting ---------------------------------------------------------
  final casting = _castInstruments(
    style,
    project,
    intent,
    sections,
    rng,
    options,
  );

  return CompositionPlan(
    intent: intent,
    style: style,
    key: key,
    tempoBpm: tempo,
    form: form,
    sections: sections,
    harmonicBars: harmonicBars,
    casting: casting,
    // Swing/humanize con leve variación por seed: cada pieza "se siente"
    // interpretada de forma distinta.
    swing: (style.swing + (rng.next() - 0.5) * 0.12).clamp(0.0, 0.35),
    humanize: (style.humanize + rng.next() * 0.06).clamp(0.0, 0.3),
    bars: bar,
    learned: options.preferences?.forStyle(style.id),
    corpusEntryId: options.corpusEntry?.id,
    progressionRoman: progressionChoice.roman,
    melodyIdea: options.melodyIdea,
  );
}

// ---------------------------------------------------------------------------
// decisions
// ---------------------------------------------------------------------------

Key _decideKey(
  Intent intent,
  ProjectState project,
  StyleDef style,
  CompositionOptions options,
  Rng rng,
) {
  // 1. Explicit in the prompt wins, then structured overrides.
  if (intent.keyHint != null) return intent.keyHint!;
  if (options.forceKey != null) return options.forceKey!;
  // 2. Modo pedido por el LLM/ánimo (preferMinor) antes del key del
  // proyecto: un proyecto sin análisis real reporta un key por defecto
  // (Do mayor) y pisaba peticiones tipo "triste/íntimo en menor".
  if (options.preferMinor != null) {
    final key = _keyWithMode(
      style,
      options.preferMinor!,
      intent.energyBias,
      rng,
    );
    if (key != null) return key;
  }
  // 3. The project key is kept when material exists.
  if (project.key != null && project.hasMaterial) return project.key!;
  // 3b. A retrieved corpus entry sets the key for fresh compositions.
  if (options.corpusEntry != null) return options.corpusEntry!.key;
  // 4. Style preference with energy bias: happy bias -> major, sad -> minor.
  final preferMinor =
      options.preferMinor ??
      (intent.energyBias < -0.2
          ? true
          : intent.energyBias > 0.2
          ? false
          : style.preferMinor);
  final minorModes = style.modes.where(_isMinorMode).toList();
  final majorModes = style.modes.where((m) => !_isMinorMode(m)).toList();
  final mode =
      preferMinor
          ? (minorModes.isNotEmpty ? minorModes.first : ScaleMode.naturalMinor)
          : (majorModes.isNotEmpty ? majorModes.first : ScaleMode.major);
  // Tonic: stable per style (A minor-ish territory keeps EZ instruments comfy).
  const tonics = [9, 2, 4, 7, 0];
  return Key(tonics[rng.nextInt(tonics.length)], mode);
}

bool _isMinorMode(ScaleMode mode) => switch (mode) {
  ScaleMode.major ||
  ScaleMode.lydian ||
  ScaleMode.mixolydian ||
  ScaleMode.pentatonicMajor => false,
  _ => true,
};

double _decideTempo(
  Intent intent,
  ProjectState project,
  StyleDef style,
  CompositionOptions options,
  Rng rng,
) {
  // 1. Petición EXPLÍCITA del usuario manda, incluso con material abierto
  // (antes el tempo del proyecto pisaba "haz una intro relajante").
  if (intent.tempoHint != null) {
    // El tempo pedido manda aunque salga del rango típico del estilo: un
    // trap a 74 BPM es legítimo (half-time), no un error a corregir.
    return intent.tempoHint!.clamp(20.0, 300.0);
  }
  if (options.forceTempo != null) {
    return options.forceTempo!.clamp(20.0, 300.0);
  }
  // 2. Energía traducida por el LLM desde la referencia del usuario.
  if (options.energyOverride != null) {
    final range = style.tempo.max - style.tempo.min;
    final bias = options.energyOverride!.clamp(-1, 1) * 0.5;
    return (style.tempo.preferred + range * bias).clamp(
      style.tempo.min,
      style.tempo.max,
    );
  }
  // 3. El tempo del proyecto es la base cuando hay material.
  if (project.hasMaterial) return project.tempoBpm;
  // 4. Energy nudges inside the style range + jitter con seed (±4 BPM):
  // sin él el tempo preferido del estilo se repetía exacto en cada
  // generación. Nunca toca hints/fuerzas (esos son del usuario).
  final range = style.tempo.max - style.tempo.min;
  final bias = intent.energyBias.clamp(-1, 1) * 0.25;
  final jitter = (rng.next() - 0.5) * 8;
  return (style.tempo.preferred + range * bias + jitter).clamp(
    style.tempo.min,
    style.tempo.max,
  );
}

FormTemplate _decideForm(
  StyleDef style,
  Intent intent,
  CompositionOptions options,
  int barsTarget,
  Rng rng,
) {
  // Estructura investigada del prompt/referencia: manda sobre la del estilo.
  final forcedSections = options.forceSections;
  if (forcedSections != null && forcedSections.isNotEmpty) {
    return FormTemplate('prompt_structure', forcedSections);
  }
  var forms = style.forms;
  if (options.forceFormId != null) {
    final forced = forms.where((f) => f.id == options.forceFormId).toList();
    if (forced.isNotEmpty) return forced.first;
  }
  // Structure hints filter: a prompt asking for a bridge prefers forms
  // containing one; a prompt asking only for an intro keeps it short.
  if (intent.structureHints.contains('bridge') ||
      intent.structureHints.contains('climax')) {
    final withBridge =
        forms
            .where(
              (f) => f.sections.any(
                (s) => s.kind == 'bridge' || s.kind == 'climax',
              ),
            )
            .toList();
    if (withBridge.isNotEmpty) forms = withBridge;
  }
  // A bars target filters forms close to the requested length.
  if (barsTarget > 0) {
    final sorted = List<FormTemplate>.of(forms)..sort(
      (a, b) => (a.totalBars - barsTarget).abs().compareTo(
        (b.totalBars - barsTarget).abs(),
      ),
    );
    // Only accept the closest form if it isn't wildly off (within 2x).
    final best = sorted.first;
    if (best.totalBars <= barsTarget * 2 || barsTarget >= best.totalBars) {
      return best;
    }
  }
  return rng.pickWeighted(forms, (_) => 1) ?? forms.first;
}

ProgressionChoice _decideProgression(
  StyleDef style,
  Intent intent,
  CompositionOptions options,
  Key key,
  Rng rng,
) {
  // 1. Override explícito: el LLM (o el usuario) dicta la armonía.
  if (options.forceProgressionRoman != null) {
    final chords = parseProgression(options.forceProgressionRoman!, key);
    if (chords.isNotEmpty) {
      return ProgressionChoice(chords, options.forceProgressionRoman!);
    }
  }
  // 2. Preferencias aprendidas: una progresión muy reforzada por el usuario
  // se usa como "ancla" con probabilidad limitada (tope 45 %), para que el
  // aprendizaje nunca vuelva a convertir la salida en una plantilla.
  final learned = options.preferences?.forStyle(style.id);
  final anchor = _learnedAnchor(style, learned, rng);
  if (anchor != null) {
    final chords = parseProgression(anchor, key);
    if (chords.isNotEmpty) return ProgressionChoice(chords, anchor);
  }
  // 4. Gramática generativa: se CONSTRUYE una armonía nueva cada vez.
  final generator = HarmonyGenerator(rng);
  final generated = generator.generate(
    style: style,
    minor: key.isMinorish,
    energy: _energy01(intent),
    // Generación libre (sin seed explícita): evita repetir armonías
    // recientes. Con seed explícita se mantiene la reproducibilidad.
    avoidRecent: options.seed == null,
  );
  final chords = parseProgression(generated.roman, key);
  if (chords.isNotEmpty) return ProgressionChoice(chords, generated.roman);
  // 5. Último recurso: pool curado del estilo.
  final fallback = parseProgression(style.progressions.first.roman, key);
  return ProgressionChoice(fallback, style.progressions.first.roman);
}

/// Energía del intent normalizada a 0..1.
double _energy01(Intent intent) =>
    ((intent.energyBias + 1) / 2).clamp(0.0, 1.0);

/// Progresión reforzada por el usuario, si la hay. La probabilidad crece
/// con el refuerzo aprendido pero se limita al 45 %.
String? _learnedAnchor(StyleDef style, StylePreferences? learned, Rng rng) {
  if (learned == null) return null;
  final candidates = <(String, double)>[];
  for (final option in style.progressions) {
    final weight = learned.progressionWeight(option.roman);
    if (weight > 1.2) candidates.add((option.roman, weight));
  }
  if (candidates.isEmpty) return null;
  final total = candidates.fold<double>(0, (sum, c) => sum + (c.$2 - 1));
  if (total <= 0) return null;
  final probability = (0.06 * total).clamp(0.0, 0.45);
  if (!rng.chance(probability)) return null;
  return candidates[rng.nextInt(candidates.length)].$1;
}

/// Segunda progresión del pool del estilo (≠ primaria) para secciones de
/// contraste. null si el pool solo tiene una opción o no parsea.
/// Key del estilo en el modo pedido (menor/mayor). Usa la misma tónica
/// rotada por seed que el camino por defecto.
Key? _keyWithMode(
  StyleDef style,
  bool preferMinor,
  double energyBias,
  Rng rng,
) {
  final minorModes = style.modes.where(_isMinorMode).toList();
  final majorModes = style.modes.where((m) => !_isMinorMode(m)).toList();
  final mode =
      preferMinor
          ? (minorModes.isNotEmpty ? minorModes.first : ScaleMode.naturalMinor)
          : (majorModes.isNotEmpty ? majorModes.first : ScaleMode.major);
  const tonics = [9, 2, 4, 7, 0];
  return Key(tonics[rng.nextInt(tonics.length)], mode);
}

ProgressionChoice? _pickSecondaryProgression(
  StyleDef style,
  String primaryRoman,
  Key key,
  Rng rng,
  double energy,
) {
  final generator = HarmonyGenerator(rng);
  for (var attempt = 0; attempt < 4; attempt++) {
    final generated = generator.generate(
      style: style,
      minor: key.isMinorish,
      energy: energy,
      contrast: true,
      avoidRecent: false,
      avoidRoman: primaryRoman,
    );
    if (generated.roman == primaryRoman) continue;
    final chords = parseProgression(generated.roman, key);
    if (chords.isEmpty) continue;
    return ProgressionChoice(chords, generated.roman);
  }
  return null;
}

/// Roles que la instrumentación pedida/investigada permite. Vacío → el
/// estilo decide (no se restringe nada).
List<InstrumentRole> _strictRoles(
  ProjectState project,
  Intent intent,
  CompositionOptions options,
) {
  final roles = <InstrumentRole>[];
  void add(InstrumentRole? role) {
    if (role == null || role == InstrumentRole.other) return;
    if (intent.excludedRoles.contains(role)) return;
    if (!roles.contains(role)) roles.add(role);
  }

  // Roles nombrados en el texto («piano de arpegios» → arp, «bajo» → bass).
  for (final role in intent.requestedRoles) {
    add(role);
  }
  // Roles de los instrumentos concretos (piano, cellos, Padshop…).
  for (final name in intent.requestedInstruments) {
    add(resolveRequestedInstrument(project.catalog, name)?.profile.role);
  }
  // El motivo investigado siempre necesita su línea melódica.
  if (options.melodyIdea?.isValid ?? false) add(InstrumentRole.melody);
  return roles;
}

List<InstrumentRole> _rolesForSection(
  StyleDef style,
  Intent intent,
  double intensity, {
  List<InstrumentRole>? strict,
}) {
  // "Una sola pista / piano solo": exactamente una pista protagonista.
  if (intent.soloMode) {
    return intent.excludedRoles.contains(InstrumentRole.melody)
        ? const []
        : const [InstrumentRole.melody];
  }
  // Instrumentación cerrada: solo lo pedido, respetando la dinámica de la
  // sección cuando el estilo conoce ese rol (intro sin batería, etc.).
  if (strict != null && strict.isNotEmpty) {
    final roles = <InstrumentRole>[];
    for (final range in style.rolePlan) {
      if (!strict.contains(range.role)) continue;
      if (intensity < range.minIntensity || intensity > range.maxIntensity) {
        continue;
      }
      if (intent.excludedRoles.contains(range.role)) continue;
      if (!roles.contains(range.role)) roles.add(range.role);
    }
    for (final role in strict) {
      if (roles.contains(role)) continue;
      if (intent.excludedRoles.contains(role)) continue;
      // Si el estilo ya lo gobierna por intensidad, no se fuerza aquí.
      if (style.rolePlan.any((r) => r.role == role)) continue;
      roles.add(role);
    }
    if (roles.isNotEmpty) return roles;
    return strict
        .where(
          (r) => r != InstrumentRole.drums && r != InstrumentRole.percussion,
        )
        .take(2)
        .toList();
  }
  final roles = <InstrumentRole>[];
  for (final range in style.rolePlan) {
    if (intensity < range.minIntensity || intensity > range.maxIntensity) {
      continue;
    }
    if (intent.excludedRoles.contains(range.role)) continue;
    roles.add(range.role);
  }
  // Explicit requests always enter — unless the prompt explicitly
  // excluded them ("trap sin batería" wins over the 'beat' alias hit).
  for (final role in intent.requestedRoles) {
    if (intent.excludedRoles.contains(role)) continue;
    if (!roles.contains(role)) roles.add(role);
  }
  return roles;
}

Map<InstrumentRole, ResolvedInstrument> _castInstruments(
  StyleDef style,
  ProjectState project,
  Intent intent,
  List<PlannedSection> sections,
  Rng rng,
  CompositionOptions options,
) {
  final roles = <InstrumentRole>{};
  for (final section in sections) {
    roles.addAll(section.roles);
  }
  final casting = <InstrumentRole, ResolvedInstrument>{};
  for (final role in roles) {
    final resolved = pickInstrument(
      project.catalog,
      role,
      styleId: style.id,
      preferredGmProgram: style.fallbackGm[role],
    );
    if (resolved != null) casting[role] = resolved;
  }
  // Explicit instrument requests override the style default for their role
  // ("con piano y flauta" must land on real sounds, not be ignored).
  final strictRequests = options.strictInstruments || intent.instrumentsOnly;
  // Con instrumentación investigada, la lista del LLM es la fuente: los
  // «piano» genéricos del texto no deben diluir 3 pianos concretos en uno.
  final requestNames =
      strictRequests && options.extraInstruments.isNotEmpty
          ? options.extraInstruments
          : intent.requestedInstruments;
  final resolvedRequests = <ResolvedInstrument>[];
  for (final name in requestNames) {
    final resolved = resolveRequestedInstrument(project.catalog, name);
    if (resolved == null) continue;
    final role = resolved.profile.role;
    // «sin flauta» también aparece como palabra de instrumento en el texto:
    // un rol excluido nunca entra al casting ni al reparto de timbres.
    if (intent.excludedRoles.contains(role)) continue;
    resolvedRequests.add(resolved);
    if (role == InstrumentRole.other || role == InstrumentRole.drums) continue;
    casting[role] = resolved;
  }
  if (strictRequests) {
    final pool =
        resolvedRequests
            .where(
              (r) =>
                  r.profile.role != InstrumentRole.drums &&
                  r.profile.role != InstrumentRole.percussion,
            )
            .toList();
    if (pool.isNotEmpty) {
      // La instrumentación pedida es la ÚNICA fuente de timbres tonales:
      // 3 pianos → melodía/acordes/arpegio/bajo con pianos, nunca cellos
      // ni flautas del estilo (el caso de la captura).
      const tonalOrder = [
        InstrumentRole.melody,
        InstrumentRole.chords,
        InstrumentRole.arp,
        InstrumentRole.pad,
        InstrumentRole.bass,
        InstrumentRole.texture,
        InstrumentRole.strings,
        InstrumentRole.brass,
        InstrumentRole.woodwinds,
        InstrumentRole.fx,
      ];
      final present = <InstrumentRole>{};
      for (final section in sections) {
        present.addAll(
          section.roles.where(
            (r) => r != InstrumentRole.drums && r != InstrumentRole.percussion,
          ),
        );
      }
      final ordered = [
        for (final role in tonalOrder)
          if (present.contains(role)) role,
        for (final role in present)
          if (!tonalOrder.contains(role)) role,
      ];
      for (var i = 0; i < ordered.length; i++) {
        casting[ordered[i]] = pool[i % pool.length];
      }
    }
  }
  // Modo solo: el instrumento pedido (p. ej. piano) es la única pista y
  // canta la melodía.
  if (intent.soloMode) {
    for (final name in intent.requestedInstruments) {
      final resolved = resolveRequestedInstrument(project.catalog, name);
      if (resolved == null || resolved.profile.role == InstrumentRole.drums) {
        continue;
      }
      casting[InstrumentRole.melody] = resolved;
      break;
    }
  }
  // El instrumento que el usuario pide para la línea melódica canta el
  // motivo investigado (p. ej. «línea de piano» → la melodía suena en el
  // piano, no en un lead genérico del estilo).
  if (options.melodyIdea != null &&
      options.melodyIdea!.isValid &&
      intent.requestedInstruments.isNotEmpty) {
    for (final name in intent.requestedInstruments) {
      final resolved = resolveRequestedInstrument(project.catalog, name);
      if (resolved == null || resolved.profile.role == InstrumentRole.drums) {
        continue;
      }
      casting[InstrumentRole.melody] = resolved;
      break;
    }
  }
  // Variedad + uso de VSTs externos: por composición (seeded), algunos roles
  // musicales cambian el casting EZ por un VST externo instalado cuyo NOMBRE
  // perfila al mismo rol (35%). Batería nunca; los built-ins siguen siendo
  // la base. Los nombres sin keywords claras se descartan (perfil genérico).
  final externalByRole = <InstrumentRole, List<ResolvedInstrument>>{};
  for (final v in project.catalog.vstInstruments) {
    final profile = profileFromName(v.name);
    if (profile.id == 'keys') continue; // fallback genérico de profileFromName
    externalByRole
        .putIfAbsent(profile.role, () => [])
        .add(
          ResolvedInstrument(token: v.token, profile: profile, label: v.name),
        );
  }
  // Con instrumentación cerrada (o instrumentos pedidos) NO se cambia el
  // timbre al azar: el usuario (o la referencia investigada) manda.
  final allowExternalSwap =
      !strictRequests && intent.requestedInstruments.isEmpty;
  for (final role in casting.keys.toList()) {
    if (!allowExternalSwap) break;
    if (role == InstrumentRole.drums) continue;
    final candidates = externalByRole[role];
    if (candidates == null || candidates.isEmpty) continue;
    if (rng.next() < 0.35) {
      casting[role] = candidates[rng.nextInt(candidates.length)];
    }
  }
  return casting;
}

/// First free bar after the project's material, as a beat position.
/// Single source of truth for planContinuation and BrainResult.startBeat.
double continuationStartBeat(ProjectState project) =>
    (project.lastMaterialBeat / 4).ceil() * 4.0;

/// Plans a continuation: keeps the project's key and tempo, skips intro
/// sections, and places new sections after the existing material.
CompositionPlan planContinuation(
  Intent intent,
  ProjectState project,
  CompositionOptions options,
) {
  final style =
      options.forceStyleId != null
          ? (styleById(options.forceStyleId!) ?? intent.style)
          : intent.style;
  // Overrides del LLM (traducción de referencias culturales: artistas,
  // bandas sonoras… que el parser local no conoce).
  final effectiveIntent =
      (options.extraInstruments.isNotEmpty || options.energyOverride != null)
          ? intent.copyWith(
            energyBias: options.energyOverride,
            requestedInstruments:
                options.extraInstruments.isNotEmpty
                    ? [
                      ...intent.requestedInstruments,
                      ...options.extraInstruments,
                    ]
                    : null,
          )
          : intent;
  intent = effectiveIntent;
  final rng = Rng(options.seed ?? DateTime.now().microsecondsSinceEpoch);
  final key = project.key ?? _decideKey(intent, project, style, options, rng);
  final tempo = project.tempoBpm;

  final continuationForms =
      style.forms
          .map(
            (f) => FormTemplate(
              f.id,
              f.sections.where((s) => s.kind != 'intro').toList(),
            ),
          )
          .where((f) => f.sections.isNotEmpty)
          .toList();
  final form =
      continuationForms.isNotEmpty
          ? continuationForms.first
          : style.forms.first;

  final startBar = (continuationStartBeat(project) / 4).round();
  final progressionChoice = _decideProgression(
    style,
    intent,
    options,
    key,
    rng,
  );
  final progression = progressionChoice.chords;

  // Instrumentación investigada/pedida: manda sobre la plantilla del estilo.
  final strictRoles =
      (options.strictInstruments || intent.instrumentsOnly)
          ? _strictRoles(project, intent, options)
          : null;
  final sections = <PlannedSection>[];
  final harmonicBars = <HarmonicBar>[];
  var bar = startBar;
  for (var si = 0; si < form.sections.length; si++) {
    final section = form.sections[si];
    final intensity = (section.intensity + intent.energyBias * 0.15).clamp(
      0.05,
      1.0,
    );
    final roles = _rolesForSection(
      style,
      intent,
      intensity,
      strict: strictRoles,
    );
    final chords = <Chord>[];
    for (var b = 0; b < section.bars; b++) {
      final chord = progression[(b + si * 2) % progression.length];
      chords.add(chord);
      harmonicBars.add(HarmonicBar(bar + b, chord, si));
    }
    sections.add(
      PlannedSection(
        section: section,
        startBar: bar,
        bars: section.bars,
        intensity: intensity,
        roles: roles,
        chords: chords,
      ),
    );
    bar += section.bars;
  }

  final casting = _castInstruments(
    style,
    project,
    intent,
    sections,
    rng,
    options,
  );
  return CompositionPlan(
    intent: intent,
    style: style,
    key: key,
    tempoBpm: tempo,
    form: form,
    sections: sections,
    harmonicBars: harmonicBars,
    casting: casting,
    // Swing/humanize con leve variación por seed: cada pieza "se siente"
    // interpretada de forma distinta.
    swing: (style.swing + (rng.next() - 0.5) * 0.12).clamp(0.0, 0.35),
    humanize: (style.humanize + rng.next() * 0.06).clamp(0.0, 0.3),
    bars: bar,
    learned: options.preferences?.forStyle(style.id),
    corpusEntryId: options.corpusEntry?.id,
    progressionRoman: progressionChoice.roman,
    melodyIdea: options.melodyIdea,
  );
}

/// Plans a complement: layers the missing roles ON TOP of the existing
/// span (same bars, same harmony) without touching what is there.
CompositionPlan planComplement(
  Intent intent,
  ProjectState project,
  CompositionOptions options,
) {
  final style =
      options.forceStyleId != null
          ? (styleById(options.forceStyleId!) ?? intent.style)
          : intent.style;
  // Overrides del LLM (traducción de referencias culturales: artistas,
  // bandas sonoras… que el parser local no conoce).
  final effectiveIntent =
      (options.extraInstruments.isNotEmpty || options.energyOverride != null)
          ? intent.copyWith(
            energyBias: options.energyOverride,
            requestedInstruments:
                options.extraInstruments.isNotEmpty
                    ? [
                      ...intent.requestedInstruments,
                      ...options.extraInstruments,
                    ]
                    : null,
          )
          : intent;
  intent = effectiveIntent;
  final rng = Rng(options.seed ?? DateTime.now().microsecondsSinceEpoch);
  final key = project.key ?? _decideKey(intent, project, style, options, rng);

  // Existing harmony wins: use the project's chord spans, else a style loop.
  final existingChords =
      project.chordSpans.isNotEmpty
          ? project.chordSpans.map((s) => s.chord).toList()
          : _decideProgression(style, intent, options, key, rng).chords;

  // Roles already present in the project are not duplicated.
  final presentRoles = <InstrumentRole>{};
  for (final track in project.tracks) {
    if (!track.isMidi) continue;
    final resolved = resolveInstrumentToken(
      track.instrument.isNotEmpty ? track.instrument : track.name,
    );
    if (resolved != null) presentRoles.add(resolved.profile.role);
    if (track.role.isNotEmpty) {
      final byToken = _roleFromToken(track.role);
      if (byToken != null) presentRoles.add(byToken);
    }
  }

  // One layered section over the existing span (or 8 fresh bars).
  final startBar = 0;
  final bars =
      project.lastMaterialBeat > 0
          ? (project.lastMaterialBeat / 4).ceil().clamp(4, 64)
          : 8;
  final intensity = 0.8;
  final strictRoles =
      (options.strictInstruments || intent.instrumentsOnly)
          ? _strictRoles(project, intent, options)
          : null;
  final roles =
      _rolesForSection(
        style,
        intent,
        intensity,
        strict: strictRoles,
      ).where((r) => !presentRoles.contains(r)).toList();
  if (roles.isEmpty) roles.addAll([InstrumentRole.pad, InstrumentRole.texture]);

  final chords = <Chord>[];
  final harmonicBars = <HarmonicBar>[];
  for (var b = 0; b < bars; b++) {
    final chord = existingChords[b % existingChords.length];
    chords.add(chord);
    harmonicBars.add(HarmonicBar(startBar + b, chord, 0));
  }
  final section = PlannedSection(
    section: const SectionPlan('chorus', 8, 0.8),
    startBar: startBar,
    bars: bars,
    intensity: intensity,
    roles: roles,
    chords: chords,
  );

  final casting = _castInstruments(
    style,
    project,
    intent,
    [section],
    rng,
    options,
  );
  return CompositionPlan(
    intent: intent,
    style: style,
    key: key,
    tempoBpm: project.tempoBpm,
    form: FormTemplate('complement', [section.section]),
    sections: [section],
    harmonicBars: harmonicBars,
    casting: casting,
    // Swing/humanize con leve variación por seed: cada pieza "se siente"
    // interpretada de forma distinta.
    swing: (style.swing + (rng.next() - 0.5) * 0.12).clamp(0.0, 0.35),
    humanize: (style.humanize + rng.next() * 0.06).clamp(0.0, 0.3),
    bars: startBar + bars,
    learned: options.preferences?.forStyle(style.id),
    corpusEntryId: options.corpusEntry?.id,
    progressionRoman: existingChords.map((c) => chordToRoman(c, key)).join('-'),
    melodyIdea: options.melodyIdea,
  );
}

InstrumentRole? _roleFromToken(String token) => switch (token) {
  'drums' => InstrumentRole.drums,
  'bass' => InstrumentRole.bass,
  'chords' => InstrumentRole.chords,
  'melody' => InstrumentRole.melody,
  'pad' => InstrumentRole.pad,
  'arp' => InstrumentRole.arp,
  'texture' => InstrumentRole.texture,
  'fx' => InstrumentRole.fx,
  'strings' => InstrumentRole.strings,
  'brass' => InstrumentRole.brass,
  'woodwinds' => InstrumentRole.woodwinds,
  'percussion' => InstrumentRole.percussion,
  _ => null,
};

/// Section kinds that should start with a crash and end with a fill.
bool sectionStartsWithCrash(String kind) => switch (kind) {
  'chorus' || 'hook' || 'drop' || 'climax' => true,
  _ => false,
};

bool sectionEndsWithFill(String kind) => switch (kind) {
  'intro' || 'breakdown' || 'outro' => false,
  _ => true,
};
