// Progressive render API used by the export progress modal. The native
// engine must be able to start a bounce, advance it in slices and report
// progress without blocking the caller for the whole file.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:cadence_ui/engine/cadence_bindings.dart';

File _writeSineWav(
  String path, {
  double seconds = 2.0,
  int sampleRate = 44100,
}) {
  final numSamples = (seconds * sampleRate).round();
  final data = ByteData(numSamples * 2);
  for (var i = 0; i < numSamples; i++) {
    final value =
        (math.sin(2 * math.pi * 440 * i / sampleRate) * 12000).round();
    data.setInt16(i * 2, value, Endian.little);
  }
  final bytes = BytesBuilder();
  void ascii4(String s) => bytes.add(s.codeUnits);
  void u32(int v) => bytes.add(
    (ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List(),
  );
  void u16(int v) => bytes.add(
    (ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List(),
  );

  final dataSize = data.lengthInBytes;
  ascii4('RIFF');
  u32(dataSize + 36);
  ascii4('WAVE');
  ascii4('fmt ');
  u32(16);
  u16(1); // PCM
  u16(1); // mono
  u32(sampleRate);
  u32(sampleRate * 2);
  u16(2);
  u16(16);
  ascii4('data');
  u32(dataSize);
  bytes.add(data.buffer.asUint8List());
  return File(path)..writeAsBytesSync(bytes.toBytes());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('progressive render finishes and reports 100%', () {
    final engine = CadenceEngine();
    addTearDown(engine.dispose);

    expect(engine.newProject(44100), CadenceResult.ok);
    final track = engine.addTrack('Progress', 0);
    final wav = _writeSineWav('/tmp/cadence_progress_tone.wav');
    expect(engine.addClip(track, wav.path, 0.0, 2.0), greaterThan(0));

    final out = '/tmp/cadence_progress_render.wav';
    final outFile = File(out);
    if (outFile.existsSync()) outFile.deleteSync();
    expect(engine.renderStartEx(out, 4, 16), CadenceResult.ok);

    // The export modal's frame ticker polls the transport bar while the
    // render session owns editMutex_. These queries must not block or the
    // whole UI freezes with the modal stuck on "Preparing render".
    expect(engine.canUndo, isFalse);
    expect(engine.canRedo, isFalse);

    var steps = 0;
    var last = 0.0;
    var status = 0;
    while (true) {
      status = engine.renderStep();
      final progress = engine.renderProgress;
      expect(progress, greaterThanOrEqualTo(last - 0.000001));
      last = progress;
      steps++;
      if (status != 0) break;
      expect(steps, lessThan(10000), reason: 'render did not finish');
    }

    expect(status, 1, reason: '1 = finished, 2 = failed');
    expect(steps, greaterThan(0));
    expect(last, closeTo(1.0, 0.000001));
    expect(engine.isRendering, isFalse);
    expect(engine.canUndo, isTrue);
    expect(outFile.existsSync(), isTrue);
    expect(outFile.lengthSync(), greaterThan(44));
  });
}
