// Local implementation of the brain's control surface: talks to the engine
// through the stable C ABI, in-process. This is what the Studio Brain dialog
// uses — the same interface the MCP server exposes remotely, so both paths
// have identical semantics (context → plan → one undo entry).
import 'dart:convert';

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
      case 'clip.remove':
        final clipId = (params['clipId'] as num?)?.toInt() ?? -1;
        final removed = engine.removeClip(clipId);
        return {'removed': removed > 0, 'revision': engine.projectRevision};
      case 'project.undo':
        engine.undo();
        return {'revision': engine.projectRevision};
      default:
        throw ControllerException('unknown_command', 'local command: $cmd');
    }
  }

  @override
  Future<void> close() async {}
}
