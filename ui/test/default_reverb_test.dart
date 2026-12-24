// New instrument tracks get an EZ Reverb insert by default (dry samples
// sound flat/synthetic); audio tracks stay clean.
import 'package:flutter_test/flutter_test.dart';
import 'package:cadence_ui/engine/engine_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('instrument tracks start with EZ Reverb, audio tracks do not', () {
    final service = EngineService();
    addTearDown(service.dispose);

    service.newEmptyProject();
    service.addTrack('Piano', 0, type: 1);
    service.addTrack('Voz', 1, type: 0);
    final tracks = service.snapshot.tracks;
    final inst = tracks.firstWhere((t) => t.name == 'Piano');
    final audio = tracks.firstWhere((t) => t.name == 'Voz');

    expect(inst.fxNames, contains('EZ Reverb'));
    expect(audio.fxNames, isNot(contains('EZ Reverb')));
  });
}
