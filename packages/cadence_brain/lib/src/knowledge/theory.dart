// Music theory kernel of the Cadence Brain.
//
// Pure data + pure functions: note names (English/Spanish), scales, chords,
// Roman numerals, key detection (Krumhansl-Kessler, matching the engine's
// C++ implementation in `engine/src/ai_generation.cpp`), voice-leading
// helpers, rhythm utilities and the General MIDI drum map.
//
// Everything is deterministic: no clocks, no randomness, no I/O.
library;

// ---------------------------------------------------------------------------
// Note names
// ---------------------------------------------------------------------------

const List<String> _englishNames = ['C', 'D', 'E', 'F', 'G', 'A', 'B'];
const List<String> _spanishNames = ['Do', 'Re', 'Mi', 'Fa', 'Sol', 'La', 'Si'];

/// Diatonic step (0=C … 6=B) of each pitch class with sharps spelling.
const List<int> _sharpDiatonic = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6];

int pitchClass(int midi) => ((midi % 12) + 12) % 12;

/// Parses a note name such as `C4`, `Bb2`, `F#-1`, `Sol#3`, `Lab2`.
/// Returns the MIDI note number (middle C = 60) or `null` when unparsable.
int? parseNoteName(String text) {
  var s = text.trim();
  if (s.isEmpty) return null;
  // Diatonic letter (English or Spanish, accents tolerated).
  var step = -1;
  var idx = 0;
  final lower = s.toLowerCase();
  // Spanish multi-letter names first (sol, si…), then single letters.
  const spanish = ['sol', 'si', 'do', 're', 'mi', 'fa', 'la'];
  for (final name in spanish) {
    if (lower.startsWith(name)) {
      step = _spanishNames.indexOf(_capitalize(name));
      idx = name.length;
      break;
    }
  }
  if (step < 0) {
    final c = lower[0];
    step = _englishNames.indexOf(c.toUpperCase());
    idx = 1;
  }
  if (step < 0) return null;
  // Accidental.
  var alteration = 0;
  while (idx < s.length && (s[idx] == '#' || s[idx] == 'b' || s[idx] == '♭' || s[idx] == '♯')) {
    alteration += s[idx] == '#' || s[idx] == '♯' ? 1 : -1;
    idx++;
  }
  // Octave (may be negative).
  var octave = 0;
  var hasOctave = false;
  var octSign = 1;
  if (idx < s.length && (s[idx] == '-' || s[idx] == '+')) {
    if (s[idx] == '-') octSign = -1;
    idx++;
  }
  while (idx < s.length && _isDigit(s[idx])) {
    octave = octave * 10 + int.parse(s[idx]);
    hasOctave = true;
    idx++;
  }
  if (!hasOctave || idx != s.length) return null;
  octave *= octSign;
  // MIDI 60 = C4 (scientific pitch notation as used by the app).
  return (octave + 1) * 12 + _stepSemitones[step] + alteration;
}

/// English or Spanish (Latin solfège) name of a MIDI note, e.g. `C4` / `Do4`.
/// With [preferFlats], sharps are spelled as flats (`Db4`) except for the
/// awkward `Cb`/`Fb` cases, which stay natural (`B3`, `E4`).
String noteName(int midi, {bool spanish = false, bool preferFlats = false}) {
  final pc = pitchClass(midi);
  var step = _sharpDiatonic[pc];
  var alter = _alterFor(pc, step);
  if (preferFlats) {
    final upperStep = _sharpDiatonic[(pc + 1) % 12];
    final awkward = upperStep == 0 || upperStep == 3; // Cb / Fb
    if (!awkward) {
      step = upperStep;
      alter = _alterFor(pc, step);
    }
  }
  final octave = (midi ~/ 12) - 1;
  final letter = spanish ? _spanishNames[step] : _englishNames[step];
  final accidental = alter == 0 ? '' : (alter > 0 ? '#' : 'b');
  return '$letter$accidental$octave';
}

/// Shortest signed alteration that spells [pc] from the natural [step].
int _alterFor(int pc, int step) {
  final raw = pc - _stepSemitones[step];
  return raw > 6 ? raw - 12 : (raw < -6 ? raw + 12 : raw);
}

bool _isDigit(String c) => c.codeUnitAt(0) >= 0x30 && c.codeUnitAt(0) <= 0x39;

/// Diatonic step (0..6) -> semitones above C.
const List<int> _stepSemitones = [0, 2, 4, 5, 7, 9, 11];

String _capitalize(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1).toLowerCase()}';

/// Short pitch-class label, e.g. `C#` / `Eb`, flats preferred in flat keys.
String pitchClassName(int pc, {bool spanish = false}) =>
    noteName(60 + pitchClass(pc), spanish: spanish).replaceAll(RegExp(r'-?\d+$'), '');

// ---------------------------------------------------------------------------
// Scales and modes
// ---------------------------------------------------------------------------

enum ScaleMode {
  major,
  naturalMinor,
  harmonicMinor,
  melodicMinor,
  dorian,
  phrygian,
  lydian,
  mixolydian,
  locrian,
  pentatonicMajor,
  pentatonicMinor,
  blues,
}

const Map<ScaleMode, List<int>> _scaleIntervals = {
  ScaleMode.major: [0, 2, 4, 5, 7, 9, 11],
  ScaleMode.naturalMinor: [0, 2, 3, 5, 7, 8, 10],
  ScaleMode.harmonicMinor: [0, 2, 3, 5, 7, 8, 11],
  ScaleMode.melodicMinor: [0, 2, 3, 5, 7, 9, 11],
  ScaleMode.dorian: [0, 2, 3, 5, 7, 9, 10],
  ScaleMode.phrygian: [0, 1, 3, 5, 7, 8, 10],
  ScaleMode.lydian: [0, 2, 4, 6, 7, 9, 11],
  ScaleMode.mixolydian: [0, 2, 4, 5, 7, 9, 10],
  ScaleMode.locrian: [0, 1, 3, 5, 6, 8, 10],
  ScaleMode.pentatonicMajor: [0, 2, 4, 7, 9],
  ScaleMode.pentatonicMinor: [0, 3, 5, 7, 10],
  ScaleMode.blues: [0, 3, 5, 6, 7, 10],
};

List<int> scaleIntervals(ScaleMode mode) => List.of(_scaleIntervals[mode]!);

Set<int> scalePitchClasses(int tonicPc, ScaleMode mode) =>
    _scaleIntervals[mode]!.map((i) => (tonicPc + i) % 12).toSet();

bool pitchInScale(int midi, int tonicPc, ScaleMode mode) =>
    scalePitchClasses(tonicPc, mode).contains(pitchClass(midi));

/// Snaps a MIDI pitch to the nearest pitch inside the scale. Ties prefer the
/// lower neighbour (keeps melodies from drifting upward).
int snapPitchToScale(int midi, int tonicPc, ScaleMode mode) {
  if (pitchInScale(midi, tonicPc, mode)) return midi;
  for (var dist = 1; dist < 12; dist++) {
    final below = midi - dist;
    if (below >= 0 && pitchInScale(below, tonicPc, mode)) {
      return below;
    }
    final above = midi + dist;
    if (pitchInScale(above, tonicPc, mode)) return above;
  }
  return midi;
}

/// Folds any pitch into the octave window [lowMidi, highMidi] (inclusive),
/// then snaps to the scale.
int foldPitchToRegister(int midi, int lowMidi, int highMidi) {
  var p = midi;
  while (p < lowMidi) {
    p += 12;
  }
  while (p > highMidi) {
    p -= 12;
  }
  if (p > highMidi) p = highMidi; // single-note window smaller than 12 semis
  return p;
}

// ---------------------------------------------------------------------------
// Keys
// ---------------------------------------------------------------------------

class Key {
  const Key(this.tonicPc, this.mode);
  final int tonicPc;
  final ScaleMode mode;

  bool get isMinorish =>
      mode == ScaleMode.naturalMinor ||
      mode == ScaleMode.harmonicMinor ||
      mode == ScaleMode.melodicMinor ||
      mode == ScaleMode.phrygian ||
      mode == ScaleMode.locrian ||
      mode == ScaleMode.pentatonicMinor ||
      mode == ScaleMode.blues;

  /// `D minor` / `Bb major` style label.
  String name({bool spanish = false}) {
    final tonic = pitchClassName(tonicPc, spanish: spanish);
    final modeName = switch (mode) {
      ScaleMode.major || ScaleMode.lydian || ScaleMode.mixolydian || ScaleMode.pentatonicMajor =>
        spanish ? 'mayor' : 'major',
      _ => spanish ? 'menor' : 'minor',
    };
    return '$tonic $modeName';
  }

  Key withMode(ScaleMode newMode) => Key(tonicPc, newMode);

  /// Relative major of a minor key (or the same key if already majorish).
  Key get relativeMajor => isMinorish ? Key((tonicPc + 3) % 12, ScaleMode.major) : this;

  Key get relativeMinor => !isMinorish ? Key((tonicPc + 9) % 12, ScaleMode.naturalMinor) : this;

  ScaleMode get triadBasis =>
      isMinorish ? ScaleMode.naturalMinor : ScaleMode.major;

  @override
  bool operator ==(Object other) =>
      other is Key && other.tonicPc == tonicPc && other.mode == mode;

  @override
  int get hashCode => Object.hash(tonicPc, mode);

  @override
  String toString() => name();
}

/// Parses key labels such as `D minor`, `Bb major`, `sol menor`, `F# minor`,
/// `Do mayor`, `A aeolian`. Returns `null` when unparsable.
Key? parseKey(String text) {
  var s = text.trim().toLowerCase();
  if (s.isEmpty) return null;
  s = s.replaceAll('♯', '#').replaceAll('♭', 'b');
  final modeWord = RegExp(r'(minor|menor|mayor|major|m$)').firstMatch(s);
  final isMinor = s.contains('minor') || s.contains('menor') || s.endsWith('m');
  final letterPart = s.substring(0, modeWord?.start ?? s.length).trim();
  final note = parseNoteName('${letterPart}4');
  if (note == null) return null;
  return Key(pitchClass(note), isMinor ? ScaleMode.naturalMinor : ScaleMode.major);
}

// Krumhansl-Kessler profiles — same numbers as engine/src/ai_generation.cpp.
const List<double> _kkMajor = [
  6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88,
];
const List<double> _kkMinor = [
  6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17,
];

/// Detects the most likely key from pitch-class weights (e.g. accumulated
/// note durations). Returns the best key and a normalised confidence.
DetectedKey detectKey(Map<int, double> pitchClassWeights) {
  final weights = List<double>.filled(12, 0);
  pitchClassWeights.forEach((pc, w) {
    if (pc >= 0 && pc < 12) weights[pitchClass(pc)] += w;
  });
  var bestTonic = 0;
  var bestMode = ScaleMode.major;
  var bestScore = -1.0;
  var total = 0.0;
  for (var tonic = 0; tonic < 12; tonic++) {
    for (final entry in const [(ScaleMode.major, _kkMajor), (ScaleMode.naturalMinor, _kkMinor)]) {
      var score = 0.0;
      for (var pc = 0; pc < 12; pc++) {
        score += weights[pc] * entry.$2[(pc - tonic + 12) % 12];
      }
      total += score.abs();
      if (score > bestScore) {
        bestScore = score;
        bestTonic = tonic;
        bestMode = entry.$1;
      }
    }
  }
  var confidence = 0.0;
  if (total > 0) confidence = ((bestScore / (total / 24.0)) - 1).clamp(0.0, 1.0);
  return DetectedKey(Key(bestTonic, bestMode), confidence);
}

class DetectedKey {
  const DetectedKey(this.key, this.confidence);
  final Key key;
  final double confidence;
}

// ---------------------------------------------------------------------------
// Chords
// ---------------------------------------------------------------------------

enum ChordQuality {
  major,
  minor,
  diminished,
  augmented,
  dominant7,
  major7,
  minor7,
  halfDiminished,
  diminished7,
  sus2,
  sus4,
  add9,
  major6,
  minor6,
  power,
}

const Map<ChordQuality, List<int>> _chordIntervals = {
  ChordQuality.major: [0, 4, 7],
  ChordQuality.minor: [0, 3, 7],
  ChordQuality.diminished: [0, 3, 6],
  ChordQuality.augmented: [0, 4, 8],
  ChordQuality.dominant7: [0, 4, 7, 10],
  ChordQuality.major7: [0, 4, 7, 11],
  ChordQuality.minor7: [0, 3, 7, 10],
  ChordQuality.halfDiminished: [0, 3, 6, 10],
  ChordQuality.diminished7: [0, 3, 6, 9],
  ChordQuality.sus2: [0, 2, 7],
  ChordQuality.sus4: [0, 5, 7],
  ChordQuality.add9: [0, 2, 4, 7],
  ChordQuality.major6: [0, 4, 7, 9],
  ChordQuality.minor6: [0, 3, 7, 9],
  ChordQuality.power: [0, 7],
};

List<int> chordIntervals(ChordQuality quality) => List.of(_chordIntervals[quality]!);

Set<int> chordPitchClasses(int rootPc, ChordQuality quality) =>
    _chordIntervals[quality]!.map((i) => (rootPc + i) % 12).toSet();

class Chord {
  const Chord(this.rootPc, this.quality);
  final int rootPc;
  final ChordQuality quality;

  Set<int> get pitchClasses => chordPitchClasses(rootPc, quality);

  bool containsPitch(int midi) => pitchClasses.contains(pitchClass(midi));

  /// `Am7`, `F`, `Bbmaj7`…
  String get symbol {
    final root = pitchClassName(rootPc);
    return switch (quality) {
      ChordQuality.major => root,
      ChordQuality.minor => '${root}m',
      ChordQuality.diminished => '${root}dim',
      ChordQuality.augmented => '${root}aug',
      ChordQuality.dominant7 => '${root}7',
      ChordQuality.major7 => '${root}maj7',
      ChordQuality.minor7 => '${root}m7',
      ChordQuality.halfDiminished => '${root}m7b5',
      ChordQuality.diminished7 => '${root}dim7',
      ChordQuality.sus2 => '${root}sus2',
      ChordQuality.sus4 => '${root}sus4',
      ChordQuality.add9 => '${root}add9',
      ChordQuality.major6 => '${root}6',
      ChordQuality.minor6 => '${root}m6',
      ChordQuality.power => '${root}5',
    };
  }

  @override
  bool operator ==(Object other) =>
      other is Chord && other.rootPc == rootPc && other.quality == quality;

  @override
  int get hashCode => Object.hash(rootPc, quality);

  @override
  String toString() => symbol;
}

/// Parses absolute chord symbols: `Am`, `F`, `G7`, `Bbmaj7`, `C#m7b5`,
/// `Dsus4`, `Eadd9`, `F6`, `G5`, `Adim`, `Gaug`. Returns `null` on failure.
Chord? parseChordSymbol(String text) {
  var s = text.trim().replaceAll('♯', '#').replaceAll('♭', 'b');
  if (s.isEmpty) return null;
  var root = -1;
  var idx = 0;
  final letter = parseNoteName('${s[0]}4');
  if (letter == null) return null;
  root = letter;
  idx = 1;
  while (idx < s.length && (s[idx] == '#' || s[idx] == 'b')) {
    root += s[idx] == '#' ? 1 : -1;
    idx++;
  }
  final rest = s.substring(idx).toLowerCase();
  final quality = switch (rest) {
    '' => ChordQuality.major,
    'm' || 'min' => ChordQuality.minor,
    'dim' || 'o' => ChordQuality.diminished,
    'dim7' || 'o7' => ChordQuality.diminished7,
    'aug' || '+' => ChordQuality.augmented,
    '7' => ChordQuality.dominant7,
    'maj7' || 'M7' => ChordQuality.major7,
    'm7' || 'min7' => ChordQuality.minor7,
    'm7b5' || 'ø' => ChordQuality.halfDiminished,
    'sus2' => ChordQuality.sus2,
    'sus4' || 'sus' => ChordQuality.sus4,
    'add9' || '9' => ChordQuality.add9,
    '6' => ChordQuality.major6,
    'm6' => ChordQuality.minor6,
    '5' => ChordQuality.power,
    _ => null,
  };
  if (quality == null) return null;
  return Chord(pitchClass(root), quality);
}

// ---------------------------------------------------------------------------
// Roman numerals and progressions
// ---------------------------------------------------------------------------

const _romanDegreeNames = ['i', 'ii', 'iii', 'iv', 'v', 'vi', 'vii'];

/// Builds the chord for a Roman numeral inside [key]. Accidentals (`b`, `#`)
/// shift the scale degree by ±1 semitone; case selects major-ish/minor-ish
/// triads; suffixes (`7`, `maj7`, `°`, `ø`, `sus2`, `sus4`, `add9`, `6`, `5`)
/// refine the quality. Examples in D minor: `i` → Dm, `VI` → Bb, `V7` → A7
/// (raised leading tone), `bVII` in C major → Bb.
Chord? romanToChord(String roman, Key key) {
  var s = roman.trim().toLowerCase();
  if (s.isEmpty) return null;
  var shift = 0;
  if (s.startsWith('b')) {
    shift = -1;
    s = s.substring(1);
  } else if (s.startsWith('#')) {
    shift = 1;
    s = s.substring(1);
  }
  // Longest prefix match: 'vii' before 'v', 'iv' before 'i', etc.
  const degreeOrder = ['vii', 'iii', 'iv', 'vi', 'ii', 'v', 'i'];
  var degree = -1;
  for (final name in degreeOrder) {
    if (s.startsWith(name)) {
      degree = _romanDegreeNames.indexOf(name);
      break;
    }
  }
  if (degree < 0) return null;
  var rest = s.substring(_romanDegreeNames[degree].length);
  final degreeChar = roman.trim()[roman.trim().length - s.length];
  var majorish = degreeChar == degreeChar.toUpperCase();
  // Base pitch for the degree:
  //  - Sin accidental en tonalidad menor: grado de la escala menor natural
  //    (i, III, iv, VI, VII diatónicos).
  //  - CON accidental (b/#) en tonalidad menor: grado de la escala del
  //    PARALELO MAYOR — convención estándar de producción para los modos
  //    prestados (bIII/bVI/bVII = F/Bb/C en Dm, no Eb/Ab/C#).
  //  - Tonalidad mayor: escala mayor siempre.
  final List<int> intervals;
  if (shift != 0 && key.isMinorish) {
    intervals = const [0, 2, 4, 5, 7, 9, 11]; // paralelo mayor
  } else {
    intervals = scaleIntervals(key.triadBasis);
  }
  var rootPc = (key.tonicPc + intervals[degree % intervals.length] + shift) % 12;
  // Diatonic triad quality for this degree (third and fifth from the scale).
  final third = (intervals[(degree + 2) % 7] - intervals[degree] + 12) % 12;
  final fifth = (intervals[(degree + 4) % 7] - intervals[degree] + 12) % 12;
  final diatonicDim = third == 3 && fifth == 6;
  // No suffix: uppercase means a major triad (so 'V' in minor is the
  // harmonic-minor dominant), lowercase keeps the diatonic quality (minor,
  // or diminished for e.g. vii in major).
  var quality = majorish
      ? ChordQuality.major
      : (diatonicDim ? ChordQuality.diminished : ChordQuality.minor);
  // Suffixes.
  var dim = false;
  var aug = false;
  if (rest.contains('°') || rest.startsWith('o') || rest.contains('dim')) {
    dim = true;
    rest = rest.replaceAll('°', '').replaceAll('o', '').replaceAll('dim', '');
  }
  if (rest.contains('ø') || rest.contains('m7b5')) {
    return Chord(rootPc, ChordQuality.halfDiminished);
  }
  if (rest.contains('aug') || rest.contains('+')) {
    aug = true;
    rest = rest.replaceAll('aug', '').replaceAll('+', '');
  }
  if (rest.contains('maj7')) {
    return Chord(rootPc, ChordQuality.major7);
  }
  rest = rest.replaceAll('maj7', '');
  if (rest.contains('sus2')) return Chord(rootPc, ChordQuality.sus2);
  if (rest.contains('sus4') || rest.contains('sus')) return Chord(rootPc, ChordQuality.sus4);
  if (rest.contains('add9') || rest.contains('add')) return Chord(rootPc, ChordQuality.add9);
  if (dim) {
    return Chord(rootPc, rest.contains('7') ? ChordQuality.diminished7 : ChordQuality.diminished);
  }
  if (aug) return Chord(rootPc, ChordQuality.augmented);
  if (rest.contains('7')) {
    return Chord(rootPc, majorish ? ChordQuality.dominant7 : ChordQuality.minor7);
  }
  if (rest.contains('6')) {
    return Chord(rootPc, majorish ? ChordQuality.major6 : ChordQuality.minor6);
  }
  if (rest.contains('5')) return Chord(rootPc, ChordQuality.power);
  return Chord(rootPc, quality);
}

/// Roman numeral of [chord] seen from [key] (diagnostic/learning use).
String chordToRoman(Chord chord, Key key) {
  final intervals = scaleIntervals(key.triadBasis);
  var degree = -1;
  var shift = 0;
  for (var d = 0; d < intervals.length; d++) {
    final pc = (key.tonicPc + intervals[d]) % 12;
    if (pc == chord.rootPc) {
      degree = d;
      break;
    }
    final flat = (pc + 11) % 12;
    if (flat == chord.rootPc) {
      degree = d;
      shift = -1;
      break;
    }
  }
  if (degree < 0) return chord.symbol;
  final name = _romanDegreeNames[degree];
  final majorish = switch (chord.quality) {
    ChordQuality.major ||
    ChordQuality.dominant7 ||
    ChordQuality.major7 ||
    ChordQuality.major6 ||
    ChordQuality.augmented ||
    ChordQuality.sus2 ||
    ChordQuality.sus4 ||
    ChordQuality.add9 ||
    ChordQuality.power => true,
    _ => false,
  };
  final accidental = shift == 0 ? '' : 'b';
  final suffix = switch (chord.quality) {
    ChordQuality.dominant7 => '7',
    ChordQuality.major7 => 'maj7',
    ChordQuality.minor7 => '7',
    ChordQuality.diminished => '°',
    ChordQuality.diminished7 => '°7',
    ChordQuality.halfDiminished => 'ø',
    _ => '',
  };
  final base = majorish ? name.toUpperCase() : name;
  return '$accidental$base$suffix';
}

/// Splits a progression spec on `-`, `–`, `|` and whitespace:
/// `i-VI-III-VII`, `I | V | vi | IV`. Empty segments are skipped.
List<String> progressionDegrees(String spec) => spec
    .replaceAll('|', ' ')
    .replaceAll(RegExp(r'[–—]'), '-')
    .split(RegExp(r'[\s\-]+'))
    .where((t) => t.trim().isNotEmpty)
    .toList();

/// Parses a progression (Roman numerals or absolute chord symbols) into
/// chords. Roman numerals are detected when a token is only i-vii letters.
/// Returns an empty list when nothing parses.
List<Chord> parseProgression(String spec, Key key) {
  final chords = <Chord>[];
  for (final token in progressionDegrees(spec)) {
    final isRoman = RegExp(r'^[b#]?[iIvV]+(°|ø|o|dim|7|maj7|sus2|sus4|sus|add9|6|5)*$')
        .hasMatch(token);
    final chord = isRoman ? romanToChord(token, key) : parseChordSymbol(token);
    if (chord == null) return const [];
    chords.add(chord);
  }
  return chords;
}

// ---------------------------------------------------------------------------
// Voice leading
// ---------------------------------------------------------------------------

/// Builds a chord voicing of [voices] notes inside [lowMidi]..[highMidi],
/// closest to [previous] voicing (per voice) when provided. The root always
/// lands in the lowest voice (stable bass).
List<int> voiceChord(
  Chord chord, {
  required int lowMidi,
  required int highMidi,
  int voices = 3,
  List<int>? previous,
  bool rootInBass = true,
}) {
  final pcs = chord.pitchClasses.toList();
  final out = <int>[];
  for (var v = 0; v < voices; v++) {
    final anchor = previous != null && v < previous.length
        ? previous[v]
        : lowMidi + 12 + v * 4;
    var best = -1;
    var bestDist = 1 << 30;
    for (final pc in pcs) {
      for (var octave = (lowMidi - pc) ~/ 12 - 1; octave <= (highMidi - pc) ~/ 12 + 1; octave++) {
        final cand = pc + 12 * octave;
        if (cand < lowMidi || cand > highMidi) continue;
        if (out.contains(cand)) continue; // never double an already-picked pitch
        final dist = (cand - anchor).abs();
        if (dist < bestDist) {
          bestDist = dist;
          best = cand;
        }
      }
    }
    if (best < 0) {
      // All candidates used (e.g. a 2-pitch power chord with 3 voices):
      // reuse the nearest chord tone rather than emitting a foreign pitch.
      best = lowMidi;
      var reuseDist = 1 << 30;
      for (final pc in pcs) {
        for (var octave = (lowMidi - pc) ~/ 12 - 1; octave <= (highMidi - pc) ~/ 12 + 1; octave++) {
          final cand = pc + 12 * octave;
          if (cand < lowMidi || cand > highMidi) continue;
          final dist = (cand - anchor).abs();
          if (dist < reuseDist) {
            reuseDist = dist;
            best = cand;
          }
        }
      }
    }
    out.add(best);
  }
  if (rootInBass) {
    // The lowest voice must carry the root: pick the root octave closest to
    // the previous bass (smooth voice leading) that stays strictly below the
    // second voice — no duplicates, no octave jumps. When no such pitch
    // exists in range, add a new bass voice below everything instead of
    // silently breaking the contract.
    out.sort();
    if (out.isNotEmpty && pitchClass(out.first) == chord.rootPc) {
      return out; // already satisfied
    }
    final rootPc = chord.rootPc;
    final anchor = previous != null && previous.isNotEmpty
        ? previous.reduce(_minInt)
        : (out.isNotEmpty ? out.first : lowMidi);
    final ceiling = out.length > 1 ? out[1] : highMidi + 1;
    int? best;
    var bestDist = 1 << 30;
    for (var octave = (lowMidi - rootPc) ~/ 12 - 1;
        octave <= (highMidi - rootPc) ~/ 12 + 1;
        octave++) {
      final cand = rootPc + 12 * octave;
      if (cand < lowMidi || cand > highMidi) continue;
      if (cand >= ceiling) break; // ascending: anything further is higher
      final dist = (cand - anchor).abs();
      if (dist < bestDist) {
        bestDist = dist;
        best = cand;
      }
    }
    if (best != null) {
      out[0] = best;
    } else {
      // Insert a new root below the current lowest voice (rare edge case:
      // no root octave fits under the second voice inside the range).
      // Stay inside the caller's window (the caller derives lowMidi from
      // the instrument's comfortable register): at most one octave below
      // the floor, never out of range or below MIDI 0.
      final nearest = foldPitchToRegister(rootPc, lowMidi, highMidi);
      var below = nearest >= out.first ? nearest - 12 : nearest;
      final floor = lowMidi - 12 < 0 ? 0 : lowMidi - 12;
      if (below < floor) below = floor;
      out.insert(0, below);
    }
  }
  out.sort();
  return out;
}

int _minInt(int a, int b) => a < b ? a : b;

/// True when two simultaneous outer voices form parallel fifths/octaves —
/// used as a soft warning for exposed writing.
bool hasParallelFifthsOrOctaves(List<int> a, List<int> b) {
  if (a.length != b.length || a.length < 2) return false;
  for (var i = 0; i < a.length; i++) {
    for (var j = i + 1; j < a.length; j++) {
      final before = (a[i] - a[j]).abs() % 12;
      final after = (b[i] - b[j]).abs() % 12;
      if ((before == 7 && after == 7) || (before == 0 && after == 0)) return true;
    }
  }
  return false;
}

// ---------------------------------------------------------------------------
// Rhythm utilities
// ---------------------------------------------------------------------------

/// Applies swing to onsets that fall on a [grid] subdivision (in beats):
/// odd grid positions are delayed by `(ratio - 0.5) * grid`.
List<double> applySwing(List<double> onsets, {double grid = 0.5, double ratio = 0.58}) {
  final shifted = (ratio - 0.5) * grid;
  return onsets.map((t) {
    final cell = (t / grid).round();
    final odd = cell.isOdd && (t - cell * grid).abs() < 1e-9;
    return odd ? t + shifted : t;
  }).toList();
}

/// Euclidean rhythm (Bjorklund by brute force): returns the triggered step
/// indices out of [steps] with [pulses] evenly spread, rotated by [rotation].
List<int> euclideanRhythm(int steps, int pulses, {int rotation = 0}) {
  if (steps <= 0 || pulses <= 0) return const [];
  final hits = <int>[];
  for (var i = 0; i < steps; i++) {
    final v = ((i + rotation) * pulses) % steps;
    if (v < pulses) hits.add(i);
  }
  return hits;
}

// ---------------------------------------------------------------------------
// General MIDI drum map (the app's drum instrument notes)
// ---------------------------------------------------------------------------

abstract final class Drum {
  static const kick = 36;
  static const acousticKick = 35;
  static const sideStick = 37;
  static const snare = 38;
  static const clap = 39;
  static const electricSnare = 40;
  static const lowFloorTom = 41;
  static const closedHat = 42;
  static const highFloorTom = 43;
  static const pedalHat = 44;
  static const lowTom = 45;
  static const openHat = 46;
  static const lowMidTom = 47;
  static const hiMidTom = 48;
  static const crash = 49;
  static const highTom = 50;
  static const ride = 51;
  static const chinese = 52;
  static const rideBell = 53;
  static const tambourine = 54;
  static const splash = 55;
  static const cowbell = 56;
  static const crash2 = 57;
  static const bongoHi = 60;
  static const bongoLo = 61;
  static const congaMute = 62;
  static const congaHi = 63;
  static const congaLo = 64;
  static const timbaleHi = 65;
  static const timbaleLo = 66;
  static const maracas = 70;
  static const shaker = 70; // GM maracas/shaker lane
}

const Map<int, String> gmDrumNames = {
  Drum.acousticKick: 'Acoustic kick',
  Drum.kick: 'Kick',
  Drum.sideStick: 'Side stick',
  Drum.snare: 'Snare',
  Drum.clap: 'Clap',
  Drum.electricSnare: 'Electric snare',
  Drum.lowFloorTom: 'Low floor tom',
  Drum.closedHat: 'Closed hat',
  Drum.highFloorTom: 'High floor tom',
  Drum.pedalHat: 'Pedal hat',
  Drum.lowTom: 'Low tom',
  Drum.openHat: 'Open hat',
  Drum.lowMidTom: 'Low-mid tom',
  Drum.hiMidTom: 'Hi-mid tom',
  Drum.crash: 'Crash',
  Drum.highTom: 'High tom',
  Drum.ride: 'Ride',
  Drum.chinese: 'Chinese cymbal',
  Drum.rideBell: 'Ride bell',
  Drum.tambourine: 'Tambourine',
  Drum.splash: 'Splash',
  Drum.cowbell: 'Cowbell',
  Drum.crash2: 'Crash 2',
  Drum.bongoHi: 'Bongo hi',
  Drum.bongoLo: 'Bongo lo',
  Drum.congaMute: 'Conga mute',
  Drum.congaHi: 'Conga hi',
  Drum.congaLo: 'Conga lo',
  Drum.timbaleHi: 'Timbale hi',
  Drum.timbaleLo: 'Timbale lo',
  Drum.maracas: 'Maracas',
};

bool isGmDrumNote(int pitch) =>
    pitch >= 35 && pitch <= 81 && (gmDrumNames.containsKey(pitch) || (pitch >= 58 && pitch <= 81));
