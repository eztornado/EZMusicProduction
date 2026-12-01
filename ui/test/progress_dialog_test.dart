// The modal used while opening a project and while exporting. It must be
// visible before the task runs, report determinate progress, and close only
// after the task finishes.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cadence_ui/l10n/l10n.dart';
import 'package:cadence_ui/ui/progress_dialog.dart';

void main() {
  testWidgets('progress modal stays until the task finishes', (tester) async {
    final gate = Completer<void>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder:
              (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      showProgressDialog(
                        context,
                        title: 'Loading test',
                        initialMessage: 'Preparing…',
                        task: (c) async {
                          c.setProgress(0.25);
                          c.setMessage('Halfway');
                          await gate.future;
                          return null;
                        },
                      );
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    // The dialog waits for its first frame plus a compositor beat before it
    // starts the blocking task.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Loading test'), findsOneWidget);
    expect(find.text('Halfway'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    // Still open while the task is blocked.
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Loading test'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Loading test'), findsNothing);
  });
}
