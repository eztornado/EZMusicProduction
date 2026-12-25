// MCP server (Model Context Protocol, stdio transport): exposes Cadence's
// local music intelligence and the running app to external agents.
//
// Protocol: JSON-RPC 2.0 over newline-delimited messages on stdin/stdout
// (spec 2024-11-05). Logs go to stderr, never stdout.
//
// Tools:
//   compose / extend / complement / fix  — the local brain (no LLM, no net)
//   project_state                        — live project context
//   mix_analyze / mix_apply              — the engine's mix assistant
//   get_style_info                       — knowledge lookup (headless)
// Resources:
//   knowledge://styles, knowledge://instruments, knowledge://effects
//   brain://preferences                  — learned preferences
//
// Without an app connection the brain tools still work (they return the
// plan); app tools answer with a well-formed tool error that explains how
// to pair (host, port, pairing code).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../compose/brain.dart';
import '../compose/planner.dart';
import '../control/app_controller.dart';
import '../corpus/corpus.dart';
import '../knowledge/effects.dart';
import '../knowledge/instruments.dart';
import '../knowledge/mix_profiles.dart';
import '../knowledge/styles.dart';
import '../learn/preferences.dart';
import '../world/project_state.dart';

class McpServerConfig {
  const McpServerConfig({
    this.host,
    this.port,
    this.token,
    this.brainDirectory,
    this.serverName = 'cadence-brain',
    this.serverVersion = '0.1.0',
    this.useCorpus = true,
  });

  /// App connection; null = headless (brain tools only).
  final String? host;
  final int? port;
  final String? token;
  final String? brainDirectory;
  final String serverName;
  final String serverVersion;
  final bool useCorpus;
}

class McpServer {
  McpServer({required this.config, this.controller});

  final McpServerConfig config;

  /// Connected app (RemoteAppController over the engine protocol), or null
  /// for headless operation.
  final CommandController? controller;

  late final MusicBrain _brain = MusicBrain(
    useCorpus: config.useCorpus,
    defaultOptions:
        config.brainDirectory != null
            ? CompositionOptions(
              preferences: PreferenceModel.loadFrom(config.brainDirectory!),
            )
            : const CompositionOptions(),
  );

  bool get hasApp => controller != null;

  // -------------------------------------------------------------------------
  // Framing
  // -------------------------------------------------------------------------

  /// Handles one JSON-RPC line; returns the response line, or null for
  /// notifications.
  Future<String?> handleLineAsync(String line) async {
    if (line.trim().isEmpty) return null;
    Map<String, dynamic> request;
    try {
      request = jsonDecode(line) as Map<String, dynamic>;
    } on FormatException {
      return _error(null, -32700, 'Parse error');
    }
    final method = request['method'] as String?;
    final id = request['id'];
    if (method == null) return null; // a response from the client: ignore
    final isNotification = !request.containsKey('id');
    try {
      final params = (request['params'] as Map?)?.cast<String, dynamic>() ?? {};
      final result = await _dispatch(method, params);
      if (isNotification) return null;
      return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': result});
    } on McpToolError catch (error) {
      if (isNotification) return null;
      // Tool-level failures are RESULTS with isError, per MCP.
      return jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'result': {
          'content': [
            {'type': 'text', 'text': '${error.code}: ${error.message}'},
          ],
          'isError': true,
        },
      });
    } on ControllerException catch (error) {
      if (isNotification) return null;
      return jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'result': {
          'content': [
            {
              'type': 'text',
              'text': 'app_error (${error.code}): ${error.message}',
            },
          ],
          'isError': true,
        },
      });
    } on McpRpcError catch (error) {
      if (isNotification) return null;
      return _error(id, error.code, error.message);
    } catch (error) {
      if (isNotification) return null;
      return _error(id, -32603, 'Internal error: $error');
    }
  }

  String _error(dynamic id, int code, String message) => jsonEncode({
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  });

  // -------------------------------------------------------------------------
  // Dispatch
  // -------------------------------------------------------------------------

  Future<Map<String, dynamic>> _dispatch(
    String method,
    Map<String, dynamic> params,
  ) async {
    switch (method) {
      case 'initialize':
        return {
          'protocolVersion': '2024-11-05',
          'capabilities': {'tools': {}, 'resources': {}},
          'serverInfo': {
            'name': config.serverName,
            'version': config.serverVersion,
          },
        };
      case 'ping':
        return {};
      case 'tools/list':
        return {'tools': tools};
      case 'tools/call':
        final name = params['name'] as String?;
        final args =
            (params['arguments'] as Map?)?.cast<String, dynamic>() ?? {};
        if (name == null || !toolNames.contains(name)) {
          throw McpToolError('unknown_tool', 'no such tool: $name');
        }
        return _callTool(name, args);
      case 'resources/list':
        return {'resources': resources};
      case 'resources/read':
        return _readResource(params['uri'] as String? ?? '');
      case 'notifications/initialized':
      case 'notifications/cancelled':
        return {};
      default:
        throw McpRpcError(-32601, 'Method not found: $method');
    }
  }

  // -------------------------------------------------------------------------
  // Tools
  // -------------------------------------------------------------------------

  static const _appRequirement =
      'Requiere la app abierta. Lanza EZMusicProduction '
      'con el control remoto activado (Preferencias → Control remoto) y reconecta '
      'el servidor MCP con --host/--port/--token.';

  Map<String, dynamic> _tool(
    String name,
    String description,
    Map<String, dynamic> properties,
    List<String> required,
  ) => {
    'name': name,
    'description': description,
    'inputSchema': {
      'type': 'object',
      'properties': properties,
      'required': required,
    },
  };

  List<Map<String, dynamic>> get tools => [
    _tool(
      'compose',
      'Compone una canción desde cero con el brain local (sin LLM). '
          'Devuelve intención + resumen + plan JSON; con "apply":true lo aplica '
          'a la app abierta como UNA entrada de undo.',
      {
        'prompt': {
          'type': 'string',
          'description': 'Brief ES/EN, p.ej. "trap oscuro con 808"',
        },
        'style': {
          'type': 'string',
          'description': 'estilo explícito',
          'enum': styleLibrary.map((s) => s.id).toList(),
        },
        'seed': {'type': 'integer', 'description': 'semilla determinista'},
        'apply': {
          'type': 'boolean',
          'description': 'aplicar a la app (por defecto false)',
        },
      },
      ['prompt'],
    ),
    _tool(
      'extend',
      'Continúa el material de la línea de tiempo: nuevas secciones tras lo '
          'último que hay, conservando tonalidad y tempo del proyecto.',
      {
        'prompt': {'type': 'string'},
        'seed': {'type': 'integer'},
        'apply': {'type': 'boolean'},
      },
      ['prompt'],
    ),
    _tool(
      'complement',
      'Añade solo los roles que faltan sobre el tramo existente '
          '(p.ej. pads y texturas sin tocar batería/bajo).',
      {
        'prompt': {'type': 'string'},
        'seed': {'type': 'integer'},
        'apply': {'type': 'boolean'},
      },
      ['prompt'],
    ),
    _tool(
      'fix',
      'Corrige el material MIDI existente: pliega registros al rango de cada '
          'instrumento, ajusta a la tonalidad, elimina notas rotas/duplicadas. '
          'Con "apply":true limpia y reemplaza esas pistas.',
      {
        'prompt': {'type': 'string'},
        'apply': {'type': 'boolean'},
      },
      ['prompt'],
    ),
    _tool(
      'project_state',
      'Contexto del proyecto abierto: tempo, compás, tonalidad, acordes por '
          'compás, pistas con clips/notas y catálogo de sonidos instalados.',
      const {},
      const [],
    ),
    _tool(
      'mix_analyze',
      'Analiza la mezcla con el asistente determinista del engine '
          '(LUFS, true-peak, masking, balance por roles). Con "style" '
          'aplica el perfil de mezcla del estilo como baseline.',
      {
        'prompt': {
          'type': 'string',
          'description': 'p.ej. "-14 LUFS electrónico"',
        },
        'style': {
          'type': 'string',
          'enum': styleLibrary.map((s) => s.id).toList(),
          'description': 'aplica el perfil de mezcla del estilo',
        },
        'targetLufs': {'type': 'number'},
        'masterOnly': {'type': 'boolean'},
      },
      const [],
    ),
    _tool(
      'mix_apply',
      'Aplica correcciones de mezcla: plan entero, un issue ("issueId") o '
          'moves concretas ("moves" JSON). UNA entrada de undo.',
      {
        'issueId': {'type': 'string'},
        'moves': {'type': 'string'},
      },
      const [],
    ),
    _tool(
      'get_style_info',
      'Conocimiento de un estilo: tempo, progresiones, grooves, formas, '
          'orquestación por intensidad y perfil de mezcla.',
      {
        'style': {
          'type': 'string',
          'enum': styleLibrary.map((s) => s.id).toList(),
        },
      },
      ['style'],
    ),
  ];

  Set<String> get toolNames => tools.map((t) => t['name'] as String).toSet();

  Future<Map<String, dynamic>> _callTool(
    String name,
    Map<String, dynamic> args,
  ) async {
    switch (name) {
      case 'compose':
      case 'extend':
      case 'complement':
      case 'fix':
        return _compositionTool(name, args);
      case 'project_state':
        return _projectStateTool();
      case 'mix_analyze':
        return _mixAnalyzeTool(args);
      case 'mix_apply':
        return _mixApplyTool(args);
      case 'get_style_info':
        return _styleInfoTool(args['style'] as String? ?? '');
      default:
        throw McpToolError('unknown_tool', name);
    }
  }

  Future<Map<String, dynamic>> _compositionTool(
    String name,
    Map<String, dynamic> args,
  ) async {
    final prompt = args['prompt'] as String? ?? '';
    final apply = args['apply'] as bool? ?? false;
    final requestedStyle = args['style'] as String?;
    if (requestedStyle != null && styleById(requestedStyle) == null) {
      throw McpToolError(
        'bad_style',
        'estilos: ${styleLibrary.map((s) => s.id).join(", ")}',
      );
    }
    final options = CompositionOptions(
      seed: args['seed'] as int?,
      forceStyleId: _validStyle(requestedStyle),
      preferences: _loadPreferences(),
    );

    BrainResult result;
    switch (name) {
      case 'extend':
        result = _brain.extend(
          prompt,
          await _requireProject(),
          options: options,
        );
        break;
      case 'complement':
        result = _brain.complement(
          prompt,
          await _requireProject(),
          options: options,
        );
        break;
      case 'fix':
        result = _brain.fix(prompt, await _requireProject());
        break;
      default:
        result = _brain.compose(prompt, ProjectState.empty(), options: options);
    }

    if (apply) {
      if (!hasApp) throw McpToolError('app_required', _appRequirement);
      // Guard: an invalid plan would be rejected AFTER the fix-mode clear,
      // leaving tracks empty. Validate before touching the app.
      if (!result.isValid) {
        throw McpToolError('invalid_plan', result.errors.join('; '));
      }
      final applied = await controller!.applyArrangementPlan(
        result.plan.toJsonString(),
      );
      return {
        'content': [
          {'type': 'text', 'text': _appliedText(result, applied)},
        ],
      };
    }
    return {
      'content': [
        {'type': 'text', 'text': _summaryText(result)},
      ],
    };
  }

  String? _validStyle(String? style) =>
      (style != null && styleById(style) != null) ? style : null;

  PreferenceModel? _loadPreferences() =>
      config.brainDirectory == null
          ? null
          : PreferenceModel.loadFrom(config.brainDirectory!);

  String _summaryText(BrainResult result) {
    final text =
        StringBuffer()
          ..writeln('## Intención')
          ..writeln(result.digest)
          ..writeln()
          ..writeln('## Resumen')
          ..writeln(
            result.plan.summary.isEmpty
                ? '(modo corrección)'
                : result.plan.summary,
          )
          ..writeln()
          ..writeln('## Estadísticas')
          ..writeln('- pistas: ${result.plan.tracks.length}')
          ..writeln('- notas: ${result.plan.totalNotes}')
          ..writeln('- compases: ${result.composition.totalBars}')
          ..writeln(
            '- tonalidad: ${result.analysis.key.key.name(spanish: true)}',
          )
          ..writeln('- progresión: ${result.composition.progressionRoman}')
          ..writeln(
            '- corpus: ${result.corpusInspiration?.title ?? '(ninguno)'}',
          )
          ..writeln('- planId: ${result.planId}')
          ..writeln();
    if (result.warnings.isNotEmpty) {
      text
        ..writeln('## Avisos')
        ..writeln(result.warnings.map((w) => '- $w').join('\n'))
        ..writeln();
    }
    text
      ..writeln('## Plan (JSON del engine)')
      ..writeln('```json')
      ..writeln(_planPreview(result))
      ..writeln('```')
      ..writeln()
      ..writeln(
        'Para aplicarlo a la app abierta, repite la llamada con "apply": true.',
      );
    return text.toString();
  }

  String _appliedText(BrainResult result, Map<String, dynamic> applied) {
    final buffer =
        StringBuffer()
          ..writeln('## Aplicado a la app')
          ..writeln('- revisión: ${applied['revision']}')
          ..writeln('- resumen: ${applied['summary']}')
          ..writeln('- UNA entrada de undo en la app')
          ..writeln()
          ..writeln('## Intención: ${result.digest}')
          ..writeln(
            '- pistas: ${result.plan.tracks.length} · notas: ${result.plan.totalNotes}',
          )
          ..writeln(
            '- tonalidad: ${result.analysis.key.key.name(spanish: true)}',
          );
    return buffer.toString();
  }

  String _planPreview(BrainResult result) {
    final json = const JsonEncoder.withIndent(
      '  ',
    ).convert(result.plan.toJson());
    return json.length < 12000
        ? json
        : '${json.substring(0, 11800)}\n… (truncado)';
  }

  Future<ProjectState> _requireProject() async {
    if (!hasApp) {
      throw McpToolError(
        'app_required',
        '$_appRequirement (para trabajar sobre material existente hace falta el proyecto abierto)',
      );
    }
    return contextToProjectState(await controller!.projectContext());
  }

  Future<Map<String, dynamic>> _projectStateTool() async {
    if (!hasApp) throw McpToolError('app_required', _appRequirement);
    final state = contextToProjectState(await controller!.projectContext());
    final text =
        StringBuffer()
          ..writeln(
            '- proyecto: ${state.projectName.isEmpty ? '(sin guardar)' : state.projectName}',
          )
          ..writeln(
            '- tempo: ${state.tempoBpm.round()} bpm · compás: ${state.timeSignature}',
          )
          ..writeln(
            '- tonalidad: ${state.key?.name(spanish: true) ?? 'sin detectar'}',
          )
          ..writeln(
            '- pistas: ${state.tracks.length} · notas: ${state.totalNotes}',
          )
          ..writeln(
            '- acordes: ${state.chordSpans.take(8).map((s) => s.symbol).join(' | ')}',
          )
          ..writeln(
            '- catálogo: ${state.catalog.ezsynthPresets.length} presets EZSynth, '
            '${state.catalog.ezorqPrograms.length} programas orquestales, '
            '${state.catalog.ezdrumsKits.length} kits de batería',
          );
    return {
      'content': [
        {'type': 'text', 'text': text.toString()},
      ],
    };
  }

  Future<Map<String, dynamic>> _mixAnalyzeTool(
    Map<String, dynamic> args,
  ) async {
    if (!hasApp) throw McpToolError('app_required', _appRequirement);
    final styleId = args['style'] as String?;
    final profile = styleId == null ? null : mixProfileForStyleId(styleId);
    if (styleId != null && profile == null) {
      throw McpToolError(
        'bad_style',
        'estilo sin perfil de mezcla: $styleId. Estilos: '
            '${styleLibrary.map((s) => s.id).join(", ")}',
      );
    }
    final request = buildMixRequest(
      profile: profile,
      prompt: args['prompt'] as String? ?? '',
      targetLufs: (args['targetLufs'] as num?)?.toDouble(),
      masterOnly: args['masterOnly'] as bool? ?? false,
    );
    final roles = <String, double>{
      for (final row
          in (request.payload['roles'] as List<dynamic>? ?? const []))
        (row as Map<String, dynamic>)['role'] as String:
            (row['db'] as num).toDouble(),
    };
    final started = await controller!.mixAnalyze(
      prompt: request.payload['prompt'] as String,
      targetLufs: (request.payload['targetLufs'] as num).toDouble(),
      truePeak: (request.payload['truePeak'] as num).toDouble(),
      profile: request.payload['profile'] as int,
      masterOnly: request.payload['masterOnly'] as bool,
      maxIssues: request.payload['maxIssues'] as int,
      roleBalanceDb: roles.isEmpty ? null : roles,
      gentle: request.payload['gentle'] as bool?,
      allowEq: request.payload['allowEq'] as bool?,
      allowDynamics: request.payload['allowDynamics'] as bool?,
    );
    final baseline =
        styleId == null
            ? 'objetivos por defecto'
            : 'baseline del estilo $styleId (${profile!.lufs.toStringAsFixed(0)} LUFS, '
                '${profile.toneProfile})';
    final warnings = (started['warnings'] as List?)?.join('; ');
    final notice =
        (warnings == null || warnings.isEmpty)
            ? ''
            : ' Aviso (no aplicado por el controlador): $warnings.';
    return {
      'content': [
        {
          'type': 'text',
          'text':
              'Análisis lanzado con $baseline. Llama a '
              'mix_apply para aplicar las correcciones (el engine procesa el '
              'render offline). Lo que hayas dicho en el prompt gana sobre el '
              'perfil para lo que sepa expresar.$notice',
        },
      ],
    };
  }

  Future<Map<String, dynamic>> _mixApplyTool(Map<String, dynamic> args) async {
    if (!hasApp) throw McpToolError('app_required', _appRequirement);
    final result = await controller!.mixApply(
      issueId: args['issueId'] as String?,
      movesJson: args['moves'] as String?,
    );
    return {
      'content': [
        {
          'type': 'text',
          'text':
              'Aplicado. Revisión ${result['revision'] ?? '?'}. '
              'UNA entrada de undo en la app.',
        },
      ],
    };
  }

  Map<String, dynamic> _styleInfoTool(String styleId) {
    final style = styleById(styleId);
    if (style == null) {
      throw McpToolError(
        'bad_style',
        'estilos: ${styleLibrary.map((s) => s.id).join(", ")}',
      );
    }
    final text =
        StringBuffer()
          ..writeln('## ${style.name} (${style.nameEs})')
          ..writeln(
            '- tempo: ${style.tempo.min.round()}-${style.tempo.max.round()} '
            '(típico ${style.tempo.preferred.round()})',
          )
          ..writeln('- modos: ${style.modes.map((m) => m.name).join(", ")}')
          ..writeln(
            '- kit EZDrums: ${style.drumKit} · swing: ${style.swing} · '
            'humanize: ${style.humanize}',
          )
          ..writeln('- perfil de mezcla: ${style.toneProfile}')
          ..writeln()
          ..writeln('### Progresiones')
          ..writeln(
            style.progressions
                .map(
                  (p) =>
                      '- ${p.roman} (peso ${p.weight})${p.note.isEmpty ? '' : ' — ${p.note}'}',
                )
                .join('\n'),
          )
          ..writeln()
          ..writeln('### Grooves')
          ..writeln(
            style.drumPatterns.map((p) => '- ${p.id} (${p.name})').join('\n'),
          )
          ..writeln()
          ..writeln('### Formas')
          ..writeln(
            style.forms
                .map(
                  (f) =>
                      '- ${f.id}: ${f.sections.map((s) => '${s.kind} ${s.bars}').join(" · ")}',
                )
                .join('\n'),
          )
          ..writeln()
          ..writeln('### Notas de arreglista')
          ..writeln(style.notes);
    return {
      'content': [
        {'type': 'text', 'text': text.toString()},
      ],
    };
  }

  // -------------------------------------------------------------------------
  // Resources
  // -------------------------------------------------------------------------

  List<Map<String, dynamic>> get resources => [
    {
      'uri': 'knowledge://styles',
      'name': 'Estilos del brain',
      'description': '12 estilos con tempos, progresiones y grooves',
      'mimeType': 'text/markdown',
    },
    {
      'uri': 'knowledge://instruments',
      'name': 'Instrumentos de la app',
      'description': 'Tokens, categorías y kits con roles y rangos',
      'mimeType': 'text/markdown',
    },
    {
      'uri': 'knowledge://effects',
      'name': 'Efectos integrados',
      'description': 'Esquemas de parámetros reales',
      'mimeType': 'text/markdown',
    },
    if (config.brainDirectory != null)
      {
        'uri': 'brain://preferences',
        'name': 'Preferencias aprendidas',
        'description': 'Pesos aprendidos del usuario (progresiones, grooves)',
        'mimeType': 'application/json',
      },
  ];

  Map<String, dynamic> _readResource(String uri) {
    final text = switch (uri) {
      'knowledge://styles' => _stylesResource(),
      'knowledge://instruments' => _instrumentsResource(),
      'knowledge://effects' => _effectsResource(),
      'brain://preferences' =>
        config.brainDirectory == null
            ? throw McpToolError(
              'not_available',
              'sin directorio de aprendizaje configurado',
            )
            : const JsonEncoder.withIndent('  ').convert(
              PreferenceModel.loadFrom(config.brainDirectory!).toJson(),
            ),
      _ => throw McpToolError('not_found', 'recurso desconocido: $uri'),
    };
    return {
      'contents': [
        {'uri': uri, 'mimeType': 'text/markdown', 'text': text},
      ],
    };
  }

  String _stylesResource() {
    final buf = StringBuffer('# Estilos de Cadence Brain\n\n');
    for (final style in styleLibrary) {
      buf
        ..writeln('## ${style.name} — ${style.nameEs}')
        ..writeln(
          '- tempo ${style.tempo.min.round()}-${style.tempo.max.round()} bpm '
          '(típico ${style.tempo.preferred.round()})',
        )
        ..writeln(
          '- progresiones: ${style.progressions.map((p) => p.roman).join(", ")}',
        )
        ..writeln(
          '- grooves: ${style.drumPatterns.map((p) => p.id).join(", ")}',
        )
        ..writeln('- kit: ${style.drumKit} · mezcla: ${style.toneProfile}')
        ..writeln();
    }
    buf
      ..writeln('## Corpus de referencia')
      ..writeln(
        seedCorpus
            .map(
              (e) =>
                  '- ${e.id} (${e.styleId}, ${e.tempoBpm.round()} bpm): ${e.title}',
            )
            .join('\n'),
      )
      ..writeln();
    return buf.toString();
  }

  String _instrumentsResource() {
    final buf =
        StringBuffer('# Instrumentos\n\n')
          ..writeln('## Tokens básicos del engine')
          ..writeln(
            const {
              'drums': 'Batería (notas GM 35-81)',
              'piano': 'Piano acústico (A0-C8)',
              'bass': 'Bajo (28-55)',
              'sub': 'Sub (24-48)',
              'keys': 'Teclas (36-96)',
              'pad': 'Pad (36-96)',
              'lead': 'Lead (36-96)',
              'pluck': 'Pluck (48-96)',
              'organ': 'Órgano',
              'bell': 'Campana',
              'acid': 'Bajo ácido',
              'riser': 'Riser FX',
            }.entries.map((e) => '- `${e.key}`: ${e.value}').join('\n'),
          )
          ..writeln()
          ..writeln('## Categorías EZSynth 2')
          ..writeln(ezsynthCategories.map((c) => '- `$c ·`').join('\n'))
          ..writeln()
          ..writeln('## Kits EZDrums')
          ..writeln(
            ezdrumsKits
                .map((k) => '- ${k.name} → ${k.styles.join(", ")}')
                .join('\n'),
          )
          ..writeln()
          ..writeln('## EZOrchestra')
          ..writeln(
            '- programas: piccolo, flute, oboe, bass clarinet, clarinet, bassoon, '
            'e horn, horn, bass trombone, trombone, tuba, trumpet, sax, violin, viola, '
            'cello, basses',
          )
          ..writeln()
          ..writeln('## GM')
          ..writeln(
            '- 128 programas (`gm:0`-`gm:127`); VST3/AU con `vst:<uid>`',
          );
    return buf.toString();
  }

  String _effectsResource() {
    final buf = StringBuffer('# Efectos integrados (esquemas reales)\n\n');
    for (final schema in effectSchemas.values) {
      buf
        ..writeln('## ${schema.name} (${schema.kind})')
        ..writeln(schema.purpose)
        ..writeln();
      if (schema.params.isNotEmpty) {
        buf
          ..writeln('| parámetro | rango | por defecto |')
          ..writeln('|---|---|---|');
        schema.params.forEach((id, spec) {
          final range =
              spec.kind == ParamKind.float
                  ? '${spec.min}..${spec.max}${spec.unit != null ? ' ${spec.unit}' : ''}'
                  : spec.kind == ParamKind.choice
                  ? spec.choices.join(' | ')
                  : 'bool';
          buf.writeln('| `$id` | $range | ${spec.def ?? '-'} |');
        });
        buf.writeln();
      }
    }
    return buf.toString();
  }
}

class McpToolError implements Exception {
  McpToolError(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

class McpRpcError implements Exception {
  McpRpcError(this.code, this.message);
  final int code;
  final String message;
}

/// Runs the server over stdin/stdout until stdin closes.
Future<void> runStdio(McpServer server) async {
  final stdinStream = stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter());
  await for (final line in stdinStream) {
    final response = await server.handleLineAsync(line);
    if (response != null) {
      stdout.writeln(response);
      await stdout.flush();
    }
  }
}
