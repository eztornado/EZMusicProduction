// Internal reference corpus: twelve fully-arranged internal songs (one per
// style) that the brain uses as inspiration. Each entry is a complete
// arrangement descriptor — form, harmonic plan, grooves, tempo, key and mood
// tags — curated by hand so the corpus is broader than one generator run.
//
// Retrieval feeds these into the planner: a prompt that resembles an entry
// inherits its arrangement DNA instead of rolling dice.
library;

import '../knowledge/styles.dart';
import '../knowledge/theory.dart';

class CorpusEntry {
  const CorpusEntry({
    required this.id,
    required this.title,
    required this.styleId,
    required this.tempoBpm,
    required this.tonicPc,
    required this.isMinor,
    required this.formId,
    required this.progressionRoman,
    required this.drumPatternIds,
    required this.moodTags,
    required this.description,
    this.energy = 0,
  });

  final String id;
  final String title;
  final String styleId;
  final double tempoBpm;
  final int tonicPc;
  final bool isMinor;
  final String formId;
  final String progressionRoman;
  final List<String> drumPatternIds;
  final List<String> moodTags; // dark, happy, chill, epic, dance, romantic…
  final String description;
  final double energy; // -1..1

  Key get key => Key(tonicPc, isMinor ? ScaleMode.naturalMinor : ScaleMode.major);

  StyleDef? get style => styleById(styleId);

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'styleId': styleId,
        'tempoBpm': tempoBpm,
        'tonicPc': tonicPc,
        'isMinor': isMinor,
        'formId': formId,
        'progressionRoman': progressionRoman,
        'drumPatternIds': drumPatternIds,
        'moodTags': moodTags,
        'description': description,
        'energy': energy,
      };

  static CorpusEntry fromJson(Map<String, dynamic> json) => CorpusEntry(
        id: json['id'] as String,
        title: json['title'] as String,
        styleId: json['styleId'] as String,
        tempoBpm: (json['tempoBpm'] as num).toDouble(),
        tonicPc: json['tonicPc'] as int,
        isMinor: json['isMinor'] as bool,
        formId: json['formId'] as String,
        progressionRoman: json['progressionRoman'] as String,
        drumPatternIds: (json['drumPatternIds'] as List).map((e) => '$e').toList(),
        moodTags: (json['moodTags'] as List).map((e) => '$e').toList(),
        description: json['description'] as String,
        energy: (json['energy'] as num?)?.toDouble() ?? 0,
      );
}

/// The seed corpus — deliberately varied: different forms, progressions and
/// moods than the style defaults, so retrieval genuinely changes outcomes.
const List<CorpusEntry> seedCorpus = [
  CorpusEntry(
    id: 'pop-midnight-drive',
    title: 'Midnight Drive',
    styleId: 'pop',
    tempoBpm: 112,
    tonicPc: 4,
    isMinor: false,
    formId: 'pop_radio',
    progressionRoman: 'vi-IV-I-V',
    drumPatternIds: ['pop_backbeat', 'pop_four_light'],
    moodTags: ['nocturnal', 'romantic', 'driving'],
    description: 'Coro entra tras 12 compases; bajo en corcheas con pickups de quinta; '
        'sintetizador de arpegio solo en el segundo coro.',
    energy: 0.3,
  ),
  CorpusEntry(
    id: 'pop-golden-hour',
    title: 'Golden Hour',
    styleId: 'pop',
    tempoBpm: 100,
    tonicPc: 9,
    isMinor: true,
    formId: 'pop_short',
    progressionRoman: 'I-V-vi-IV',
    drumPatternIds: ['pop_half'],
    moodTags: ['warm', 'nostalgic', 'chill'],
    description: 'Estrofa medio tiempo solo con piano y batería ligera; el coro abre '
        'con toda la banda y coros apilados.',
    energy: -0.1,
  ),
  CorpusEntry(
    id: 'rock-broken-radio',
    title: 'Broken Radio',
    styleId: 'rock',
    tempoBpm: 132,
    tonicPc: 2,
    isMinor: true,
    formId: 'rock_band',
    progressionRoman: 'i-bVI-bIII-bVII',
    drumPatternIds: ['rock_backbeat', 'rock_pounding'],
    moodTags: ['dark', 'angry', 'driving'],
    description: 'Riffs de power chords en estrofas, octavas en el solo; la batería '
        'duplica el kick en el último coro.',
    energy: 0.4,
  ),
  CorpusEntry(
    id: 'rock-open-road',
    title: 'Open Road',
    styleId: 'rock',
    tempoBpm: 118,
    tonicPc: 7,
    isMinor: false,
    formId: 'rock_band',
    progressionRoman: 'I-bVII-IV-I',
    drumPatternIds: ['rock_backbeat', 'rock_half'],
    moodTags: ['free', 'uplifting', 'driving'],
    description: 'Mixolidio clásico; estrofas con hat abierto en contratiempo; '
        'clímax con half-time y crash largo.',
    energy: 0.5,
  ),
  CorpusEntry(
    id: 'edm-neon-cascade',
    title: 'Neon Cascade',
    styleId: 'edm',
    tempoBpm: 126,
    tonicPc: 9,
    isMinor: true,
    formId: 'edm_club',
    progressionRoman: 'i-VI-III-VII',
    drumPatternIds: ['house_four', 'edm_build', 'edm_drop'],
    moodTags: ['dance', 'bright', 'festival'],
    description: 'Build con snare roll de 8 compases y riser; el drop deja sitio '
        '(sin hats cerrados) para el sub; arpegio de 16ths como gancho.',
    energy: 0.7,
  ),
  CorpusEntry(
    id: 'edm-deep-water',
    title: 'Deep Water',
    styleId: 'edm',
    tempoBpm: 122,
    tonicPc: 2,
    isMinor: true,
    formId: 'edm_radio',
    progressionRoman: 'i-iv-VI-V',
    drumPatternIds: ['house_four', 'edm_drop'],
    moodTags: ['deep', 'hypnotic', 'night'],
    description: 'Progresión Dm menor profunda; bajo offbeat con notas largas; '
        'pads con filtro que se abre en el breakdown.',
    energy: 0.2,
  ),
  CorpusEntry(
    id: 'trap-shadow-work',
    title: 'Shadow Work',
    styleId: 'trap',
    tempoBpm: 142,
    tonicPc: 9,
    isMinor: true,
    formId: 'trap_song',
    progressionRoman: 'i-bIII-VII',
    drumPatternIds: ['trap_triplets', 'trap_rolling'],
    moodTags: ['dark', 'moody', 'hard'],
    description: '808 desliza entre tónica y bIII; hats en tresillos con rolls de '
        '16ths al final de cada hook; melodía de campana espaciada.',
    energy: -0.3,
  ),
  CorpusEntry(
    id: 'trap-glass-city',
    title: 'Glass City',
    styleId: 'trap',
    tempoBpm: 150,
    tonicPc: 4,
    isMinor: true,
    formId: 'trap_song',
    progressionRoman: 'i-VI',
    drumPatternIds: ['trap_basic', 'trap_rolling'],
    moodTags: ['cold', 'futuristic', 'hard'],
    description: 'Loop de dos acordes hipnótico; el hook sube el arpegio una octava; '
        'verse deja solo 808 y hats.',
    energy: 0.1,
  ),
  CorpusEntry(
    id: 'reggaeton-playa-noche',
    title: 'Playa Noche',
    styleId: 'reggaeton',
    tempoBpm: 92,
    tonicPc: 9,
    isMinor: true,
    formId: 'reggaeton_radio',
    progressionRoman: 'i-VI-III-VII',
    drumPatternIds: ['dembow'],
    moodTags: ['summer', 'dance', 'romantic'],
    description: 'Dembow clásico sin variaciones en el verso; el coro añade maracas '
        'y sube el pad; melodía con chiamadas cortas.',
    energy: 0.4,
  ),
  CorpusEntry(
    id: 'reggaeton-fuego-lento',
    title: 'Fuego Lento',
    styleId: 'reggaeton',
    tempoBpm: 96,
    tonicPc: 2,
    isMinor: true,
    formId: 'reggaeton_radio',
    progressionRoman: 'i-bVII-bVI-V',
    drumPatternIds: ['dembow_fat'],
    moodTags: ['sensual', 'dark', 'dance'],
    description: 'Andalusí descendente; stabs rítmicos de piano eléctrico; el puente '
        'se queda a capella con dembow.',
    energy: 0.2,
  ),
  CorpusEntry(
    id: 'lofi-rainy-window',
    title: 'Rainy Window',
    styleId: 'lofi',
    tempoBpm: 76,
    tonicPc: 0,
    isMinor: false,
    formId: 'lofi_loop',
    progressionRoman: 'Imaj7-vi7-ii7-V7',
    drumPatternIds: ['lofi_boombap'],
    moodTags: ['chill', 'rainy', 'cozy'],
    description: 'Anatole relajado con séptimas; rhodes con swing medio; textura de '
        'lluvia y vinilo por encima.',
    energy: -0.4,
  ),
  CorpusEntry(
    id: 'lofi-late-cafe',
    title: 'Late Café',
    styleId: 'lofi',
    tempoBpm: 82,
    tonicPc: 7,
    isMinor: false,
    formId: 'lofi_loop',
    progressionRoman: 'ii7-V7-Imaj7-vi7',
    drumPatternIds: ['lofi_lazy'],
    moodTags: ['chill', 'warm', 'night'],
    description: 'G major; contratiempo de guitarra limpia; melodía de flauta tímida '
        'solo en el segundo tema.',
    energy: -0.2,
  ),
  CorpusEntry(
    id: 'rnb-silk-slow',
    title: 'Silk Slow',
    styleId: 'rnb',
    tempoBpm: 84,
    tonicPc: 9,
    isMinor: true,
    formId: 'rnb_slow',
    progressionRoman: 'i7-bVII7-bVImaj7-V7',
    drumPatternIds: ['rnb_laid'],
    moodTags: ['sensual', 'smooth', 'night'],
    description: 'Acordes con séptima y novena; bajo sincopado detrás del beat; '
        'voces de pad responden a la melodía.',
    energy: -0.1,
  ),
  CorpusEntry(
    id: 'folk-cedar-lines',
    title: 'Cedar Lines',
    styleId: 'folk',
    tempoBpm: 96,
    tonicPc: 4,
    isMinor: false,
    formId: 'folk_song',
    progressionRoman: 'I-V-vi-IV',
    drumPatternIds: ['folk_light'],
    moodTags: ['warm', 'honest', 'calm'],
    description: 'Guitarra acústica punteada en estrofas, rasgueada en coros; '
        'strings entran solo en el último coro.',
    energy: 0.1,
  ),
  CorpusEntry(
    id: 'cinematic-last-light',
    title: 'Last Light',
    styleId: 'cinematic',
    tempoBpm: 72,
    tonicPc: 2,
    isMinor: true,
    formId: 'cue_arc',
    progressionRoman: 'i-bVI-bIII-bVII',
    drumPatternIds: ['cine_pulse', 'cine_hits'],
    moodTags: ['epic', 'emotional', 'dark'],
    description: 'D menor; cuerdas largas suben por registro en el desarrollo; '
        'metales y timbales entran en el clímax con redención a bVII.',
    energy: 0.6,
  ),
  CorpusEntry(
    id: 'cinematic-first-snow',
    title: 'First Snow',
    styleId: 'cinematic',
    tempoBpm: 66,
    tonicPc: 0,
    isMinor: false,
    formId: 'cue_short',
    progressionRoman: 'I-V-vi-IV',
    drumPatternIds: ['folk_none'],
    moodTags: ['tender', 'hopeful', 'calm'],
    description: 'Piano solo con celesta; sin percusión; crescendo lento hacia el '
        'clímax con cuerdas suaves y coda íntima.',
    energy: -0.2,
  ),
  CorpusEntry(
    id: 'latin-callejera',
    title: 'Callejera',
    styleId: 'latin',
    tempoBpm: 98,
    tonicPc: 9,
    isMinor: true,
    formId: 'latin_groove',
    progressionRoman: 'i-iv-V7-i',
    drumPatternIds: ['salsa_tumbao'],
    moodTags: ['dance', 'street', 'hot'],
    description: 'Menor con dominante; montuno de piano en 3-2; metales de respuesta '
        'en mambos de 2 compases.',
    energy: 0.6,
  ),
  CorpusEntry(
    id: 'funk-superslide',
    title: 'Superslide',
    styleId: 'funk',
    tempoBpm: 104,
    tonicPc: 2,
    isMinor: false,
    formId: 'funk_vamp',
    progressionRoman: 'I7-IV7',
    drumPatternIds: ['funk_main', 'funk_ghost'],
    moodTags: ['groovy', 'playful', 'hot'],
    description: 'Vamp de dos acordes; bajo sincopado de 16ths con octavas; guitarra '
        'chicken-pick en contratiempos.',
    energy: 0.5,
  ),
  CorpusEntry(
    id: 'synthwave-nightline',
    title: 'Nightline',
    styleId: 'synthwave',
    tempoBpm: 98,
    tonicPc: 9,
    isMinor: true,
    formId: 'synth_outrun',
    progressionRoman: 'i-VI-III-VII',
    drumPatternIds: ['synth_gated', 'synth_drive'],
    moodTags: ['retro', 'night', 'driving'],
    description: 'Arpegio de 16ths como motor permanente; snare gated con reverb '
        'larga; el clímax abre el filtro del pad.',
    energy: 0.5,
  ),
];

CorpusEntry? retrieveById(String id) {
  for (final entry in seedCorpus) {
    if (entry.id == id) return entry;
  }
  return null;
}

/// A query for corpus retrieval.
class CorpusQuery {
  const CorpusQuery({
    this.styleId,
    this.tempoBpm,
    this.isMinor,
    this.moodTags = const [],
    this.energy,
  });

  final String? styleId;
  final double? tempoBpm;
  final bool? isMinor;
  final List<String> moodTags;
  final double? energy;
}

class CorpusMatch {
  const CorpusMatch(this.entry, this.score);
  final CorpusEntry entry;
  final double score;
}

/// Ranks the corpus against a query. Style dominates; then tempo, mode,
/// energy and mood overlaps.
List<CorpusMatch> retrieveFromCorpus(CorpusQuery query, {int limit = 3}) {
  final matches = <CorpusMatch>[];
  for (final entry in seedCorpus) {
    if (query.styleId != null && entry.styleId != query.styleId) continue;
    var score = 1.0;
    if (query.tempoBpm != null) {
      final distance = (entry.tempoBpm - query.tempoBpm!).abs();
      score += (1.0 - distance.clamp(0, 40) / 40) * 0.6;
    }
    if (query.isMinor != null && query.isMinor == entry.isMinor) score += 0.5;
    if (query.energy != null) {
      score += (1.0 - (entry.energy - query.energy!).abs().clamp(0, 2) / 2) * 0.4;
    }
    var moodHits = 0;
    for (final tag in query.moodTags) {
      if (entry.moodTags.contains(tag)) moodHits++;
    }
    score += moodHits * 0.3;
    matches.add(CorpusMatch(entry, score));
  }
  matches.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : a.entry.id.compareTo(b.entry.id);
  });
  return matches.take(limit).toList();
}
