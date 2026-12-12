// Style library: 12 genres with real musical content — tempo ranges, weighted
// harmonic progressions (Roman numerals relative to the chosen key), drum
// patterns on a 16-step grid (General MIDI drum notes), bass/chord/melody
// behaviour, arrangement forms, orchestration plans by section intensity and
// mixing tone profiles (compatible with the engine's mix assistant).
//
// This is the "taste" of the brain as data: no network, no model, no prompt.
library;

import 'instruments.dart';
import 'theory.dart';

class TempoRange {
  const TempoRange(this.min, this.max, this.preferred);
  final double min;
  final double max;
  final double preferred;
}

class ProgressionOption {
  const ProgressionOption(this.roman, {this.weight = 1.0, this.note = ''});
  final String roman; // e.g. 'i-VI-III-VII'
  final double weight;
  final String note;
}

/// One bar of a drum groove on a 16-step grid (step = 1/16 note).
class DrumPattern {
  const DrumPattern(
    this.id, {
    this.name = '',
    this.steps = 16,
    required this.hits,
    this.accents = const {},
    this.weight = 1.0,
  });

  final String id;
  final String name;
  final int steps;
  final Map<int, List<int>> hits; // GM drum note -> step indices
  final Map<int, double> accents; // GM drum note -> base velocity 0..1
  final double weight;

  bool get isEmpty => hits.isEmpty;
}

class SectionPlan {
  const SectionPlan(this.kind, this.bars, this.intensity);
  final String kind; // intro, verse, preChorus, chorus, bridge, hook, drop,
  // build, breakdown, solo, outro, theme, development, climax, coda
  final int bars;
  final double intensity; // 0..1 — drives orchestration density
}

class FormTemplate {
  const FormTemplate(this.id, this.sections);
  final String id;
  final List<SectionPlan> sections;

  int get totalBars => sections.fold(0, (sum, s) => sum + s.bars);
}

class BassStyle {
  const BassStyle(
    this.kind, {
    this.lowMidi = 33,
    this.highMidi = 50,
    this.density = 0.5,
    this.noteLengthBeats = 1,
  });

  /// roots8ths | offbeat8 | sub808 | syncopated16 | tumbao | longNotes
  final String kind;
  final int lowMidi;
  final int highMidi;
  final double density; // 0..1 note density
  final double noteLengthBeats;
}

class ChordStyle {
  const ChordStyle(this.kind, {this.voices = 3, this.density = 0.6, this.arpUp = true});

  /// sustain | rhythmic8ths | stabs | arp16 | arp8 | montuno | swells
  final String kind;
  final int voices;
  final double density;
  final bool arpUp;
}

class MelodyStyle {
  const MelodyStyle({
    this.lowMidi = 67,
    this.highMidi = 86,
    this.density = 0.5,
    this.syncopation = 0.4,
    this.contours = const ['arch', 'rising', 'riff'],
    this.motifBeats = 4,
  });

  final int lowMidi;
  final int highMidi;
  final double density;
  final double syncopation;
  final List<String> contours;
  final double motifBeats;
}

/// Which roles join at which section intensity (0..1).
class RoleRange {
  const RoleRange(this.role, this.minIntensity, {this.maxIntensity = 1.1, this.weight = 1});
  final InstrumentRole role;
  final double minIntensity;
  final double maxIntensity;
  final int weight;
}

class StyleDef {
  const StyleDef({
    required this.id,
    required this.name,
    required this.nameEs,
    required this.aliases,
    required this.tempo,
    required this.modes,
    required this.progressions,
    required this.drumPatterns,
    required this.drumKit,
    required this.swing,
    required this.humanize,
    required this.bassStyle,
    required this.chordStyle,
    required this.melodyStyle,
    required this.forms,
    required this.rolePlan,
    required this.fallbackGm,
    required this.toneProfile,
    this.harmonicRhythmBars = 1,
    this.preferMinor = true,
    this.notes = '',
  });

  final String id;
  final String name;
  final String nameEs;
  final List<String> aliases; // lowercase tokens EN + ES for intent matching
  final TempoRange tempo;
  final List<ScaleMode> modes;
  final List<ProgressionOption> progressions;
  final List<DrumPattern> drumPatterns;
  final String drumKit; // EZDrums kit name
  final double swing; // 0..1
  final double humanize; // 0..1
  final BassStyle bassStyle;
  final ChordStyle chordStyle;
  final MelodyStyle melodyStyle;
  final List<FormTemplate> forms;
  final List<RoleRange> rolePlan;
  final Map<InstrumentRole, int> fallbackGm; // GM program fallback per role
  final String toneProfile; // pop|electronic|hiphop|rock|acoustic|orchestral
  final int harmonicRhythmBars; // bars per chord
  final bool preferMinor;
  final String notes;

  DrumPattern patternById(String id) =>
      drumPatterns.firstWhere((p) => p.id == id, orElse: () => drumPatterns.first);

  bool wantsRole(InstrumentRole role, double intensity) {
    for (final r in rolePlan) {
      if (r.role == role) return intensity >= r.minIntensity && intensity <= r.maxIntensity;
    }
    return false;
  }
}

// ---------------------------------------------------------------------------
// Drum pattern building blocks (GM notes; see theory.Drum)
// ---------------------------------------------------------------------------

DrumPattern _p(
  String id, {
  String name = '',
  required Map<int, List<int>> hits,
  Map<int, double> accents = const {},
  double weight = 1,
}) =>
    DrumPattern(id, name: name, hits: hits, accents: accents, weight: weight);

const _hats8 = [0, 2, 4, 6, 8, 10, 12, 14];
const _hats16 = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15];
const _hatsOff = [2, 6, 10, 14];

DrumPattern _popBackbeat() => _p('pop_backbeat',
    name: 'Backbeat 8ths',
    hits: {
      Drum.kick: [0, 8],
      Drum.snare: [4, 12],
      Drum.closedHat: _hats8,
      Drum.crash: [0],
    },
    accents: {Drum.kick: 0.95, Drum.snare: 0.85, Drum.closedHat: 0.45, Drum.crash: 0.7});

DrumPattern _popFourLight() => _p('pop_four_light',
    name: 'Light four-on-floor',
    hits: {
      Drum.kick: [0, 4, 8, 12],
      Drum.clap: [4, 12],
      Drum.closedHat: _hatsOff,
      Drum.crash: [0],
    },
    accents: {Drum.kick: 0.9, Drum.clap: 0.75, Drum.closedHat: 0.5});

DrumPattern _popHalfTime() => _p('pop_half',
    name: 'Half-time',
    hits: {
      Drum.kick: [0],
      Drum.snare: [8],
      Drum.closedHat: _hats8,
    },
    accents: {Drum.kick: 1.0, Drum.snare: 0.8, Drum.closedHat: 0.4});

DrumPattern _rockBackbeat() => _p('rock_backbeat',
    name: 'Driving backbeat',
    hits: {
      Drum.kick: [0, 7, 8],
      Drum.snare: [4, 12],
      Drum.closedHat: _hats8,
      Drum.openHat: [10],
      Drum.crash: [0],
    },
    accents: {Drum.kick: 1.0, Drum.snare: 0.9, Drum.closedHat: 0.5, Drum.openHat: 0.6});

DrumPattern _rockPounding() => _p('rock_pounding',
    name: 'Pounding eighth kicks',
    hits: {
      Drum.kick: [0, 2, 6, 8, 10, 14],
      Drum.snare: [4, 12],
      Drum.closedHat: _hats8,
      Drum.crash: [0],
    },
    accents: {Drum.kick: 1.0, Drum.snare: 0.95});

DrumPattern _rockHalf() => _p('rock_half',
    name: 'Half-time crush',
    hits: {
      Drum.kick: [0, 9],
      Drum.snare: [8],
      Drum.crash: [0],
      Drum.closedHat: _hats8,
    },
    accents: {Drum.kick: 1.0, Drum.snare: 0.9, Drum.crash: 0.8});

DrumPattern _houseFour() => _p('house_four',
    name: 'Four-on-floor offbeat hats',
    hits: {
      Drum.kick: [0, 4, 8, 12],
      Drum.openHat: _hatsOff,
      Drum.clap: [4, 12],
      Drum.closedHat: _hats16,
    },
    accents: {Drum.kick: 1.0, Drum.openHat: 0.65, Drum.clap: 0.8, Drum.closedHat: 0.3});

DrumPattern _edmBuild() => _p('edm_build',
    name: 'Build-up snare roll',
    hits: {
      Drum.kick: [0, 4, 8, 12],
      Drum.snare: [12, 13, 14, 15],
      Drum.closedHat: _hats16,
    },
    accents: {Drum.kick: 0.9, Drum.snare: 0.6, Drum.closedHat: 0.35});

DrumPattern _edmDrop() => _p('edm_drop',
    name: 'Drop half-time punch',
    hits: {
      Drum.kick: [0, 4, 8, 12],
      Drum.clap: [4, 12],
      Drum.crash: [0],
      Drum.closedHat: [2, 10],
    },
    accents: {Drum.kick: 1.0, Drum.clap: 0.9, Drum.crash: 0.85});

DrumPattern _trapBasic() => _p('trap_basic',
    name: 'Trap half-time',
    hits: {
      Drum.kick: [0, 6, 10],
      Drum.snare: [8],
      Drum.clap: [8],
      Drum.closedHat: _hats8,
    },
    accents: {Drum.kick: 1.0, Drum.snare: 0.75, Drum.clap: 0.7, Drum.closedHat: 0.4});

DrumPattern _trapRolling() => _p('trap_rolling',
    name: 'Rolling 16th hats',
    hits: {
      Drum.kick: [0, 6, 10],
      Drum.snare: [8],
      Drum.closedHat: _hats16,
      Drum.openHat: [14],
    },
    accents: {Drum.kick: 1.0, Drum.snare: 0.8, Drum.closedHat: 0.35, Drum.openHat: 0.5});

DrumPattern _trapTriplet() => _p('trap_triplets',
    name: 'Triplet-feel hats',
    hits: {
      Drum.kick: [0, 7, 10],
      Drum.snare: [8],
      Drum.closedHat: [0, 3, 6, 8, 11, 14],
    },
    accents: {Drum.kick: 1.0, Drum.snare: 0.8, Drum.closedHat: 0.45});

DrumPattern _dembow() => _p('dembow',
    name: 'Dembow clásico',
    hits: {
      Drum.kick: [0, 8],
      Drum.snare: [3, 6, 11, 14],
      Drum.pedalHat: [4, 12],
    },
    accents: {Drum.kick: 1.0, Drum.snare: 0.7, Drum.pedalHat: 0.35});

DrumPattern _dembowFat() => _p('dembow_fat',
    name: 'Dembow con síntesis',
    hits: {
      Drum.kick: [0, 6, 8, 14],
      Drum.snare: [3, 11],
      Drum.clap: [6, 14],
      Drum.pedalHat: [4, 12],
    },
    accents: {Drum.kick: 1.0, Drum.snare: 0.7, Drum.clap: 0.65});

DrumPattern _lofiBoom() => _p('lofi_boombap',
    name: 'Boom bap',
    hits: {
      Drum.kick: [0, 10],
      Drum.snare: [4, 12],
      Drum.closedHat: _hats8,
      Drum.shaker: [2, 6, 10, 14],
    },
    accents: {Drum.kick: 0.9, Drum.snare: 0.65, Drum.closedHat: 0.35, Drum.shaker: 0.3});

DrumPattern _lofiLazy() => _p('lofi_lazy',
    name: 'Lazy swing',
    hits: {
      Drum.kick: [0, 7, 10],
      Drum.snare: [4, 12],
      Drum.closedHat: _hats8,
      Drum.openHat: [6],
    },
    accents: {Drum.kick: 0.85, Drum.snare: 0.6, Drum.closedHat: 0.3});

DrumPattern _rnbLaid() => _p('rnb_laid',
    name: 'Laid-back',
    hits: {
      Drum.kick: [0, 6, 10],
      Drum.snare: [4, 12],
      Drum.closedHat: _hats8,
      Drum.openHat: [14],
    },
    accents: {Drum.kick: 0.9, Drum.snare: 0.7, Drum.closedHat: 0.35});

DrumPattern _rnbModern() => _p('rnb_modern',
    name: 'Modern snaps',
    hits: {
      Drum.kick: [0, 7, 11],
      Drum.clap: [4, 12],
      Drum.closedHat: [0, 2, 4, 6, 8, 10, 12, 14],
    },
    accents: {Drum.kick: 0.9, Drum.clap: 0.65, Drum.closedHat: 0.3});

DrumPattern _folkLight() => _p('folk_light',
    name: 'Kick + side stick',
    hits: {
      Drum.kick: [0, 8],
      Drum.sideStick: [4, 12],
      Drum.shaker: _hats8,
    },
    accents: {Drum.kick: 0.75, Drum.sideStick: 0.6, Drum.shaker: 0.35});

DrumPattern _folkNone() => _p('folk_none', name: 'Sin batería', hits: {}, weight: 0.4);

DrumPattern _cinePulse() => _p('cine_pulse',
    name: 'Low pulse',
    hits: {
      Drum.kick: [0, 4, 8, 12],
      Drum.lowFloorTom: [6, 14],
      Drum.crash: [0],
    },
    accents: {Drum.kick: 0.9, Drum.lowFloorTom: 0.6, Drum.crash: 0.7});

DrumPattern _cineHits() => _p('cine_hits',
    name: 'Orchestral hits',
    hits: {
      Drum.kick: [0, 8],
      Drum.highFloorTom: [8],
      Drum.crash: [0, 8],
      Drum.lowFloorTom: [14, 15],
    },
    accents: {Drum.kick: 1.0, Drum.highFloorTom: 0.8, Drum.crash: 0.8, Drum.lowFloorTom: 0.7});

DrumPattern _salsaTumbao() => _p('salsa_tumbao',
    name: 'Clave y tumbao',
    hits: {
      Drum.sideStick: [0, 3, 6, 10, 14], // son clave 3-2
      Drum.congaHi: [2, 7, 12],
      Drum.congaLo: [4, 9],
      Drum.cowbell: [0, 6, 10],
    },
    accents: {Drum.sideStick: 0.7, Drum.congaHi: 0.6, Drum.congaLo: 0.65, Drum.cowbell: 0.6});

DrumPattern _cumbia() => _p('cumbia',
    name: 'Cumbia',
    hits: {
      Drum.kick: [0, 4, 8, 12],
      Drum.maracas: _hats8,
      Drum.congaLo: [6, 14],
      Drum.highFloorTom: [10],
    },
    accents: {Drum.kick: 0.85, Drum.maracas: 0.4, Drum.congaLo: 0.55, Drum.highFloorTom: 0.6});

DrumPattern _funkMain() => _p('funk_main',
    name: 'Funk pocket',
    hits: {
      Drum.kick: [0, 3, 6, 10],
      Drum.snare: [4, 12],
      Drum.closedHat: _hats16,
      Drum.openHat: [8],
    },
    accents: {Drum.kick: 1.0, Drum.snare: 0.85, Drum.closedHat: 0.4, Drum.openHat: 0.6});

DrumPattern _funkGhost() => _p('funk_ghost',
    name: 'Ghost notes',
    hits: {
      Drum.kick: [0, 10],
      Drum.snare: [4, 7, 12, 15],
      Drum.closedHat: _hats16,
    },
    accents: {Drum.kick: 1.0, Drum.snare: 0.9, Drum.closedHat: 0.35});

DrumPattern _synthGated() => _p('synth_gated',
    name: 'Gated snare',
    hits: {
      Drum.kick: [0, 8],
      Drum.snare: [4, 12],
      Drum.openHat: _hatsOff,
      Drum.crash: [0],
    },
    accents: {Drum.kick: 1.0, Drum.snare: 0.9, Drum.openHat: 0.6, Drum.crash: 0.75});

DrumPattern _synthDrive() => _p('synth_drive',
    name: 'Driving eighths',
    hits: {
      Drum.kick: [0, 4, 8, 12],
      Drum.openHat: _hatsOff,
      Drum.clap: [4, 12],
      Drum.crash: [0],
    },
    accents: {Drum.kick: 1.0, Drum.openHat: 0.6, Drum.clap: 0.75});

// ---------------------------------------------------------------------------
// The styles
// ---------------------------------------------------------------------------

final List<StyleDef> styleLibrary = [
  StyleDef(
    id: 'pop',
    name: 'Pop',
    nameEs: 'Pop',
    aliases: [
      'pop', 'comercial', 'radio', 'radiofriendly', 'pegadizo', 'catchy',
      'popero',
    ],
    tempo: const TempoRange(96, 124, 108),
    modes: [ScaleMode.major, ScaleMode.naturalMinor],
    progressions: const [
      ProgressionOption('I-V-vi-IV', weight: 0.35, note: 'El clásico absoluto del pop'),
      ProgressionOption('vi-IV-I-V', weight: 0.3, note: 'Empieza en el relativo menor'),
      ProgressionOption('I-vi-IV-V', weight: 0.2, note: '50s clásico'),
      ProgressionOption('IV-I-V-vi', weight: 0.15),
    ],
    drumPatterns: [_popBackbeat(), _popFourLight(), _popHalfTime()],
    drumKit: 'Acústica',
    swing: 0.0,
    humanize: 0.35,
    bassStyle: BassStyle('roots8ths', density: 0.55),
    chordStyle: ChordStyle('rhythmic8ths', voices: 3),
    melodyStyle: MelodyStyle(lowMidi: 69, highMidi: 88, density: 0.5, syncopation: 0.35),
    forms: [
      FormTemplate('pop_radio', [
        SectionPlan('intro', 4, 0.3),
        SectionPlan('verse', 8, 0.5),
        SectionPlan('preChorus', 4, 0.65),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('verse', 8, 0.55),
        SectionPlan('preChorus', 4, 0.65),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('bridge', 4, 0.6),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('outro', 4, 0.3),
      ]),
      FormTemplate('pop_short', [
        SectionPlan('intro', 4, 0.3),
        SectionPlan('verse', 8, 0.5),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('verse', 8, 0.6),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('outro', 4, 0.3),
      ]),
    ],
    rolePlan: const [
      RoleRange(InstrumentRole.drums, 0.15),
      RoleRange(InstrumentRole.bass, 0.15),
      RoleRange(InstrumentRole.chords, 0.05),
      RoleRange(InstrumentRole.pad, 0.3),
      RoleRange(InstrumentRole.melody, 0.3),
      RoleRange(InstrumentRole.arp, 0.7),
      RoleRange(InstrumentRole.texture, 0.8),
    ],
    fallbackGm: {
      InstrumentRole.chords: 0,
      InstrumentRole.bass: 33,
      InstrumentRole.melody: 81,
      InstrumentRole.arp: 98,
      InstrumentRole.pad: 89,
    },
    toneProfile: 'pop',
    preferMinor: false,
    notes: 'Melodía cantable al frente; coros con toda la banda; estrofas más vacías.',
  ),
  StyleDef(
    id: 'rock',
    name: 'Rock',
    nameEs: 'Rock',
    aliases: ['rock', 'punk', 'indie', 'alternativo', 'grunge', 'garage'],
    tempo: const TempoRange(108, 150, 124),
    modes: [ScaleMode.mixolydian, ScaleMode.naturalMinor, ScaleMode.major],
    progressions: const [
      ProgressionOption('I-bVII-IV-I', weight: 0.3, note: 'Mixolidio clásico'),
      ProgressionOption('i-bVI-bIII-bVII', weight: 0.3, note: 'Menor épico'),
      ProgressionOption('I-IV-V-IV', weight: 0.25),
      ProgressionOption('i-iv-bVII-i', weight: 0.15),
    ],
    drumPatterns: [_rockBackbeat(), _rockPounding(), _rockHalf()],
    drumKit: 'Acústica',
    swing: 0.0,
    humanize: 0.3,
    bassStyle: BassStyle('roots8ths', density: 0.7, noteLengthBeats: 0.5),
    chordStyle: ChordStyle('rhythmic8ths', voices: 3, density: 0.8),
    melodyStyle: MelodyStyle(lowMidi: 67, highMidi: 86, density: 0.45, syncopation: 0.3),
    forms: [
      FormTemplate('rock_band', [
        SectionPlan('intro', 4, 0.4),
        SectionPlan('verse', 8, 0.55),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('verse', 8, 0.6),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('solo', 8, 0.8),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('outro', 4, 0.5),
      ]),
    ],
    rolePlan: const [
      RoleRange(InstrumentRole.drums, 0.1),
      RoleRange(InstrumentRole.bass, 0.1),
      RoleRange(InstrumentRole.chords, 0.05),
      RoleRange(InstrumentRole.melody, 0.4),
      RoleRange(InstrumentRole.texture, 0.85),
    ],
    fallbackGm: {
      InstrumentRole.chords: 30,
      InstrumentRole.bass: 34,
      InstrumentRole.melody: 30,
    },
    toneProfile: 'rock',
    preferMinor: false,
    notes: 'Guitarras con power chords; bajo en corcheas rectas; batería abierta.',
  ),
  StyleDef(
    id: 'edm',
    name: 'EDM / House',
    nameEs: 'Electrónica de baile',
    aliases: ['edm', 'house', 'electronic', 'electro', 'electronica', 'electrónica',
        'baile', 'dance', 'techno', 'club', 'rave', 'fiesta'],
    tempo: const TempoRange(118, 132, 124),
    modes: [ScaleMode.naturalMinor, ScaleMode.dorian],
    progressions: const [
      ProgressionOption('i-VI-III-VII', weight: 0.4, note: 'Loop épico de festival'),
      ProgressionOption('i-iv-VI-V', weight: 0.3),
      ProgressionOption('VI-VII-i-i', weight: 0.2, note: 'Subida'),
      ProgressionOption('i-bIII-bVII-iv', weight: 0.1),
    ],
    drumPatterns: [_houseFour(), _edmBuild(), _edmDrop()],
    drumKit: '909',
    swing: 0.0,
    humanize: 0.1,
    bassStyle: BassStyle('offbeat8', lowMidi: 33, highMidi: 45, density: 0.9, noteLengthBeats: 0.4),
    chordStyle: ChordStyle('stabs', voices: 3),
    melodyStyle: MelodyStyle(lowMidi: 72, highMidi: 91, density: 0.4, syncopation: 0.5),
    forms: [
      FormTemplate('edm_club', [
        SectionPlan('intro', 8, 0.2),
        SectionPlan('build', 8, 0.6),
        SectionPlan('drop', 16, 1.0),
        SectionPlan('breakdown', 8, 0.35),
        SectionPlan('build', 4, 0.7),
        SectionPlan('drop', 16, 1.0),
        SectionPlan('outro', 8, 0.25),
      ]),
      FormTemplate('edm_radio', [
        SectionPlan('intro', 4, 0.3),
        SectionPlan('verse', 8, 0.5),
        SectionPlan('build', 4, 0.7),
        SectionPlan('drop', 8, 1.0),
        SectionPlan('breakdown', 4, 0.35),
        SectionPlan('drop', 8, 1.0),
        SectionPlan('outro', 4, 0.25),
      ]),
    ],
    rolePlan: const [
      RoleRange(InstrumentRole.drums, 0.1),
      RoleRange(InstrumentRole.bass, 0.15),
      RoleRange(InstrumentRole.chords, 0.2),
      RoleRange(InstrumentRole.arp, 0.3),
      RoleRange(InstrumentRole.melody, 0.5),
      RoleRange(InstrumentRole.pad, 0.25),
      RoleRange(InstrumentRole.fx, 0.5),
    ],
    fallbackGm: {
      InstrumentRole.bass: 38,
      InstrumentRole.chords: 88,
      InstrumentRole.arp: 98,
      InstrumentRole.melody: 81,
      InstrumentRole.pad: 89,
      InstrumentRole.fx: 119,
    },
    toneProfile: 'electronic',
    notes: 'Sidechain implícito: pads y acordes dejan respirar al kick; drops densos.',
  ),
  StyleDef(
    id: 'trap',
    name: 'Trap / Hip-hop',
    nameEs: 'Trap / Hip-hop',
    aliases: [
      'trap', 'hiphop', 'hip-hop', 'rap', 'drill', '808', '808s', 'beat',
      'rapero', 'rapper',
    ],
    tempo: const TempoRange(130, 160, 140),
    modes: [ScaleMode.naturalMinor, ScaleMode.harmonicMinor],
    progressions: const [
      ProgressionOption('i-VI', weight: 0.3, note: 'Loop de dos acordes'),
      ProgressionOption('i-bIII-VII', weight: 0.3),
      ProgressionOption('i-iv-VI-V', weight: 0.2),
      ProgressionOption('i-VI-III-VII', weight: 0.2),
    ],
    drumPatterns: [_trapBasic(), _trapRolling(), _trapTriplet()],
    drumKit: 'Trap 808',
    swing: 0.0,
    humanize: 0.15,
    bassStyle: BassStyle('sub808', lowMidi: 26, highMidi: 40, density: 0.4, noteLengthBeats: 2),
    chordStyle: ChordStyle('sustain', voices: 3, density: 0.3),
    melodyStyle: MelodyStyle(lowMidi: 74, highMidi: 93, density: 0.55, syncopation: 0.7,
        contours: ['riff', 'arch', 'call']),
    forms: [
      FormTemplate('trap_song', [
        SectionPlan('intro', 4, 0.15),
        SectionPlan('hook', 8, 1.0),
        SectionPlan('verse', 16, 0.5),
        SectionPlan('hook', 8, 1.0),
        SectionPlan('verse', 16, 0.5),
        SectionPlan('hook', 8, 1.0),
        SectionPlan('outro', 4, 0.2),
      ]),
    ],
    rolePlan: const [
      RoleRange(InstrumentRole.drums, 0.05),
      RoleRange(InstrumentRole.bass, 0.05),
      RoleRange(InstrumentRole.chords, 0.1),
      RoleRange(InstrumentRole.melody, 0.15),
      RoleRange(InstrumentRole.pad, 0.5),
      RoleRange(InstrumentRole.arp, 0.6),
      RoleRange(InstrumentRole.fx, 0.7),
    ],
    fallbackGm: {
      InstrumentRole.bass: 38,
      InstrumentRole.chords: 4,
      InstrumentRole.melody: 80,
      InstrumentRole.pad: 89,
    },
    toneProfile: 'hiphop',
    harmonicRhythmBars: 2,
    notes: '808 deslizante con el kick; hats en tresillos; melodía oscura y espaciada.',
  ),
  StyleDef(
    id: 'reggaeton',
    name: 'Reggaetón',
    nameEs: 'Reggaetón',
    aliases: ['reggaeton', 'reguetón', 'regueton', 'perreo', 'dembow', 'urbano'],
    tempo: const TempoRange(88, 100, 94),
    modes: [ScaleMode.naturalMinor, ScaleMode.harmonicMinor],
    progressions: const [
      ProgressionOption('i-VI-III-VII', weight: 0.35),
      ProgressionOption('i-iv-v', weight: 0.25),
      ProgressionOption('i-bVII-bVI-V', weight: 0.2, note: 'Andalusí'),
      ProgressionOption('i-V', weight: 0.2),
    ],
    drumPatterns: [_dembow(), _dembowFat()],
    drumKit: 'Latina',
    swing: 0.0,
    humanize: 0.2,
    bassStyle: BassStyle('sub808', lowMidi: 28, highMidi: 43, density: 0.5, noteLengthBeats: 1.5),
    chordStyle: ChordStyle('stabs', voices: 3, density: 0.4),
    melodyStyle: MelodyStyle(lowMidi: 67, highMidi: 86, density: 0.5, syncopation: 0.6),
    forms: [
      FormTemplate('reggaeton_radio', [
        SectionPlan('intro', 4, 0.25),
        SectionPlan('verse', 8, 0.55),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('verse', 8, 0.55),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('bridge', 4, 0.5),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('outro', 4, 0.25),
      ]),
    ],
    rolePlan: const [
      RoleRange(InstrumentRole.drums, 0.05),
      RoleRange(InstrumentRole.bass, 0.1),
      RoleRange(InstrumentRole.chords, 0.1),
      RoleRange(InstrumentRole.melody, 0.2),
      RoleRange(InstrumentRole.pad, 0.4),
      RoleRange(InstrumentRole.percussion, 0.5),
    ],
    fallbackGm: {
      InstrumentRole.bass: 38,
      InstrumentRole.chords: 4,
      InstrumentRole.melody: 65,
      InstrumentRole.percussion: 118,
    },
    toneProfile: 'hiphop',
    notes: 'Dembow infalible: snare en 3-3-2; sub grave; stabs rítmicos.',
  ),
  StyleDef(
    id: 'lofi',
    name: 'Lo-fi',
    nameEs: 'Lo-fi',
    aliases: ['lofi', 'lo-fi', 'chill', 'study', 'relax', 'relajante', 'estudiar', 'jazzy'],
    tempo: const TempoRange(68, 88, 78),
    modes: [ScaleMode.major, ScaleMode.dorian],
    progressions: const [
      ProgressionOption('Imaj7-vi7-ii7-V7', weight: 0.3, note: 'Anatole relajado'),
      ProgressionOption('ii7-V7-Imaj7-vi7', weight: 0.25),
      ProgressionOption('IVmaj7-iii7-vi7-I6', weight: 0.2),
      ProgressionOption('Imaj7-IVmaj7-iii7-vi7', weight: 0.25),
    ],
    drumPatterns: [_lofiBoom(), _lofiLazy()],
    drumKit: 'LoFi',
    swing: 0.55,
    humanize: 0.6,
    bassStyle: BassStyle('roots8ths', lowMidi: 33, highMidi: 45, density: 0.4, noteLengthBeats: 2),
    chordStyle: ChordStyle('swells', voices: 4, density: 0.35),
    melodyStyle: MelodyStyle(lowMidi: 69, highMidi: 84, density: 0.35, syncopation: 0.5),
    forms: [
      FormTemplate('lofi_loop', [
        SectionPlan('intro', 4, 0.2),
        SectionPlan('theme', 16, 0.6),
        SectionPlan('theme', 16, 0.7),
        SectionPlan('breakdown', 8, 0.3),
        SectionPlan('theme', 16, 0.6),
        SectionPlan('outro', 4, 0.2),
      ]),
    ],
    rolePlan: const [
      RoleRange(InstrumentRole.drums, 0.05),
      RoleRange(InstrumentRole.bass, 0.1),
      RoleRange(InstrumentRole.chords, 0.02),
      RoleRange(InstrumentRole.melody, 0.15),
      RoleRange(InstrumentRole.pad, 0.5),
      RoleRange(InstrumentRole.texture, 0.7),
    ],
    fallbackGm: {
      InstrumentRole.chords: 4,
      InstrumentRole.bass: 33,
      InstrumentRole.melody: 73,
      InstrumentRole.pad: 89,
    },
    toneProfile: 'hiphop',
    preferMinor: false,
    notes: 'Acordes con séptimas; swing medio; textura con ruido y vinilo.',
  ),
  StyleDef(
    id: 'rnb',
    name: 'R&B / Soul',
    nameEs: 'R&B / Soul',
    aliases: ['rnb', 'r&b', 'soul', 'soulful', 'slowjam', 'neo-soul'],
    tempo: const TempoRange(72, 96, 84),
    modes: [ScaleMode.naturalMinor, ScaleMode.major, ScaleMode.dorian],
    progressions: const [
      ProgressionOption('i7-IVmaj7-i7-V7', weight: 0.3),
      ProgressionOption('Imaj7-vi7-ii7-V7', weight: 0.3),
      ProgressionOption('i7-v7-IVmaj7-V7', weight: 0.2),
      ProgressionOption('i7-bVII7-bVImaj7-V7', weight: 0.2),
    ],
    drumPatterns: [_rnbLaid(), _rnbModern()],
    drumKit: 'Jazz',
    swing: 0.4,
    humanize: 0.5,
    bassStyle: BassStyle('syncopated16', density: 0.6, noteLengthBeats: 0.75),
    chordStyle: ChordStyle('rhythmic8ths', voices: 4, density: 0.5),
    melodyStyle: MelodyStyle(lowMidi: 67, highMidi: 86, density: 0.45, syncopation: 0.6),
    forms: [
      FormTemplate('rnb_slow', [
        SectionPlan('intro', 4, 0.3),
        SectionPlan('verse', 8, 0.5),
        SectionPlan('preChorus', 4, 0.65),
        SectionPlan('chorus', 8, 0.95),
        SectionPlan('bridge', 8, 0.6),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('outro', 4, 0.35),
      ]),
    ],
    rolePlan: const [
      RoleRange(InstrumentRole.drums, 0.1),
      RoleRange(InstrumentRole.bass, 0.1),
      RoleRange(InstrumentRole.chords, 0.02),
      RoleRange(InstrumentRole.melody, 0.2),
      RoleRange(InstrumentRole.pad, 0.35),
      RoleRange(InstrumentRole.arp, 0.6),
    ],
    fallbackGm: {
      InstrumentRole.chords: 4,
      InstrumentRole.bass: 33,
      InstrumentRole.melody: 65,
      InstrumentRole.arp: 98,
    },
    toneProfile: 'pop',
    notes: 'Acordes con séptima y novena; groove atrás del beat; coros espaciosos.',
  ),
  StyleDef(
    id: 'folk',
    name: 'Acoustic / Folk',
    nameEs: 'Acústico / Folk',
    aliases: [
      'folk', 'acustico', 'acústico', 'acoustic', 'cantautor', 'singer',
      'country', 'balada', 'guitarra', 'folklore',
    ],
    tempo: const TempoRange(84, 116, 96),
    modes: [ScaleMode.major, ScaleMode.dorian],
    progressions: const [
      ProgressionOption('I-IV-V-I', weight: 0.3),
      ProgressionOption('I-V-vi-IV', weight: 0.3),
      ProgressionOption('I-vi-ii-V', weight: 0.2),
      ProgressionOption('i-bVII-i-IV', weight: 0.2),
    ],
    drumPatterns: [_folkNone(), _folkLight()],
    drumKit: 'Acústica',
    swing: 0.2,
    humanize: 0.55,
    bassStyle: BassStyle('roots8ths', density: 0.5),
    chordStyle: ChordStyle('rhythmic8ths', voices: 4, density: 0.7),
    melodyStyle: MelodyStyle(lowMidi: 67, highMidi: 84, density: 0.4, syncopation: 0.25),
    forms: [
      FormTemplate('folk_song', [
        SectionPlan('intro', 4, 0.2),
        SectionPlan('verse', 8, 0.5),
        SectionPlan('chorus', 8, 0.9),
        SectionPlan('verse', 8, 0.55),
        SectionPlan('chorus', 8, 0.95),
        SectionPlan('bridge', 4, 0.5),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('outro', 4, 0.25),
      ]),
    ],
    rolePlan: const [
      RoleRange(InstrumentRole.drums, 0.4),
      RoleRange(InstrumentRole.bass, 0.2),
      RoleRange(InstrumentRole.chords, 0.02),
      RoleRange(InstrumentRole.melody, 0.15),
      RoleRange(InstrumentRole.pad, 0.7),
    ],
    fallbackGm: {
      InstrumentRole.chords: 25,
      InstrumentRole.bass: 33,
      InstrumentRole.melody: 73,
      InstrumentRole.pad: 52,
    },
    toneProfile: 'acoustic',
    preferMinor: false,
    notes: 'Guitarra acústica al frente; strings sutiles en coros; nada sintético.',
  ),
  StyleDef(
    id: 'cinematic',
    name: 'Cinematic / Orchestral',
    nameEs: 'Cinemática / Orquestal',
    aliases: ['cinematic', 'cine', 'orquestal', 'orquesta', 'orchestral', 'epic',
        'épica', 'epico', 'épico', 'trailer', 'banda sonora', 'soundtrack',
        'pelicula', 'película', 'piano emocional', 'emotiva', 'emotional'],
    tempo: const TempoRange(60, 100, 76),
    modes: [ScaleMode.naturalMinor, ScaleMode.dorian, ScaleMode.major],
    progressions: const [
      ProgressionOption('i-bVI-bIII-bVII', weight: 0.3, note: 'Fanfarria menor'),
      ProgressionOption('i-iv-bVII-bIII', weight: 0.25),
      ProgressionOption('i-bVII-VI-V', weight: 0.2, note: 'Andalusí orquestal'),
      ProgressionOption('I-V-vi-IV', weight: 0.15, note: 'Esperanzador'),
      ProgressionOption('i-VI-iv-i', weight: 0.1),
    ],
    drumPatterns: [_cinePulse(), _cineHits()],
    drumKit: 'Acústica',
    swing: 0.0,
    humanize: 0.4,
    bassStyle: BassStyle('longNotes', lowMidi: 28, highMidi: 48, density: 0.3, noteLengthBeats: 4),
    chordStyle: ChordStyle('swells', voices: 4, density: 0.3),
    melodyStyle: MelodyStyle(lowMidi: 72, highMidi: 91, density: 0.35, syncopation: 0.15,
        contours: ['arch', 'rising', 'falling']),
    forms: [
      FormTemplate('cue_arc', [
        SectionPlan('intro', 8, 0.15),
        SectionPlan('theme', 8, 0.4),
        SectionPlan('development', 8, 0.6),
        SectionPlan('climax', 8, 1.0),
        SectionPlan('outro', 8, 0.2),
      ]),
      FormTemplate('cue_short', [
        SectionPlan('intro', 4, 0.2),
        SectionPlan('theme', 8, 0.5),
        SectionPlan('climax', 8, 1.0),
        SectionPlan('coda', 4, 0.25),
      ]),
    ],
    rolePlan: const [
      RoleRange(InstrumentRole.drums, 0.45),
      RoleRange(InstrumentRole.bass, 0.1),
      RoleRange(InstrumentRole.chords, 0.15),
      RoleRange(InstrumentRole.strings, 0.25),
      RoleRange(InstrumentRole.melody, 0.3),
      RoleRange(InstrumentRole.brass, 0.55),
      RoleRange(InstrumentRole.woodwinds, 0.4),
      RoleRange(InstrumentRole.percussion, 0.45),
      RoleRange(InstrumentRole.pad, 0.6),
    ],
    fallbackGm: {
      InstrumentRole.bass: 43,
      InstrumentRole.chords: 48,
      InstrumentRole.strings: 48,
      InstrumentRole.melody: 73,
      InstrumentRole.brass: 60,
      InstrumentRole.woodwinds: 71,
      InstrumentRole.percussion: 47,
      InstrumentRole.pad: 52,
    },
    toneProfile: 'orchestral',
    harmonicRhythmBars: 2,
    notes: 'Cuerdas largas; metales en el clímax; dinámica por secciones, no por volumen.',
  ),
  StyleDef(
    id: 'latin',
    name: 'Latin / Salsa',
    nameEs: 'Latina / Salsa',
    aliases: ['salsa', 'latin', 'latina', 'cumbia', 'timba', 'montuno', 'tropical',
        'son', 'mambo'],
    tempo: const TempoRange(92, 110, 100),
    modes: [ScaleMode.major, ScaleMode.naturalMinor],
    progressions: const [
      ProgressionOption('i-iv-V7-i', weight: 0.3),
      ProgressionOption('I-vi-ii-V7', weight: 0.3),
      ProgressionOption('i-bVII-bVI-V7', weight: 0.2),
      ProgressionOption('I-IV-V-IV', weight: 0.2),
    ],
    drumPatterns: [_salsaTumbao(), _cumbia()],
    drumKit: 'Latina',
    swing: 0.1,
    humanize: 0.45,
    bassStyle: BassStyle('tumbao', density: 0.7, noteLengthBeats: 0.75),
    chordStyle: ChordStyle('montuno', voices: 3, density: 0.8),
    melodyStyle: MelodyStyle(lowMidi: 67, highMidi: 88, density: 0.55, syncopation: 0.55,
        contours: ['riff', 'call', 'arch']),
    forms: [
      FormTemplate('latin_groove', [
        SectionPlan('intro', 4, 0.3),
        SectionPlan('theme', 8, 0.55),
        SectionPlan('chorus', 8, 0.9),
        SectionPlan('solo', 8, 0.7),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('outro', 4, 0.4),
      ]),
    ],
    rolePlan: const [
      RoleRange(InstrumentRole.drums, 0.1),
      RoleRange(InstrumentRole.percussion, 0.15),
      RoleRange(InstrumentRole.bass, 0.1),
      RoleRange(InstrumentRole.chords, 0.1),
      RoleRange(InstrumentRole.melody, 0.25),
      RoleRange(InstrumentRole.brass, 0.5),
    ],
    fallbackGm: {
      InstrumentRole.chords: 0,
      InstrumentRole.bass: 33,
      InstrumentRole.melody: 57,
      InstrumentRole.brass: 57,
    },
    toneProfile: 'acoustic',
    preferMinor: false,
    notes: 'Clave 3-2 manda: bajo en tumbao y montuno sincronizados con la clave.',
  ),
  StyleDef(
    id: 'funk',
    name: 'Funk',
    nameEs: 'Funk',
    aliases: ['funk', 'groove', 'disco', 'motown', 'slap'],
    tempo: const TempoRange(94, 116, 104),
    modes: [ScaleMode.mixolydian, ScaleMode.dorian],
    progressions: const [
      ProgressionOption('I7-IV7', weight: 0.35, note: 'Vamp de dos acordes'),
      ProgressionOption('i7-IV7', weight: 0.3),
      ProgressionOption('I7-iii7-iv7-I7', weight: 0.2),
      ProgressionOption('i7-bVII7-i7-IV7', weight: 0.15),
    ],
    drumPatterns: [_funkMain(), _funkGhost()],
    drumKit: '808 Clásica',
    swing: 0.25,
    humanize: 0.4,
    bassStyle: BassStyle('syncopated16', density: 0.85, noteLengthBeats: 0.5),
    chordStyle: ChordStyle('stabs', voices: 3, density: 0.6),
    melodyStyle: MelodyStyle(lowMidi: 69, highMidi: 86, density: 0.5, syncopation: 0.65),
    forms: [
      FormTemplate('funk_vamp', [
        SectionPlan('intro', 4, 0.35),
        SectionPlan('theme', 8, 0.6),
        SectionPlan('chorus', 8, 0.9),
        SectionPlan('solo', 8, 0.7),
        SectionPlan('chorus', 8, 1.0),
        SectionPlan('outro', 4, 0.4),
      ]),
    ],
    rolePlan: const [
      RoleRange(InstrumentRole.drums, 0.05),
      RoleRange(InstrumentRole.bass, 0.05),
      RoleRange(InstrumentRole.chords, 0.1),
      RoleRange(InstrumentRole.melody, 0.2),
      RoleRange(InstrumentRole.brass, 0.5),
      RoleRange(InstrumentRole.percussion, 0.6),
    ],
    fallbackGm: {
      InstrumentRole.chords: 27,
      InstrumentRole.bass: 33,
      InstrumentRole.melody: 65,
      InstrumentRole.brass: 61,
    },
    toneProfile: 'pop',
    preferMinor: false,
    notes: 'Bajo sincopado es el protagonista; stabs cortos en el 2+; metales de respuesta.',
  ),
  StyleDef(
    id: 'synthwave',
    name: 'Synthwave',
    nameEs: 'Synthwave',
    aliases: ['synthwave', 'retrowave', 'synth', '80s', 'ochentero', 'retro',
        'outrun', 'vaporwave'],
    tempo: const TempoRange(85, 112, 98),
    modes: [ScaleMode.naturalMinor, ScaleMode.dorian],
    progressions: const [
      ProgressionOption('i-VI-III-VII', weight: 0.4),
      ProgressionOption('i-VII-VI-VII', weight: 0.25),
      ProgressionOption('i-iv-VI-V', weight: 0.2),
      ProgressionOption('i-bIII-bVII-iv', weight: 0.15),
    ],
    drumPatterns: [_synthGated(), _synthDrive()],
    drumKit: 'SynthWave',
    swing: 0.0,
    humanize: 0.2,
    bassStyle: BassStyle('offbeat8', lowMidi: 33, highMidi: 45, density: 0.8, noteLengthBeats: 0.5),
    chordStyle: ChordStyle('arp16', voices: 3),
    melodyStyle: MelodyStyle(lowMidi: 72, highMidi: 89, density: 0.4, syncopation: 0.35),
    forms: [
      FormTemplate('synth_outrun', [
        SectionPlan('intro', 8, 0.2),
        SectionPlan('theme', 8, 0.5),
        SectionPlan('development', 8, 0.7),
        SectionPlan('climax', 8, 1.0),
        SectionPlan('outro', 8, 0.3),
      ]),
    ],
    rolePlan: const [
      RoleRange(InstrumentRole.drums, 0.1),
      RoleRange(InstrumentRole.bass, 0.1),
      RoleRange(InstrumentRole.chords, 0.15),
      RoleRange(InstrumentRole.arp, 0.2),
      RoleRange(InstrumentRole.melody, 0.35),
      RoleRange(InstrumentRole.pad, 0.3),
      RoleRange(InstrumentRole.fx, 0.6),
    ],
    fallbackGm: {
      InstrumentRole.bass: 38,
      InstrumentRole.chords: 88,
      InstrumentRole.arp: 98,
      InstrumentRole.melody: 81,
      InstrumentRole.pad: 89,
      InstrumentRole.fx: 119,
    },
    toneProfile: 'electronic',
    notes: 'Arpegio de 16ths como motor; pads anchos; snare con reverb gated.',
  ),
];

// ---------------------------------------------------------------------------
// Style lookup and matching
// ---------------------------------------------------------------------------

StyleDef? styleById(String id) {
  for (final s in styleLibrary) {
    if (s.id == id) return s;
  }
  return null;
}

class StyleMatch {
  const StyleMatch(this.style, this.score, this.matchedAliases);
  final StyleDef style;
  final double score;
  final List<String> matchedAliases;
}

/// Folds Spanish accented vowels so matching is accent-insensitive.
String foldAccents(String s) => s
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ü', 'u');

/// Scores every style against free text (prompt, artist references, mood
/// words). Deterministic: word-boundary alias matching with weights.
///
/// Long aliases (≥5 chars) may match with a letter suffix so derived words
/// count ('reguetonero' for 'regueton'); short aliases require an exact
/// word — otherwise 'son' (latin) would fire inside 'song' or 'sonido'.
List<StyleMatch> matchStyles(String text) {
  final lower = ' ${foldAccents(text.toLowerCase())} ';
  final matches = <StyleMatch>[];
  for (final style in styleLibrary) {
    var score = 0.0;
    final matched = <String>[];
    for (final alias in style.aliases) {
      final needle = RegExp.escape(foldAccents(alias));
      // Matching rule (Kody round 2):
      //  - <4 chars: exact word only ('son' never matches 'song').
      //  - >=4 chars: optional plural 's' ('beat' matches 'beats').
      //  - >=7 chars: any letter suffix up to 4 chars ('reguetonero').
      // The terminator is a non-letter, so punctuation ('¡trap!') works and
      // digit-ending aliases ('808s' via its own alias) stay intact.
      final RegExp pattern;
      if (alias.length >= 7) {
        pattern = RegExp(' $needle[a-z]{0,4}[^a-z]');
      } else if (alias.length >= 4) {
        pattern = RegExp(' $needle(s?)[^a-z]');
      } else {
        pattern = RegExp(' $needle[^a-z]');
      }
      if (pattern.hasMatch(lower)) {
        score += alias.length > 5 ? 2.0 : 1.5;
        matched.add(alias);
      }
    }
    if (score > 0) matches.add(StyleMatch(style, score, matched));
  }
  matches.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : a.style.id.compareTo(b.style.id);
  });
  return matches;
}
