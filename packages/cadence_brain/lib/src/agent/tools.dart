// Agent tool registry: the capabilities the AI copilot can invoke against
// the live project. Tools are declared with JSON-schema parameters so the
// LLM can call them via OpenAI-compatible tool-calling.
//
// Wire format note: chat/completions (OpenAI, OpenRouter, Ollama, LM Studio)
// expects `tools: [{type: "function", function: {name, description,
// parameters}}]` — `toSchema()` produces exactly that shape.
//
// Large payloads: compose results are stored in a [PlanStore] and referenced
// by `plan_id`, so a 150 KB plan never travels back through the model.
// Project context is summarized; the full sound catalog lives behind the
// separate `catalog` tool.
//
// The executor receives closures — the same interface for the in-app
// copilot (LocalAppController over the C ABI) and for the MCP server
// (RemoteAppController over WebSocket).
library;

import '../compose/melody_idea.dart';
import 'dart:convert';

import '../compose/intent.dart' show BrainTask;
import '../knowledge/mix_profiles.dart';
import '../world/plan.dart';
import '../world/project_state.dart';

/// The facade every tool talks to.
abstract class AgentBrain {
  /// Full read-only project context (tempo, key, chords, tracks with
  /// instruments and FX, installed catalog: VSTs, presets, kits).
  Future<Map<String, dynamic>> projectContext();

  /// Validates and applies an arrangement plan as ONE undo entry.
  Future<Map<String, dynamic>> applyPlan(String planJson);

  /// Starts the offline mix analysis. Returns job state. The optional
  /// style-profile fields mirror [AppController.mixAnalyze].
  Future<Map<String, dynamic>> mixAnalyze({
    String prompt,
    double targetLufs,
    double truePeak,
    int profile,
    bool masterOnly,
    Map<String, double>? roleBalanceDb,
    bool? gentle,
    bool? allowEq,
    bool? allowDynamics,
  });

  /// Polls the mix analysis; `report` present when ready.
  Future<Map<String, dynamic>> mixState();

  /// Applies mix fixes (whole plan, an issue, or moves JSON).
  Future<Map<String, dynamic>> mixApply({String? issueId, String? movesJson});

  /// Generic engine command escape hatch (transport.tempo, track.add,
  /// track.set_instrument, fx.add, mixer.set_track, clip.move, …).
  Future<Map<String, dynamic>> command(String cmd, Map<String, dynamic> params);
}

/// What the compose family returns: a human summary for the chat plus the
/// full plan JSON (stored, never echoed to the model).
class ComposeOutcome {
  const ComposeOutcome({
    required this.summary,
    required this.planJson,
    this.meta = const {},
  });

  final String summary;
  final String planJson;

  /// Small facts for the model: style, key, tempo, tracks, notes…
  final Map<String, dynamic> meta;
}

/// A compose-family request: the verbatim prompt plus optional structured
/// overrides the model may set from the user's spec.
class AgentComposeRequest {
  const AgentComposeRequest({
    required this.prompt,
    required this.task,
    this.seed,
    this.style,
    this.key,
    this.bpm,
    this.bars,
    this.mood,
    this.mode,
    this.instruments = const [],
    this.energy,
    this.chords = const [],
    this.structure = const [],
    this.melody,
  });

  final String prompt;
  final String task; // compose | extend | complement | fix
  final int? seed;
  final String? style;
  final String? key; // 'La menor', 'A minor', 're menor'…
  final double? bpm;
  final int? bars;

  /// Ánimo/textura en palabras del LLM ('íntimo y emotivo', 'épico
  /// sombrío'…) traducido de referencias culturales del usuario.
  final String? mood;

  /// 'mayor' | 'menor' — modo musical que el LLM deduce de la referencia.
  final String? mode;

  /// Instrumentos concretos que la pieza debe llevar (traducidos de la
  /// referencia o pedidos por el usuario). Se resuelven contra el catálogo
  /// real instalado.
  final List<String> instruments;

  /// Energía 0..1 (0 muy calmado, 1 máxima energía) traducida del ánimo.
  final double? energy;

  /// Acordes exactos cuando el usuario los pide (símbolos o romanos).
  final List<String> chords;

  /// Estructura investigada: [{tipo: 'intro', compases: 4}, …].
  final List<Map<String, dynamic>> structure;

  /// Motivo melódico investigado/diseñado por el modelo.
  final MelodyIdea? melody;
}

/// Stores composed plans by id so the model applies them without echoing
/// megabytes of JSON. Keeps the most recent [maxEntries] plans.
class PlanStore {
  PlanStore({this.maxEntries = 8});

  final int maxEntries;
  final Map<String, String> _plans = <String, String>{};
  final List<String> _order = <String>[];
  int _counter = 0;

  String put(String planJson) {
    final id = 'plan-${_counter++}';
    _plans[id] = planJson;
    _order.add(id);
    while (_order.length > maxEntries) {
      _plans.remove(_order.removeAt(0));
    }
    return id;
  }

  String? get(String? id) => id == null ? null : _plans[id];

  String? get lastId => _order.isEmpty ? null : _order.last;

  int get length => _plans.length;
}

class AgentTool {
  const AgentTool({
    required this.name,
    required this.description,
    required this.parameters,
    required this.run,
    this.requiredParameters = const [],
  });

  final String name;
  final String description;
  final Map<String, dynamic> parameters; // JSON schema "properties"
  final List<String> requiredParameters;
  final Future<String> Function(Map<String, dynamic> args) run;

  /// OpenAI chat/completions wire format.
  Map<String, dynamic> toSchema() => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': {
        'type': 'object',
        'properties': parameters,
        'required': requiredParameters,
      },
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

/// Builds the tool set against closures. [compose] runs the local composer
/// (brain 2.0) and returns a summary + the full plan JSON, which this
/// registry stores in [planStore] under a short id.
List<AgentTool> defaultTools({
  required Future<Map<String, dynamic>> Function() projectContext,
  required Future<ComposeOutcome> Function(AgentComposeRequest request) compose,
  required PlanStore planStore,
  required Future<Map<String, dynamic>> Function(String planJson) applyPlan,
  required Future<Map<String, dynamic>> Function({
    String prompt,
    double targetLufs,
    double truePeak,
    int profile,
    bool masterOnly,
    Map<String, double>? roleBalanceDb,
    bool? gentle,
    bool? allowEq,
    bool? allowDynamics,
  })
  mixAnalyze,
  required Future<Map<String, dynamic>> Function() mixState,
  required Future<Map<String, dynamic>> Function({
    String? issueId,
    String? movesJson,
  })
  mixApply,
  required Future<Map<String, dynamic>> Function(
    String cmd,
    Map<String, dynamic> params,
  )
  engineCommand,
  Future<Map<String, dynamic>> Function({int? trackId, int bars, int? seed})?
  musicvaeMelody,
  // Ficha de un efecto/instrumento instalado (knowledge base + valores
  // vivos del engine). Si es null la tool plugin_info no se expone.
  Future<Map<String, dynamic>> Function(String name, int? trackId, int? slot)?
  pluginInfo,
  // Búsqueda web (DuckDuckGo Lite) para consultar referencias actuales.
  // Si es null la tool web_search no se expone.
  Future<Map<String, dynamic>> Function(String query)? webSearch,
  // Lectura de una página (texto limpio) para investigar partituras/análisis.
  Future<Map<String, dynamic>> Function(String url)? webFetch,
  // Investigación multi-fuente de una referencia (autor/obra/BSO).
  Future<Map<String, dynamic>> Function(String reference)? researchReference,
  Future<List<Map<String, dynamic>>> Function(String query)? findMidi,
  Future<Map<String, dynamic>> Function(String url)? readMidi,
}) {
  final composeParams = <String, dynamic>{
    'prompt': {
      'type': 'string',
      'description':
          'La petición del usuario, VERBATIM (es la especificación prioritaria)',
    },
    'seed': {
      'type': 'integer',
      'description':
          'Número de VARIACIÓN (1, 2, 3…). Úsalo para que el usuario compare '
          'versiones distintas de la misma petición: incrementa en cada '
          'variación o cuando pida «otra versión». NUNCA repitas el mismo '
          'número entre peticiones distintas. La armonía SIEMPRE se genera '
          'nueva, así que no esperes plantillas idénticas',
    },
    'style': {
      'type': 'string',
      'description':
          'estilo a forzar si el prompt no lo dice claro: pop, rock, edm, trap, '
          'reggaeton, lofi, rnb, folk, cinematic, latin, funk, synthwave',
    },
    'key': {
      'type': 'string',
      'description':
          'tonalidad a forzar, p.ej. "La menor", "re menor", "A minor"',
    },
    'bpm': {'type': 'number', 'description': 'tempo a forzar'},
    'bars': {'type': 'integer', 'description': 'compases totales a procurar'},
    'mood': {
      'type': 'string',
      'description':
          'ánimo/textura en 2-4 palabras. TRADUCE aquí referencias culturales '
          'del usuario (artistas, bandas sonoras, subgéneros): p.ej. '
          '"Made in Abyss / Kevin Penkin" → "íntimo, emotivo, orquestal '
          'delicado con piano y cuerdas suaves"',
    },
    'modo': {
      'type': 'string',
      'enum': ['mayor', 'menor'],
      'description':
          'modo musical que deduces de la referencia o del ánimo (menor para '
          'triste/oscuro/íntimo/nostálgico; mayor para brillante/épico '
          'triunfal). Omítelo si ya es ambiguo',
    },
    'instrumentos': {
      'type': 'array',
      'items': {'type': 'string'},
      'description':
          'instrumentación COMPLETA y concreta de la pieza, traducida de la '
          'referencia o pedida por el usuario (p.ej. ["piano", "clarinete", '
          '"cuerdas suaves"]). Se resuelve contra el catálogo instalado y es '
          'AUTORITATIVA: no se añadirán otros instrumentos del estilo. Si la '
          'referencia lleva batería/bajo/pads, inclúyelos aquí',
    },
    'energia': {
      'type': 'number',
      'description':
          '0..1 — 0 muy calmado/ambiental, 0.5 medio, 1 máxima energía. '
          'Traduce el ánimo de la referencia',
    },
    'chords': {
      'type': 'array',
      'items': {'type': 'string'},
      'description':
          'Acordes EXACTOS cuando el usuario o la referencia los pide (p.ej. '
          '["Em","Am","D","G"] o ["i","VI","III","VII"]). Si no los pide, '
          'OMÍTELO: el compositor genera una armonía nueva cada vez',
    },
    'estructura': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'tipo': {
            'type': 'string',
            'description':
                'intro|verse|preChorus|chorus|bridge|hook|drop|climax|outro',
          },
          'compases': {'type': 'integer'},
        },
        'required': ['tipo', 'compases'],
      },
      'description':
          'Estructura INVESTIGADA de la referencia (intro 4, verse 8, chorus '
          '8…). Úsala cuando hayas averiguado la forma real de la obra',
    },
    'melody': {
      'type': 'object',
      'properties': {
        'motivo': {
          'type': 'array',
          'items': {'type': 'integer'},
          'description':
              'GRADOS de escala relativos a la tónica del motivo principal '
              '(0=tónica, 2=tercera, 4=quinta, -1=séptima inferior). 4–16 '
              'valores. Es el ADN melódico investigado de la referencia',
        },
        'ritmo': {
          'type': 'array',
          'items': {'type': 'number'},
          'description':
              'Duración en tiempos de cada nota del motivo (opcional; se '
              'normaliza a frases de 2 compases)',
        },
        'registro': {
          'type': 'string',
          'enum': ['grave', 'medio', 'agudo'],
        },
        'densidad': {'type': 'number', 'description': '0..1'},
        'caracter': {
          'type': 'string',
          'description': 'p.ej. "nostálgico, caja de música, respiración"',
        },
      },
      'required': ['motivo'],
    },
  };

  AgentTool composeTool(String task, String description) => AgentTool(
    name: task,
    description: description,
    parameters: composeParams,
    requiredParameters: const ['prompt'],
    run: (args) async {
      final outcome = await compose(
        AgentComposeRequest(
          prompt: args['prompt'] as String? ?? '',
          task: task,
          seed: (args['seed'] as num?)?.toInt(),
          style: args['style'] as String?,
          key: args['key'] as String?,
          bpm: (args['bpm'] as num?)?.toDouble(),
          bars: (args['bars'] as num?)?.toInt(),
          // BUG histórico: el schema declaraba estos campos pero no se
          // reenviaban al cerebro, así que el ánimo/instrumentos/energía
          // del prompt se perdían por el camino.
          mood: args['mood'] as String?,
          mode: args['modo'] as String?,
          instruments:
              (args['instrumentos'] as List?)
                  ?.map((e) => e.toString())
                  .where((e) => e.trim().isNotEmpty)
                  .toList() ??
              const [],
          energy: (args['energia'] as num?)?.toDouble(),
          chords:
              (args['chords'] as List?)
                  ?.map((e) => e.toString())
                  .where((e) => e.trim().isNotEmpty)
                  .toList() ??
              const [],
          structure:
              (args['estructura'] as List?)
                  ?.whereType<Map>()
                  .map(Map<String, dynamic>.from)
                  .toList() ??
              const [],
          melody: MelodyIdea.fromJson(args['melody']),
        ),
      );
      final planId = planStore.put(outcome.planJson);
      return jsonEncode({
        'ok': true,
        'summary': outcome.summary,
        ...outcome.meta,
        'plan_id': planId,
        'siguiente_paso':
            'Para aplicar: apply_plan con {"plan_id": "$planId"}. '
            'NO reenvíes el plan JSON.',
      });
    },
  );

  final tools = <AgentTool>[
    AgentTool(
      name: 'project_state',
      description:
          'Estado del proyecto abierto: tempo, compás, tonalidad, acordes por '
          'compás y pistas (instrumento, plugin uid, volumen, paneo, clips con '
          'extensión y densidad). LLÁMALO SIEMPRE antes de componer o arreglar. '
          'El catálogo de sonidos instalados está en la herramienta `catalog`.',
      parameters: const {},
      run: (_) async {
        final context = await projectContext();
        return const JsonEncoder.withIndent(
          '  ',
        ).convert(summarizeProjectContext(context));
      },
    ),
    AgentTool(
      name: 'catalog',
      description:
          'Catálogo de sonidos INSTALADOS en este ordenador: presets EZSynth '
          '(token ezsynth:<preset>), programas General MIDI de EZInstruments '
          '(gm:<índice>), programas EZOrchestra (ezorq:<programa>), kits '
          'EZDrums y VST/AU de instrumento (vst:<uid>). Úsalo para elegir '
          'instrumentos reales. NUNCA inventes sonidos que no estén aquí.',
      parameters: const {},
      run: (_) async {
        final context = await projectContext();
        return jsonEncode(summarizeCatalog(context));
      },
    ),
    composeTool(
      BrainTask.compose.name,
      'Compone un arreglo completo desde cero con el cerebro musical local '
      '(teoría + patrones por estilo). Devuelve un RESUMEN y un plan_id. '
      'NO lo apliques sin confirmación salvo que el usuario ya lo pida '
      'explícitamente ("compón y aplícalo"); para aplicar usa apply_plan.',
    ),
    composeTool(
      BrainTask.extend.name,
      'Amplía el material existente: nuevas secciones tras lo último que hay, '
      'conservando tonalidad y tempo del proyecto.',
    ),
    composeTool(
      BrainTask.complement.name,
      'Añade SOLO los roles que faltan sobre el tramo existente (p.ej. hay '
      'batería y bajo: añade acordes, melodía, pads) sin tocar lo que ya hay.',
    ),
    composeTool(
      BrainTask.fix.name,
      'Corrige el material MIDI existente: pliega registros al rango de cada '
      'instrumento, ajusta a la tonalidad, elimina notas rotas o duplicadas. '
      'El plan incluye clear_tracks; aplícalo con apply_plan.',
    ),
    AgentTool(
      name: 'apply_plan',
      description:
          'Aplica un plan de arreglo al proyecto como UNA entrada de undo. El '
          'engine valida TODO el plan antes de tocar nada: si es inválido, el '
          'proyecto queda intacto y recibes el error. Usa el plan_id que '
          'devolvieron compose/extend/complement/fix.',
      parameters: {
        'plan_id': {
          'type': 'string',
          'description': 'id devuelto por compose/extend/complement/fix',
        },
        'plan': {
          'type': 'string',
          'description':
              'plan JSON completo (solo para planes pequeños que TÚ hayas '
              'escrito, p.ej. reescrituras quirúrgicas)',
        },
      },
      run: (args) async {
        final planId = args['plan_id'] as String?;
        final inline = args['plan'] as String?;
        final planJson = planStore.get(planId) ?? inline;
        if (planJson == null || planJson.isEmpty) {
          return 'ERROR: pasa "plan_id" (recomendado) o "plan" (JSON). '
              'plan_id desconocido: los planes caducan tras varios turnos; '
              'vuelve a llamar a compose.';
        }
        final result = await applyPlan(planJson);
        return const JsonEncoder.withIndent('  ').convert(result);
      },
    ),
    AgentTool(
      name: 'mix_analyze',
      description:
          'Analiza la mezcla con el asistente determinista del engine (LUFS, '
          'true-peak, enmascaramiento, balance por roles). Con "style" aplica '
          'el perfil de mezcla del estilo (LUFS, true-peak, curva tonal y '
          'balance por roles) como baseline; lo que diga el prompt gana para '
          'lo que sepa expresar. Es un job asíncrono: después llama a '
          'mix_state hasta que devuelva el report.',
      parameters: {
        'prompt': {
          'type': 'string',
          'description': 'p.ej. "-14 LUFS electrónico"',
        },
        'style': {
          'type': 'string',
          'description':
              'id de estilo de la librería: aplica su perfil de mezcla',
        },
        'targetLufs': {'type': 'number'},
        'masterOnly': {'type': 'boolean'},
      },
      run: (args) async {
        final styleId = args['style'] as String?;
        final profile = styleId == null ? null : mixProfileForStyleId(styleId);
        if (styleId != null && profile == null) {
          return 'ERROR: estilo sin perfil de mezcla: $styleId. Estilos: '
              '${kStyleMixProfiles.keys.join(", ")}';
        }
        final request = buildMixRequest(
          profile: profile,
          prompt: args['prompt'] as String? ?? '',
          targetLufs: (args['targetLufs'] as num?)?.toDouble(),
          masterOnly: args['masterOnly'] as bool? ?? false,
        );
        final result = await mixAnalyze(
          prompt: request.payload['prompt'] as String,
          targetLufs: (request.payload['targetLufs'] as num).toDouble(),
          truePeak: (request.payload['truePeak'] as num).toDouble(),
          profile: request.payload['profile'] as int,
          masterOnly: args['masterOnly'] as bool? ?? false,
          roleBalanceDb:
              request.roleBalanceDb.isEmpty ? null : request.roleBalanceDb,
          gentle: request.payload['gentle'] as bool?,
          allowEq: request.payload['allowEq'] as bool?,
          allowDynamics: request.payload['allowDynamics'] as bool?,
        );
        final encoded = jsonEncode(result);
        final warnings = (result['warnings'] as List?)?.join('; ');
        return (warnings == null || warnings.isEmpty)
            ? encoded
            : 'Aviso (no aplicado por el controlador): $warnings\n$encoded';
      },
    ),
    AgentTool(
      name: 'mix_state',
      description:
          'Estado del análisis de mezcla. Espera hasta ~25 s a que termine y '
          'devuelve el report completo (issues con id, niveles, sugerencias). '
          'Si aún sigue en curso, vuelve a llamarla UNA sola vez más tarde; '
          'no sondees en bucle.',
      parameters: const {},
      run: (_) async => jsonEncode(await mixState()),
    ),
    AgentTool(
      name: 'mix_apply',
      description:
          'Aplica correcciones de mezcla como UNA entrada de undo: el plan '
          'completo, un issue por id, o moves JSON del report.',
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
    if (musicvaeMelody != null)
      AgentTool(
        name: 'musicvae_melody',
        description:
            'Regenera la MELODÍA de una pista con el modelo Magenta MusicVAE '
            'local (no es un LLM): inferencia real con los modelos instalados. '
            'Aplica el clip resultante como UNA entrada de undo. Requiere los '
            'modelos AI instalados; si no lo están devolverá un error claro.',
        parameters: {
          'track_id': {
            'type': 'integer',
            'description':
                'pista destino; si se omite, la primera pista de '
                'melodía MIDI con clips',
          },
          'bars': {
            'type': 'integer',
            'description': 'compases a generar (def 8)',
          },
          'seed': {'type': 'integer'},
        },
        run: (args) async {
          final result = await musicvaeMelody(
            trackId: (args['track_id'] as num?)?.toInt(),
            bars: (args['bars'] as num?)?.toInt() ?? 8,
          );
          return jsonEncode(result);
        },
      ),
    AgentTool(
      name: 'engine_command',
      description:
          'Edición precisa de bajo nivel sobre el proyecto en vivo. Comandos: '
          'transport.tempo {bpm} · track.add {name, type?: "instrument"|"audio"} '
          '· track.set_instrument {track_id, instrument: "ezsynth:<preset>|'
          'gm:<n>|ezorq:<programa>|vst:<uid>"} · mixer.set_track {track_id, '
          'volume_db?, pan?, mute?, solo?} · fx.add {track_id, plugin} (los VST '
          'externos cargan en segundo plano: si fx.set_param dice que aún no '
          'hay efecto vivo, reintenta en unos segundos) · '
          'fx.remove {track_id, slot} · fx.bypass {track_id, slot, bypass} · '
          'fx.params {track_id, slot} (lista parámetros con valores actuales) · '
          'fx.set_param {track_id, slot, param_id, value NORMALIZADO 0-1} · '
          'clip.move {clip_id, start_beat} · clip.remove {clip_id} · '
          'project.undo {}. Devuelve {revision} o un error claro.',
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
  // Búsqueda web: consultar referencias (artistas, estilos, épocas) antes
  // de traducirlas a intención musical.
  if (webSearch != null) {
    tools.add(
      AgentTool(
        name: 'web_search',
        description:
            'Busca en internet información ACTUAL (artistas, bandas sonoras, '
            'subgéneros, épocas, referencias del usuario). Devuelve títulos, '
            'extractos y urls. Úsala cuando el usuario mencione algo que no '
            'conoces con seguridad, para traducir la referencia a ánimo, '
            'instrumentos, modo y energía de compose.',
        parameters: {
          'query': {'type': 'string'},
        },
        run: (args) async {
          final query = args['query'] as String? ?? '';
          if (query.trim().isEmpty) {
            return jsonEncode({'error': 'falta query'});
          }
          return jsonEncode(await webSearch(query));
        },
      ),
    );
  }

  // Investigación profunda de una referencia musical.
  if (researchReference != null) {
    tools.add(
      AgentTool(
        name: 'research_reference',
        description:
            'Investiga a fondo una referencia musical (artista, obra, BSO, '
            'proyecto): busca su estructura, instrumentación, partituras y '
            'armonía, y LEE las fuentes (Wikipedia/IMSLP/MuseScore/analysis). '
            'Devuelve resultados con extractos y textos de páginas. Úsala '
            'SIEMPRE que el usuario mencione un autor u obra antes de componer, '
            'y traduce los hallazgos a los parámetros de compose: modo, bpm, '
            'estructura, instrumentos, chords y melody.',
        parameters: {
          'reference': {
            'type': 'string',
            'description':
                'autor — obra (p.ej. "Kevin Penkin — Made in Abyss")',
          },
        },
        requiredParameters: const ['reference'],
        run: (args) async {
          final reference = (args['reference'] as String? ?? '').trim();
          if (reference.isEmpty) {
            return jsonEncode({'error': 'falta la referencia'});
          }
          return jsonEncode(await researchReference(reference));
        },
      ),
    );
  }
  // Lectura de una página concreta (tras una búsqueda o investigación).
  if (webFetch != null) {
    tools.add(
      AgentTool(
        name: 'web_fetch',
        description:
            'Lee una página web y devuelve su texto limpio (máx ~7k chars). '
            'Úsala para leer la fuente más relevante de research_reference / '
            'web_search: Wikipedia, IMSLP, MuseScore, análisis, entrevistas… '
            'Extrae hechos concretos (estructura, instrumentos, tonalidad, '
            'motivos melódicos), no impresiones.',
        parameters: {
          'url': {'type': 'string'},
        },
        requiredParameters: const ['url'],
        run: (args) async {
          final url = (args['url'] as String? ?? '').trim();
          if (url.isEmpty) return jsonEncode({'error': 'falta url'});
          return jsonEncode(await webFetch(url));
        },
      ),
    );
  }
  // Búsqueda de archivos MIDI de la referencia (notas exactas).
  if (findMidi != null) {
    tools.add(
      AgentTool(
        name: 'find_midi',
        description:
            'Busca archivos MIDI (.mid) de la referencia en la web. Un MIDI '
            'tiene las NOTAS EXACTAS: tonalidad, tempo, compás, acordes por '
            'compás y motivo melódico. Úsala cuando necesites el material '
            'real de la obra (melodía/armonía exacta), porque MuseScore no '
            'es legible (JS) y Hooktheory solo da acordes en texto. '
            'Combina con read_midi sobre la url elegida.',
        parameters: {
          'query': {
            'type': 'string',
            'description': 'p. ej. "genshin impact main theme midi"',
          },
        },
        requiredParameters: const ['query'],
        run: (args) async {
          final query = (args['query'] as String? ?? '').trim();
          if (query.isEmpty) return jsonEncode({'error': 'falta query'});
          final results = await findMidi(query);
          return jsonEncode({
            'candidatos': results,
            'nota': 'elige el más fiel al tema original y pásalo a read_midi',
          });
        },
      ),
    );
  }
  // Lectura de un MIDI concreto: notas, acordes y motivo reales.
  if (readMidi != null) {
    tools.add(
      AgentTool(
        name: 'read_midi',
        description:
            'Descarga y analiza un archivo MIDI (url directa .mid o página '
            'de detalle de BitMIDI). Devuelve: tempo, compás, tonalidad, '
            'pistas con rangos, ACORDES POR COMPÁS y el MOTIVO melódico en '
            'grados de escala + ritmo — usa `motivo` y `ritmo` DIRECTAMENTE '
            'en compose.melody y `acordes_por_compas` para compose.chords. '
            'Es la fuente más fiel que puedes tener de la referencia.',
        parameters: {
          'url': {'type': 'string'},
        },
        requiredParameters: const ['url'],
        run: (args) async {
          final url = (args['url'] as String? ?? '').trim();
          if (url.isEmpty) return jsonEncode({'error': 'falta url'});
          return jsonEncode(await readMidi(url));
        },
      ),
    );
  }
  // Ficha de un efecto/instrumento instalado: requiere knowledge base.
  if (pluginInfo != null) {
    tools.add(
      AgentTool(
        name: 'plugin_info',
        description:
            'Ficha completa de UN efecto o instrumento instalado: qué hace, '
            'para qué sirve y sus parámetros (con valores actuales si está '
            'insertado en una pista). Úsala antes de ajustar un efecto que no '
            'conozcas o cuando el usuario pregunte qué hace un plugin. El '
            'nombre debe coincidir con el catálogo (catalog).',
        parameters: {
          'nombre': {'type': 'string'},
          'track_id': {'type': 'integer'},
          'slot': {'type': 'integer'},
        },
        run: (args) async {
          final name = args['nombre'] as String? ?? '';
          if (name.isEmpty) return jsonEncode({'error': 'falta nombre'});
          final trackId = (args['track_id'] as num?)?.toInt();
          final slot = (args['slot'] as num?)?.toInt();
          return jsonEncode(await pluginInfo(name, trackId, slot));
        },
      ),
    );
  }
  return tools;
}

// ---------------------------------------------------------------------------
// Context summarization: the engine context is big (notes sampled, full
// catalog). The model needs the musical state, not megabytes.
// ---------------------------------------------------------------------------

/// Compact view of the live project for the `project_state` tool: musical
/// facts per track without note dumps or the catalog.
Map<String, dynamic> summarizeProjectContext(Map<String, dynamic> context) {
  final tracks = <Map<String, dynamic>>[];
  var totalNotes = 0;
  for (final t in (context['tracks'] as List? ?? const []).whereType<Map>()) {
    final clips = <Map<String, dynamic>>[];
    var trackNotes = 0;
    for (final c in (t['clips'] as List? ?? const []).whereType<Map>()) {
      final notes = (c['note_count'] as num?)?.toInt() ?? 0;
      trackNotes += notes;
      clips.add({
        'clip_id': c['clip_id'],
        'start_beat': c['start_beat'],
        'length_beats': c['length_beats'],
        'note_count': notes,
        if (c['pitch_low'] != null) 'pitch_low': c['pitch_low'],
        if (c['pitch_high'] != null) 'pitch_high': c['pitch_high'],
        if (c['muted'] == true) 'muted': true,
      });
    }
    totalNotes += trackNotes;
    tracks.add({
      'track_id': t['track_id'],
      'name': t['name'],
      'type': t['type'],
      'role': t['role'],
      'instrument': t['instrument'],
      if (t['instrument_uid'] != null) 'instrument_uid': t['instrument_uid'],
      'volume_db': t['volume_db'],
      'pan': t['pan'],
      if (t['muted'] == true) 'muted': true,
      if (t['solo'] == true) 'solo': true,
      'clips': clips,
    });
  }
  final analysis = context['analysis'];
  return {
    'tempo_bpm': context['tempo_bpm'],
    'beats_per_bar': context['beats_per_bar'],
    'key': context['key'],
    'has_material': context['has_material'],
    'window_start_beat': context['window_start_beat'],
    'window_end_beat': context['window_end_beat'],
    if (context['chord_line'] is String &&
        (context['chord_line'] as String).isNotEmpty)
      'chord_line': context['chord_line'],
    if (analysis is Map) ...{
      'density_per_beat': analysis['density_per_beat'],
      'median_pitch': analysis['median_pitch'],
      if (analysis['heard'] != null) 'heard': analysis['heard'],
    },
    'track_count': tracks.length,
    'notes_total': totalNotes,
    'tracks': tracks,
  };
}

/// Compact but complete view of the installed sound catalog for the
/// `catalog` tool. GM program index = its `gm:` token number.
Map<String, dynamic> summarizeCatalog(Map<String, dynamic> context) {
  final available = context['available_instruments'];
  if (available is! Map) return {'error': 'catálogo no disponible'};
  final vst = <String>[];
  for (final p
      in (available['vst_instruments'] as List? ?? const []).whereType<Map>()) {
    vst.add('${p['name']} — ${p['token']}');
  }
  // Efectos insertables con fx.add (nombre EXACTO) y sus built-ins EZ con
  // parámetros ajustables por fx.set_param. COMPACTO: el catálogo debe
  // seguir cabiendo entero en el límite del wire (30k); el detalle vivo de
  // cada slot lo da fx.params.
  final vstFx = <String>[];
  for (final p
      in (available['vst_effects'] as List? ?? const []).whereType<Map>()) {
    final cat = p['category'] as String? ?? '';
    vstFx.add(
      '${p['name']}'
      '${cat.isEmpty ? '' : ' ($cat)'}'
      ' — fabricante ${p['manufacturer']}',
    );
  }
  final ezFx = <Map<String, dynamic>>[];
  for (final f
      in (available['builtin_fx'] as List? ?? const []).whereType<Map>()) {
    final params = <String>[];
    for (final p in (f['params'] as List? ?? const []).whereType<Map>()) {
      final unit = p['unit'] as String? ?? '';
      params.add(
        '${p['id']} ${p['name']}'
        '${unit.isEmpty ? '' : ' ($unit)'}'
        ' defecto=${p['default']}',
      );
    }
    ezFx.add({'nombre': f['name'], 'params': params});
  }
  return {
    'tokens': available['tokens'],
    'ezsynth_presets': available['ezsynth_presets'],
    'ezinst_programs': {
      'nota': 'El índice de la lista es su número gm:',
      'nombres': available['ezinst_programs'],
    },
    'ezorq_programs': available['ezorq_programs'],
    'ezorq_hint': available['ezorq_hint'],
    'ezdrums_kits': available['ezdrums_kits'],
    'vst_instruments': vst,
    'efectos_vst_externos': vstFx,
    'efectos_builtin_ez': ezFx,
    if (available['fx_hint'] != null) 'fx_hint': available['fx_hint'],
  };
}

/// Valida un plan JSON con las mismas reglas que el engine (sin red).
String validatePlanJson(String planJson) {
  final plan = ArrangementPlan.fromJson(
    jsonDecode(planJson) as Map<String, dynamic>,
  );
  final errors = plan.validate();
  return errors.isEmpty ? 'OK' : errors.join('; ');
}

/// Helper: contexto del proyecto tipado para análisis previo a componer.
ProjectState stateFromContext(Map<String, dynamic> context) =>
    ProjectState.fromContextJson(context);
