# Cadence Brain — arquitectura de la IA local

Este documento describe el sistema de inteligencia musical local de
EZMusicProduction: composición, arreglo, corrección y mezcla **sin LLM, sin
red y sin claves de API**. Todo el conocimiento vive en datos versionados en
el repositorio; todo el aprendizaje vive en ficheros locales del usuario.

Estado: implementado (PRs 1-6), integrado en la UI (PR 7).

## 1. Principios

1. **Sin modelo de lenguaje**: la comprensión del prompt es de reglas
   (ES/EN, plegado de acentos, scoring difuso contra vocabulario). La
   creación musical es generativa simbólica (MIDI) guiada por conocimiento.
2. **Determinismo**: misma (prompt, semilla, preferencias) → mismo plan,
   siempre. Auditable y reproducible.
3. **Conocimiento como datos**: estilos, instrumentos y efectos son ficheros
   Dart puros con contenido musical real, no prompts.
4. **Contratos de engine**: el brain solo produce un plan JSON que el engine
   ya sabe validar y aplicar atómicamente (una entrada de undo).
5. **Privacidad**: eventos y preferencias en el perfil local del usuario
   (`~/Library/Cadence/brain/`). Nada sale del equipo.

## 2. Capas

```
packages/cadence_brain/ (Dart puro — sin Flutter)
├─ knowledge/   teoría · instrumentos · efectos · 12 estilos
├─ world/       estado de proyecto · análisis musical · validador de planes
├─ compose/     intención · planificador · generadores · plan builder · brain
├─ corpus/      18 canciones de referencia + retrieval
├─ learn/       eventos JSONL · extracción de patrones · preferencias
├─ control/     AppController (interfaz) · RemoteAppController (WebSocket)
└─ mcp/         servidor MCP stdio (JSON-RPC 2.0)

ui/lib/ai/      LocalAppController (C ABI) · BrainService (eventos+feedback)
ui/lib/ui/      studio_brain_dialog.dart (Studio Brain)
engine/src/     remote_server.cpp: project.context · arrange.applyPlan ·
                mix.analyze/poll/apply
```

### 2.1 Knowledge (`src/knowledge/`)

- **theory.dart**: notas EN/ES, escalas/modos, acordes, numerales romanos con
  tríadas diatónicas y dominante de menor armónico, detección de tonalidad
  Krumhansl-Kessler (mismos perfiles que `ai_generation.cpp`), voice-leading,
  swing, ritmos euclidianos, drum map GM.
- **instruments.dart**: perfiles con identificadores reales — categorías
  EZSynth 2 (`Bass ·`, `Pad ·`…), kits EZDrums (`Trap 808`, `Latina`…),
  programas EZOrchestra, 128 GM, heurísticas de nombres para VST3/AU. Rango
  de escritura, registro idóneo, politelia, huella frecuencial y mezcla.
- **effects.dart**: los 10 efectos EZ con ids/rangos/choices reales de
  `engine/src/ez*.cpp` y recetas por rol y perfil de tono del máster.
- **styles.dart**: 12 estilos (pop, rock, edm, trap, reggaetón, lofi, rnb,
  folk, cinematic, latin, funk, synthwave) con tempos, progresiones
  ponderadas, grooves en rejilla de 16 pasos, formas, orquestación por
  intensidad de sección y perfiles de mezcla compatibles con `mixai`.
- **mix_profiles.dart**: los perfiles de mezcla por estilo como datos —
  objetivo LUFS, true-peak, índice de perfil tonal del engine, guardas
  (gentle / EQ / dinámica) y deltas de balance por rol sobre los defectos de
  `mixai.cpp` (un test de paridad compara las tablas contra el C++).
  `buildMixRequestForStyle` produce el payload exacto de `mix.analyze`;
  el prompt del usuario gana para lo que sepa expresar porque el engine
  interpreta el prompt DESPUÉS de aplicar el perfil.

### 2.2 World (`src/world/`)

- **plan.dart**: modelo del `ArrangementPlan` del engine con validador de
  paridad exacta con `parseArrangementPlan` (alias, clamps, límites
  16/16/4000/12000, beats máx. 4096). Compuerta local: si no valida aquí,
  no se envía al engine.
- **project_state.dart**: `ProjectState` desde el contexto JSON del engine
  (tempo, compás, tonalidad, acordes por compás, pistas/clips/notas,
  `available_instruments`).
- **analyzer.dart**: detección de tonalidad (KK con énfasis de bajo ×1.4 y
  bajada de compás ×1.35), acordes por compás por scoring, densidad,
  registro, cobertura por roles. La tonalidad del proyecto es autoridad; la
  detección local queda expuesta para detectar desacuerdos (modo corregir).

### 2.3 Compose (`src/compose/`)

Flujo: `prompt → Intent → CompositionPlan → notas → ArrangementPlan`.

- **intent.dart**: tarea (componer/ampliar/completar/corregir/mezclar),
  estilo con confianza y alternativas, hints de tempo/tonalidad/compases,
  energía (alegre/triste/oscuro/épico), roles pedidos y excluidos.
- **planner.dart**: hoja de decisiones — tonalidad (proyecto > prompt >
  corpus > estilo+energía), tempo (el del proyecto manda), forma, progresión
  ponderada (conocimiento × preferencias aprendidas), orquestación por
  intensidad, reparto de instrumentos del catálogo instalado.
- **generators/**:
  - drums: patrones de estilo + fills + crashes + swing + humanize (GM).
  - bass: roots8ths / offbeat8 / sub808 / syncopated16 / tumbao / longNotes,
    siempre tonos de acorde.
  - chords/pads/arps: voicings con voice-leading entre compases, stabs,
    arp16/8, montuno alineado a clave, swells.
  - melody: motivo + desarrollo (secuencia, inversión, call-response),
    anclas a tonos de acorde en tiempos fuertes, snap a escala, frases con
    respiración, resolución monofónica.
- **brain.dart**: orquestador — `compose` / `extend` (continúa tras el
  material, conservando tonalidad/tempo) / `complement` (solo roles
  ausentes) / `fix` (pliega registros, ajusta a tonalidad, deduplica;
  devuelve lista de pistas a limpiar antes de aplicar).

### 2.4 Corpus (`src/corpus/`)

18 canciones internas arregladas (descriptores completos: forma, progresión,
tonalidad, tempo, grooves, ánimos). Retrieval por estilo/tempo/modo/energía/
ánimo; el mejor match inspira forma+progresión+tonalidad de composiciones
frescas. Opciones explícitas y proyecto existente siempre ganan.

### 2.5 Learn (`src/learn/`)

- **events.dart**: JSONL append-only — generaciones, veredictos
  (aceptado/rechazado/parcial + roles editados). Tolera líneas corruptas.
- **patterns.dart**: patrones de proyectos y planes — progresión en
  numerales, rejillas de batería 16 pasos, densidad, roles.
- **preferences.dart**: pesos auditables por estilo (progresión, grooves)
  y sesgo de densidad. `reinforce` (+0.6/+0.4), `penalize` (−0.4/−0.3, piso
  0.05). Persistencia JSON. Los pesos multiplican los pesos de estilo en el
  planificador y en la elección de grooves.

### 2.6 Control y MCP

- **control/app_controller.dart**: interfaz de alto nivel (contexto,
  aplicar plan, mezcla, estado, tempo, añadir pista) + errores tipados por
  código de protocolo.
- **control/remote_app_controller.dart**: cliente WebSocket del protocolo
  del engine (hello + código de 6 dígitos, correlación por id, eventos push).
- **mcp/server.dart** + `bin/cadence_mcp.dart`: servidor MCP stdio. Tools:
  `compose`, `extend`, `complement`, `fix`, `project_state`, `mix_analyze`,
  `mix_apply`, `get_style_info`. Resources: `knowledge://styles`,
  `knowledge://instruments`, `knowledge://effects`, `brain://preferences`.
  Headless sin app: las tools del brain funcionan; las de app responden
  `app_required`.

## 3. Integración en la app

- **ui/lib/ai/local_app_controller.dart**: la misma interfaz sobre la C ABI.
- **ui/lib/ai/brain_service.dart**: posee brain + eventos + preferencias
  (`~/Library/Cadence/brain/`); aplica resultados (limpiando pistas en modo
  corrección) y registra feedback.
- **ui/lib/ui/studio_brain_dialog.dart**: diálogo Studio Brain — tarea
  auto-seleccionada por material, prompt, chips de estilo/semilla, vista
  previa (intención, forma, pistas con conteos, avisos), aplicar, 👍/👎.
- Toolbar: botón destacado "Brain". El Arreglista IA (LLM) se conserva como
  opción avanzada.

## 4. Flujos

### 4.1 Componer (local)

```
prompt → Intent → (corpus + preferencias + estilos) → CompositionPlan
       → generadores → ArrangementPlan → validador Dart
       → engine.applyAiArrangement (UNA undo) → evento generation
       → 👍/👎 → evento outcome → preferencias actualizadas
```

### 4.2 Componer (MCP, agente externo)

```
agente ⇄ MCP stdio (jsonrpc) ⇄ tools/call compose {apply:true}
       ⇄ RemoteAppController ⇄ ws://app:47823 ⇄ remote_server.cpp
       ⇄ Engine::applyAiArrangement (UNA undo)
```

## 5. Garantías y evaluación

Invariante duro en tests (cada estilo × prompt × semilla):

- El plan pasa la validación del engine (0 errores en 48 generaciones de
  la batería; 92.226 notas).
- Bajo/acordes/arpegios: **tonos de acorde del compás** (99.97%).
- Melodía: en escala (97.26% — el resto son terceras de V7, por diseño) y
  registro cantable.
- Batería: solo notas del drum map GM (100%).
- Determinismo byte-idéntico por semilla; diversidad entre semillas.
- Aprendizaje: aceptar 'i-VI' ×10 en trap pasa de ~30% a ~75% de elecciones
  (200 semillas); rechazar ×6 hunde una progresión bajo el 10%.

Reproducible: `dart run packages/cadence_brain/bin/eval_brain.dart`.

## 6. Limitaciones conocidas

- Prompts muy ambiguos sin señales de estilo caen a pop con confianza
  cero — la UI lo muestra y permite elegir estilo.
- La comprensión del prompt es léxica: referencias a artistas concretos se
  ignoran salvo sinónimos de estilo.
- El aprendizaje es de conteos ponderados (no redes); mejora distribuciones
  de decisiones, no crea vocabulario nuevo.
- El corpus cubre los 12 estilos incluidos; estilos nuevos requieren datos
  (estilo + grooves + progresiones + corpus semilla).

## 7. Roadmap

- Exportar corpus del usuario: "aprender de este proyecto" a escala (los
  patrones ya se extraen; falta UI para confirmar).
- Variación de secciones por retrieval de detalle (groove por sección).
- ~~Perfiles de mezcla por estilo consumidos por el asistente de mezcla~~ →
  entregado: `knowledge/mix_profiles.dart` + protocolo `mix.analyze`
  (roles y guardas por estilo); queda llevar roles/flags también por el
  binding C local (hoy solo el protocolo remoto los transporta).
- Sincronización de preferencias entre máquinas (fichero portable).
