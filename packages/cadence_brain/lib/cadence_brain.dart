// Cadence Brain — local music intelligence for EZMusicProduction.
//
// Knowledge core (this export): music theory, instrument profiles for every
// sound family of the app, effect schemas with real parameter ids, and the
// style library. Later layers (world model, composer, corpus, learning,
// control, MCP) build on top of these.
library;

export 'src/knowledge/effects.dart';
export 'src/knowledge/instruments.dart';
export 'src/knowledge/styles.dart';
export 'src/knowledge/theory.dart';
export 'src/world/analyzer.dart';
export 'src/world/plan.dart';
export 'src/world/project_state.dart';
