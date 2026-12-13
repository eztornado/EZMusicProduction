/// Manual del programa para el system prompt del agente (L0).
///
/// Curado a mano y versionado con la app: describe qué puede hacer el DAW y
/// qué puede hacer el agente dentro de él. Es la capa de conocimiento más
/// barata (0 tokens de generación, 0 alucinación) y la que más mejora la
/// planificación del modelo.
///
/// Mantener COMPACTO: va en TODAS las peticiones. Objetivo < 6.000 caracteres.
library;

const String kProgramManual = '''
MANUAL DEL PROGRAMA (para planificar y guiar al usuario):

PROYECTO
· Nuevo / Abrir (incluye importar mezclas de Cubase .cpr) / Guardar / Export
  (bounce de la mezcla a archivo).
· El proyecto tiene tempo, compás, tonalidad y acordes detectados; el agente
  los ve por project_state y los respeta salvo especificación contraria.

PISTAS
· Añadir pista con instrumento del catálogo real (track.add vía plan).
· Cambiar instrumento de una pista existente: engine_command
  track.set_instrument {track_id, instrument}.
· Volumen (dB), pan, mute, solo por pista: engine_command mixer.set_track.
· Cada pista admite cadena de efectos: fx.add / fx.remove / fx.bypass y
  fx.set_param {track_id, slot, param_id, value} para ajustar parámetros.
· Los efectos disponibles (built-ins EZ + VST externos) están en catalog;
  los built-ins exponen sus parámetros con nombre, rango y valor por defecto.

CLIPS Y EDICIÓN
· Clips MIDI con notas (pitch, inicio, duración, velocidad); mover, copiar,
  pegar, dividir; snap a rejilla (activable).
· Piano roll para editar notas; automatización por pista (curvas).
· clip.move / clip.remove por engine_command.

TRANSPORTE Y GRABACIÓN
· Espacio = play/pausa, R = grabar (audio y MIDI), metrónomo, loop.
· transport.tempo por engine_command para el BPM.

MEZCLA E IA
· mix_analyze → mix_state → mix_apply: análisis de mezcla (LUFS, true peak,
  problemas por pista) y aplicación de movimientos.
· musicvae_melody: regenera la melodía de la pista principal con modelos
  Magenta locales (no necesita LLM).
· El agente (yo) compone/arregla con compose/extend/complement/fix y aplica
  con apply_plan por plan_id.

INTERFAZ (para guiar, no hay tool)
· Toolbar: Sonidos (biblioteca), Brain (este chat), Asistente de mezcla,
  Rejilla, Mixer, Piano roll, Control remoto, Preferencias (dispositivo de
  audio, tema, carpetas de plugins VST).
· Piano roll, Mixer y Automatización se desacoplan en ventanas propias.
· Atajos: ⌘S guardar, ⌘O abrir, espacio play/pausa, R grabar.

POLÍTICA DE LÍMITES
· Si el usuario pide algo que no está expuesto como tool (p. ej. dibujar
  automatización concreta), dilo y guíale con el paso manual exacto.
· Nunca prometas acciones del programa que no existan.
''';

/// Manual en el idioma solicitado. De momento solo ES (el prompt base es ES);
/// el agente responde en el idioma del usuario con independencia de esto.
String programManual({String language = 'es'}) => kProgramManual;
