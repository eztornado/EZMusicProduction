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

/// A drum groove spanning `bars` bars on a 16-step grid per bar. Steps are
/// ABSOLUTE across all bars (0..bars*16-1). `vel` carries per-hit velocity
/// overrides (note -> {step: velocity 0..1}) for real accent structure:
/// offbeat accents, ghost notes, crescendos into the downbeat.
class DrumPattern {
  const DrumPattern(
    this.id, {
    this.name = '',
    this.bars = 1,
    required this.hits,
    this.vel = const {},
    this.weight = 1.0,
  });

  final String id;
  final String name;
  final int bars;
  final Map<int, List<int>> hits; // GM drum note -> absolute step indices
  final Map<int, Map<int, double>> vel; // GM drum note -> {step: velocity}
  final double weight;

  int get stepsPerBar => 16;
  int get totalSteps => bars * 16;

  bool get isEmpty => hits.isEmpty;

  /// Base velocity for a hit: explicit vel override, else style accent map,
  /// else a sensible default per drum.
  double velocityFor(int note, int step, Map<int, double> styleAccents) {
    final shape = vel[note];
    if (shape != null) {
      final v = shape[step] ?? shape[-1];
      if (v != null) return v.clamp(0.15, 1.0);
    }
    return (styleAccents[note] ?? _defaultAccent(note)).clamp(0.15, 1.0);
  }
}

double _defaultAccent(int drum) => switch (drum) {
      Drum.kick => 0.95,
      Drum.snare => 0.85,
      Drum.clap => 0.8,
      Drum.sideStick => 0.6,
      Drum.closedHat => 0.5,
      Drum.pedalHat => 0.4,
      Drum.openHat => 0.6,
      Drum.crash => 0.75,
      Drum.ride => 0.5,
      Drum.congaHi => 0.6,
      Drum.congaLo => 0.65,
      Drum.cowbell => 0.6,
      Drum.shaker => 0.35, // maracas comparten nota GM 70
      Drum.highFloorTom => 0.7,
      Drum.lowFloorTom => 0.7,
      _ => 0.5,
    };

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
// Drum grooves: multi-bar (2-4 bars), written by hand as a producer would.
// Steps are ABSOLUTE across bars (16 per bar). Vel maps carry the accent
// structure — offbeat accents, ghost notes, crescendos into downbeats.
// ---------------------------------------------------------------------------

const _hats8 = [0, 2, 4, 6, 8, 10, 12, 14];
const _hats16 = [
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
  16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31,
];
const _hatsOff = [2, 6, 10, 14, 18, 22, 26, 30];

DrumPattern _g(
  String id, {
  String name = '',
  int bars = 2,
  required Map<int, List<int>> hits,
  Map<int, Map<int, double>> vel = const {},
  double weight = 1,
}) =>
    DrumPattern(id, name: name, bars: bars, hits: hits, vel: vel, weight: weight);

// --- trap -------------------------------------------------------------------

final _trapClasico = _g('trap_clasico',
    name: 'Clásico half-time',
    hits: {
      Drum.kick: [0, 10, 16, 26],
      Drum.snare: [8, 24],
      Drum.clap: [8, 24],
      Drum.closedHat: [0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30],
      Drum.openHat: [22],
    },
    vel: {
      Drum.kick: {0: 1.0, 10: 0.9, 16: 1.0, 26: 0.9},
      Drum.snare: {8: 0.8, 24: 0.85},
      Drum.clap: {8: 0.7, 24: 0.75},
      Drum.closedHat: {
        0: 0.7, 4: 0.6, 8: 0.75, 12: 0.6, 16: 0.7, 20: 0.6, 24: 0.75, 28: 0.6,
        -1: 0.45,
      },
      Drum.openHat: {22: 0.55},
    });

final _trapRolls = _g('trap_rolls',
    name: 'Rolls de 16ths',
    hits: {
      Drum.kick: [0, 7, 16, 26],
      Drum.snare: [8, 24],
      Drum.clap: [24],
      Drum.closedHat: _hats16,
      Drum.openHat: [30],
    },
    vel: {
      Drum.kick: {0: 1.0, 7: 0.85, 16: 0.95, 26: 0.9},
      Drum.snare: {8: 0.8, 24: 0.85},
      Drum.closedHat: {
        0: 0.65, 8: 0.7, 16: 0.65, 24: 0.7, 28: 0.55, 29: 0.6, 30: 0.65, 31: 0.7,
        -1: 0.4,
      },
      Drum.openHat: {30: 0.5},
    });

final _trapTriplets = _g('trap_triplets',
    name: 'Hats en tresillos',
    hits: {
      Drum.kick: [0, 7, 10, 16, 23],
      Drum.snare: [8, 24],
      Drum.closedHat: [0, 3, 6, 8, 11, 14, 16, 19, 22, 24, 27, 30],
    },
    vel: {
      Drum.kick: {0: 1.0, 7: 0.9, 10: 0.85, 16: 0.95, 23: 0.85},
      Drum.snare: {8: 0.8, 24: 0.85},
      Drum.closedHat: {0: 0.6, 6: 0.55, 8: 0.65, 16: 0.6, 22: 0.55, 24: 0.65, -1: 0.4},
    });

// --- house / edm -------------------------------------------------------------

final _houseFour = _g('house_four',
    name: 'Four-on-floor clásico',
    hits: {
      Drum.kick: [0, 4, 8, 12, 16, 20, 24, 28],
      Drum.openHat: _hatsOff,
      Drum.clap: [4, 12, 20, 28],
      Drum.closedHat: [1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21, 23, 25, 27, 29, 31],
    },
    vel: {
      Drum.kick: {0: 1.0, 4: 0.95, 8: 1.0, 12: 0.95, 16: 1.0, 20: 0.95, 24: 1.0, 28: 0.95},
      Drum.openHat: {-1: 0.6, 2: 0.65, 6: 0.65, 10: 0.65, 14: 0.65},
      Drum.clap: {4: 0.8, 12: 0.8, 20: 0.82, 28: 0.85},
      Drum.closedHat: {-1: 0.28},
    });

final _houseGroove = _g('house_groove',
    name: 'Groove con syncopa',
    hits: {
      Drum.kick: [0, 4, 8, 11, 16, 20, 24, 27],
      Drum.clap: [4, 12, 20, 28],
      Drum.openHat: [2, 6, 10, 14, 18, 22, 26, 30],
      Drum.closedHat: _hats16,
      Drum.snare: [27],
    },
    vel: {
      Drum.kick: {0: 1.0, 11: 0.8, 27: 0.8, -1: 0.9},
      Drum.snare: {27: 0.55},
      Drum.clap: {4: 0.8, 12: 0.8, 20: 0.8, 28: 0.85},
      Drum.openHat: {-1: 0.6},
      Drum.closedHat: {-1: 0.3, 0: 0.4, 8: 0.4, 16: 0.4, 24: 0.4},
    });

final _edmBuild = _g('edm_build',
    name: 'Build-up con snare roll',
    hits: {
      Drum.kick: [0, 4, 8, 12, 16, 20, 24, 28],
      Drum.snare: [12, 13, 14, 15, 28, 29, 30, 31],
      Drum.closedHat: _hats16,
    },
    vel: {
      Drum.snare: {
        12: 0.45, 13: 0.5, 14: 0.6, 15: 0.7, 28: 0.7, 29: 0.78, 30: 0.86, 31: 0.95,
      },
      Drum.kick: {-1: 0.9},
      Drum.closedHat: {-1: 0.35},
    });

final _edmDrop = _g('edm_drop',
    name: 'Drop punch',
    hits: {
      Drum.kick: [0, 4, 8, 12, 16, 20, 24, 28],
      Drum.clap: [4, 12, 20, 28],
      Drum.crash: [0],
      Drum.closedHat: [2, 10, 18, 26],
    },
    vel: {
      Drum.kick: {-1: 1.0},
      Drum.clap: {4: 0.9, 12: 0.9, 20: 0.9, 28: 0.95},
      Drum.crash: {0: 0.85},
      Drum.closedHat: {-1: 0.4},
    });

// --- rock --------------------------------------------------------------------

final _rockBackbeat = _g('rock_backbeat',
    name: 'Backbeat driving',
    hits: {
      Drum.kick: [0, 7, 8, 16, 23, 24],
      Drum.snare: [4, 12, 20, 28],
      Drum.closedHat: _hats8 + [16, 18, 20, 22, 24, 26, 28, 30],
      Drum.openHat: [10, 26],
      Drum.crash: [0],
    },
    vel: {
      Drum.kick: {0: 1.0, 7: 0.75, 8: 0.95, 16: 1.0, 23: 0.8, 24: 0.9},
      Drum.snare: {4: 0.9, 12: 0.95, 20: 0.85, 28: 1.0},
      Drum.closedHat: {-1: 0.5, 4: 0.6, 12: 0.6, 20: 0.6, 28: 0.65},
      Drum.openHat: {10: 0.6, 26: 0.6},
      Drum.crash: {0: 0.8},
    });

final _rockPounding = _g('rock_pounding',
    name: 'Kicks dobles',
    hits: {
      Drum.kick: [0, 2, 6, 8, 10, 14, 16, 18, 22, 24, 26, 30],
      Drum.snare: [4, 12, 20, 28],
      Drum.closedHat: [0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30],
      Drum.crash: [0, 16],
    },
    vel: {
      Drum.kick: {-1: 0.95},
      Drum.snare: {4: 0.9, 12: 0.95, 20: 0.9, 28: 1.0},
      Drum.closedHat: {-1: 0.45},
      Drum.crash: {0: 0.8, 16: 0.7},
    });

final _rockHalf = _g('rock_half',
    name: 'Half-time crush',
    hits: {
      Drum.kick: [0, 9, 16, 25],
      Drum.snare: [8, 24],
      Drum.crash: [0],
      Drum.closedHat: _hats8 + [16, 18, 20, 22, 24, 26, 28, 30],
    },
    vel: {
      Drum.kick: {0: 1.0, 9: 0.8, 16: 0.95, 25: 0.8},
      Drum.snare: {8: 0.95, 24: 1.0},
      Drum.crash: {0: 0.85},
      Drum.closedHat: {-1: 0.45},
    });

// --- pop ---------------------------------------------------------------------

final _popBackbeat = _g('pop_backbeat',
    name: 'Backbeat con hats',
    hits: {
      Drum.kick: [0, 8, 22, 16, 26],
      Drum.snare: [4, 12, 20, 28],
      Drum.closedHat: _hats8 + [16, 18, 20, 22, 24, 26, 28, 30],
      Drum.openHat: [14, 30],
      Drum.crash: [0],
    },
    vel: {
      Drum.kick: {0: 0.95, 8: 0.9, 16: 0.95, 22: 0.7, 26: 0.9},
      Drum.snare: {4: 0.85, 12: 0.9, 20: 0.85, 28: 0.95},
      Drum.closedHat: {-1: 0.45, 2: 0.55, 10: 0.55, 18: 0.55, 26: 0.55},
      Drum.openHat: {14: 0.55, 30: 0.6},
      Drum.crash: {0: 0.7},
    });

final _popFour = _g('pop_four',
    name: 'Four-on-floor ligero',
    hits: {
      Drum.kick: [0, 4, 8, 12, 16, 20, 24, 28],
      Drum.clap: [4, 12, 20, 28],
      Drum.closedHat: [2, 6, 10, 14, 18, 22, 26, 30],
      Drum.crash: [0],
    },
    vel: {
      Drum.kick: {-1: 0.9},
      Drum.clap: {4: 0.75, 12: 0.75, 20: 0.78, 28: 0.85},
      Drum.closedHat: {-1: 0.45},
      Drum.crash: {0: 0.7},
    });

final _popHalf = _g('pop_half',
    name: 'Half-time suave',
    hits: {
      Drum.kick: [0, 16],
      Drum.snare: [8, 24],
      Drum.closedHat: _hats8 + [16, 18, 20, 22, 24, 26, 28, 30],
    },
    vel: {
      Drum.kick: {0: 0.9, 16: 0.85},
      Drum.snare: {8: 0.75, 24: 0.85},
      Drum.closedHat: {-1: 0.38},
    });

// --- reggaeton ----------------------------------------------------------------

final _dembow = _g('dembow',
    name: 'Dembow clásico',
    hits: {
      Drum.kick: [0, 8, 16, 24],
      Drum.snare: [3, 6, 11, 14, 19, 22, 27, 30],
      Drum.pedalHat: [4, 12, 20, 28],
    },
    vel: {
      Drum.kick: {0: 1.0, 8: 0.95, 16: 1.0, 24: 0.95},
      Drum.snare: {3: 0.7, 6: 0.75, 11: 0.7, 14: 0.75, 19: 0.7, 22: 0.75, 27: 0.7, 30: 0.78},
      Drum.pedalHat: {-1: 0.35},
    });

final _dembowFat = _g('dembow_fat',
    name: 'Dembow con claps',
    hits: {
      Drum.kick: [0, 6, 8, 14, 16, 22, 24, 30],
      Drum.snare: [3, 11, 19, 27],
      Drum.clap: [6, 14, 22, 30],
      Drum.pedalHat: [4, 12, 20, 28],
    },
    vel: {
      Drum.kick: {-1: 0.95},
      Drum.snare: {3: 0.7, 11: 0.75, 19: 0.7, 27: 0.78},
      Drum.clap: {6: 0.65, 14: 0.7, 22: 0.65, 30: 0.72},
      Drum.pedalHat: {-1: 0.35},
    });

// --- lofi ----------------------------------------------------------------------

final _lofiBoom = _g('lofi_boombap',
    name: 'Boom bap',
    hits: {
      Drum.kick: [0, 10, 16, 22, 26],
      Drum.snare: [4, 7, 12, 15, 20, 23, 28, 31],
      Drum.closedHat: _hats8 + [16, 18, 20, 22, 24, 26, 28, 30],
    },
    vel: {
      Drum.kick: {0: 0.9, 10: 0.85, 16: 0.9, 22: 0.8, 26: 0.85},
      Drum.snare: {
        4: 0.65, 7: 0.25, 12: 0.7, 15: 0.22,
        20: 0.65, 23: 0.25, 28: 0.75, 31: 0.28,
      },
      Drum.closedHat: {-1: 0.35},
    });

final _lofiLazy = _g('lofi_lazy',
    name: 'Lazy swing',
    hits: {
      Drum.kick: [0, 7, 10, 16, 23],
      Drum.snare: [4, 12, 20, 28],
      Drum.closedHat: _hats8 + [16, 18, 20, 22, 24, 26, 28, 30],
      Drum.openHat: [6, 22],
    },
    vel: {
      Drum.kick: {0: 0.85, 7: 0.7, 10: 0.8, 16: 0.85, 23: 0.7},
      Drum.snare: {4: 0.6, 12: 0.65, 20: 0.6, 28: 0.7},
      Drum.closedHat: {-1: 0.3},
      Drum.openHat: {6: 0.45, 22: 0.45},
    });

// --- rnb ----------------------------------------------------------------------

final _rnbLaid = _g('rnb_laid',
    name: 'Laid-back',
    hits: {
      Drum.kick: [0, 6, 10, 16, 22],
      Drum.snare: [4, 12, 20, 28],
      Drum.closedHat: _hats8 + [16, 18, 20, 22, 24, 26, 28, 30],
      Drum.openHat: [14, 30],
    },
    vel: {
      Drum.kick: {0: 0.9, 6: 0.75, 10: 0.8, 16: 0.9, 22: 0.75},
      Drum.snare: {4: 0.7, 12: 0.75, 20: 0.7, 28: 0.8},
      Drum.closedHat: {-1: 0.35},
      Drum.openHat: {14: 0.5, 30: 0.55},
    });

final _rnbModern = _g('rnb_modern',
    name: 'Snaps modernos',
    hits: {
      Drum.kick: [0, 7, 11, 16, 23, 26],
      Drum.clap: [4, 12, 20, 28],
      Drum.closedHat: [0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30],
    },
    vel: {
      Drum.kick: {0: 0.9, 7: 0.8, 11: 0.8, 16: 0.9, 23: 0.8, 26: 0.85},
      Drum.clap: {4: 0.65, 12: 0.65, 20: 0.68, 28: 0.72},
      Drum.closedHat: {-1: 0.3, 2: 0.4, 10: 0.4, 18: 0.4, 26: 0.4},
    });

// --- folk ----------------------------------------------------------------------

final _folkLight = _g('folk_light',
    name: 'Kick + side stick',
    hits: {
      Drum.kick: [0, 8, 16, 24],
      Drum.sideStick: [4, 12, 20, 28],
      Drum.shaker: _hats8 + [16, 18, 20, 22, 24, 26, 28, 30],
    },
    vel: {
      Drum.kick: {0: 0.7, 8: 0.75, 16: 0.7, 24: 0.78},
      Drum.sideStick: {4: 0.6, 12: 0.6, 20: 0.62, 28: 0.65},
      Drum.shaker: {-1: 0.32},
    });

final _folkNone = _g('folk_none', name: 'Sin batería', hits: {}, weight: 0.4);

// --- cinematic -----------------------------------------------------------------

final _cinePulse = _g('cine_pulse',
    name: 'Pulso grave',
    bars: 4,
    hits: {
      Drum.kick: [0, 8, 16, 24, 32, 40, 48, 56],
      Drum.lowFloorTom: [6, 22, 38, 54],
      Drum.highFloorTom: [46, 62],
      Drum.crash: [0, 32],
    },
    vel: {
      Drum.kick: {0: 0.9, 8: 0.8, 16: 0.85, 24: 0.8, 32: 0.9, 40: 0.82, 48: 0.88, 56: 0.85},
      Drum.lowFloorTom: {6: 0.6, 22: 0.6, 38: 0.65, 54: 0.68},
      Drum.highFloorTom: {46: 0.6, 62: 0.65},
      Drum.crash: {0: 0.7, 32: 0.7},
    });

final _cineHits = _g('cine_hits',
    name: 'Hits orquestales',
    bars: 2,
    hits: {
      Drum.kick: [0, 8, 16, 24],
      Drum.highFloorTom: [8, 24],
      Drum.crash: [0, 8, 16, 24],
      Drum.lowFloorTom: [14, 15, 30, 31],
    },
    vel: {
      Drum.kick: {0: 1.0, 8: 0.9, 16: 1.0, 24: 0.95},
      Drum.highFloorTom: {8: 0.8, 24: 0.85},
      Drum.crash: {0: 0.8, 8: 0.6, 16: 0.85, 24: 0.6},
      Drum.lowFloorTom: {14: 0.7, 15: 0.75, 30: 0.7, 31: 0.8},
    });

// --- latin ----------------------------------------------------------------------

final _salsaTumbao = _g('salsa_tumbao',
    name: 'Clave 3-2 + tumbao',
    bars: 2,
    hits: {
      Drum.sideStick: [0, 3, 6, 26, 30], // clave son 3-2 real
      Drum.congaHi: [2, 7, 18, 23],
      Drum.congaLo: [4, 9, 20, 25],
      Drum.cowbell: [12, 16, 22, 26],
    },
    vel: {
      Drum.sideStick: {0: 0.75, 3: 0.7, 6: 0.7, 26: 0.72, 30: 0.72},
      Drum.congaHi: {2: 0.6, 7: 0.62, 18: 0.6, 23: 0.62},
      Drum.congaLo: {4: 0.65, 9: 0.6, 20: 0.62, 25: 0.6},
      Drum.cowbell: {12: 0.6, 16: 0.62, 22: 0.58, 26: 0.62},
    });

final _cumbia = _g('cumbia',
    name: 'Cumbia',
    bars: 2,
    hits: {
      Drum.kick: [0, 4, 8, 12, 16, 20, 24, 28],
      Drum.maracas: _hats8 + [16, 18, 20, 22, 24, 26, 28, 30],
      Drum.congaLo: [6, 14, 22, 30],
      Drum.highFloorTom: [10, 26],
    },
    vel: {
      Drum.kick: {-1: 0.85},
      Drum.maracas: {-1: 0.38},
      Drum.congaLo: {6: 0.55, 14: 0.58, 22: 0.55, 30: 0.6},
      Drum.highFloorTom: {10: 0.6, 26: 0.62},
    });

// --- funk ----------------------------------------------------------------------

final _funkMain = _g('funk_main',
    name: 'Pocket con ghost notes',
    bars: 2,
    hits: {
      Drum.kick: [0, 3, 6, 10, 16, 19, 22, 26],
      Drum.snare: [4, 7, 11, 12, 15, 20, 23, 27, 28, 31],
      Drum.closedHat: _hats16,
      Drum.openHat: [8, 24],
    },
    vel: {
      Drum.kick: {0: 1.0, 3: 0.85, 6: 0.8, 10: 0.85, 16: 1.0, 19: 0.85, 22: 0.8, 26: 0.85},
      Drum.snare: {
        4: 0.88, 7: 0.28, 11: 0.25, 12: 0.92, 15: 0.3,
        20: 0.85, 23: 0.26, 27: 0.28, 28: 0.95, 31: 0.32,
      },
      Drum.closedHat: {-1: 0.4, 2: 0.5, 6: 0.5, 10: 0.52, 14: 0.5, 18: 0.5, 22: 0.52, 26: 0.5, 30: 0.55},
      Drum.openHat: {8: 0.6, 24: 0.6},
    });

final _funkGhost = _g('funk_ghost',
    name: '16ths con ghosts',
    bars: 2,
    hits: {
      Drum.kick: [0, 10, 16, 26],
      Drum.snare: [4, 7, 11, 12, 15, 20, 23, 27, 28, 31],
      Drum.closedHat: _hats16,
    },
    vel: {
      Drum.kick: {0: 1.0, 10: 0.85, 16: 0.95, 26: 0.85},
      Drum.snare: {
        4: 0.9, 7: 0.26, 11: 0.24, 12: 0.95, 15: 0.3,
        20: 0.85, 23: 0.26, 27: 0.28, 28: 1.0, 31: 0.32,
      },
      Drum.closedHat: {-1: 0.35},
    });

// --- synthwave -----------------------------------------------------------------

final _synthGated = _g('synth_gated',
    name: 'Snare gated',
    bars: 2,
    hits: {
      Drum.kick: [0, 8, 16, 24],
      Drum.snare: [4, 12, 20, 28],
      Drum.openHat: _hatsOff,
      Drum.crash: [0],
    },
    vel: {
      Drum.kick: {0: 1.0, 8: 0.95, 16: 1.0, 24: 0.95},
      Drum.snare: {4: 0.9, 12: 0.95, 20: 0.9, 28: 1.0},
      Drum.openHat: {-1: 0.55},
      Drum.crash: {0: 0.75},
    });

final _synthDrive = _g('synth_drive',
    name: 'Corcheas driving',
    bars: 2,
    hits: {
      Drum.kick: [0, 4, 8, 12, 16, 20, 24, 28],
      Drum.openHat: _hatsOff,
      Drum.clap: [4, 12, 20, 28],
      Drum.crash: [0],
    },
    vel: {
      Drum.kick: {-1: 0.95},
      Drum.openHat: {-1: 0.6},
      Drum.clap: {4: 0.78, 12: 0.78, 20: 0.8, 28: 0.85},
      Drum.crash: {0: 0.72},
    });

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
    drumPatterns: [_popBackbeat, _popFour, _popHalf],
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
    drumPatterns: [_rockBackbeat, _rockPounding, _rockHalf],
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
    drumPatterns: [_houseFour, _edmBuild, _edmDrop, _houseGroove],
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
    drumPatterns: [_trapClasico, _trapRolls, _trapTriplets],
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
    drumPatterns: [_dembow, _dembowFat],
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
    drumPatterns: [_lofiBoom, _lofiLazy],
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
    drumPatterns: [_rnbLaid, _rnbModern],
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
    drumPatterns: [_folkNone, _folkLight],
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
    drumPatterns: [_cinePulse, _cineHits],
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
      // La intro épica debe TENER cuerdas y melodía desde el principio:
      // cuerdas son la identidad del estilo (bajo intensidad 0.1).
      RoleRange(InstrumentRole.drums, 0.45),
      RoleRange(InstrumentRole.bass, 0.1),
      RoleRange(InstrumentRole.chords, 0.15),
      RoleRange(InstrumentRole.strings, 0.1),
      RoleRange(InstrumentRole.melody, 0.2),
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
    drumPatterns: [_salsaTumbao, _cumbia],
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
    drumPatterns: [_funkMain, _funkGhost],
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
    drumPatterns: [_synthGated, _synthDrive],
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
