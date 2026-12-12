// Studio Brain dialog: widget smoke test (no dylib) + full flow test with
// the real engine when CADENCE_ENGINE_DYLIB is available.
//
// The full-flow test composes a trap plan with the LOCAL brain (no LLM, no
// network), applies it to the project as one undo entry and records the
// user's verdict into the learning store.
import 'dart:io';

import 'package:cadence_ui/ai/brain_service.dart';
import 'package:cadence_ui/engine/cadence_bindings.dart';
import 'package:cadence_ui/engine/engine_service.dart';
import 'package:cadence_ui/l10n/l10n.dart';
import 'package:cadence_ui/ui/studio_brain_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(EngineService service) => MaterialApp(
      locale: const Locale('es'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showStudioBrainDialog(context, service, anchorSeconds: 0),
            child: const Text('open'),
          ),
        ),
      ),
    );

String? _resolveDylib() {
  final env = Platform.environment['CADENCE_ENGINE_DYLIB'];
  if (env != null && File(env).existsSync()) return env;
  const candidates = [
    '../build-engine/engine/libcadence_engine.dylib',
    '../build-engine/engine/libcadence_engine.so',
    '../build/engine/libcadence_engine.dylib',
    '../build/engine/libcadence_engine.so',
  ];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) return File(candidate).absolute.path;
  }
  return null;
}

void main() {
  testWidgets('smoke: renders tasks, prompt, options and privacy note',
      (tester) async {
    final dylibPath = _resolveDylib();
    if (dylibPath == null) {
      // ignore: avoid_print
      print('SKIP: sin dylib — compila el engine para este test');
      return;
    }
    final tempDir = Directory.systemTemp.createTempSync('brain_ui_smoke');
    BrainService.reset();
    BrainService.overrideDirectory(tempDir.path);
    addTearDown(() {
      BrainService.reset();
      BrainService.overrideDirectory(null);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    // The dialog must drive the SAME engine instance the test set up.
    final service = EngineService(dylibPath: dylibPath);
    addTearDown(service.dispose);

    await tester.pumpWidget(_host(service));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Studio Brain (IA local)'), findsOneWidget);
    expect(find.text('Sin LLM · offline'), findsOneWidget);
    expect(find.text('Componer desde cero'), findsOneWidget);
    expect(find.text('Ampliar'), findsOneWidget);
    expect(find.text('Completar'), findsOneWidget);
    expect(find.text('Corregir'), findsOneWidget);
    expect(find.text('Auto (del prompt)'), findsOneWidget);
    expect(find.text('Trap 808'), findsNothing); // styles live in the dropdown
    expect(find.textContaining('100% local'), findsOneWidget);
    // Empty prompt → Generate disabled.
    final generate = tester.widget<TextButton>(
      find.ancestor(
        of: find.text('Generar'),
        matching: find.byType(TextButton),
      ),
    );
    expect(generate.onPressed, isNull);

    // Switching to fix mode works without touching the engine.
    await tester.tap(find.text('Corregir'));
    await tester.pumpAndSettle();
    expect(find.text('Corregir'), findsOneWidget);

    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
  });

  testWidgets('full flow: compose → preview → apply → feedback (real engine)',
      (tester) async {
    final dylibPath = _resolveDylib();
    if (dylibPath == null) {
      // ignore: avoid_print
      print('SKIP: sin dylib — compila el engine para el flujo completo');
      return;
    }

    final tempDir = Directory.systemTemp.createTempSync('brain_ui_full');
    BrainService.reset();
    BrainService.overrideDirectory(tempDir.path);
    addTearDown(() {
      BrainService.reset();
      BrainService.overrideDirectory(null);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    // Real engine through the same bindings the app uses.
    final engine = CadenceEngine(dylibPath: dylibPath);
    addTearDown(engine.dispose);
    expect(engine.newProject(48000), CadenceResult.ok);
    final drumsTrack = engine.addTrack('Drums', 0);
    final clip = engine.addMidiClip(drumsTrack, 0, 10);
    engine.midiClipAddNote(clip, 36, 0.9, 0.0, 0.15);
    expect(engine.setTempoBpm(96), isTrue);

    // The dialog must drive the SAME engine instance the test set up.
    final service = EngineService.attachEngine(engine.handleAddress);
    addTearDown(service.dispose);
    final revisionBefore = engine.projectRevision;

    await tester.pumpWidget(_host(service));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // There is MIDI material → the task starts in "Ampliar".
    expect(find.text('Ampliar'), findsOneWidget);

    // Write the prompt and generate.
    await tester.enterText(
      find.byType(TextField).first,
      'trap oscuro con 808 y melodía de campana',
    );
    await tester.pump(); // rebuild: Enable Generate with the prompt
    await tester.tap(find.text('Generar'));
    await tester.pump();
    // The generation runs synchronously on the platform channel-free path;
    // settle the microtasks.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    // The preview appears with the intent and track rows.
    expect(find.textContaining('Trap'), findsWidgets);
    expect(find.textContaining('compases'), findsWidgets);
    expect(find.textContaining('clips ·'), findsWidgets);

    // Apply: one undo entry, project grows.
    await tester.tap(find.text('Aplicar al proyecto'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(engine.projectRevision, greaterThan(revisionBefore));
    expect(find.textContaining('✓'), findsWidgets);

    // MusicVAE: con los modelos Magenta instalados, el botón regenera la
    // melodía del hook vía el flujo AI del engine (inferencia en tiempo
    // real dentro de runAsync).
    final vaeButton = find.text('🎵 Melodía (MusicVAE)');
    if (tester.widgetList<Text>(vaeButton).isNotEmpty) {
      final buttonEnabled = tester
              .widget<TextButton>(
                find.ancestor(
                    of: vaeButton, matching: find.byType(TextButton)),
              )
              .onPressed !=
          null;
      if (buttonEnabled) {
        final revisionBeforeVae = engine.projectRevision;
        await tester.tap(vaeButton);
        await tester.runAsync(() async {
          final deadline = DateTime.now().add(const Duration(seconds: 60));
          while (DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
            if (service.aiGeneration.state == 2) return;
          }
        });
        expect(service.aiGeneration.state, 2,
            reason: 'MusicVAE no llegó a ready en 60s');
        final clipId = service.applyAiGeneration();
        expect(clipId, isNotNull, reason: 'aplicar MusicVAE');
        expect(engine.projectRevision, greaterThan(revisionBeforeVae));
        // ignore: avoid_print
        print('MusicVAE aplicada al hook: clip $clipId');
      }
    }

    // Feedback: 👍 records the outcome + preferences in the temp dir.
    final feedbackTooltip = find.byTooltip('Bien — aprender de esto');
    expect(feedbackTooltip, findsOneWidget);
    await tester.ensureVisible(feedbackTooltip);
    await tester.pumpAndSettle();
    await tester.tap(feedbackTooltip);
    await tester.pumpAndSettle();

    final eventsFile = File('${tempDir.path}/events.jsonl');
    expect(eventsFile.existsSync(), isTrue);
    expect(eventsFile.readAsStringSync(), contains('"outcome":"accepted"'));
    expect(
      File('${tempDir.path}/preferences.json').existsSync(),
      isTrue,
    );
  }, timeout: const Timeout(Duration(minutes: 3)));
}
