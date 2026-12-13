// Agent tool registry: the capabilities the AI copilot can invoke against
// the live project. Tools are declared with JSON-schema parameters so the
// LLM can call them via OpenAI-compatible tool-calling.
//
// The executor receives an [AgentBrain] facade — the same interface for the
// in-app copilot (LocalAppController over the C ABI) and for the MCP server
// (RemoteAppController over WebSocket).
library;

import 'dart:convert';


import '../compose/intent.dart' show BrainTask;
import '../world/plan.dart';
import '../world/project_state.dart';

/// The facade every tool talks to.
abstract class AgentBrain {
  /// Full read-only project context (tempo, key, chords, tracks with
  /// instruments and FX, installed catalog: VSTs, presets, kits).
  Future<Map<String, dynamic>> projectContext();

  /// Validates and applies an arrangement plan as ONE undo entry.
  Future<Map<String, dynamic>> applyPlan(String planJson);

  /// Starts the offline mix analysis. Returns job state.
  Future<Map<String, dynamic>> mixAnalyze({String prompt, double targetLufs});

  /// Applies mix fixes (whole plan, an issue, or moves JSON).
  Future<Map<String, dynamic>> mixApply({String? issueId, String? movesJson});

  /// Generic engine command escape hatch (clip.move, fx.setParam, …).
  Future<Map<String, dynamic>> command(String cmd, Map<String, dynamic> params);
}

class AgentTool {
  const AgentTool({
    required this.name,
    required this.description,
    required this.parameters,
    required this.run,
  });

  final String name;
  final String description;
  final Map<String, dynamic> parameters; // JSON schema "properties"
  final Future<String> Function(Map<String, dynamic> args) run;

  Map<String, dynamic> toSchema() => {
        'name': name,
        'description': description,
        'inputSchema': {
          'type': 'object',
          'properties': parameters,
          'required': const [],
        },
      };

  Future<String> call(Map<String, dynamic> args) async {
    try {
      return await run(args);
    } catch (error) {
      return 'ERROR: $error';
    }
  }
}

/// Builds the tool set against a brain facade. [composePlan] runs the local
/// composer (brain 2.0) and returns a compact summary + the full plan JSON
/// for subsequent apply_plan calls.
List<AgentTool> defaultTools({
  required Future<Map<String, dynamic>> Function() projectContext,
  required Future<String> Function(String prompt, String task) composeWithTask,
  required Future<Map<String, dynamic>> Function(String planJson) applyPlan,
  required Future<Map<String, dynamic>> Function({String prompt, double targetLufs}) mixAnalyze,
  required Future<Map<String, dynamic>> Function({String? issueId, String? movesJson}) mixApply,
  required Future<Map<String, dynamic>> Function(String cmd, Map<String, dynamic> params)
      engineCommand,
}) {
  return [
    AgentTool(
      name: 'project_state',
      description:
          'Estado completo del proyecto abierto: tempo, compás, tonalidad, '
          'acordes por compás, pistas (instrumento, VST/plugin uid, clips, '
          'notas), cadenas de FX por pista y catálogo instalado (VSTs, '
          'presets EZSynth, kits EZDrums, programas EZOrchestra, efectos). '
          'LLÁMALO SIEMPRE antes de componer o arreglar.',
      parameters: const {},
      run: (_) async {
        final context = await projectContext();
        return const JsonEncoder.withIndent('  ').convert(context);
      },
    ),
    AgentTool(
      name: 'compose',
      description:
          'Compone un arreglo completo desde cero con el cerebro musical '
              'local (teoría + patrones + corpus). Devuelve el RESUMEN y el '
              'plan JSON completo. NO lo apliques sin confirmar primero con '
              'el usuario salvo que el usuario ya lo haya pedido explícitamente '
              '("compón y aplícalo"); para aplicar usa apply_plan.',
      parameters: {
        'prompt': {
          'type': 'string',
          'description': 'La petición del usuario, VERBATIM (es la especificación prioritaria)',
        },
        'seed': {'type': 'integer', 'description': 'semilla determinista opcional'},
      },
      run: (args) async => composeWithTask(
          args['prompt'] as String? ?? '', BrainTask.compose.name),
    ),
    AgentTool(
      name: 'extend',
      description:
          'Amplía el material existente de la línea de tiempo: nuevas '
          'secciones tras lo último que hay, conservando tonalidad y tempo.',
      parameters: {
        'prompt': {'type': 'string'},
        'seed': {'type': 'integer'},
      },
      run: (args) async =>
          composeWithTask(args['prompt'] as String? ?? '', BrainTask.extend.name),
    ),
    AgentTool(
      name: 'complement',
      description:
          'Añade SOLO los roles que faltan sobre el tramo existente '
              '(p.ej. la app tiene batería y bajo: añade acordes, melodía, '
              'pads) sin tocar lo que ya hay.',
      parameters: {
        'prompt': {'type': 'string'},
        'seed': {'type': 'integer'},
      },
      run: (args) async =>
          composeWithTask(args['prompt'] as String? ?? '', BrainTask.complement.name),
    ),
    AgentTool(
      name: 'fix',
      description:
          'Corrige el material MIDI existente: pliega registros al rango de '
          'cada instrumento, ajusta a la tonalidad, elimina notas rotas o '
          'duplicadas. Devuelve el plan con clear_tracks; aplícalo con apply_plan.',
      parameters: {
        'prompt': {'type': 'string'},
      },
      run: (args) async =>
          composeWithTask(args['prompt'] as String? ?? '', BrainTask.fix.name),
    ),
    AgentTool(
      name: 'apply_plan',
      description:
          'Aplica un plan de arreglo JSON al proyecto como UNA entrada de '
          'undo. El engine valida TODO el plan antes de tocar nada: si es '
          'inválido, el proyecto queda intacto y recibes el error.',
      parameters: {
        'plan': {'type': 'string', 'description': 'Plan JSON completo'},
      },
      run: (args) async {
        final result = await applyPlan(args['plan'] as String? ?? '');
        return const JsonEncoder.withIndent('  ').convert(result);
      },
    ),
    AgentTool(
      name: 'mix_analyze',
      description:
          'Analiza la mezcla con el asistente determinista del engine '
              '(LUFS, true-peak, enmascaramiento, balance por roles).',
      parameters: {
        'prompt': {'type': 'string', 'description': 'p.ej. "-14 LUFS electrónico"'},
        'targetLufs': {'type': 'number'},
      },
      run: (args) async {
        final result = await mixAnalyze(
          prompt: args['prompt'] as String? ?? '',
          targetLufs: (args['targetLufs'] as num?)?.toDouble() ?? -14,
        );
        return jsonEncode(result);
      },
    ),
    AgentTool(
      name: 'mix_apply',
      description: 'Aplica las correcciones de mezcla como UNA entrada de undo.',
      parameters: {
        'issueId': {'type': 'string'},
        'moves': {'type': 'string', 'description': 'moves JSON del análisis'},
      },
      run: (args) async {
        final result = await mixApply(
          issueId: args['issueId'] as String?,
          movesJson: args['moves'] as String?,
        );
        return jsonEncode(result);
      },
    ),
    AgentTool(
      name: 'set_tempo',
      description: 'Cambia el tempo del proyecto (BPM).',
      parameters: {
        'bpm': {'type': 'number'},
      },
      run: (args) async {
        final bpm = (args['bpm'] as num).toDouble();
        final result = await engineCommand(
          'transport.tempo',
          {'bpm': bpm},
        );
        return jsonEncode(result);
      },
    ),
    AgentTool(
      name: 'add_track',
      description: 'Añade una pista de instrumento al proyecto.',
      parameters: {
        'name': {'type': 'string'},
      },
      run: (args) async {
        final result = await engineCommand(
          'track.add',
          {'name': args['name'] as String? ?? 'Track', 'type': 'instrument'},
        );
        return jsonEncode(result);
      },
    ),
    AgentTool(
      name: 'engine_command',
      description:
          'Comando de bajo nivel del protocolo del engine: clip.move, '
              'clip.remove, fx.add, fx.setParam, fx.remove, automation.*, '
              'transport.*, mixer.setTrack… Úsalo SOLO para edición precisa '
              'que no cubran las otras herramientas.',
      parameters: {
        'cmd': {'type': 'string'},
        'params': {'type': 'object'},
      },
      run: (args) async {
        final result = await engineCommand(
          args['cmd'] as String? ?? '',
          (args['params'] as Map?)?.cast<String, dynamic>() ?? {},
        );
        return jsonEncode(result);
      },
    ),
  ];
}

/// Valida un plan JSON con las mismas reglas que el engine (sin red).
String validatePlanJson(String planJson) {
  final plan = ArrangementPlan.fromJson(
      jsonDecode(planJson) as Map<String, dynamic>);
  final errors = plan.validate();
  return errors.isEmpty ? 'OK' : errors.join('; ');
}

/// Helper: contexto del proyecto tipado para análisis previo a componer.
ProjectState stateFromContext(Map<String, dynamic> context) =>
    ProjectState.fromContextJson(context);
