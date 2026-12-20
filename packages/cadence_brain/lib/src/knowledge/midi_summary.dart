// Lectura de MIDI real para la investigación del agente.
//
// La investigación web (MuseScore/Hooktheory) da metadatos y acordes en
// texto, pero NO notas: MuseScore renderiza por JS tras Cloudflare y
// Hooktheory publica la línea de acordes como texto plano. El único formato
// con las notas exactas, abierto y descargable es el MIDI estándar (SMF).
// Este parser extrae de un .mid: tempo, compás, tonalidad, pistas, línea de
// acordes por compás y el MOTIVO melódico en grados de escala + ritmo —
// el mismo formato que compose espera en `melody` — para que el agente
// componga con el ADN real de la referencia en vez de inventarlo.
library;

import 'dart:convert';
import 'dart:typed_data';

const List<String> _pcNames = [
  'C',
  'C#',
  'D',
  'Eb',
  'E',
  'F',
  'F#',
  'G',
  'Ab',
  'A',
  'Bb',
  'B',
];
const List<int> _majorScale = [0, 2, 4, 5, 7, 9, 11];
const List<int> _minorScale = [0, 2, 3, 5, 7, 8, 10];

class MidiNoteSummary {
  MidiNoteSummary({
    required this.beat,
    required this.midi,
    required this.durationBeats,
  });
  final double beat;
  final int midi;
  final double durationBeats;
}

class MidiTrackSummary {
  MidiTrackSummary({
    required this.index,
    required this.name,
    required this.channel,
    required this.program,
    required this.noteCount,
    required this.minPitch,
    required this.maxPitch,
    required this.medianPitch,
  });
  final int index;
  final String name;
  final int channel;
  final int program;
  final int noteCount;
  final int minPitch;
  final int maxPitch;
  final double medianPitch;
}

/// Resumen legible por el LLM de un archivo MIDI estándar (SMF 0/1).
class MidiSummary {
  MidiSummary({
    this.ok = false,
    this.error = '',
    this.tempoBpm = 0,
    this.timeSignature = '',
    this.keySignature = '',
    this.keyGuess = '',
    this.tonicPc = 0,
    this.minor = false,
    this.bars = 0,
    this.totalNotes = 0,
    this.tracks = const [],
    this.melodyTrack = -1,
    this.melody = const [],
    this.motifDegrees = const [],
    this.motifRhythm = const [],
    this.chordBars = const [],
  });

  final bool ok;
  final String error;
  final double tempoBpm;
  final String timeSignature;
  final String keySignature; // del meta FF 59, si viene
  final String keyGuess; // estimado por histograma si no hay meta
  final int tonicPc;
  final bool minor;
  final int bars;
  final int totalNotes;
  final List<MidiTrackSummary> tracks;
  final int melodyTrack;
  final List<MidiNoteSummary> melody;
  final List<int> motifDegrees;
  final List<double> motifRhythm;
  final List<String> chordBars;

  /// JSON compacto para el contexto del agente.
  Map<String, dynamic> toJson() => {
    'ok': ok,
    if (error.isNotEmpty) 'error': error,
    if (ok) ...{
      'tempo_bpm': (tempoBpm * 10).round() / 10,
      if (timeSignature.isNotEmpty) 'compas': timeSignature,
      if (keySignature.isNotEmpty) 'armadura': keySignature,
      'tonalidad': keySignature.isNotEmpty ? keySignature : keyGuess,
      'tonic_pc': tonicPc,
      'modo': minor ? 'menor' : 'mayor',
      'compases': bars,
      'notas': totalNotes,
      'pistas': tracks.map((t) => t.toJson()).toList(),
      if (melodyTrack >= 0) 'pista_melodia': melodyTrack,
      'melodia': [
        for (final n in melody) [n.beat, n.midi, n.durationBeats],
      ],
      // Grados de escala relativos a la tónica (0 = tónica, 7 = tónica
      // +octava): pasan DIRECTOS a compose.melody.motivo.
      'motivo': motifDegrees,
      'ritmo': motifRhythm,
      'acordes_por_compas': chordBars,
    },
  };

  String toJsonString() => jsonEncode(toJson());
}

extension on MidiTrackSummary {
  Map<String, dynamic> toJson() => {
    'i': index,
    if (name.isNotEmpty) 'nombre': name,
    'canal': channel,
    if (program >= 0) 'programa': program,
    'notas': noteCount,
    'rango': '$minPitch-$maxPitch',
    'mediana': medianPitch.round(),
  };
}

class _RawNote {
  _RawNote(this.track, this.channel, this.pitch, this.velocity, this.startTick);
  final int track;
  final int channel;
  final int pitch;
  final int velocity;
  final int startTick;
  int endTick = 0;
}

/// Analiza un archivo MIDI y devuelve el resumen para el agente.
MidiSummary summarizeMidi(List<int> bytes) {
  final r = _Reader(_asBytes(bytes));
  try {
    if (bytes.length < 14 || r.u32() != 0x4D546864) {
      return MidiSummary(error: 'no es un MIDI válido (falta MThd)');
    }
    r.u32(); // header length
    r.u16(); // format
    final ntrks = r.u16();
    final division = r.u16();
    final tpq = (division & 0x8000) != 0 || division == 0 ? 480 : division;

    final tempos = <int>[]; // µs por negra
    var timeSignature = '';
    var keySignature = '';
    final notes = <_RawNote>[];
    final trackInfos = <(int, String)>[]; // (index, name)
    final programs = <int, int>{}; // track → último program change
    final channels = <int, int>{};

    for (var ti = 0; ti < ntrks && !r.eof; ti++) {
      if (r.remaining < 8) break;
      final chunkId = r.u32();
      final chunkLen = r.u32();
      // ignore: avoid_print
      print(
        '[dbg] ti=$ti chunk=${chunkId.toRadixString(16)} len=$chunkLen eof=${r.eof}',
      );
      final end = r.offset + chunkLen;
      if (chunkId != 0x4D54726B) {
        // MTrk
        r.skip(chunkLen);
        continue;
      }
      var tick = 0;
      int running = 0;
      var name = '';
      final pending = <int, _RawNote>{}; // (channel<<8|pitch) → note
      while (r.offset < end) {
        tick += r.vlv();
        final first = r.u8();
        int status;
        if (first & 0x80 != 0) {
          status = first;
          if (first < 0xF0) running = first;
        } else {
          r.back();
          if (running == 0) {
            r.offset = end; // estado corrupto: abandona ALINEADO al chunk
            break;
          }
          status = running;
        }
        if (status == 0xFF) {
          final type = r.u8();
          final len = r.vlv();
          switch (type) {
            case 0x51:
              if (len >= 3) tempos.add((r.u8() << 16) | (r.u8() << 8) | r.u8());
            case 0x58:
              if (len >= 2) {
                final num = r.u8();
                final den = 1 << r.u8();
                r.skip(len - 2);
                timeSignature = '$num/$den';
              }
            case 0x59:
              if (len >= 2) {
                final sf = r.u8();
                final mi = r.u8();
                r.skip(len - 2);
                keySignature = _keySigName(sf.toSigned(8), mi != 0);
                // (nombre completo, p. ej. «Ab minor»)
              }
            case 0x03:
              name = latin1.decode(r.bytes(len), allowInvalid: true).trim();
            default:
              r.skip(len);
          }
          if (type == 0x2F) break; // end of track
        } else if (status == 0xF0 || status == 0xF7) {
          r.skip(r.vlv());
        } else {
          final kind = status & 0xF0;
          final channel = status & 0x0F;
          switch (kind) {
            case 0x90:
              final pitch = r.u8();
              final vel = r.u8();
              final key = (channel << 8) | pitch;
              if (vel == 0) {
                _closeNote(pending, key, tick, notes);
              } else {
                // Note-on repetido sin off: cierra el anterior aquí.
                _closeNote(pending, key, tick, notes);
                pending[key] = _RawNote(ti, channel, pitch, vel, tick);
              }
              channels[channel] = (channels[channel] ?? 0) + 1;
            case 0x80:
              final pitch = r.u8();
              r.u8();
              _closeNote(pending, (channel << 8) | pitch, tick, notes);
            case 0xC0:
              programs[trackInfos.length] = r.u8();
            case 0xA0:
              r.skip(2);
            case 0xB0:
              r.skip(2);
            case 0xE0:
              r.skip(2);
            case 0xD0:
              r.skip(1);
            default:
              r.offset = end; // estado corrupto: abandona el track
          }
        }
      }
      for (final key in pending.keys.toList()) {
        _closeNote(pending, key, tick, notes);
      }
      trackInfos.add((trackInfos.length, name));
      // ignore: avoid_print
      print('[dbg] fin track $ti offset=${r.offset} notas=${notes.length}');
    }

    if (notes.isEmpty) return MidiSummary(error: 'el MIDI no tiene notas');

    // Los tracks reales se numeran por aparición; reasigna índices.
    final byTrack = <int, List<_RawNote>>{};
    for (final n in notes) {
      (byTrack[n.track] ??= []).add(n);
    }

    // Tempo: el primero si hay varios (el segundo suele ser un cambio de
    // sección); ninguno → 120.
    final tempoBpm = tempos.isNotEmpty ? (60000000.0 / tempos.first) : 120.0;

    // ---------- tonalidad ----------
    int tonicPc = 0;
    var minor = false;
    final histogram = List<double>.filled(12, 0);
    for (final n in notes) {
      histogram[n.pitch % 12] += (n.endTick - n.startTick) * n.velocity / 128.0;
    }
    if (keySignature.isNotEmpty) {
      final meta = _keySigFromName(keySignature);
      tonicPc = meta.$1;
      minor = meta.$2;
    } else {
      final guess = _guessKey(histogram);
      tonicPc = guess.$1;
      minor = guess.$2;
      keySignature = '';
    }
    final keyGuess = '${_pcNames[tonicPc]} ${minor ? 'minor' : 'major'}';

    var totalBeats = 0.0;
    for (final n in notes) {
      final beats = n.endTick / tpq;
      if (beats > totalBeats) totalBeats = beats;
    }
    final beatsPerBar =
        timeSignature.isEmpty
            ? 4.0
            : double.tryParse(timeSignature.split('/').first) ?? 4.0;
    final bars = (totalBeats / beatsPerBar).ceil();

    // ---------- pistas ----------
    final trackSummaries = <MidiTrackSummary>[];
    for (final ti in byTrack.keys.toList()..sort()) {
      final list =
          byTrack[ti]!..sort((a, b) => a.startTick.compareTo(b.startTick));
      final pitches = list.map((n) => n.pitch).toList()..sort();
      trackSummaries.add(
        MidiTrackSummary(
          index: ti,
          name: ti < trackInfos.length ? trackInfos[ti].$2 : '',
          channel: list.first.channel,
          program: programs[ti] ?? -1,
          noteCount: list.length,
          minPitch: pitches.first,
          maxPitch: pitches.last,
          medianPitch: pitches[pitches.length ~/ 2].toDouble(),
        ),
      );
    }

    // ---------- pista melódica + motivo ----------
    final melodyTracks =
        trackSummaries
            .where((t) => t.noteCount >= 8 && t.medianPitch >= 55)
            .toList()
          ..sort((a, b) => b.medianPitch.compareTo(a.medianPitch));
    final melodyTrack = melodyTracks.isEmpty ? -1 : melodyTracks.first.index;

    final melodyOut = <MidiNoteSummary>[];
    var motifDegrees = <int>[];
    var motifRhythm = <double>[];
    if (melodyTrack >= 0) {
      final list =
          byTrack[melodyTrack]!
            ..sort((a, b) => a.startTick.compareTo(b.startTick));
      for (final n in list.take(40)) {
        melodyOut.add(
          MidiNoteSummary(
            beat: (n.startTick / tpq * 4).round() / 4,
            midi: n.pitch,
            durationBeats: ((n.endTick - n.startTick) / tpq * 4).round() / 4,
          ),
        );
      }
      final motifNotes =
          melodyOut.where((n) => n.beat < 12).toList().take(14).toList();
      final intervals = minor ? _minorScale : _majorScale;
      final pitchesSorted = list.map((n) => n.pitch).toList()..sort();
      final median = pitchesSorted[pitchesSorted.length ~/ 2];
      var tonicPitch = median;
      while (tonicPitch % 12 != tonicPc) {
        tonicPitch--;
      }
      for (final n in motifNotes) {
        final diff = n.midi - tonicPitch;
        final octave = diff >= 0 ? diff ~/ 12 : (diff + 1) ~/ 12 - 1;
        var rem = diff - octave * 12;
        while (!intervals.contains(rem)) {
          rem--;
          if (rem < 0) break;
        }
        if (rem < 0) rem = 0;
        motifDegrees.add(octave * 7 + intervals.indexOf(rem));
        motifRhythm.add(_snapDuration(n.durationBeats));
      }
    }

    // ---------- acordes por compás ----------
    final chordBars = _chordLine(notes, tpq, beatsPerBar, bars, tonicPc);

    return MidiSummary(
      ok: true,
      tempoBpm: tempoBpm,
      timeSignature: timeSignature,
      keySignature: keySignature,
      keyGuess: keyGuess,
      tonicPc: tonicPc,
      minor: minor,
      bars: bars,
      totalNotes: notes.length,
      tracks: trackSummaries.take(8).toList(),
      melodyTrack: melodyTrack,
      melody: melodyOut,
      motifDegrees: motifDegrees,
      motifRhythm: motifRhythm,
      chordBars: chordBars,
    );
  } catch (e) {
    return MidiSummary(error: 'MIDI no legible: $e');
  }
}

void _closeNote(
  Map<int, _RawNote> pending,
  int key,
  int tick,
  List<_RawNote> out,
) {
  final note = pending.remove(key);
  if (note == null) return;
  note.endTick = tick > note.startTick ? tick : note.startTick + 1;
  out.add(note);
}

double _snapDuration(double beats) {
  const grid = [0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0];
  double best = grid.first;
  var bestDist = double.infinity;
  for (final g in grid) {
    final d = (beats - g).abs();
    if (d < bestDist) {
      bestDist = d;
      best = g;
    }
  }
  return best;
}

/// Línea de acordes (un símbolo por compás) ponderando las notas que SUENAN
/// en cada compás por duración y velocidad; el bajo inclina la fundamental.
List<String> _chordLine(
  List<_RawNote> notes,
  int tpq,
  double beatsPerBar,
  int bars,
  int tonicPc,
) {
  final out = <String>[];
  final limit = bars.clamp(1, 32);
  for (var bar = 0; bar < limit; bar++) {
    final barStart = (bar * beatsPerBar * tpq).round();
    final barEnd = ((bar + 1) * beatsPerBar * tpq).round();
    final weights = List<double>.filled(12, 0);
    var bassPc = -1;
    var bassPitch = 1 << 30;
    for (final n in notes) {
      final overlap =
          (n.endTick < barEnd ? n.endTick : barEnd) -
          (n.startTick > barStart ? n.startTick : barStart);
      if (overlap <= 0) continue;
      weights[n.pitch % 12] += overlap * n.velocity / 128.0;
      if (n.pitch < bassPitch) {
        bassPitch = n.pitch;
        bassPc = n.pitch % 12;
      }
    }
    final total = weights.fold(0.0, (a, b) => a + b);
    if (total <= 0) {
      out.add('.');
      continue;
    }
    final maxW = weights.fold(0.0, (a, b) => b > a ? b : a);
    // Candidatos: clases con peso relevante. La fundamental se elige por
    // verosimilitud (tercera/quinta encima + bajo + tónica), no por el peso
    // bruto: en una tríada las tres notas pesan igual.
    final candidates = <int>[
      for (var pc = 0; pc < 12; pc++)
        if (weights[pc] >= maxW * 0.5) pc,
    ];
    var root = candidates.first;
    var bestScore = -1.0;
    for (final cand in candidates) {
      final third =
          (weights[(cand + 3) % 12] >= maxW * 0.2 ? 1.0 : 0.0) +
          (weights[(cand + 4) % 12] >= maxW * 0.2 ? 1.0 : 0.0);
      final fifth = weights[(cand + 7) % 12] >= maxW * 0.2 ? 1.0 : 0.0;
      final bassBonus = bassPc == cand ? 0.25 : 0.0;
      final tonicBonus = cand == tonicPc ? 0.1 : 0.0;
      final score =
          weights[cand] +
          maxW * (0.45 * third + 0.3 * fifth + bassBonus + tonicBonus);
      if (score > bestScore) {
        bestScore = score;
        root = cand;
      }
    }
    final rel = <int, double>{};
    for (var pc = 0; pc < 12; pc++) {
      if (weights[pc] > total * 0.12) {
        rel[(pc - root) % 12] = weights[pc];
      }
    }
    final hasMin3 = (rel[3] ?? 0) > 0;
    final hasMaj3 = (rel[4] ?? 0) > 0;
    final hasFifth = (rel[7] ?? 0) > 0;
    final hasFlat5 = (rel[6] ?? 0) > 0;
    String suffix;
    if (hasMin3 && hasFlat5) {
      suffix = 'dim';
    } else if (hasMin3) {
      suffix = 'm';
    } else if (hasMaj3) {
      suffix = '';
    } else if (hasFifth) {
      suffix = '5';
    } else {
      suffix = '';
    }
    var symbol = '${_pcNames[root]}$suffix';
    if (bassPc >= 0 && bassPc != root) symbol += '/${_pcNames[bassPc]}';
    out.add(symbol);
  }
  return out;
}

String _keySigName(int sf, bool minor) {
  const sharps = ['C', 'G', 'D', 'A', 'E', 'B', 'F#', 'C#'];
  const flats = ['C', 'F', 'Bb', 'Eb', 'Ab', 'Db', 'Gb', 'Cb'];
  final tonic = sf >= 0 ? sharps[sf.clamp(0, 7)] : flats[(-sf).clamp(0, 7)];
  return '$tonic ${minor ? 'minor' : 'major'}';
}

(int, bool) _keySigFromName(String name) {
  final pc = _pcNames.indexOf(name.split(' ').first);
  return (pc < 0 ? 0 : pc, name.endsWith('minor'));
}

/// Estimación tonal por histograma ponderado (perfil Krumhansl simplificado).
(int, bool) _guessKey(List<double> histogram) {
  const major = [
    6.35,
    2.23,
    3.48,
    2.33,
    4.38,
    4.09,
    2.52,
    5.19,
    2.39,
    3.66,
    2.29,
    2.88,
  ];
  const minor = [
    6.33,
    2.68,
    3.52,
    5.38,
    2.60,
    3.53,
    2.54,
    4.75,
    3.98,
    2.69,
    3.34,
    3.17,
  ];
  var best = 0.0;
  var bestPc = 0;
  var bestMinor = false;
  for (var mode = 0; mode < 2; mode++) {
    final profile = mode == 0 ? major : minor;
    for (var tonic = 0; tonic < 12; tonic++) {
      var score = 0.0;
      for (var pc = 0; pc < 12; pc++) {
        score += histogram[(pc + tonic) % 12] * profile[pc];
      }
      if (score > best) {
        best = score;
        bestPc = tonic;
        bestMinor = mode == 1;
      }
    }
  }
  return (bestPc, bestMinor);
}

class _Reader {
  _Reader(this.data);
  final Uint8List data;
  int offset = 0;

  bool get eof => offset >= data.length;
  int get remaining => data.length - offset;

  int u8() => data[offset++];

  int u16() => (u8() << 8) | u8();

  int u32() => (u8() << 24) | (u8() << 16) | (u8() << 8) | u8();

  void back() => offset--;

  void skip(int n) => offset += n;

  int vlv() {
    var value = 0;
    for (var i = 0; i < 4; i++) {
      final b = u8();
      value = (value << 7) | (b & 0x7F);
      if (b & 0x80 == 0) break;
    }
    return value;
  }

  Uint8List bytes(int n) {
    final end = (offset + n).clamp(0, data.length);
    final out = data.sublist(offset, end);
    offset = end;
    return out;
  }
}

Uint8List _asBytes(List<int> input) =>
    input is Uint8List ? input : Uint8List.fromList(input);
