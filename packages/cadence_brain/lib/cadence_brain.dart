// Cadence Brain — local music intelligence for EZMusicProduction.
//
// Knowledge core (this export): music theory, instrument profiles for every
// sound family of the app, effect schemas with real parameter ids, and the
// style library. Later layers (world model, composer, corpus, learning,
// control, MCP) build on top of these.
library;

export 'src/knowledge/effects.dart';
export 'src/knowledge/builtin_fx_docs.dart';
export 'src/knowledge/instruments.dart';
export 'src/knowledge/midi_summary.dart';
export 'src/knowledge/mix_profiles.dart';
export 'src/knowledge/program_manual.dart';
export 'src/knowledge/styles.dart';
export 'src/knowledge/theory.dart';
export 'src/compose/brain.dart';
export 'src/corpus/corpus.dart';
export 'src/compose/generators/bass.dart';
export 'src/compose/generators/chords.dart';
export 'src/compose/generators/drums.dart';
export 'src/compose/generators/melody.dart';
export 'src/compose/harmony.dart';
export 'src/compose/intent.dart';
export 'src/compose/melody_idea.dart';
export 'src/compose/plan_builder.dart';
export 'src/compose/planner.dart';
export 'src/compose/rng.dart';
export 'src/control/app_controller.dart';
export 'src/control/remote_app_controller.dart';
export 'src/mcp/server.dart';
export 'src/agent/tools.dart';
export 'src/agent/loop.dart';
export 'src/learn/events.dart';
export 'src/learn/patterns.dart';
export 'src/learn/preferences.dart';
export 'src/world/analyzer.dart';
export 'src/world/plan.dart';
export 'src/world/project_state.dart';
