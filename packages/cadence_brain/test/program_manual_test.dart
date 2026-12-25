// F1/L3: el system prompt integra el manual del programa y las líneas de
// efectos; la tool plugin_info se expone solo con knowledge base.
import 'dart:convert';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

void main() {
  test('el prompt integra manual y líneas de plugins', () {
    final prompt = agentSystemPrompt(
      appName: 'EZMusicProduction',
      programManualText: programManual(),
      pluginLines: const ['· EZ Reverb: reverberación para espacio'],
    );
    expect(prompt, contains('MANUAL DEL PROGRAMA'));
    expect(prompt, contains('mix_analyze')); // flujo ya existente
    expect(prompt, contains('fx.set_param')); // el manual documenta comandos
    expect(prompt, contains('EFECTOS INSTALADOS'));
    expect(prompt, contains('EZ Reverb'));
    // Compacto: el manual completo no debe dispararse.
    expect(prompt.length, lessThan(12000));
  });

  test('plugin_info solo se expone con knowledge base', () async {
    Future<Map<String, dynamic>> info(
      String name,
      int? trackId,
      int? slot,
    ) async => {'name': name};
    final withKb = defaultTools(
      projectContext: () async => {'has_material': false},
      compose: (_) async => ComposeOutcome(summary: 's', planJson: '{}'),
      planStore: PlanStore(),
      applyPlan: (_) async => {},
      mixAnalyze:
          ({
            prompt = '',
            targetLufs = -14.0,
            truePeak = -1.0,
            profile = -1,
            masterOnly = false,
            roleBalanceDb,
            gentle,
            allowEq,
            allowDynamics,
          }) async => {},
      mixState: () async => {},
      mixApply: ({issueId, movesJson}) async => {},
      engineCommand: (_, __) async => {},
      pluginInfo: info,
    );
    expect(withKb.any((t) => t.name == 'plugin_info'), isTrue);

    final withoutKb = defaultTools(
      projectContext: () async => {'has_material': false},
      compose: (_) async => ComposeOutcome(summary: 's', planJson: '{}'),
      planStore: PlanStore(),
      applyPlan: (_) async => {},
      mixAnalyze:
          ({
            prompt = '',
            targetLufs = -14.0,
            truePeak = -1.0,
            profile = -1,
            masterOnly = false,
            roleBalanceDb,
            gentle,
            allowEq,
            allowDynamics,
          }) async => {},
      mixState: () async => {},
      mixApply: ({issueId, movesJson}) async => {},
      engineCommand: (_, __) async => {},
    );
    expect(withoutKb.any((t) => t.name == 'plugin_info'), isFalse);
  });

  test(
    'plugin_info responde la ficha y los valores vivos llegan del caller',
    () async {
      final withKb = defaultTools(
        projectContext: () async => {'has_material': false},
        compose: (_) async => ComposeOutcome(summary: 's', planJson: '{}'),
        planStore: PlanStore(),
        applyPlan: (_) async => {},
        mixAnalyze:
            ({
              prompt = '',
              targetLufs = -14.0,
              truePeak = -1.0,
              profile = -1,
              masterOnly = false,
              roleBalanceDb,
              gentle,
              allowEq,
              allowDynamics,
            }) async => {},
        mixState: () async => {},
        mixApply: ({issueId, movesJson}) async => {},
        engineCommand: (_, __) async => {},
        pluginInfo:
            (name, trackId, slot) async => {
              'name': name,
              'summary': 'reverb',
              if (trackId != null && slot != null)
                'valores_actuales': {'fx': 'EZ Reverb'},
            },
      );
      final tool = withKb.firstWhere((t) => t.name == 'plugin_info');
      final result =
          jsonDecode(await tool.call({'nombre': 'EZ Reverb'}))
              as Map<String, dynamic>;
      expect(result['summary'], 'reverb');
    },
  );
}
