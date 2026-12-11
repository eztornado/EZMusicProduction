# cadence_brain

Local music intelligence for **EZMusicProduction**. Pure Dart: no LLM, no
network, no Flutter dependency — everything runs offline and is fully
deterministic given a seed.

This package is the knowledge core of the "Cadence Brain" (see
`docs/design/ai-brain.md` and issue #2). Later layers build on it:

```
knowledge/  ← this package: theory, instruments, effects, styles
world/      project state + musical analysis (upcoming)
compose/    intent → plan → arrangement JSON (upcoming)
corpus/     reference songs + retrieval (upcoming)
learn/      event store, pattern extraction, preferences (upcoming)
control/    AppController: local (C ABI) and remote (WebSocket) (upcoming)
mcp/        MCP stdio server exposing the app to external agents (upcoming)
```

## What's inside

### `theory.dart`
- Note names EN/ES (`C4`, `Sol#3`), scales and modes, chord building,
  absolute chord symbols (`Am7`, `Bbmaj7`) and Roman numerals (`i-VI-III-VII`)
  with correct diatonic triads and the harmonic-minor dominant.
- Key detection with Krumhansl-Kessler profiles (same numbers as the C++
  engine in `engine/src/ai_generation.cpp`).
- Voice-leading helpers (voicings with root in bass, parallel fifths), swing,
  Euclidean rhythms and the General MIDI drum map.

### `instruments.dart`
Profiles for every sound family of the app, with real identifiers from the
engine: EZSynth 2 preset categories (`Bass ·`, `Pad ·`, …), EZDrums kits
(`Trap 808`, `Latina`, …), EZOrchestra programs (`violin`, `cello`, …),
General MIDI programs, plus VST3/AU name heuristics. Each profile carries the
writing range, sweet register, polyphony, frequency footprint and mix starting
points. `InstrumentCatalog.fromJson` mirrors the engine's
`available_instruments` object and `pickInstrument()` casts a role to the best
installed sound.

### `effects.dart`
The ten built-in EZ effects with their **real** parameter ids, ranges,
defaults and choice lists (mirrored from `engine/src/ez*.cpp`), plus
production recipes per instrument role and per master tone profile. Every
recipe validates against the schemas.

### `styles.dart`
Twelve styles (pop, rock, edm, trap, reggaetón, lofi, rnb, folk, cinematic,
latin, funk, synthwave) with tempo ranges, weighted progressions, 16-step drum
patterns on GM notes, bass/chord/melody behaviour, arrangement forms,
orchestration plans by section intensity and mixing tone profiles. The same
file provides deterministic style matching for free text (EN/ES, accent-folded).

## Development

```bash
cd packages/cadence_brain
dart pub get
dart analyze
dart test
```

CI runs the same commands via `.github/workflows/brain-tests.yml`.
