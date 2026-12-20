// Local implementation of the brain's control surface: talks to the engine
// through the stable C ABI, in-process. This is what the Studio Brain dialog
// uses — the same interface the MCP server exposes remotely, so both paths
// have identical semantics (context → plan → one undo entry).
import 'dart:convert';
import 'dart:math' as math;

import 'package:cadence_brain/cadence_brain.dart';

import '../engine/cadence_bindings.dart';

class LocalAppController implements CommandController {
  LocalAppController(this.engine);

  final CadenceEngine engine;

  /// Identity for controller re-binding (multi-window / test engines).
  int get engineHandleAddress => engine.handleAddress;

  String? get _lastError {
    try {
      final error = engine.lastError;
      return error.isEmpty ? null : error;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Map<String, dynamic>> projectContext({
    int trackId = -1,
    double anchor = 0,
    int bars = 16,
  }) async {
    final json = engine.aiContextJson(
      selectedTrackId: trackId,
      anchorSeconds: anchor,
      bars: bars,
    );
    final decoded = jsonDecode(json);
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  @override
  Future<Map<String, dynamic>> applyArrangementPlan(String planJson) async {
    final before = engine.projectRevision;
    if (!engine.applyAiArrangement(planJson)) {
      throw ControllerException(
        'invalid_argument',
        _lastError ?? 'the engine rejected the plan',
      );
    }
    // El plan se compone a un BPM concreto (p. ej. 74 en una balada): el
    // transporte debe adoptarlo. Antes el resumen decía 74 pero el proyecto
    // seguía a 120 y la pieza sonaba al doble de velocidad.
    var planTempo = _planTempo(planJson);
    if (planTempo != null && planTempo >= 20 && planTempo <= 300 &&
        (engine.tempoBpm - planTempo).abs() > 0.01) {
      engine.setTempoBpm(planTempo);
    }
    return {
      'revision': engine.projectRevision,
      'previousRevision': before,
      if (engine.aiArrangementResultJson.isNotEmpty)
        'summary': jsonDecode(engine.aiArrangementResultJson),
    };
  }

  @override
  Future<Map<String, dynamic>> mixAnalyze({
    String prompt = '',
    double targetLufs = -14,
    double truePeak = -1,
    int profile = -1,
    bool masterOnly = false,
    int maxIssues = 12,
  }) async {
    final started = engine.startMixAnalysis(
      prompt: prompt,
      targetLufs: targetLufs,
      truePeakDb: truePeak,
      profile: profile,
      masterOnly: masterOnly,
      maxIssues: maxIssues,
    );
    if (!started) {
      throw ControllerException('bad_request', _lastError ?? 'analysis did not start');
    }
    return {'state': engine.mixAnalysisState};
  }

  @override
  Future<Map<String, dynamic>> mixState() async {
    final state = engine.mixAnalysisState;
    return {
      'state': state,
      'running': state == 1,
      if (state == 2 && engine.mixAnalysisJson.isNotEmpty)
        'report': jsonDecode(engine.mixAnalysisJson),
    };
  }

  @override
  Future<Map<String, dynamic>> mixApply({String? issueId, String? movesJson}) async {
    final ok = movesJson != null
        ? engine.applyMixMoves(movesJson)
        : issueId != null
            ? engine.applyMixIssue(issueId)
            : engine.applyMixPlan();
    if (!ok) {
      throw ControllerException('invalid_argument', _lastError ?? 'nothing applied');
    }
    return {
      'revision': engine.projectRevision,
      if (engine.mixApplyResultJson.isNotEmpty)
        'applied': jsonDecode(engine.mixApplyResultJson),
    };
  }

  @override
  Future<Map<String, dynamic>> projectState() async {
    final tracks = <Map<String, dynamic>>[];
    final trackTotal = engine.trackCount;
    for (var t = 0; t < trackTotal; t++) {
      final trackId = engine.trackIdAt(t);
      final clips = <Map<String, dynamic>>[];
      final clipCount = engine.trackClipCount(trackId);
      for (var c = 0; c < clipCount; c++) {
        final clipId = engine.clipIdAt(trackId, c);
        if (clipId > 0) {
          clips.add({'id': clipId, 'isMidi': engine.clipIsMidi(clipId)});
        }
      }
      tracks.add({'id': trackId, 'clips': clips});
    }
    return {
      'state': {
        'revision': engine.projectRevision,
        'tracks': tracks,
      },
    };
  }

  @override
  Future<Map<String, dynamic>> setTempo(double bpm) async {
    if (!engine.setTempoBpm(bpm)) {
      throw ControllerException('invalid_argument', _lastError ?? 'tempo rejected');
    }
    return {'tempoBpm': bpm, 'revision': engine.projectRevision};
  }

  @override
  Future<Map<String, dynamic>> addTrack(
    String name, {
    int colorIndex = 0,
    bool instrument = true,
  }) async {
    final trackId = engine.addTrack(name, colorIndex,
        type: instrument ? 1 : 0);
    if (trackId <= 0) {
      throw ControllerException('invalid_argument', _lastError ?? 'track not added');
    }
    return {'trackId': trackId, 'revision': engine.projectRevision};
  }

  @override
  Future<Map<String, dynamic>> command(String cmd, Map<String, dynamic> params) async {
    switch (cmd) {
      case 'transport.tempo':
        final bpm = (params['bpm'] as num?)?.toDouble() ?? 0;
        if (bpm <= 0 || !engine.setTempoBpm(bpm)) {
          throw ControllerException('invalid_argument', 'tempo rejected');
        }
        return {'tempoBpm': bpm, 'revision': engine.projectRevision};
      case 'track.add':
        final name = params['name'] as String? ?? 'Track';
        final type = params['type'] as String? ?? 'instrument';
        final trackId = engine.addTrack(name, 0, type: type == 'audio' ? 0 : 1);
        if (trackId <= 0) {
          throw ControllerException('invalid_argument', 'track not added');
        }
        return {'trackId': trackId, 'revision': engine.projectRevision};
      case 'track.set_instrument':
        // Reuses the plan path: a minimal plan that only retunes the
        // instrument of an existing track (same resolver as compose plans:
        // ezsynth:<preset>, gm:<n>, ezorq:<programa>, vst:<uid>).
        final trackId = (params['track_id'] as num?)?.toInt() ?? -1;
        final instrument = params['instrument'] as String? ?? '';
        if (trackId <= 0 || instrument.isEmpty) {
          throw ControllerException('invalid_argument',
              'track.set_instrument necesita track_id e instrument');
        }
        final plan = jsonEncode({
          'tracks': [
            {'track_id': trackId, 'instrument': instrument, 'clips': []},
          ],
        });
        if (!engine.applyAiArrangement(plan)) {
          throw ControllerException(
              'invalid_argument', _lastError ?? 'instrument rejected');
        }
        return {
          'trackId': trackId,
          'instrument': instrument,
          'revision': engine.projectRevision,
        };
      case 'mixer.set_track':
        final trackId = (params['track_id'] as num?)?.toInt() ?? -1;
        if (trackId <= 0) {
          throw ControllerException('invalid_argument', 'track_id requerido');
        }
        final applied = <String>[];
        final volumeDb = params['volume_db'];
        if (volumeDb is num) {
          final linear = _dbToLinear(volumeDb.toDouble());
          if (engine.setTrackVolume(trackId, linear) != 0) {
            throw ControllerException('invalid_argument', 'volume rejected');
          }
          applied.add('volume');
        }
        final pan = params['pan'];
        if (pan is num) {
          if (engine.setTrackPan(trackId, pan.toDouble().clamp(-1, 1)) != 0) {
            throw ControllerException('invalid_argument', 'pan rejected');
          }
          applied.add('pan');
        }
        final mute = params['mute'];
        if (mute is bool) {
          engine.setTrackMute(trackId, mute);
          applied.add('mute');
        }
        final solo = params['solo'];
        if (solo is bool) {
          engine.setTrackSolo(trackId, solo);
          applied.add('solo');
        }
        if (applied.isEmpty) {
          throw ControllerException(
              'invalid_argument', 'nada que aplicar: volume_db, pan, mute o solo');
        }
        return {'trackId': trackId, 'applied': applied,
            'revision': engine.projectRevision};
      case 'fx.add':
        final trackId = (params['track_id'] as num?)?.toInt() ?? -1;
        final plugin = params['plugin'] as String? ?? '';
        if (trackId <= 0 || plugin.isEmpty) {
          throw ControllerException(
              'invalid_argument', 'fx.add necesita track_id y plugin');
        }
        final index = _fxPluginIndex(plugin);
        if (index < 0) {
          throw ControllerException('not_found', 'no hay ningún efecto "$plugin"');
        }
        if (engine.trackAddFx(trackId, index) != 0) {
          throw ControllerException(
              'invalid_argument', _lastError ?? 'fx rejected');
        }
        return {'trackId': trackId, 'plugin': plugin,
            'revision': engine.projectRevision};
      case 'fx.remove':
        final trackId = (params['track_id'] as num?)?.toInt() ?? -1;
        final slot = (params['slot'] as num?)?.toInt() ?? -1;
        if (trackId <= 0 || slot < 0) {
          throw ControllerException(
              'invalid_argument', 'fx.remove necesita track_id y slot');
        }
        if (engine.trackRemoveFx(trackId, slot) != 0) {
          throw ControllerException(
              'invalid_argument', _lastError ?? 'fx not removed');
        }
        return {'trackId': trackId, 'slot': slot,
            'revision': engine.projectRevision};
      case 'fx.bypass':
        final trackId = (params['track_id'] as num?)?.toInt() ?? -1;
        final slot = (params['slot'] as num?)?.toInt() ?? -1;
        final bypass = params['bypass'] == true;
        if (trackId <= 0 || slot < 0) {
          throw ControllerException(
              'invalid_argument', 'fx.bypass necesita track_id y slot');
        }
        if (engine.trackSetFxBypass(trackId, slot, bypass) != 0) {
          throw ControllerException(
              'invalid_argument', _lastError ?? 'bypass rejected');
        }
        return {'trackId': trackId, 'slot': slot, 'bypass': bypass,
            'revision': engine.projectRevision};
      case 'fx.params':
        final trackId = (params['track_id'] as num?)?.toInt() ?? -1;
        final slot = (params['slot'] as num?)?.toInt() ?? -1;
        if (trackId <= 0 || slot < 0) {
          throw ControllerException(
              'invalid_argument', 'fx.params necesita track_id y slot');
        }
        final json = jsonDecode(engine.trackFxParams(trackId, slot));
        if (json is Map && json['error'] != null) {
          throw ControllerException('not_found', '${json['error']}');
        }
        return json;
      case 'fx.set_param':
        final trackId = (params['track_id'] as num?)?.toInt() ?? -1;
        final slot = (params['slot'] as num?)?.toInt() ?? -1;
        final paramId = params['param_id'] as String? ?? '';
        final value = (params['value'] as num?)?.toDouble();
        if (trackId <= 0 || slot < 0 || paramId.isEmpty || value == null) {
          throw ControllerException('invalid_argument',
              'fx.set_param necesita track_id, slot, param_id y value (0-1)');
        }
        if (value < 0 || value > 1) {
          throw ControllerException('invalid_argument',
              'value debe estar NORMALIZADO 0-1 (ver catalog/fx.params)');
        }
        if (engine.trackSetFxParam(trackId, slot, paramId, value) != 0) {
          throw ControllerException(
              'invalid_argument', _lastError ?? 'param rejected');
        }
        // Devuelve el estado real tras el ajuste para que el modelo verifique.
        final after = jsonDecode(
                engine.trackFxParam(trackId, slot, paramId))
            as Map<String, dynamic>;
        return {'trackId': trackId, 'slot': slot,
            'param': after, 'revision': engine.projectRevision};
      case 'clip.move':
        final clipId = (params['clip_id'] as num?)?.toInt() ?? -1;
        final startBeat = (params['start_beat'] as num?)?.toDouble() ?? -1;
        if (clipId <= 0 || startBeat < 0) {
          throw ControllerException(
              'invalid_argument', 'clip.move necesita clip_id y start_beat');
        }
        // Beats -> seconds at the CURRENT tempo (constant-tempo projects).
        final seconds = startBeat * 60.0 / engine.tempoBpm;
        engine.setClipStart(clipId, seconds);
        return {'clipId': clipId, 'startBeat': startBeat,
            'revision': engine.projectRevision};
      case 'clip.remove':
        final clipId = (params['clipId'] as num?)?.toInt() ?? -1;
        final removed = engine.removeClip(clipId);
        return {'removed': removed > 0, 'revision': engine.projectRevision};
      case 'project.undo':
        engine.undo();
        return {'revision': engine.projectRevision};
      default:
        throw ControllerException('unknown_command',
            'local command: $cmd (ver engine_command para la lista soportada)');
    }
  }

  double _dbToLinear(double db) => math.pow(10.0, db / 20.0).toDouble();

  /// Index of an installed effect plugin by (case-insensitive) substring.
  int _fxPluginIndex(String name) {
    final query = name.toLowerCase();
    for (var i = 0; i < engine.pluginCount; i++) {
      if (engine.pluginNameAt(i).toLowerCase().contains(query)) return i;
    }
    return -1;
  }

  @override
  Future<void> close() async {}
}

/// BPM declarado por un plan de arreglo (`tempo_bpm`, raíz o dentro de
/// `plan`/`arrangement`). null si el plan no lo trae.
double? _planTempo(String planJson) {
  try {
    var root = jsonDecode(planJson);
    if (root is! Map) return null;
    for (final wrapper in const ['plan', 'arrangement']) {
      final nested = root[wrapper];
      if (nested is Map) {
        root = nested;
        break;
      }
    }
    final raw = root['tempo_bpm'] ?? root['tempo'];
    if (raw is num) return raw.toDouble();
    return double.tryParse('${raw ?? ''}');
  } on FormatException {
    return null;
  }
}
