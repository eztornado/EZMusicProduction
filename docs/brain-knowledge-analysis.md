# Análisis: conocimiento del programa y de plugins para el motor de IA

> **ESTADO: IMPLEMENTADO (F1-F4)** — L0 manual en system prompt, L1 efectos
> con parámetros en catalog, L3 plugin_info, L2 enriquecimiento LLM cacheado
> con progreso en Brain. Ver `agent_chat_panel` + `plugin_knowledge_service`.


> Petición: cuando haya un LLM configurado, al arrancar la app (con modal de
> carga) el LLM analiza y describe todos los VSTs/efectos del sistema; esa
> base se suma a un system prompt con la descripción de todas las funciones
> del programa. Se carga internamente al abrir Brain; invisible al usuario.

## 1. Estado actual verificado (hechos, no opiniones)

| Área | Estado hoy |
|---|---|
| Catálogo para la IA | Solo **instrumentos** VST externos (`aiContextJson` salta lo que no es instrumento y todo lo `Internal`). **Los efectos ni existen para el agente**: ni los VST de efecto ni los 9 built-ins (EZ EQ Pro, Compressor, Limiter, Reverb, Delay, AutoFilter, Chorus, Drive…). |
| Acción sobre efectos | `fx.add` / `fx.remove` / `fx.bypass` por **nombre**. **No existe** `fx.set_param`: el agente puede insertar un reverb pero no puede ponerle mix 30 %. |
| Parámetros de efectos | Los built-ins son `AudioProcessor` JUCE reales (`ezfx.h`) con parámetros con nombre y estado XML — accesibles sin riesgo. Los VST externos requieren **instanciarlos** para leer parámetros (riesgo de crash; existe `dead_mans_pedal.txt` para eso). |
| System prompt | Estático (~1,5 k tokens): identidad, reglas, flujo de tools. **No describe** el programa (guardar/abrir/exportar, mixer, preferencias, atajos…) ni plugins. |
| Conocimiento de plugins | Ninguno. El modelo adivina por el nombre (glm-5.3-flash conoce los populares, inventa los raros). |
| Persistencia IA | `~/Library/Cadence/` (ajustes, credenciales, `brain/events.jsonl`). Sitio natural para una caché de conocimiento. |

## 2. Qué parte de la idea vale y qué hay que corregir

### Vale mucho — con matices
1. **Conocer el programa entero** (no solo las tools): el mayor salto de calidad
   por euro. Hoy el agente sabe *llamar* a `mix_analyze` pero no sabe que
   existe un asistente de mezcla en la UI, que hay export, atajos, etc. Un
   "manual del programa" en el system prompt mejora planificación y respuestas.
2. **Conocer los efectos instalados**: hoy el agente mezcla "a ciegas" (solo
   gain/pan). Descripciones reales + control de parámetros = mezcla real.
3. **Cachear por plugin**: los plugins casi nunca cambian → generar una vez.

### Hay que corregir (diseño)
1. **«El LLM describe los plugins» en vacío = alucinación**. Si solo le pasas
   el nombre, inventa funciones. Solución: darle la **verdad del engine**
   (fabricante, categoría, y **lista de parámetros con nombre** donde exista)
   y pedirle uso práctico, marcando la entrada como *no verificada*. Para los
   built-ins EZ, ni siquiera hace falta el LLM: los describimos nosotros
   (curado, exacto, gratis).
2. **Todo al system prompt = coste y ruido en cada llamada.** Con 30 plugins
   descritos, +6-10 k tokens en TODAS las peticiones. Correcto: system prompt
   con manual + resumen de una línea por plugin; **detalle completo bajo
   demanda** con una tool `plugin_info(nombre)`.
3. **Regenerar en cada arranque = latencia y coste al nonsenso.** La lista de
   plugins es estable: generar solo para uids nuevos/cambiados y cachear en
   `~/Library/Cadence/brain/plugin_kb.json` (invalidación por hash del set).
4. **Modal bloqueante en el arranque**: escanear VSTs al inicio puede ser
   lento y los externos pueden colgar. Recomendación: **arranque normal**;
   la generación corre en segundo plano tras inicializar el audio; si el
   usuario abre Brain antes de que termine, ahí sí un modal de progreso
   («Analizando plugins 3/12»). El usuario nunca bloquea su arranque por el
   conocimiento de la IA. (Si aún así quieres modal al inicio, puede hacerse
   no-bloqueante: barra pequeña que desaparece.)
5. **Conocimiento sin acción es voz, no manos.** El beneficio real llega con
   `fx.set_param(track, slot, paramId, value)` (C API trivial sobre
   `AudioProcessor::getParameters()` para built-ins) para que el agente
   *aplique* lo que sabe («te pongo el delay a 3/8 con feedback bajo»).

## 3. Arquitectura propuesta (capas)

```
L0 MANUAL DEL PROGRAMA (curado, estático, en el repo)
   · Cómo funciona el DAW: proyecto, pistas, clips, mixer, export,
     preferencias, atajos, ventanas desacopladas, motor remoto…
   · Políticas del agente (ya existen; se amplían).
   · Coste: ~1,5-2 k tokens SIEMPRE en el system prompt. Escrito a mano,
     versionado con la app, cero alucinación, cero coste de generación.

L1 VERDAD DEL ENGINE (catálogo extendido)
   · catalog pasa a incluir también EFECTOS: externos (nombre, fabricante,
     formato, uid, categoría) + built-ins EZ con sus PARAMETROS CON NOMBRE
     (ezfx.h ya los tiene: id, nombre, rango, skew, unidad).
   · Es "lo que existe y se puede tocar". Fuente de verdad, siempre fresca,
     coste cero.

L2 ENRIQUECIMIENTO LLM (una vez por plugin, cacheado)
   · PluginKnowledgeService (ui/ai): tras el arranque, si hay clave+modelo:
     - Escanea el catálogo (L1) y compara con plugin_kb.json.
     - Para uids nuevos: lotes de ~5 plugins por petición. Entrada:
       fabricante, nombre, categoría, parámetros; salida JSON:
       {resumen, para_qué, claves_uso, ajustes_típicos}.
     - Cache con hash del set de plugins + versión de app. Solo regenera
       cambios.
   · Built-ins EZ: entradas CURADAS incluidas en el repo (sin LLM).
   · Fallback sin clave: el agente sigue funcionando con L0+L1.

L3 RECUPERACIÓN (prompt acotado)
   · System prompt: L0 + una línea por efecto instalado (nombre → resumen).
   · Tool nueva `plugin_info(nombre)`: ficha completa bajo demanda.
   · Tope de presupuesto de prompt intacto (kMaxToolResultChars ya existe).
```

### Para que el conocimiento sirva de algo: `fx.set_param`
- C API: `cadence_engine_track_set_fx_param(track, slot, paramId, value)`
  → localiza el `AudioProcessor` del slot y `setValueNotifyingHost`.
- `engine_command fx.set_param` en `LocalAppController`.
- Con esto, «ponle un compressor al bajo, threshold −18 dB y ratio 4:1»
  pasa de teoría a hecho (built-ins: 100 % fiable).

## 4. UX del modal (tu propuesta, ajustada)

- **Arranque**: la app abre SIEMPRE al instante. La generación corre en
  background (badge en la toolbar/Brain: «IA: aprendiendo plugins 3/12»).
- **Brain**: si abres Brain mientras genera, modal pequeño de progreso con
  cancelar; al terminar desaparece. El agente ya es usable durante la
  generación (con L0+L1) y gana L2 al terminar.
- Clave sin configurar → no hay modal ni generación (fallback L0+L1+curado).

## 5. Costes (glm-5.3-flash)

- Generación inicial: p. ej. 20 efectos externos → 4 peticiones lotes ×
  ~1,5 k tokens ≈ 6 k tokens **una vez**. Regeneración solo al instalar
  plugins. Consultas `plugin_info`: resultados cacheados, coste cero LLM.
- System prompt +L0: +1,5 k tokens por llamada — asumible y estable
  (los proveedores con prompt-caching lo aprovechan).

## 6. Riesgos y mitigaciones

| Riesgo | Mitigación |
|---|---|
| Alucinación en descripciones | Grounding con parámetros reales (L1) + flag `unverified` + entradas curadas para EZ + el usuario puede corregir |
| Escaneo/instancia de VST cuelga o crashea | Solo leer descriptores del host (sin instanciar) en L1; instanciar solo built-ins; `dead_mans_pedal` respetado |
| Prompt inflado | L3: resumen de 1 línea en prompt, detalle por tool; presupuesto ya existente |
| Latencia de arranque | Generación en background; nunca bloquea el arranque |
| Sin clave | Degradación elegante a L0+L1+curados |
| Staleness | Hash del set de plugins + versión de app en la caché |

## 7. Plan por fases (aprobables por separado)

- **F1 — Manual del programa (L0)**: escribir `knowledge/program_manual.dart`,
  integrarlo en `agentSystemPrompt`, tests de contraste de tamaño.
  *Esfuerzo: bajo. Valor: alto e inmediato.*
- **F2 — Efectos en el catálogo (L1)**: engine expone efectos externos y
  built-ins con parámetros en `aiContextJson`; tool `catalog` los muestra;
  tests del engine. *Esfuerzo: medio. Valor: alto.*
- **F3 — `fx.set_param` + `plugin_info`**: C API + bindings +
  `engine_command` + tool de ficha. *Esfuerzo: medio. Valor: alto (manos).*
- **F4 — Enriquecimiento LLM cacheado (L2) + modal de progreso en Brain**:
  `PluginKnowledgeService`, lotes, caché, badge/modal, fallback.
  *Esfuerzo: alto. Valor: medio-alto (pulido).*

## 8. Recomendación

Aprobar F1+F2+F3 ahora (el 80 % del valor, sin coste de LLM recurrente y sin
riesgo de arranque), y F4 detrás, ya con el terreno preparado. El modal
bloqueante de arranque NO: badge + modal solo en Brain; mismo efecto, cero
castigo al usuario que no abre Brain.
