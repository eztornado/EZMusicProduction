// App control surface: the same high-level commands the brain needs to take
// over the application, whether it runs inside the DAW (local C ABI) or from
// outside (MCP over the remote WebSocket protocol).
//
// The engine contract is the engine's remote protocol (see
// docs/design/remote-control.md) extended with the brain commands:
// project.context, arrange.applyPlan, mix.analyze, mix.poll, mix.apply.
library;

import 'dart:async';

import '../compose/brain.dart';
import '../world/project_state.dart';

/// Errors surfaced by any controller implementation.
class ControllerException implements Exception {
  const ControllerException(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => 'ControllerException($code): $message';
}

/// One high-level command against the running application.
abstract interface class AppController {
  /// Full read-only project context (tempo, key, chords, tracks, catalog).
  Future<Map<String, dynamic>> projectContext({
    int trackId = -1,
    double anchor = 0,
    int bars = 16,
  });

  /// Applies a validated arrangement plan as ONE undo entry. The project is
  /// untouched when the plan is invalid. Returns {revision, summary}.
  Future<Map<String, dynamic>> applyArrangementPlan(String planJson);

  /// Starts the offline mix analysis. Poll [mixState] until ready.
  Future<Map<String, dynamic>> mixAnalyze({
    String prompt = '',
    double targetLufs = -14,
    double truePeak = -1,
    int profile = -1,
    bool masterOnly = false,
    int maxIssues = 12,
  });

  /// Polls the mix analysis state; `report` present when ready.
  Future<Map<String, dynamic>> mixState();

  /// Applies the whole mix plan, one issue's fixes, or raw moves.
  Future<Map<String, dynamic>> mixApply({String? issueId, String? movesJson});

  /// Full project + transport state.
  Future<Map<String, dynamic>> projectState();

  /// Convenience: tempo change (revision comes back).
  Future<Map<String, dynamic>> setTempo(double bpm);

  /// Convenience: add an instrument/audio track.
  Future<Map<String, dynamic>> addTrack(String name,
      {int colorIndex = 0, bool instrument = true});

  /// Releases the connection/resources.
  Future<void> close();
}

/// Parses an engine context JSON into the brain's ProjectState.
ProjectState contextToProjectState(Map<String, dynamic> context) =>
    ProjectState.fromContextJson(context);

/// A plan-ready helper: applies a [BrainResult] through any controller.
/// Controllers that can clear tracks (fix mode) implement CommandController.
Future<Map<String, dynamic>> applyBrainResult(
  CommandController controller,
  BrainResult result,
) async {
  if (!result.isValid) {
    throw ControllerException('invalid_plan', result.errors.join('; '));
  }
  // Fix mode replaces track content: clear those tracks first via undo-safe
  // operations. The remote protocol clears clips explicitly.
  if (result.requiresClearTracks.isNotEmpty) {
    final state = await controller.projectState();
    final tracks = (state['state']?['tracks'] as List?) ?? const [];
    for (final track in tracks.whereType<Map>()) {
      final id = (track['id'] as num?)?.toInt() ?? -1;
      if (!result.requiresClearTracks.contains(id)) continue;
      for (final clip in ((track['clips'] as List?) ?? const []).whereType<Map>()) {
        await controller.command('clip.remove', {'clipId': clip['id']});
      }
    }
  }
  return controller.applyArrangementPlan(result.plan.toJsonString());
}

/// Extension point so controllers can expose protocol-level commands beyond
/// the typed interface (clip moves, fx params…).
abstract class CommandController implements AppController {
  Future<Map<String, dynamic>> command(String cmd, Map<String, dynamic> params);
}
