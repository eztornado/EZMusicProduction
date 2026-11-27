# MUSIO interoperability

MUSIO is installed on this machine as a commercial AU/VST3 instrument with a
large proprietary content store. EZOrquestra does **not** decode, repackage or
redistribute that content.

## What was evaluated

- `/Users/Shared/Musio Connect` — the installed content store. Its samples use
  the proprietary `.mwc` container (`MWC1` / `PLP1` headers); there is no
  documented public format or export manifest.
- `/Library/Audio/Plug-Ins/Components/Musio.component` — the installed Audio
  Unit. This is the supported integration point: EZMusicProduction already
  hosts AU/VST3 instruments, so a MUSIO track can be used without copying its
  samples into another sampler.
- MUSIO's browser and performance controls were reviewed only for general
  interaction patterns (searchable categories, articulation lists, expressive
  performance controls). EZOrquestra's visual identity, code and assets are
  original.

## Why the samples are not bundled

The `.mwc` store is commercial content. Decoding it, converting it, or shipping
it inside EZOrquestra would bypass MUSIO's licence and could not be distributed
safely. EZOrquestra therefore keeps its own Alpine Project-style WAV/JSON
library and exposes the user's licensed MUSIO installation through the normal
plugin host.

## Adding a native MUSIO path later

A supported integration would require one of:

1. a documented MUSIO export/interchange format, or
2. explicit permission from the content owner to read the store, and
3. a licence review covering offline rendering and redistribution.

Until then, the safe workflow is: create a MUSIO instrument track in
EZMusicProduction, automate it with the host, and use EZOrquestra's Pitch Lab
for libraries whose samples the project is allowed to manage directly.
