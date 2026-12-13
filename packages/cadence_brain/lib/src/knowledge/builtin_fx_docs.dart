/// Fichas curadas de los efectos built-in EZ (L2 "curado").
///
/// DESCRIBEN USO, no parámetros concretos: los ids/rangos reales los da el
/// catálogo del engine (L1, `builtin_fx` en `catalog`) y NUNCA se inventan
/// aquí. Esto evita alucinaciones y describe la intención de cada unidad.
library;

const Map<String, Map<String, dynamic>> kBuiltinFxDocs = {
  'EZ EQ Pro': {
    'resumen': 'Ecualizador paramétrico de 4 bandas con filtros conmutables.',
    'usos': [
      'Quitar retumbo con low cut (80-100 Hz) en voces/guitarras',
      'Corregir resonancias con una campana estrecha',
      'Añadir aire con high shelf suave',
    ],
    'claves': [
      'Cada banda: activar, tipo de filtro, frecuencia, ganancia y Q',
      'Siempre activo antes de otros efectos en la cadena',
    ],
  },
  'EZ Compressor': {
    'resumen': 'Compresor dinámico clásico para controlar el rango dinámico.',
    'usos': [
      'Pegada en batería y bajo',
      'Glue de buses (compresión suave, ratio bajo)',
      'Domar picos de voz',
    ],
    'claves': [
      'Threshold marca cuándo actúa; ratio cuánto comprime',
      'Attack lento deja pasar transitorios; release rápido añade densidad',
      'Compensa el nivel perdido con el gain de salida',
    ],
  },
  'EZ Limiter': {
    'resumen': 'Limitador de techo para master y buses finales.',
    'usos': [
      'Ancla el nivel máximo sin clipping',
      'Último eslabón de la cadena de mezcla/master',
    ],
    'claves': [
      'Ajusta el techo y empuja la reducción hasta el nivel objetivo',
      'No abuses: >3-6 dB de reducción constante suele escucharse mal',
    ],
  },
  'EZ Reverb': {
    'resumen': 'Reverberación para dar espacio y profundidad.',
    'usos': [
      'Colocar voz o pads en un espacio',
      'Ambiente en batería (reverb corta)',
    ],
    'claves': [
      'Mezcla seco/húmedo baja para que quede "en" la mezcla',
      'Predelay corto separa la voz del eco',
      'Colas largas ensucian mezclas densas: úsalas con criterio',
    ],
  },
  'EZ Delay': {
    'resumen': 'Delay con filtros para ecos rítmicos y efectos.',
    'usos': [
      'Ecos a corchea/negra sincronizados con el tempo',
      'Ping-pong estéreo en pads y leads',
    ],
    'claves': [
      'Feedback alto = colas largas; filtra para que sea musical',
      'Mezcla baja para usarlo como textura',
    ],
  },
  'EZ AutoFilter': {
    'resumen': 'Filtro dinámico/envolvente con movimiento.',
    'usos': [
      'Sweeps modulares en synth y drums',
      'Efectos de "radio"/telephone con banda estrecha',
    ],
    'claves': [
      'La frecuencia central se mueve con la envolvente o un LFO',
      'Resonancia alta = carácter ácido',
    ],
  },
  'EZ Chorus': {
    'resumen': 'Chorus para ensanchar y duplicar señales.',
    'usos': [
      'Ensancha guitarras limpias, pads y coros',
      'Profundidad baja en voces para densidad sin detune',
    ],
    'claves': [
      'Mezcla moderada; demasiada profundidad suena "marinera"',
    ],
  },
  'EZ Drive': {
    'resumen': 'Saturación/overdrive para cuerpo y agresividad.',
    'usos': [
      'Calentar bajo y batería con drive bajo',
      'Riffs de guitarra con más mordida',
    ],
    'claves': [
      'Drive alto añade armónicos y comprime: bájale el nivel de salida',
      'Tonos medios antes de saturar suenan más naturales',
    ],
  },
  'EZ Utility': {
    'resumen': 'Utilidad de gain/pan/width para ajustes de nivel fino.',
    'usos': [
      'Ganancia estructural antes/después de efectos',
      'Duplicar señales con paneos opuestos',
    ],
    'claves': [
      'Útil como "ganancia de trabajo" entre efectos',
    ],
  },
};
