import 'dart:convert';
import 'dart:typed_data';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

/// Construye un MIDI estándar en memoria: pista 0 con metas (tempo, compás,
/// armadura), pista 1 con acordes (tríadas + bajo) y pista 2 con melodía.
Uint8List buildTestMidi() {
  const tpq = 480;

  void vlq(BytesBuilder b, int value) {
    final bytes = <int>[value & 0x7F];
    var v = value >> 7;
    while (v > 0) {
      bytes.insert(0, 0x80 | (v & 0x7F));
      v >>= 7;
    }
    b.add(bytes);
  }

  void meta(BytesBuilder b, int type, List<int> data) {
    b.add([0xFF, type, data.length]);
    b.add(data);
  }

  Uint8List track(List<int> Function() build) {
    final body = BytesBuilder();
    body.add(build());
    body.add([0x00, 0xFF, 0x2F, 0x00]); // delta 0 + fin de pista
    final out = BytesBuilder();
    out.add(utf8.encode('MTrk'));
    out.add([
      (body.length >> 24) & 0xFF,
      (body.length >> 16) & 0xFF,
      (body.length >> 8) & 0xFF,
      body.length & 0xFF,
    ]);
    out.add(body.takeBytes());
    return out.takeBytes();
  }

  // Pista de metas: 120 BPM, 4/4, Do mayor.
  final metas = track(() {
    final b = BytesBuilder();
    vlq(b, 0);
    meta(b, 0x03, utf8.encode('meta'));
    vlq(b, 0);
    meta(b, 0x51, [0x07, 0xA1, 0x20]); // 500000 µs → 120 BPM
    vlq(b, 0);
    meta(b, 0x58, [4, 2, 24, 8]); // 4/4
    vlq(b, 0);
    meta(b, 0x59, [0, 0]); // C major
    return b.takeBytes();
  });

  // Acordes: 4 compases — C, G, Am, F (tríada + bajo, redonda cada uno).
  final chords = track(() {
    final b = BytesBuilder();
    const bars = [
      [36, 60, 64, 67], // C
      [43, 55, 59, 62], // G
      [45, 57, 60, 64], // Am
      [41, 53, 57, 60], // F
    ];
    var tick = 0;
    for (var bi = 0; bi < bars.length; bi++) {
      final bar = bars[bi];
      final barStart = bi * tpq * 4;
      for (var i = 0; i < bar.length; i++) {
        vlq(b, barStart - tick);
        tick = barStart;
        b.add([0x90, bar[i], 90]);
      }
      final offTick = barStart + tpq * 4;
      for (var i = 0; i < bar.length; i++) {
        vlq(b, offTick - tick);
        tick = offTick;
        b.add([0x80, bar[i], 0]);
      }
    }
    return b.takeBytes();
  });

  // Melodía: Sol4 La4 Si4 Sol4 | Mi4... en Do mayor: grados [4,5,6,4]…
  final melody = track(() {
    final b = BytesBuilder();
    const notes = [67, 69, 71, 72, 71, 69, 67, 64]; // G A B C' B A G E
    var tick = 0;
    for (var i = 0; i < notes.length; i++) {
      vlq(b, i * tpq - tick);
      tick = i * tpq;
      b.add([0x90, notes[i], 100]);
      vlq(b, tpq - 1);
      tick += tpq - 1;
      b.add([0x80, notes[i], 0]);
    }
    return b.takeBytes();
  });

  final out = BytesBuilder();
  out.add(utf8.encode('MThd'));
  out.add([0, 0, 0, 6, 0, 1, 0, 3]);
  out.add([(tpq >> 8) & 0xFF, tpq & 0xFF]);
  for (final t in [metas, chords, melody]) {
    out.add(t);
  }
  return out.takeBytes();
}

void main() {
  test('summarizeMidi extrae tempo, compás, armadura, acordes y motivo', () {
    final summary = summarizeMidi(buildTestMidi());
    expect(summary.ok, isTrue, reason: summary.error);
    expect(summary.tempoBpm, closeTo(120, 0.1));
    expect(summary.timeSignature, '4/4');
    expect(summary.keySignature, 'C major');
    expect(summary.tonicPc, 0);
    expect(summary.minor, isFalse);
    expect(summary.totalNotes, 16 + 8);
    // Pista melódica: la del registro más alto con notas suficientes.
    expect(summary.melodyTrack, 2);
    // Motivo en grados: G A B C' B A G E sobre Do mayor
    // → 4 5 6 7 6 5 4 2.
    expect(summary.motifDegrees, [4, 5, 6, 7, 6, 5, 4, 2]);
    expect(summary.motifRhythm, everyElement(1.0));
    // Línea de acordes por compás.
    expect(summary.chordBars.take(4), ['C', 'G', 'Am', 'F']);
    // JSON compacto con las claves que compose espera.
    final json = summary.toJson();
    expect(json['motivo'], summary.motifDegrees);
    expect(json['tempo_bpm'], closeTo(120, 0.1));
  });

  test('bytes que no son MIDI devuelven error controlado', () {
    final summary = summarizeMidi(utf8.encode('<html>nope</html>'));
    expect(summary.ok, isFalse);
    expect(summary.error, isNotEmpty);
    expect(summary.toJsonString(), contains('error'));
  });
}
