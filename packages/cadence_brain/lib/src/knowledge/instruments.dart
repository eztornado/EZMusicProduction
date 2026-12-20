// Instrument knowledge: what every sound in the app is, what it is for and
// how to write (and mix) for it.
//
// Built-in instruments with real identifiers from the engine:
//  - EZSynth 2 presets use "Category · Name" (Bass, Lead, Pad, Keys, Pluck,
//    Arp, Perc, Texture, Strings, Brass, Horn, Hybrid, MPE).
//  - EZDrums synthesized kits: "808 Clásica", "909", "Acústica", "LoFi",
//    "Trap 808", "SynthWave", "Jazz", "Latina".
//  - EZOrchestra programs: piccolo, flute, oboe, bass clarinet, clarinet,
//    bassoon, e horn, horn, bass trombone, trombone, tuba, trumpet, sax,
//    violin, viola, cello, basses.
//  - EZInstruments: the 128 General MIDI programs (`gm:<0-127>`).
// External VST3/AU instruments are profiled by name heuristics.
library;

enum InstrumentRole {
  drums,
  percussion,
  bass,
  chords,
  pad,
  melody,
  arp,
  texture,
  fx,
  strings,
  brass,
  woodwinds,
  other,
}

/// Static knowledge about one kind of instrument sound.
class InstrumentProfile {
  const InstrumentProfile({
    required this.id,
    required this.display,
    required this.role,
    required this.lowMidi,
    required this.highMidi,
    this.sweetLowMidi,
    this.sweetHighMidi,
    this.polyphonic = true,
    this.freqLowHz = 20,
    this.freqHighHz = 20000,
    this.gainDbBias = 0,
    this.panBias = 0,
    this.highPassHz = 0,
    this.reverbWet = 0.15,
    this.notes = '',
  });

  final String id;
  final String display;
  final InstrumentRole role;

  /// Comfortable writing range, MIDI note numbers.
  final int lowMidi;
  final int highMidi;

  /// Where the instrument is most expressive (falls back to range).
  final int? sweetLowMidi;
  final int? sweetHighMidi;
  final bool polyphonic;

  /// Dominant frequency footprint in Hz (for mixing/masking awareness).
  final double freqLowHz;
  final double freqHighHz;

  /// Mix starting points.
  final double gainDbBias;
  final double panBias; // -1 = left, +1 = right
  final double highPassHz;
  final double reverbWet;

  final String notes;

  int get sweetLow => sweetLowMidi ?? lowMidi;
  int get sweetHigh => sweetHighMidi ?? highMidi;

  bool covers(int midi) => midi >= lowMidi && midi <= highMidi;

  /// Folds a pitch into the instrument's comfortable register.
  int fitPitch(int midi) {
    var p = midi;
    while (p < lowMidi) {
      p += 12;
    }
    while (p > highMidi) {
      p -= 12;
    }
    if (p > highMidi) p = highMidi;
    return p;
  }
}

// ---------------------------------------------------------------------------
// General MIDI
// ---------------------------------------------------------------------------

/// GM program families (program / 8) with shared writing knowledge.
const Map<int, InstrumentProfile> _gmFamilies = {
  0: InstrumentProfile(
    // Piano
    id: 'gm-piano',
    display: 'Piano',
    role: InstrumentRole.chords,
    lowMidi: 21,
    highMidi: 108,
    sweetLowMidi: 48,
    sweetHighMidi: 84,
    freqLowHz: 27,
    freqHighHz: 4200,
    gainDbBias: -1,
    highPassHz: 40,
    reverbWet: 0.18,
  ),
  1: InstrumentProfile(
    // Chromatic percussion
    id: 'gm-chromatic',
    display: 'Chromatic percussion',
    role: InstrumentRole.chords,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 84,
    freqLowHz: 130,
    freqHighHz: 6000,
    gainDbBias: -3,
    panBias: 0.15,
    reverbWet: 0.25,
  ),
  2: InstrumentProfile(
    // Organ
    id: 'gm-organ',
    display: 'Organ',
    role: InstrumentRole.chords,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 48,
    sweetHighMidi: 79,
    freqLowHz: 65,
    freqHighHz: 8000,
    gainDbBias: -3,
    highPassHz: 60,
    reverbWet: 0.2,
  ),
  3: InstrumentProfile(
    // Guitar
    id: 'gm-guitar',
    display: 'Guitar',
    role: InstrumentRole.chords,
    lowMidi: 40,
    highMidi: 88,
    sweetLowMidi: 52,
    sweetHighMidi: 79,
    freqLowHz: 82,
    freqHighHz: 5200,
    gainDbBias: -3,
    panBias: 0.25,
    highPassHz: 80,
    reverbWet: 0.15,
  ),
  4: InstrumentProfile(
    // Bass
    id: 'gm-bass',
    display: 'Bass',
    role: InstrumentRole.bass,
    lowMidi: 28,
    highMidi: 60,
    sweetLowMidi: 33,
    sweetHighMidi: 50,
    polyphonic: false,
    freqLowHz: 41,
    freqHighHz: 400,
    gainDbBias: 0,
    highPassHz: 0,
    reverbWet: 0.05,
  ),
  5: InstrumentProfile(
    // Strings (solo)
    id: 'gm-strings',
    display: 'Strings',
    role: InstrumentRole.strings,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 55,
    sweetHighMidi: 88,
    freqLowHz: 65,
    freqHighHz: 5000,
    gainDbBias: -4,
    panBias: 0.2,
    highPassHz: 70,
    reverbWet: 0.3,
  ),
  6: InstrumentProfile(
    // Ensemble
    id: 'gm-ensemble',
    display: 'String ensemble',
    role: InstrumentRole.strings,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 48,
    sweetHighMidi: 86,
    freqLowHz: 65,
    freqHighHz: 5000,
    gainDbBias: -5,
    panBias: 0,
    highPassHz: 70,
    reverbWet: 0.35,
  ),
  7: InstrumentProfile(
    // Brass
    id: 'gm-brass',
    display: 'Brass',
    role: InstrumentRole.brass,
    lowMidi: 36,
    highMidi: 94,
    sweetLowMidi: 52,
    sweetHighMidi: 79,
    freqLowHz: 87,
    freqHighHz: 4000,
    gainDbBias: -4,
    highPassHz: 80,
    reverbWet: 0.22,
  ),
  8: InstrumentProfile(
    // Reed / pipe (woodwinds)
    id: 'gm-woodwinds',
    display: 'Woodwinds',
    role: InstrumentRole.woodwinds,
    lowMidi: 48,
    highMidi: 108,
    sweetLowMidi: 60,
    sweetHighMidi: 91,
    polyphonic: false,
    freqLowHz: 130,
    freqHighHz: 6000,
    gainDbBias: -5,
    panBias: 0.1,
    highPassHz: 100,
    reverbWet: 0.28,
  ),
  9: InstrumentProfile(
    // Pipe (flutes)
    id: 'gm-pipe',
    display: 'Pipe',
    role: InstrumentRole.woodwinds,
    lowMidi: 48,
    highMidi: 108,
    sweetLowMidi: 60,
    sweetHighMidi: 91,
    polyphonic: false,
    freqLowHz: 260,
    freqHighHz: 6000,
    gainDbBias: -6,
    panBias: 0.1,
    highPassHz: 120,
    reverbWet: 0.3,
  ),
  10: InstrumentProfile(
    // Synth lead
    id: 'gm-lead',
    display: 'Synth lead',
    role: InstrumentRole.melody,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 86,
    polyphonic: false,
    freqLowHz: 130,
    freqHighHz: 12000,
    gainDbBias: -3,
    reverbWet: 0.15,
  ),
  11: InstrumentProfile(
    // Synth pad
    id: 'gm-pad',
    display: 'Synth pad',
    role: InstrumentRole.pad,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 48,
    sweetHighMidi: 84,
    freqLowHz: 98,
    freqHighHz: 8000,
    gainDbBias: -8,
    panBias: 0,
    highPassHz: 90,
    reverbWet: 0.4,
  ),
  12: InstrumentProfile(
    // Synth effects
    id: 'gm-fx',
    display: 'Synth FX',
    role: InstrumentRole.fx,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 96,
    freqLowHz: 200,
    freqHighHz: 16000,
    gainDbBias: -10,
    panBias: 0.1,
    reverbWet: 0.5,
  ),
  13: InstrumentProfile(
    // Ethnic
    id: 'gm-ethnic',
    display: 'Ethnic',
    role: InstrumentRole.chords,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 55,
    sweetHighMidi: 86,
    freqLowHz: 98,
    freqHighHz: 8000,
    gainDbBias: -5,
    panBias: 0.2,
    reverbWet: 0.25,
  ),
  14: InstrumentProfile(
    // Percussive
    id: 'gm-perc',
    display: 'Percussive',
    role: InstrumentRole.percussion,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 88,
    freqLowHz: 150,
    freqHighHz: 10000,
    gainDbBias: -6,
    panBias: 0.25,
    reverbWet: 0.2,
  ),
  15: InstrumentProfile(
    // Sound effects
    id: 'gm-sfx',
    display: 'Sound effects',
    role: InstrumentRole.fx,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 48,
    sweetHighMidi: 96,
    freqLowHz: 100,
    freqHighHz: 16000,
    gainDbBias: -10,
    reverbWet: 0.4,
  ),
};

/// Refinements for the GM programs the styles actually use.
const Map<int, InstrumentProfile> _gmPrograms = {
  0: InstrumentProfile(
    id: 'gm:0',
    display: 'Acoustic Grand Piano',
    role: InstrumentRole.chords,
    lowMidi: 21,
    highMidi: 108,
    sweetLowMidi: 48,
    sweetHighMidi: 84,
    freqLowHz: 27,
    freqHighHz: 4200,
    gainDbBias: -1,
    highPassHz: 40,
    reverbWet: 0.18,
  ),
  4: InstrumentProfile(
    id: 'gm:4',
    display: 'Electric Piano',
    role: InstrumentRole.chords,
    lowMidi: 28,
    highMidi: 96,
    sweetLowMidi: 53,
    sweetHighMidi: 84,
    freqLowHz: 55,
    freqHighHz: 6000,
    gainDbBias: -3,
    highPassHz: 60,
    reverbWet: 0.2,
  ),
  25: InstrumentProfile(
    id: 'gm:25',
    display: 'Acoustic Guitar',
    role: InstrumentRole.chords,
    lowMidi: 40,
    highMidi: 88,
    sweetLowMidi: 52,
    sweetHighMidi: 76,
    freqLowHz: 82,
    freqHighHz: 5200,
    gainDbBias: -3,
    panBias: 0.25,
    highPassHz: 80,
    reverbWet: 0.15,
  ),
  27: InstrumentProfile(
    id: 'gm:27',
    display: 'Electric Guitar (clean)',
    role: InstrumentRole.chords,
    lowMidi: 40,
    highMidi: 88,
    sweetLowMidi: 52,
    sweetHighMidi: 79,
    freqLowHz: 82,
    freqHighHz: 5200,
    gainDbBias: -3,
    panBias: 0.3,
    highPassHz: 90,
    reverbWet: 0.18,
  ),
  30: InstrumentProfile(
    id: 'gm:30',
    display: 'Overdriven Guitar',
    role: InstrumentRole.chords,
    lowMidi: 40,
    highMidi: 88,
    sweetLowMidi: 52,
    sweetHighMidi: 76,
    freqLowHz: 82,
    freqHighHz: 6500,
    gainDbBias: -4,
    panBias: 0.2,
    highPassHz: 100,
    reverbWet: 0.2,
  ),
  33: InstrumentProfile(
    id: 'gm:33',
    display: 'Electric Bass (finger)',
    role: InstrumentRole.bass,
    lowMidi: 28,
    highMidi: 55,
    sweetLowMidi: 33,
    sweetHighMidi: 48,
    polyphonic: false,
    freqLowHz: 41,
    freqHighHz: 400,
    gainDbBias: 0,
    reverbWet: 0.04,
  ),
  34: InstrumentProfile(
    id: 'gm:34',
    display: 'Electric Bass (pick)',
    role: InstrumentRole.bass,
    lowMidi: 28,
    highMidi: 55,
    sweetLowMidi: 33,
    sweetHighMidi: 48,
    polyphonic: false,
    freqLowHz: 41,
    freqHighHz: 500,
    gainDbBias: 0,
    reverbWet: 0.04,
  ),
  38: InstrumentProfile(
    id: 'gm:38',
    display: 'Synth Bass',
    role: InstrumentRole.bass,
    lowMidi: 24,
    highMidi: 55,
    sweetLowMidi: 28,
    sweetHighMidi: 45,
    polyphonic: false,
    freqLowHz: 33,
    freqHighHz: 400,
    gainDbBias: 0,
    reverbWet: 0.04,
  ),
  40: InstrumentProfile(
    id: 'gm:40',
    display: 'Violin',
    role: InstrumentRole.melody,
    lowMidi: 55,
    highMidi: 103,
    sweetLowMidi: 62,
    sweetHighMidi: 88,
    polyphonic: false,
    freqLowHz: 196,
    freqHighHz: 4000,
    gainDbBias: -5,
    panBias: 0.15,
    highPassHz: 120,
    reverbWet: 0.3,
  ),
  42: InstrumentProfile(
    id: 'gm:42',
    display: 'Cello',
    role: InstrumentRole.bass,
    lowMidi: 36,
    highMidi: 81,
    sweetLowMidi: 43,
    sweetHighMidi: 64,
    polyphonic: false,
    freqLowHz: 65,
    freqHighHz: 2000,
    gainDbBias: -5,
    panBias: 0.2,
    highPassHz: 60,
    reverbWet: 0.3,
  ),
  43: InstrumentProfile(
    id: 'gm:43',
    display: 'Contrabass',
    role: InstrumentRole.bass,
    lowMidi: 28,
    highMidi: 55,
    sweetLowMidi: 33,
    sweetHighMidi: 48,
    polyphonic: false,
    freqLowHz: 41,
    freqHighHz: 1000,
    gainDbBias: -3,
    reverbWet: 0.2,
  ),
  45: InstrumentProfile(
    id: 'gm:45',
    display: 'Pizzicato Strings',
    role: InstrumentRole.chords,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 55,
    sweetHighMidi: 84,
    freqLowHz: 100,
    freqHighHz: 5000,
    gainDbBias: -5,
    panBias: 0.2,
    reverbWet: 0.25,
  ),
  48: InstrumentProfile(
    id: 'gm:48',
    display: 'String Ensemble',
    role: InstrumentRole.strings,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 48,
    sweetHighMidi: 86,
    freqLowHz: 65,
    freqHighHz: 5000,
    gainDbBias: -5,
    highPassHz: 70,
    reverbWet: 0.35,
  ),
  52: InstrumentProfile(
    id: 'gm:52',
    display: 'Choir Aahs',
    role: InstrumentRole.pad,
    lowMidi: 48,
    highMidi: 91,
    sweetLowMidi: 55,
    sweetHighMidi: 84,
    freqLowHz: 130,
    freqHighHz: 5000,
    gainDbBias: -8,
    reverbWet: 0.45,
  ),
  56: InstrumentProfile(
    id: 'gm:56',
    display: 'Trumpet',
    role: InstrumentRole.melody,
    lowMidi: 52,
    highMidi: 86,
    sweetLowMidi: 58,
    sweetHighMidi: 82,
    polyphonic: false,
    freqLowHz: 165,
    freqHighHz: 4000,
    gainDbBias: -5,
    highPassHz: 90,
    reverbWet: 0.25,
  ),
  57: InstrumentProfile(
    id: 'gm:57',
    display: 'Trombone',
    role: InstrumentRole.chords,
    lowMidi: 40,
    highMidi: 77,
    sweetLowMidi: 45,
    sweetHighMidi: 67,
    polyphonic: false,
    freqLowHz: 87,
    freqHighHz: 2000,
    gainDbBias: -5,
    highPassHz: 70,
    reverbWet: 0.25,
  ),
  60: InstrumentProfile(
    id: 'gm:60',
    display: 'French Horn',
    role: InstrumentRole.brass,
    lowMidi: 40,
    highMidi: 77,
    sweetLowMidi: 48,
    sweetHighMidi: 72,
    polyphonic: false,
    freqLowHz: 110,
    freqHighHz: 2500,
    gainDbBias: -5,
    reverbWet: 0.3,
  ),
  65: InstrumentProfile(
    id: 'gm:65',
    display: 'Alto Sax',
    role: InstrumentRole.melody,
    lowMidi: 54,
    highMidi: 89,
    sweetLowMidi: 58,
    sweetHighMidi: 80,
    polyphonic: false,
    freqLowHz: 175,
    freqHighHz: 4000,
    gainDbBias: -5,
    panBias: 0.2,
    highPassHz: 90,
    reverbWet: 0.25,
  ),
  68: InstrumentProfile(
    id: 'gm:68',
    display: 'Oboe',
    role: InstrumentRole.melody,
    lowMidi: 58,
    highMidi: 91,
    sweetLowMidi: 62,
    sweetHighMidi: 84,
    polyphonic: false,
    freqLowHz: 250,
    freqHighHz: 5000,
    gainDbBias: -6,
    panBias: 0.1,
    highPassHz: 120,
    reverbWet: 0.3,
  ),
  70: InstrumentProfile(
    id: 'gm:70',
    display: 'Bassoon',
    role: InstrumentRole.chords,
    lowMidi: 34,
    highMidi: 75,
    sweetLowMidi: 40,
    sweetHighMidi: 62,
    polyphonic: false,
    freqLowHz: 90,
    freqHighHz: 2000,
    gainDbBias: -6,
    highPassHz: 60,
    reverbWet: 0.28,
  ),
  71: InstrumentProfile(
    id: 'gm:71',
    display: 'Clarinet',
    role: InstrumentRole.melody,
    lowMidi: 50,
    highMidi: 90,
    sweetLowMidi: 58,
    sweetHighMidi: 84,
    polyphonic: false,
    freqLowHz: 147,
    freqHighHz: 4000,
    gainDbBias: -6,
    panBias: 0.1,
    highPassHz: 90,
    reverbWet: 0.3,
  ),
  72: InstrumentProfile(
    id: 'gm:72',
    display: 'Piccolo',
    role: InstrumentRole.melody,
    lowMidi: 74,
    highMidi: 100,
    sweetLowMidi: 74,
    sweetHighMidi: 100,
    polyphonic: false,
    freqLowHz: 520,
    freqHighHz: 8000,
    gainDbBias: -8,
    highPassHz: 300,
    reverbWet: 0.3,
  ),
  73: InstrumentProfile(
    id: 'gm:73',
    display: 'Flute',
    role: InstrumentRole.melody,
    lowMidi: 60,
    highMidi: 96,
    sweetLowMidi: 65,
    sweetHighMidi: 91,
    polyphonic: false,
    freqLowHz: 260,
    freqHighHz: 6000,
    gainDbBias: -6,
    panBias: 0.15,
    highPassHz: 150,
    reverbWet: 0.3,
  ),
  80: InstrumentProfile(
    id: 'gm:80',
    display: 'Synth Lead (square)',
    role: InstrumentRole.melody,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 84,
    polyphonic: false,
    freqLowHz: 130,
    freqHighHz: 12000,
    gainDbBias: -3,
    reverbWet: 0.15,
  ),
  81: InstrumentProfile(
    id: 'gm:81',
    display: 'Synth Lead (saw)',
    role: InstrumentRole.melody,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 84,
    polyphonic: false,
    freqLowHz: 110,
    freqHighHz: 14000,
    gainDbBias: -4,
    reverbWet: 0.15,
  ),
  88: InstrumentProfile(
    id: 'gm:88',
    display: 'Synth Pad (new age)',
    role: InstrumentRole.pad,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 48,
    sweetHighMidi: 84,
    freqLowHz: 98,
    freqHighHz: 8000,
    gainDbBias: -8,
    highPassHz: 90,
    reverbWet: 0.4,
  ),
  89: InstrumentProfile(
    id: 'gm:89',
    display: 'Synth Pad (warm)',
    role: InstrumentRole.pad,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 48,
    sweetHighMidi: 84,
    freqLowHz: 98,
    freqHighHz: 6000,
    gainDbBias: -8,
    highPassHz: 90,
    reverbWet: 0.4,
  ),
  98: InstrumentProfile(
    id: 'gm:98',
    display: 'Crystal',
    role: InstrumentRole.arp,
    lowMidi: 48,
    highMidi: 108,
    sweetLowMidi: 65,
    sweetHighMidi: 96,
    freqLowHz: 400,
    freqHighHz: 12000,
    gainDbBias: -8,
    panBias: 0.1,
    highPassHz: 200,
    reverbWet: 0.35,
  ),
  118: InstrumentProfile(
    id: 'gm:118',
    display: 'Synth Drum',
    role: InstrumentRole.percussion,
    lowMidi: 35,
    highMidi: 60,
    freqLowHz: 50,
    freqHighHz: 8000,
    gainDbBias: -4,
    reverbWet: 0.1,
  ),
  119: InstrumentProfile(
    id: 'gm:119',
    display: 'Reverse Cymbal',
    role: InstrumentRole.fx,
    lowMidi: 35,
    highMidi: 81,
    freqLowHz: 300,
    freqHighHz: 16000,
    gainDbBias: -10,
    reverbWet: 0.5,
  ),
  47: InstrumentProfile(
    id: 'gm:47',
    display: 'Timpani',
    role: InstrumentRole.percussion,
    lowMidi: 36,
    highMidi: 60,
    sweetLowMidi: 38,
    sweetHighMidi: 55,
    freqLowHz: 60,
    freqHighHz: 800,
    gainDbBias: -5,
    reverbWet: 0.4,
  ),
};

/// Profile for a GM program: exact refinement when known, family otherwise.
InstrumentProfile gmProfile(int program) {
  if (program < 0 || program > 127) program = 0;
  return _gmPrograms[program] ?? _gmFamilies[program ~/ 8]!;
}

// ---------------------------------------------------------------------------
// EZSynth 2 categories
// ---------------------------------------------------------------------------

const Map<String, InstrumentProfile> _ezsynthCategories = {
  'Bass': InstrumentProfile(
    id: 'ezsynth-bass',
    display: 'EZSynth bass',
    role: InstrumentRole.bass,
    lowMidi: 24,
    highMidi: 55,
    sweetLowMidi: 28,
    sweetHighMidi: 45,
    polyphonic: false,
    freqLowHz: 33,
    freqHighHz: 400,
    gainDbBias: 0,
    reverbWet: 0.05,
  ),
  'Lead': InstrumentProfile(
    id: 'ezsynth-lead',
    display: 'EZSynth lead',
    role: InstrumentRole.melody,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 84,
    polyphonic: false,
    freqLowHz: 110,
    freqHighHz: 14000,
    gainDbBias: -3,
    reverbWet: 0.18,
  ),
  'Pad': InstrumentProfile(
    id: 'ezsynth-pad',
    display: 'EZSynth pad',
    role: InstrumentRole.pad,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 48,
    sweetHighMidi: 84,
    freqLowHz: 80,
    freqHighHz: 9000,
    gainDbBias: -8,
    highPassHz: 90,
    reverbWet: 0.4,
  ),
  'Keys': InstrumentProfile(
    id: 'ezsynth-keys',
    display: 'EZSynth keys',
    role: InstrumentRole.chords,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 53,
    sweetHighMidi: 86,
    freqLowHz: 70,
    freqHighHz: 8000,
    gainDbBias: -4,
    highPassHz: 70,
    reverbWet: 0.22,
  ),
  'Pluck': InstrumentProfile(
    id: 'ezsynth-pluck',
    display: 'EZSynth pluck',
    role: InstrumentRole.arp,
    lowMidi: 48,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 88,
    freqLowHz: 200,
    freqHighHz: 12000,
    gainDbBias: -6,
    panBias: 0.2,
    highPassHz: 150,
    reverbWet: 0.2,
  ),
  'Arp': InstrumentProfile(
    id: 'ezsynth-arp',
    display: 'EZSynth arp',
    role: InstrumentRole.arp,
    lowMidi: 48,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 88,
    freqLowHz: 150,
    freqHighHz: 12000,
    gainDbBias: -7,
    panBias: 0.15,
    highPassHz: 120,
    reverbWet: 0.25,
  ),
  'Perc': InstrumentProfile(
    id: 'ezsynth-perc',
    display: 'EZSynth perc',
    role: InstrumentRole.percussion,
    lowMidi: 36,
    highMidi: 84,
    freqLowHz: 100,
    freqHighHz: 12000,
    gainDbBias: -6,
    reverbWet: 0.2,
  ),
  'Texture': InstrumentProfile(
    id: 'ezsynth-texture',
    display: 'EZSynth texture',
    role: InstrumentRole.texture,
    lowMidi: 48,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 96,
    freqLowHz: 200,
    freqHighHz: 16000,
    gainDbBias: -12,
    highPassHz: 250,
    reverbWet: 0.5,
  ),
  'Strings': InstrumentProfile(
    id: 'ezsynth-strings',
    display: 'EZSynth strings',
    role: InstrumentRole.strings,
    lowMidi: 43,
    highMidi: 96,
    sweetLowMidi: 53,
    sweetHighMidi: 88,
    freqLowHz: 80,
    freqHighHz: 8000,
    gainDbBias: -7,
    highPassHz: 80,
    reverbWet: 0.35,
  ),
  'Brass': InstrumentProfile(
    id: 'ezsynth-brass',
    display: 'EZSynth brass',
    role: InstrumentRole.brass,
    lowMidi: 43,
    highMidi: 89,
    sweetLowMidi: 52,
    sweetHighMidi: 79,
    polyphonic: false,
    freqLowHz: 110,
    freqHighHz: 6000,
    gainDbBias: -6,
    highPassHz: 90,
    reverbWet: 0.25,
  ),
  'Horn': InstrumentProfile(
    id: 'ezsynth-horn',
    display: 'EZSynth horn',
    role: InstrumentRole.brass,
    lowMidi: 40,
    highMidi: 84,
    sweetLowMidi: 50,
    sweetHighMidi: 74,
    polyphonic: false,
    freqLowHz: 110,
    freqHighHz: 4000,
    gainDbBias: -7,
    reverbWet: 0.3,
  ),
  'Hybrid': InstrumentProfile(
    id: 'ezsynth-hybrid',
    display: 'EZSynth hybrid',
    role: InstrumentRole.chords,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 55,
    sweetHighMidi: 86,
    freqLowHz: 80,
    freqHighHz: 10000,
    gainDbBias: -6,
    highPassHz: 80,
    reverbWet: 0.3,
  ),
  'MPE': InstrumentProfile(
    id: 'ezsynth-mpe',
    display: 'EZSynth MPE',
    role: InstrumentRole.melody,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 86,
    polyphonic: false,
    freqLowHz: 110,
    freqHighHz: 12000,
    gainDbBias: -5,
    reverbWet: 0.2,
  ),
};

/// Profile for an EZSynth 2 preset name like `Bass · Sub Zero`.
InstrumentProfile? ezsynthProfile(String presetName) {
  final idx = presetName.indexOf('·');
  final category = (idx > 0 ? presetName.substring(0, idx) : presetName).trim();
  return _ezsynthCategories[category];
}

/// All EZSynth 2 category names, most-used first.
List<String> get ezsynthCategories => _ezsynthCategories.keys.toList();

// ---------------------------------------------------------------------------
// EZOrchestra (sampled orchestral programs)
// ---------------------------------------------------------------------------

const Map<String, InstrumentProfile> _ezorqPrograms = {
  'piccolo': InstrumentProfile(
    id: 'ezorq-piccolo',
    display: 'Piccolo',
    role: InstrumentRole.melody,
    lowMidi: 72,
    highMidi: 108,
    sweetLowMidi: 74,
    sweetHighMidi: 100,
    polyphonic: false,
    freqLowHz: 520,
    freqHighHz: 8000,
    gainDbBias: -8,
    highPassHz: 300,
    reverbWet: 0.35,
  ),
  'flute': InstrumentProfile(
    id: 'ezorq-flute',
    display: 'Flute',
    role: InstrumentRole.melody,
    lowMidi: 60,
    highMidi: 96,
    sweetLowMidi: 65,
    sweetHighMidi: 91,
    polyphonic: false,
    freqLowHz: 260,
    freqHighHz: 6000,
    gainDbBias: -6,
    panBias: 0.1,
    highPassHz: 150,
    reverbWet: 0.35,
  ),
  'oboe': InstrumentProfile(
    id: 'ezorq-oboe',
    display: 'Oboe',
    role: InstrumentRole.melody,
    lowMidi: 58,
    highMidi: 91,
    sweetLowMidi: 62,
    sweetHighMidi: 84,
    polyphonic: false,
    freqLowHz: 250,
    freqHighHz: 5000,
    gainDbBias: -6,
    highPassHz: 120,
    reverbWet: 0.35,
  ),
  'bass clarinet': InstrumentProfile(
    id: 'ezorq-bass-clarinet',
    display: 'Bass clarinet',
    role: InstrumentRole.woodwinds,
    lowMidi: 46,
    highMidi: 84,
    sweetLowMidi: 40,
    sweetHighMidi: 65,
    polyphonic: false,
    freqLowHz: 90,
    freqHighHz: 2500,
    gainDbBias: -6,
    highPassHz: 60,
    reverbWet: 0.3,
  ),
  'clarinet': InstrumentProfile(
    id: 'ezorq-clarinet',
    display: 'Clarinet',
    role: InstrumentRole.melody,
    lowMidi: 50,
    highMidi: 93,
    sweetLowMidi: 58,
    sweetHighMidi: 84,
    polyphonic: false,
    freqLowHz: 147,
    freqHighHz: 4000,
    gainDbBias: -6,
    panBias: 0.1,
    highPassHz: 90,
    reverbWet: 0.3,
  ),
  'bassoon': InstrumentProfile(
    id: 'ezorq-bassoon',
    display: 'Bassoon',
    role: InstrumentRole.woodwinds,
    lowMidi: 28,
    highMidi: 72,
    sweetLowMidi: 36,
    sweetHighMidi: 62,
    polyphonic: false,
    freqLowHz: 70,
    freqHighHz: 2000,
    gainDbBias: -6,
    highPassHz: 50,
    reverbWet: 0.3,
  ),
  'e horn': InstrumentProfile(
    id: 'ezorq-e-horn',
    display: 'French horn',
    role: InstrumentRole.brass,
    lowMidi: 35,
    highMidi: 77,
    sweetLowMidi: 48,
    sweetHighMidi: 72,
    polyphonic: false,
    freqLowHz: 110,
    freqHighHz: 2500,
    gainDbBias: -6,
    reverbWet: 0.35,
  ),
  'horn': InstrumentProfile(
    id: 'ezorq-horn',
    display: 'French horn',
    role: InstrumentRole.brass,
    lowMidi: 35,
    highMidi: 77,
    sweetLowMidi: 48,
    sweetHighMidi: 72,
    polyphonic: false,
    freqLowHz: 110,
    freqHighHz: 2500,
    gainDbBias: -6,
    reverbWet: 0.35,
  ),
  'bass trombone': InstrumentProfile(
    id: 'ezorq-bass-trombone',
    display: 'Bass trombone',
    role: InstrumentRole.brass,
    lowMidi: 34,
    highMidi: 70,
    sweetLowMidi: 38,
    sweetHighMidi: 58,
    polyphonic: false,
    freqLowHz: 75,
    freqHighHz: 1500,
    gainDbBias: -5,
    highPassHz: 50,
    reverbWet: 0.3,
  ),
  'trombone': InstrumentProfile(
    id: 'ezorq-trombone',
    display: 'Trombone',
    role: InstrumentRole.brass,
    lowMidi: 40,
    highMidi: 72,
    sweetLowMidi: 45,
    sweetHighMidi: 67,
    polyphonic: false,
    freqLowHz: 87,
    freqHighHz: 2000,
    gainDbBias: -5,
    highPassHz: 70,
    reverbWet: 0.3,
  ),
  'tuba': InstrumentProfile(
    id: 'ezorq-tuba',
    display: 'Tuba',
    role: InstrumentRole.bass,
    lowMidi: 28,
    highMidi: 55,
    sweetLowMidi: 33,
    sweetHighMidi: 50,
    polyphonic: false,
    freqLowHz: 45,
    freqHighHz: 800,
    gainDbBias: -4,
    reverbWet: 0.25,
  ),
  'trumpet': InstrumentProfile(
    id: 'ezorq-trumpet',
    display: 'Trumpet',
    role: InstrumentRole.melody,
    lowMidi: 52,
    highMidi: 94,
    sweetLowMidi: 58,
    sweetHighMidi: 82,
    polyphonic: false,
    freqLowHz: 165,
    freqHighHz: 4000,
    gainDbBias: -5,
    highPassHz: 90,
    reverbWet: 0.28,
  ),
  'sax': InstrumentProfile(
    id: 'ezorq-sax',
    display: 'Saxophone',
    role: InstrumentRole.melody,
    lowMidi: 49,
    highMidi: 82,
    sweetLowMidi: 54,
    sweetHighMidi: 82,
    polyphonic: false,
    freqLowHz: 130,
    freqHighHz: 4000,
    gainDbBias: -5,
    panBias: 0.15,
    highPassHz: 80,
    reverbWet: 0.28,
  ),
  'violin': InstrumentProfile(
    id: 'ezorq-violin',
    display: 'Violin',
    role: InstrumentRole.melody,
    lowMidi: 55,
    highMidi: 103,
    sweetLowMidi: 62,
    sweetHighMidi: 88,
    polyphonic: false,
    freqLowHz: 196,
    freqHighHz: 4000,
    gainDbBias: -5,
    panBias: 0.15,
    highPassHz: 120,
    reverbWet: 0.35,
  ),
  'viola': InstrumentProfile(
    id: 'ezorq-viola',
    display: 'Viola',
    role: InstrumentRole.strings,
    lowMidi: 48,
    highMidi: 91,
    sweetLowMidi: 55,
    sweetHighMidi: 79,
    polyphonic: false,
    freqLowHz: 130,
    freqHighHz: 3000,
    gainDbBias: -5,
    panBias: 0.1,
    highPassHz: 90,
    reverbWet: 0.35,
  ),
  'cello': InstrumentProfile(
    id: 'ezorq-cello',
    display: 'Cello',
    role: InstrumentRole.bass,
    lowMidi: 36,
    highMidi: 72,
    sweetLowMidi: 43,
    sweetHighMidi: 64,
    polyphonic: false,
    freqLowHz: 65,
    freqHighHz: 2000,
    gainDbBias: -5,
    panBias: 0.15,
    highPassHz: 55,
    reverbWet: 0.35,
  ),
  'basses': InstrumentProfile(
    id: 'ezorq-basses',
    display: 'Double basses',
    role: InstrumentRole.bass,
    lowMidi: 28,
    highMidi: 55,
    sweetLowMidi: 33,
    sweetHighMidi: 48,
    polyphonic: false,
    freqLowHz: 41,
    freqHighHz: 1000,
    gainDbBias: -3,
    reverbWet: 0.3,
  ),
  'bass': InstrumentProfile(
    id: 'ezorq-bass',
    display: 'Double basses',
    role: InstrumentRole.bass,
    lowMidi: 28,
    highMidi: 55,
    sweetLowMidi: 33,
    sweetHighMidi: 48,
    polyphonic: false,
    freqLowHz: 41,
    freqHighHz: 1000,
    gainDbBias: -3,
    reverbWet: 0.3,
  ),
};

/// Profile for an EZOrchestra program name (as returned by the engine scan).
InstrumentProfile? ezorqProfile(String program) {
  final key = program.trim().toLowerCase();
  if (_ezorqPrograms.containsKey(key)) return _ezorqPrograms[key];
  // Partial match: "cellos ensemble" -> cello.
  for (final entry in _ezorqPrograms.entries) {
    if (key.contains(entry.key)) return entry.value;
  }
  return null;
}

// ---------------------------------------------------------------------------
// EZDrums kits
// ---------------------------------------------------------------------------

class DrumKitProfile {
  const DrumKitProfile(this.name, this.styles, this.gainDbBias);
  final String name;
  final List<String> styles; // style ids this kit fits best
  final double gainDbBias;
}

const List<DrumKitProfile> ezdrumsKits = [
  DrumKitProfile('808 Clásica', ['pop', 'rnb', 'funk', 'synthwave'], -1),
  DrumKitProfile('909', ['edm', 'pop', 'synthwave'], 0),
  DrumKitProfile('Acústica', ['rock', 'folk', 'pop', 'rnb', 'cinematic'], -1),
  DrumKitProfile('LoFi', ['lofi', 'rnb'], -2),
  DrumKitProfile('Trap 808', ['trap', 'hiphop', 'reggaeton'], 0),
  DrumKitProfile('SynthWave', ['synthwave', 'edm', 'pop'], 0),
  DrumKitProfile('Jazz', ['rnb', 'folk', 'lofi', 'funk'], -2),
  DrumKitProfile('Latina', ['reggaeton', 'latin'], 0),
];

DrumKitProfile? ezdrumsKitProfile(String name) {
  for (final kit in ezdrumsKits) {
    if (kit.name.toLowerCase() == name.trim().toLowerCase()) return kit;
  }
  return null;
}

// ---------------------------------------------------------------------------
// Catalog resolution (installed sounds <-> knowledge)
// ---------------------------------------------------------------------------

/// Mirror of the engine's `available_instruments` object.
class InstrumentCatalog {
  const InstrumentCatalog({
    required this.ezsynthPresets,
    required this.gmPrograms,
    required this.ezorqPrograms,
    required this.ezdrumsKits,
    required this.vstInstruments,
  });

  factory InstrumentCatalog.fromJson(Map<String, dynamic> json) =>
      InstrumentCatalog(
        ezsynthPresets: (json['ezsynth_presets'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
        gmPrograms: (json['ezinst_programs'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
        ezorqPrograms: (json['ezorq_programs'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
        ezdrumsKits: (json['ezdrums_kits'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
        vstInstruments: (json['vst_instruments'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(
              (m) => VstInstrument(
                token: m['token']?.toString() ?? '',
                name: m['name']?.toString() ?? '',
                manufacturer: m['manufacturer']?.toString() ?? '',
                format: m['format']?.toString() ?? '',
              ),
            )
            .toList(growable: false),
      );

  final List<String> ezsynthPresets;
  final List<String> gmPrograms; // index == GM program number
  final List<String> ezorqPrograms;
  final List<String> ezdrumsKits;
  final List<VstInstrument> vstInstruments;

  /// `drums`, `piano`, `bass`, `sub`, `keys`, `pad`, `lead`, `pluck`,
  /// `organ`, `bell`, `acid`, `riser` — the engine's plain tokens.
  static const plainTokens = [
    'drums',
    'piano',
    'bass',
    'sub',
    'keys',
    'pad',
    'lead',
    'pluck',
    'organ',
    'bell',
    'acid',
    'riser',
  ];
}

class VstInstrument {
  const VstInstrument({
    required this.token,
    required this.name,
    required this.manufacturer,
    required this.format,
  });
  final String token;
  final String name;
  final String manufacturer;
  final String format;
}

/// A sound the brain can actually place in the project: knowledge profile +
/// the exact token the engine accepts in an arrangement plan.
class ResolvedInstrument {
  const ResolvedInstrument({
    required this.token,
    required this.profile,
    required this.label,
  });
  final String token;
  final InstrumentProfile profile;
  final String label;
}

const Map<String, InstrumentProfile> _plainTokenProfiles = {
  'drums': InstrumentProfile(
    id: 'drums',
    display: 'Drums',
    role: InstrumentRole.drums,
    lowMidi: 35,
    highMidi: 81,
    freqLowHz: 40,
    freqHighHz: 16000,
    gainDbBias: -2,
    reverbWet: 0.1,
  ),
  'piano': InstrumentProfile(
    id: 'piano',
    display: 'Piano',
    role: InstrumentRole.chords,
    lowMidi: 21,
    highMidi: 108,
    sweetLowMidi: 48,
    sweetHighMidi: 84,
    freqLowHz: 27,
    freqHighHz: 4200,
    gainDbBias: -1,
    highPassHz: 40,
    reverbWet: 0.18,
  ),
  'bass': InstrumentProfile(
    id: 'bass',
    display: 'Bass',
    role: InstrumentRole.bass,
    lowMidi: 28,
    highMidi: 55,
    sweetLowMidi: 33,
    sweetHighMidi: 48,
    polyphonic: false,
    freqLowHz: 41,
    freqHighHz: 400,
    gainDbBias: 0,
    reverbWet: 0.04,
  ),
  'sub': InstrumentProfile(
    id: 'sub',
    display: 'Sub bass',
    role: InstrumentRole.bass,
    lowMidi: 24,
    highMidi: 48,
    sweetLowMidi: 26,
    sweetHighMidi: 40,
    polyphonic: false,
    freqLowHz: 28,
    freqHighHz: 200,
    gainDbBias: 0,
    reverbWet: 0.02,
  ),
  'keys': InstrumentProfile(
    id: 'keys',
    display: 'Keys',
    role: InstrumentRole.chords,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 53,
    sweetHighMidi: 86,
    freqLowHz: 70,
    freqHighHz: 8000,
    gainDbBias: -4,
    highPassHz: 70,
    reverbWet: 0.22,
  ),
  'pad': InstrumentProfile(
    id: 'pad',
    display: 'Pad',
    role: InstrumentRole.pad,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 48,
    sweetHighMidi: 84,
    freqLowHz: 80,
    freqHighHz: 9000,
    gainDbBias: -8,
    highPassHz: 90,
    reverbWet: 0.4,
  ),
  'lead': InstrumentProfile(
    id: 'lead',
    display: 'Lead',
    role: InstrumentRole.melody,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 86,
    polyphonic: false,
    freqLowHz: 110,
    freqHighHz: 14000,
    gainDbBias: -3,
    reverbWet: 0.16,
  ),
  'pluck': InstrumentProfile(
    id: 'pluck',
    display: 'Pluck',
    role: InstrumentRole.arp,
    lowMidi: 48,
    highMidi: 96,
    sweetLowMidi: 60,
    sweetHighMidi: 88,
    freqLowHz: 200,
    freqHighHz: 12000,
    gainDbBias: -6,
    panBias: 0.2,
    highPassHz: 150,
    reverbWet: 0.2,
  ),
  'organ': InstrumentProfile(
    id: 'organ',
    display: 'Organ',
    role: InstrumentRole.chords,
    lowMidi: 36,
    highMidi: 96,
    sweetLowMidi: 48,
    sweetHighMidi: 79,
    freqLowHz: 65,
    freqHighHz: 8000,
    gainDbBias: -3,
    highPassHz: 60,
    reverbWet: 0.2,
  ),
  'bell': InstrumentProfile(
    id: 'bell',
    display: 'Bell',
    role: InstrumentRole.arp,
    lowMidi: 48,
    highMidi: 108,
    sweetLowMidi: 65,
    sweetHighMidi: 96,
    freqLowHz: 400,
    freqHighHz: 12000,
    gainDbBias: -8,
    panBias: 0.1,
    highPassHz: 200,
    reverbWet: 0.35,
  ),
  'acid': InstrumentProfile(
    id: 'acid',
    display: 'Acid bass',
    role: InstrumentRole.bass,
    lowMidi: 24,
    highMidi: 60,
    sweetLowMidi: 28,
    sweetHighMidi: 48,
    polyphonic: false,
    freqLowHz: 33,
    freqHighHz: 6000,
    gainDbBias: -2,
    reverbWet: 0.08,
  ),
  'riser': InstrumentProfile(
    id: 'riser',
    display: 'Riser',
    role: InstrumentRole.fx,
    lowMidi: 48,
    highMidi: 96,
    freqLowHz: 200,
    freqHighHz: 18000,
    gainDbBias: -10,
    reverbWet: 0.5,
  ),
};

/// Resolves an engine instrument token (`drums`, `gm:40`, `ezsynth:<preset>`,
/// `ezorq:<program>`, `vst:<uid>`, plain English/Spanish names) to knowledge.
/// Returns `null` when the token is unknown to the brain.
ResolvedInstrument? resolveInstrumentToken(
  String token, {
  InstrumentCatalog? catalog,
}) {
  final t = token.trim();
  final plain = _plainTokenProfiles[t.toLowerCase()];
  if (plain != null) {
    return ResolvedInstrument(token: t, profile: plain, label: plain.display);
  }
  if (t.startsWith('gm:')) {
    final n = int.tryParse(t.substring(3));
    if (n == null) return null;
    final p = gmProfile(n);
    return ResolvedInstrument(token: t, profile: p, label: p.display);
  }
  if (t.startsWith('ezsynth:')) {
    final name = t.substring('ezsynth:'.length);
    final p = ezsynthProfile(name);
    if (p == null) return null;
    return ResolvedInstrument(token: t, profile: p, label: name);
  }
  if (t.startsWith('ezorq:')) {
    final name = t.substring('ezorq:'.length);
    final p = ezorqProfile(name);
    if (p == null) return null;
    return ResolvedInstrument(token: t, profile: p, label: p.display);
  }
  if (t.startsWith('vst:')) {
    final p = profileFromName(t.substring(4));
    return ResolvedInstrument(token: t, profile: p, label: t.substring(4));
  }
  // Human names ("Violines", "Piano eléctrico"…): free-name profiling.
  final p = profileFromName(t);
  return ResolvedInstrument(token: t, profile: p, label: t);
}

/// Best-effort profiling of any instrument name (EN/ES), used for VSTs and
/// free-text. Never returns null: falls back to a generic chord profile.
InstrumentProfile profileFromName(String name) {
  final s = name.toLowerCase();
  bool has(List<String> words) => words.any(s.contains);
  if (has(['drum', 'bateria', 'batería', 'kit', 'perc'])) {
    return _plainTokenProfiles['drums']!;
  }
  if (has(['sub', '808'])) return _plainTokenProfiles['sub']!;
  if (has(['bass', 'bajo'])) {
    return has(['acid', 'reese', 'growl'])
        ? _plainTokenProfiles['acid']!
        : _plainTokenProfiles['bass']!;
  }
  if (has(['pad', 'atmos', 'drone', 'textura'])) {
    return _plainTokenProfiles['pad']!;
  }
  if (has(['pluck', 'púa', 'pua', 'kalimba', 'marimba'])) {
    return _plainTokenProfiles['pluck']!;
  }
  if (has([
    'lead',
    'flute',
    'trumpet',
    'sax',
    'violin',
    'melody',
    'melodia',
    'melodía',
    'guitarra lead',
    'sintetizador lead',
  ])) {
    return _plainTokenProfiles['lead']!;
  }
  if (has(['bell', 'campana', 'glocken', 'celesta'])) {
    return _plainTokenProfiles['bell']!;
  }
  if (has(['organ', 'organo', 'órgano'])) return _plainTokenProfiles['organ']!;
  if (has([
    'strings',
    'cuerdas',
    'ensemble',
    'orquesta',
    'viola',
    'cello',
    'orquestal',
  ])) {
    return _gmFamilies[6]!;
  }
  if (has([
    'brass',
    'viento metal',
    'horn',
    'trompeta',
    'trombon',
    'trombón',
  ])) {
    return _gmFamilies[7]!;
  }
  if (has(['flauta', 'clarinete', 'oboe', 'fagot', 'woodwind'])) {
    return _gmFamilies[8]!;
  }
  if (has([
    'piano',
    'keys',
    'teclado',
    'rhodes',
    'wurli',
    'ep ',
    'electric piano',
  ])) {
    return has(['electric', 'eléctrico', 'rhodes', 'wurli'])
        ? gmProfile(4)
        : _plainTokenProfiles['piano']!;
  }
  if (has(['guitar', 'guitarra', 'ukelele'])) return _gmFamilies[3]!;
  if (has(['arp', 'arpegio', 'secuenciador'])) {
    return _plainTokenProfiles['pluck']!;
  }
  if (has(['riser', 'fx', 'efecto', 'sweep', 'downlifter'])) {
    return _plainTokenProfiles['riser']!;
  }
  return _plainTokenProfiles['keys']!;
}

/// Per-style sound casting: ordered preferences per role, resolved against
/// the INSTALLED catalog. This is what makes a trap beat sound like trap and
/// a folk tune sound like folk instead of everything sharing one synth.
///
/// Hint formats (first that resolves wins; otherwise role defaults run):
///   `ezsynth:<keyword>` – first preset whose name contains `<keyword>`
///   `ezorq:<keyword>`   – first EZOrchestra program containing `<keyword>`
///   `gm:<program>`      – fixed General MIDI program
///   `sub`               – the engine's internal 808/sub bass
/// The first hint that resolves wins; when none does, the role defaults run.
const Map<String, Map<InstrumentRole, List<String>>> _styleSoundPrefs = {
  'pop': {
    InstrumentRole.bass: ['ezsynth:Rubber', 'ezsynth:Sub Zero'],
    InstrumentRole.chords: ['ezsynth:Keys · Electric', 'ezsynth:Wurli'],
    InstrumentRole.melody: ['ezsynth:Lead · Neon'],
    InstrumentRole.pad: ['ezsynth:Warm Analog', 'ezsynth:Aurora'],
    InstrumentRole.arp: ['ezsynth:Pluck · Crystal'],
    InstrumentRole.texture: ['ezsynth:Noise Bed'],
  },
  'rock': {
    InstrumentRole.bass: ['ezsynth:Growl', 'ezsynth:Rubber'],
    InstrumentRole.melody: ['ezsynth:Screamer', 'ezsynth:Lead · Neon'],
    InstrumentRole.texture: ['ezsynth:Noise Bed'],
  },
  'edm': {
    InstrumentRole.bass: ['ezsynth:Wavetable', 'ezsynth:FM Punch'],
    InstrumentRole.melody: ['ezsynth:Sync Cut', 'ezsynth:Detune'],
    InstrumentRole.arp: ['ezsynth:Trance Gate', 'ezsynth:16th Pluck'],
    InstrumentRole.pad: ['ezsynth:Evolving WT', 'ezsynth:Granular Air'],
    InstrumentRole.texture: ['ezsynth:Riser'],
  },
  'trap': {
    InstrumentRole.bass: ['sub', 'ezsynth:808 Long'],
    InstrumentRole.chords: ['ezsynth:Keys · Bell', 'ezsynth:Keys · Electric'],
    InstrumentRole.melody: ['ezsynth:Lead · Square Solo', 'ezsynth:Detune'],
    InstrumentRole.arp: ['ezsynth:Pluck · Digital'],
    InstrumentRole.pad: ['ezsynth:Dark Matter', 'ezsynth:Granular Air'],
    InstrumentRole.texture: ['ezsynth:Granular Air'],
  },
  'hiphop': {
    InstrumentRole.bass: ['sub', 'ezsynth:808 Long'],
    InstrumentRole.chords: ['ezsynth:Keys · Bell', 'ezsynth:Wurli'],
    InstrumentRole.melody: ['ezsynth:Lead · Square Solo', 'ezsynth:Detune'],
    InstrumentRole.pad: ['ezsynth:Dark Matter'],
  },
  'reggaeton': {
    InstrumentRole.bass: ['sub', 'ezsynth:Sub Zero'],
    InstrumentRole.chords: ['ezsynth:Keys · Electric'],
    InstrumentRole.melody: ['ezsynth:Lead · Neon'],
    InstrumentRole.pad: ['ezsynth:Warm Analog'],
  },
  'lofi': {
    InstrumentRole.bass: ['ezsynth:Rubber', 'ezsynth:Sub Zero Tape'],
    InstrumentRole.chords: ['ezsynth:Wurli', 'ezsynth:Keys · Electric Tape'],
    InstrumentRole.melody: ['ezsynth:FM Glass', 'ezsynth:Neon Tape'],
    InstrumentRole.pad: ['ezsynth:Warm Analog', 'ezsynth:Granular Cloud'],
    InstrumentRole.texture: ['ezsynth:Noise Bed'],
  },
  'rnb': {
    InstrumentRole.bass: ['ezsynth:Rubber', 'ezsynth:FM Punch'],
    InstrumentRole.chords: ['ezsynth:Wurli', 'ezsynth:Keys · Electric'],
    InstrumentRole.melody: ['ezsynth:Ribbon', 'ezsynth:Lead · Neon'],
    InstrumentRole.pad: ['ezsynth:Choir', 'ezsynth:Warm Analog'],
    InstrumentRole.arp: ['ezsynth:Pluck · Grain'],
  },
  'folk': {
    InstrumentRole.bass: ['ezsynth:Bass · Pluck', 'ezsynth:Rubber'],
    InstrumentRole.melody: [
      'ezsynth:Lead · MPE Flute',
      'ezsynth:Pluck · Nylon',
    ],
    InstrumentRole.pad: ['ezsynth:Granular Air'],
  },
  'cinematic': {
    InstrumentRole.bass: ['ezorq:basses', 'gm:32'],
    InstrumentRole.chords: ['ezorq:strings', 'ezorq:violin'],
    InstrumentRole.melody: ['ezorq:violin', 'ezsynth:Lead · FM Glass'],
    InstrumentRole.pad: ['ezsynth:Pad · Cinematic', 'ezsynth:Choir'],
    InstrumentRole.strings: ['ezorq:strings', 'ezorq:cello'],
    InstrumentRole.brass: ['ezorq:horn', 'ezorq:trumpet'],
    InstrumentRole.woodwinds: ['ezorq:flute', 'ezorq:oboe'],
    InstrumentRole.texture: ['ezsynth:Granular Cloud', 'ezsynth:Drone'],
  },
  'latin': {
    InstrumentRole.bass: ['ezsynth:Sub Zero', 'ezsynth:Rubber'],
    InstrumentRole.chords: ['ezsynth:Keys · Electric', 'gm:0'],
    InstrumentRole.melody: ['ezsynth:Lead · Neon'],
    InstrumentRole.brass: ['ezorq:trumpet', 'ezsynth:Brass · Analog'],
    InstrumentRole.pad: ['ezsynth:Warm Analog'],
  },
  'funk': {
    InstrumentRole.bass: ['ezsynth:Rubber', 'ezsynth:FM Punch'],
    InstrumentRole.chords: ['ezsynth:Keys · Clav', 'ezsynth:Keys · Electric'],
    InstrumentRole.melody: ['ezsynth:Ribbon', 'ezsynth:Screamer'],
    InstrumentRole.brass: ['ezorq:trumpet', 'ezsynth:Horn · Warm'],
  },
  'synthwave': {
    InstrumentRole.bass: ['ezsynth:FM Punch', 'ezsynth:Wavetable'],
    InstrumentRole.melody: ['ezsynth:Detune', 'ezsynth:Lead · Neon'],
    InstrumentRole.arp: ['ezsynth:Arp · Pulse', 'ezsynth:16th Pluck'],
    InstrumentRole.pad: ['ezsynth:Aurora', 'ezsynth:Glass'],
    InstrumentRole.texture: ['ezsynth:Riser'],
  },
};

/// Resolves one style/role against the catalog using the preference table.
/// Todos los sonidos del estilo/rol que resuelven contra el catálogo
/// instalado (para rotar entre alternativas en vez de repetir la primera).
List<ResolvedInstrument> resolveSoundPrefsCandidates(
  InstrumentCatalog catalog,
  String styleId,
  InstrumentRole role,
) {
  final hints = _styleSoundPrefs[styleId]?[role] ?? const [];
  final out = <ResolvedInstrument>[];
  for (final hint in hints) {
    final resolved = _resolveHint(catalog, hint);
    if (resolved != null && !out.any((r) => r.token == resolved.token)) {
      out.add(resolved);
    }
  }
  return out;
}

ResolvedInstrument? _resolveHint(InstrumentCatalog catalog, String hint) {
  if (hint.startsWith('ezsynth:')) {
    final keyword = hint.substring(8).toLowerCase();
    for (final preset in catalog.ezsynthPresets) {
      if (preset.toLowerCase().contains(keyword)) {
        return ResolvedInstrument(
          token: 'ezsynth:$preset',
          profile: profileFromName(preset),
          label: preset,
        );
      }
    }
  } else if (hint.startsWith('ezorq:')) {
    final keyword = hint.substring(6).toLowerCase();
    for (final program in catalog.ezorqPrograms) {
      if (program.toLowerCase().contains(keyword)) {
        final profile = ezorqProfile(program);
        if (profile != null) {
          return ResolvedInstrument(
            token: 'ezorq:$program',
            profile: profile,
            label: program,
          );
        }
      }
    }
  } else if (hint.startsWith('gm:')) {
    final program = int.tryParse(hint.substring(3));
    if (program != null) {
      return ResolvedInstrument(
        token: 'gm:$program',
        profile: gmProfile(program),
        label: gmProfile(program).display,
      );
    }
  } else if (hint == 'sub') {
    return const ResolvedInstrument(
      token: 'sub',
      profile: InstrumentProfile(
        id: 'sub',
        display: 'Sub bass',
        role: InstrumentRole.bass,
        lowMidi: 24,
        highMidi: 48,
        sweetLowMidi: 26,
        sweetHighMidi: 40,
        polyphonic: false,
        freqLowHz: 28,
        freqHighHz: 200,
        gainDbBias: 0,
        reverbWet: 0.02,
      ),
      label: 'Sub bass',
    );
  }
  return null;
}

/// Common Spanish → English instrument names so a request like "flauta" can
/// resolve against catalogs and engine tokens that use English names.
const Map<String, String> _instrumentNameSynonyms = {
  'piano acustico': 'acoustic grand piano',
  'piano de cola': 'acoustic grand piano',
  'grand piano': 'acoustic grand piano',
  'piano electrico': 'electric grand piano',
  'piano de juguete': 'toy piano',
  'rhodes': 'electric piano',
  'piano': 'acoustic grand piano',
  'flauta': 'flute',
  'flautas': 'flute',
  'trompeta': 'trumpet',
  'trompetas': 'trumpet',
  'trompa': 'horn',
  'trompas': 'horn',
  'trombon': 'trombone',
  'trombón': 'trombone',
  'trombon bajo': 'bass trombone',
  'trombón bajo': 'bass trombone',
  'clarinete': 'clarinet',
  'clarinete bajo': 'bass clarinet',
  'flautin': 'piccolo',
  'flautín': 'piccolo',
  'piccolo': 'piccolo',
  'violonchelo': 'cello',
  'contrafagot': 'bassoon',
  'contrafagot bajo': 'bassoon',
  'oboe': 'oboe',
  'fagot': 'bassoon',
  'fagote': 'bassoon',
  'sax': 'sax',
  'saxofon': 'sax',
  'saxofón': 'sax',
  'violin': 'violin',
  'violines': 'violin',
  'viola': 'viola',
  'cello': 'cello',
  'chelo': 'cello',
  'contrabajo': 'basses',
  'arpa': 'harp',
  'tuba': 'tuba',
  'corneta': 'horn',
  'corno': 'horn',
  'guitarra': 'guitar',
  'organo': 'organ',
  'órgano': 'organ',
  'campanas': 'bell',
  'campana': 'bell',
  'marimba': 'marimba',
  'acordeon': 'accordion',
  'acordeón': 'accordion',
  'pads': 'pad',
  'pad': 'pad',
  'cuerdas': 'strings',
  'metales': 'brass',
  'vientos': 'woodwind',
};

/// Resolves a free-text instrument the user explicitly asked for
/// ("con piano y flauta") into a concrete installed token. Order:
/// EZSynth preset → EZOrchestra program → GM program → free engine token.
/// Never returns a null profile: falls back to best-effort naming.
ResolvedInstrument? resolveRequestedInstrument(
  InstrumentCatalog catalog,
  String name,
) {
  final raw = name.trim();
  if (raw.isEmpty) return null;
  final lower = raw.toLowerCase();

  // 1. Tokens EXACTOS del catálogo (los emite el LLM y los propios planes).
  // Antes «gm:0 Acoustic Grand Piano» se fuzzy-matcheaba a un preset EZSynth
  // («Keys · Toy Piano») porque el resolver ignoraba el prefijo.
  if (lower.startsWith('gm:')) {
    final index = _gmIndexFor(catalog, raw.substring(3).trim());
    return index == null ? null : _gmResolved(catalog, index);
  }
  if (lower.startsWith('ezsynth:')) {
    final preset = _bestCatalogName(
      catalog.ezsynthPresets,
      raw.substring(8).trim(),
    );
    if (preset == null) return null;
    return ResolvedInstrument(
      token: 'ezsynth:$preset',
      profile: profileFromName(preset),
      label: preset,
    );
  }
  if (lower.startsWith('ezorq:')) {
    final program = _bestEzOrqName(
      catalog.ezorqPrograms,
      raw.substring(6).trim(),
    );
    final profile = program == null ? null : ezorqProfile(program);
    if (program == null || profile == null) return null;
    return ResolvedInstrument(
      token: 'ezorq:$program',
      profile: profile,
      label: program,
    );
  }
  if (lower.startsWith('vst:')) {
    return _resolveVst(catalog, raw.substring(4).trim());
  }

  // 2. Nombre libre: sinónimos ES→EN y búsqueda en el catálogo.
  final query = lower;
  String resolvedQuery = query;
  for (final entry in _instrumentNameSynonyms.entries) {
    if (query.contains(entry.key)) {
      resolvedQuery = entry.value;
      break;
    }
  }
  // VST instalado por nombre exacto (Padshop, Serum…): el usuario lo pidió.
  final vst = _resolveVst(catalog, raw) ?? _resolveVst(catalog, resolvedQuery);
  if (vst != null) return vst;

  // Solo se busca por el nombre resuelto: mezclar el texto original hacía
  // que «piano» (sinónimo: acoustic grand piano) cayera en «Keys · Toy Piano».
  for (final preset in catalog.ezsynthPresets) {
    if (preset.toLowerCase().contains(resolvedQuery)) {
      return ResolvedInstrument(
        token: 'ezsynth:$preset',
        profile: profileFromName(preset),
        label: preset,
      );
    }
  }
  final orq = _bestEzOrqName(catalog.ezorqPrograms, resolvedQuery);
  if (orq != null) {
    final profile = ezorqProfile(orq);
    if (profile != null) {
      return ResolvedInstrument(
        token: 'ezorq:$orq',
        profile: profile,
        label: orq,
      );
    }
  }
  final gmIndex =
      _gmIndexFor(catalog, resolvedQuery) ?? _gmIndexFor(catalog, query);
  if (gmIndex != null) return _gmResolved(catalog, gmIndex);
  // Free name: the engine resolves short names ('flute', 'violin'…) and
  // profileFromName gives a best-effort role for range/mix decisions.
  return ResolvedInstrument(
    token: resolvedQuery,
    profile: profileFromName(resolvedQuery),
    label: name,
  );
}

String _normaliseInstrumentName(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

/// Índice GM a partir de un número («0») o un nombre (exacto, luego contiene).
int? _gmIndexFor(InstrumentCatalog catalog, String wanted) {
  final text = wanted.trim();
  if (text.isEmpty) return null;
  final digits = RegExp(r'^(\d{1,3})\b').firstMatch(text);
  if (digits != null) {
    final index = int.parse(digits.group(1)!);
    if (index >= 0 && index <= 127) return index;
  }
  final want = _normaliseInstrumentName(text);
  if (want.isEmpty) return null;
  for (var i = 0; i < catalog.gmPrograms.length; i++) {
    if (_normaliseInstrumentName(catalog.gmPrograms[i]) == want) return i;
  }
  for (var i = 0; i < catalog.gmPrograms.length; i++) {
    final name = _normaliseInstrumentName(catalog.gmPrograms[i]);
    if (name.contains(want) || want.contains(name)) return i;
  }
  return null;
}

ResolvedInstrument _gmResolved(InstrumentCatalog catalog, int index) {
  final label =
      index >= 0 && index < catalog.gmPrograms.length
          ? catalog.gmPrograms[index]
          : 'GM $index';
  return ResolvedInstrument(
    token: 'gm:$index',
    profile: gmProfile(index),
    label: label,
  );
}

String? _bestCatalogName(List<String> options, String wanted) {
  final want = _normaliseInstrumentName(wanted);
  if (want.isEmpty) return null;
  for (final option in options) {
    if (_normaliseInstrumentName(option) == want) return option;
  }
  for (final option in options) {
    if (_normaliseInstrumentName(option).contains(want)) return option;
  }
  return null;
}

/// Picks the EZOrchestra program that best matches a free-text request.
///
/// The catalog is scanned alphabetically, so the naive `contains` used to
/// answer "trumpet" with the 2nd trumpet harmon mute and "cello" with the
/// synthetic `_St` patch. Every requested word must appear, and qualifiers
/// the user did not ask for cost points; sustained articulations (the
/// default sound of an instrument) get a bonus.
String? _bestEzOrqName(List<String> options, String wanted) {
  final want = _normaliseInstrumentName(wanted);
  if (want.isEmpty) return null;
  for (final option in options) {
    if (_normaliseInstrumentName(option) == want) return option;
  }
  // "mute"/"sordina" are qualifiers, not part of the program name: the
  // muted variant is called "Harmon" or "Straight" in the library.
  const qualifiers = {'mute', 'muted', 'sordina', 'con', 'with'};
  final tokens = want
      .split(' ')
      .where((t) => t.isNotEmpty && !qualifiers.contains(t))
      .toList();
  if (tokens.isEmpty) return null;
  final wantsMute =
      want.contains('mute') ||
      want.contains('harmon') ||
      want.contains('straight');
  final wantsShort =
      want.contains('stacc') ||
      want.contains('spicc') ||
      want.contains('pizz') ||
      want.contains('trem') ||
      want.contains('marc');
  final wantsPart2 = want.contains(' 2') || want.contains('second');
  final wantsSolo = want.contains('solo');
  final wantsBass = want.contains('bass');

  String? best;
  var bestScore = 1 << 30;
  for (final option in options) {
    final stem = _normaliseInstrumentName(option);
    if (!tokens.every(stem.contains)) continue;
    var score = stem.length;
    if (!wantsPart2 &&
        (stem.contains(' 2 ') || stem.endsWith(' 2'))) {
      score += 200;
    }
    if (!wantsMute &&
        (stem.contains('harmon') ||
            stem.contains('straight') ||
            stem.contains('mute'))) {
      score += 150;
    }
    if (wantsMute &&
        (stem.contains('harmon') ||
            stem.contains('straight') ||
            stem.contains('mute'))) {
      score -= 60;
    }
    if (!wantsShort &&
        (stem.endsWith(' st') ||
            stem.contains(' stacc') ||
            stem.contains(' spicc') ||
            stem.contains(' pizz') ||
            stem.contains(' trem') ||
            stem.contains(' marc'))) {
      score += 120;
    }
    if (!wantsBass && stem.contains(' bass')) score += 80;
    if (!wantsSolo && stem.contains(' solo')) score += 40;
    if (stem.contains(' samples')) score += 200;
    if (stem.contains(' eb ')) score += 40;
    if (stem.contains(' longs') ||
        stem.contains(' sustain') ||
        stem.contains(' vibrato') ||
        stem.contains(' arco')) {
      score -= 60;
    }
    if (score < bestScore) {
      bestScore = score;
      best = option;
    }
  }
  return best;
}

ResolvedInstrument? _resolveVst(InstrumentCatalog catalog, String wanted) {
  final want = _normaliseInstrumentName(wanted);
  if (want.isEmpty) return null;
  for (final vst in catalog.vstInstruments) {
    if (_normaliseInstrumentName(vst.name) == want ||
        _normaliseInstrumentName(vst.token) == want) {
      return ResolvedInstrument(
        token: vst.token,
        profile: profileFromName(vst.name),
        label: vst.name,
      );
    }
  }
  // Coincidencia por palabra (evita que un nombre genérico secuestre un VST).
  for (final vst in catalog.vstInstruments) {
    final name = _normaliseInstrumentName(vst.name);
    if (name.split(' ').contains(want)) {
      return ResolvedInstrument(
        token: vst.token,
        profile: profileFromName(vst.name),
        label: vst.name,
      );
    }
  }
  return null;
}

/// Chooses the best installed token for a role/style. Order:
/// 1. Style sound preferences ([_styleSoundPrefs]) — real per-style casting.
/// 2. Role defaults (EZSynth category, EZOrchestra, GM fallback).
///
/// Returns `null` when nothing fits (caller decides fallback).
ResolvedInstrument? pickInstrument(
  InstrumentCatalog catalog,
  InstrumentRole role, {
  String? styleId,
  int? preferredGmProgram,
  Object? rotationRng, // tipo dinámico para evitar import circular (Rng)
  double Function()? rotationRoll,
}) {
  final viaStyle =
      styleId == null
          ? null
          : resolveSoundPrefsCandidates(catalog, styleId, role);
  if (viaStyle != null && viaStyle.isNotEmpty) {
    if (rotationRoll != null && viaStyle.length > 1) {
      return viaStyle[(rotationRoll() * viaStyle.length).floor()];
    }
    return viaStyle.first;
  }

  switch (role) {
    case InstrumentRole.drums:
      return const ResolvedInstrument(
        token: 'drums',
        profile: InstrumentProfile(
          id: 'drums',
          display: 'Drums',
          role: InstrumentRole.drums,
          lowMidi: 35,
          highMidi: 81,
          freqLowHz: 40,
          freqHighHz: 16000,
          gainDbBias: -2,
          reverbWet: 0.1,
        ),
        label: 'Drums',
      );
    case InstrumentRole.bass:
      // Style synths first, then EZSynth bass presets, then GM basses.
      if (styleId == 'trap' || styleId == 'hiphop') {
        return const ResolvedInstrument(
          token: 'sub',
          profile: InstrumentProfile(
            id: 'sub',
            display: 'Sub bass',
            role: InstrumentRole.bass,
            lowMidi: 24,
            highMidi: 48,
            sweetLowMidi: 26,
            sweetHighMidi: 40,
            polyphonic: false,
            freqLowHz: 28,
            freqHighHz: 200,
            gainDbBias: 0,
            reverbWet: 0.02,
          ),
          label: 'Sub bass',
        );
      }
      final preset = catalog.ezsynthPresets.firstWhere(
        (p) => p.toLowerCase().startsWith('bass'),
        orElse: () => '',
      );
      if (preset.isNotEmpty) {
        return ResolvedInstrument(
          token: 'ezsynth:$preset',
          profile: _ezsynthCategories['Bass']!,
          label: preset,
        );
      }
      return ResolvedInstrument(
        token: 'gm:${preferredGmProgram ?? 33}',
        profile: gmProfile(preferredGmProgram ?? 33),
        label: gmProfile(preferredGmProgram ?? 33).display,
      );
    case InstrumentRole.chords:
    case InstrumentRole.pad:
    case InstrumentRole.melody:
    case InstrumentRole.arp:
    case InstrumentRole.texture:
    case InstrumentRole.strings:
    case InstrumentRole.brass:
    case InstrumentRole.woodwinds:
    case InstrumentRole.percussion:
    case InstrumentRole.fx:
      return _pickMelodic(catalog, role, preferredGmProgram);
    case InstrumentRole.other:
      return null;
  }
}

ResolvedInstrument? _pickMelodic(
  InstrumentCatalog catalog,
  InstrumentRole role,
  int? preferredGmProgram,
) {
  const categoryForRole = {
    InstrumentRole.pad: 'Pad',
    InstrumentRole.melody: 'Lead',
    InstrumentRole.arp: 'Pluck',
    InstrumentRole.texture: 'Texture',
    InstrumentRole.strings: 'Strings',
    InstrumentRole.brass: 'Brass',
  };
  final category = categoryForRole[role];
  if (category != null) {
    final preset = catalog.ezsynthPresets.firstWhere(
      (p) => p.toLowerCase().startsWith(category.toLowerCase()),
      orElse: () => '',
    );
    if (preset.isNotEmpty) {
      return ResolvedInstrument(
        token: 'ezsynth:$preset',
        profile: _ezsynthCategories[category]!,
        label: preset,
      );
    }
  }
  if (role == InstrumentRole.strings ||
      (role == InstrumentRole.melody && catalog.ezorqPrograms.isNotEmpty)) {
    const ezorqForRole = {
      InstrumentRole.strings: 'violin',
      InstrumentRole.melody: 'flute',
    };
    final wanted = ezorqForRole[role];
    if (wanted != null) {
      final program = catalog.ezorqPrograms.firstWhere(
        (p) => p.toLowerCase().contains(wanted),
        orElse: () => '',
      );
      if (program.isNotEmpty) {
        final profile = ezorqProfile(program);
        // Unknown program names must not inherit a wrong-role profile
        // (e.g. woodwinds for strings): fall through to the GM fallback.
        if (profile != null) {
          return ResolvedInstrument(
            token: 'ezorq:$program',
            profile: profile,
            label: program,
          );
        }
      }
    }
  }
  if (preferredGmProgram != null) {
    return ResolvedInstrument(
      token: 'gm:$preferredGmProgram',
      profile: gmProfile(preferredGmProgram),
      label: gmProfile(preferredGmProgram).display,
    );
  }
  // Generic fallbacks per role.
  const fallback = {
    InstrumentRole.chords: 0, // piano
    InstrumentRole.pad: 89,
    InstrumentRole.melody: 81,
    InstrumentRole.arp: 98,
    InstrumentRole.texture: 89,
    InstrumentRole.strings: 48,
    InstrumentRole.brass: 60,
    InstrumentRole.woodwinds: 73,
    InstrumentRole.percussion: 118,
    InstrumentRole.fx: 119,
  };
  final program = fallback[role] ?? 0;
  return ResolvedInstrument(
    token: 'gm:$program',
    profile: gmProfile(program),
    label: gmProfile(program).display,
  );
}
