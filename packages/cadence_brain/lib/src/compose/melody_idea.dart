// Motivo melódico diseñado por el LLM a partir de su investigación
// (búsqueda web + conocimiento) y desarrollado por el generador local.
//
// El LLM no escribe la pieza completa: aporta el ADN melódico — grados de
// escala relativos a la tónica, ritmo, registro y carácter — que es
// exactamente lo que define una melodía reconocible. El motor lo convierte
// en notas reales y lo desarrolla (pregunta/respuesta, secuencias,
// inversión, aumentación rítmica) sobre la armonía generada.
library;

/// Motivo melódico compacto.
class MelodyIdea {
  const MelodyIdea({
    required this.degrees,
    this.rhythm = const [],
    this.register = 'medio',
    this.density,
    this.character = '',
    this.articulation = '',
    this.source = '',
  });

  /// Grados de escala relativos a la tónica (0 = tónica, 2 = tercera,
  /// -1 = séptima inferior…). Se permiten valores fuera de la octava.
  final List<int> degrees;

  /// Duración en tiempos de cada nota. Vacío → reparto uniforme de la
  /// frase de 2 compases.
  final List<double> rhythm;

  /// 'grave' | 'medio' | 'agudo'.
  final String register;

  /// Densidad 0..1 (0 = muy espaciada, 1 = densa). null → estilo.
  final double? density;

  /// Descripción del carácter ('nostálgico, caja de música…').
  final String character;

  /// Articulación/ornamentación pedida ('legato, portamento…').
  final String articulation;

  /// Referencia investigada de la que sale el motivo.
  final String source;

  bool get isValid => degrees.isNotEmpty;

  int get lowMidi => switch (register) {
    'grave' => 45,
    'agudo' => 72,
    _ => 57,
  };

  int get highMidi => switch (register) {
    'grave' => 64,
    'agudo' => 93,
    _ => 84,
  };

  /// Acepta tanto claves en español (motivo/ritmo/registro) como en inglés
  /// (degrees/rhythm/register) para que el modelo no falle por nombres.
  static MelodyIdea? fromJson(Object? json) {
    if (json is! Map) return null;
    final rawDegrees =
        json['motivo'] ?? json['grados'] ?? json['degrees'] ?? json['notes'];
    if (rawDegrees is! List) return null;
    final degrees = <int>[];
    for (final value in rawDegrees.take(32)) {
      final degree =
          value is num ? value.toInt() : int.tryParse(value.toString().trim());
      if (degree != null) degrees.add(degree);
    }
    if (degrees.isEmpty) return null;
    // Red de seguridad: si el modelo manda ALTURAS MIDI (48, 62, 67…) en vez
    // de grados, se aproximan a grados para no deformar el motivo.
    final midiLike =
        degrees.length >= 2 && degrees.every((d) => d >= 36 && d <= 96);
    final normalizedDegrees =
        midiLike
            ? degrees
                .map((pitch) => ((pitch - 60) / 2).round().clamp(-14, 14))
                .toList()
            : degrees.map((d) => d.clamp(-28, 28)).toList();
    final rawRhythm = json['ritmo'] ?? json['rhythm'] ?? json['lengths'];
    final rhythm = <double>[];
    if (rawRhythm is List) {
      for (final value in rawRhythm.take(32)) {
        final length =
            value is num
                ? value.toDouble()
                : double.tryParse(value.toString().trim());
        if (length != null && length > 0) rhythm.add(length.clamp(0.05, 8.0));
      }
    }
    final register =
        (json['registro'] ?? json['register'] ?? json['range'] ?? 'medio')
            .toString()
            .toLowerCase();
    final rawDensity = json['densidad'] ?? json['density'];
    final density =
        rawDensity is num
            ? rawDensity.toDouble().clamp(0.0, 1.0)
            : double.tryParse('${rawDensity ?? ''}')?.clamp(0.0, 1.0);
    return MelodyIdea(
      degrees: normalizedDegrees,
      rhythm: rhythm,
      register:
          register.contains('grav') || register.contains('low')
              ? 'grave'
              : register.contains('agu') ||
                  register.contains('high') ||
                  register.contains('alt')
              ? 'agudo'
              : 'medio',
      density: density,
      character: (json['caracter'] ?? json['character'] ?? '').toString(),
      articulation:
          (json['articulacion'] ?? json['articulation'] ?? '').toString(),
      source: (json['fuente'] ?? json['source'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'motivo': degrees,
    if (rhythm.isNotEmpty) 'ritmo': rhythm,
    'registro': register,
    if (density != null) 'densidad': density,
    if (character.isNotEmpty) 'caracter': character,
    if (articulation.isNotEmpty) 'articulacion': articulation,
    if (source.isNotEmpty) 'fuente': source,
  };

  @override
  String toString() =>
      'MelodyIdea(${degrees.length} notas, $register, "$character")';
}
