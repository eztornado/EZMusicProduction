// Generador armónico generativo.
//
// Sustituye la selección de progresiones de una lista fija por una gramática
// funcional: la armonía se CONSTRUYE cada vez (tónica → subdominante →
// dominante → tónica) con intercambio modal, dominantes secundarias y
// coloraturas según el estilo, la energía y el azar. El resultado es un
// conjunto de grados romanos que `parseProgression` convierte en acordes en
// la tonalidad de la pieza.
//
// Además mantiene un historial por estilo/modo para no repetir la misma
// armonía entre generaciones libres (sin seed explícita): si la gramática
// vuelve a producir una progresión reciente, se regenera o se muta.
library;

import '../knowledge/styles.dart';
import 'rng.dart';

/// Progresión generada: grados romanos listos para `parseProgression`.
class GeneratedProgression {
  const GeneratedProgression(this.roman, {this.contrast = false});

  final String roman;

  /// True si se generó para una sección de contraste (estribillo/puente).
  final bool contrast;
}

/// Roles armónicos funcionales.
enum _Role { tonic, subdominant, dominant, color }

class HarmonyGenerator {
  HarmonyGenerator(this.rng);

  final Rng rng;

  /// Historial de progresiones recientes (últimas [maxHistory]) por
  /// estilo+modo. Solo se consulta en generaciones libres, para que las
  /// generaciones con seed explícita sigan siendo reproducibles.
  static final Map<String, List<String>> _history = {};
  static const int maxHistory = 8;

  /// Probabilidad de extensión armónica (7ª, add9, sus…) por perfil tonal.
  static const Map<String, double> _extensionChance = {
    'pop': 0.16,
    'electronic': 0.28,
    'hiphop': 0.26,
    'rock': 0.14,
    'acoustic': 0.24,
    'orchestral': 0.32,
  };

  /// Sufijos válidos para cada perfil (todos los entiende `romanToChord`).
  static const Map<String, List<String>> _extensions = {
    'pop': ['add9', '6', 'maj7'],
    'electronic': ['7', 'sus4', 'add9'],
    'hiphop': ['7', 'add9'],
    'rock': ['5', 'add9', 'sus4'],
    'acoustic': ['add9', 'maj7', '6'],
    'orchestral': ['maj7', 'add9', 'sus2'],
  };

  /// Pesos de rol por perfil tonal (cuánto le gusta a cada estilo pasar
  /// por cada función armónica).
  static const Map<String, Map<_Role, double>> _roleWeights = {
    'pop': {
      _Role.tonic: 1.1,
      _Role.subdominant: 1.1,
      _Role.dominant: 1.2,
      _Role.color: 0.8,
    },
    'electronic': {
      _Role.tonic: 1.4,
      _Role.subdominant: 1.0,
      _Role.dominant: 0.9,
      _Role.color: 1.1,
    },
    'hiphop': {
      _Role.tonic: 1.7,
      _Role.subdominant: 0.9,
      _Role.dominant: 0.6,
      _Role.color: 1.0,
    },
    'rock': {
      _Role.tonic: 1.1,
      _Role.subdominant: 1.2,
      _Role.dominant: 1.0,
      _Role.color: 0.7,
    },
    'acoustic': {
      _Role.tonic: 1.0,
      _Role.subdominant: 1.2,
      _Role.dominant: 1.0,
      _Role.color: 0.9,
    },
    'orchestral': {
      _Role.tonic: 1.0,
      _Role.subdominant: 1.2,
      _Role.dominant: 1.1,
      _Role.color: 1.5,
    },
  };

  /// Vocabulario armónico: rol → grados romanos disponibles.
  /// Menor (escala natural + préstamos del paralelo mayor + dominante
  /// armónica). Uppercase = tríada mayor, lowercase = menor/disminuida.
  static const List<MapEntry<_Role, List<String>>> _minorVocab = [
    MapEntry(_Role.tonic, ['i', 'i7', 'III', 'VI', 'iadd9']),
    MapEntry(_Role.subdominant, ['iv', 'iv7', 'bVII', 'ii', 'IV']),
    MapEntry(_Role.dominant, ['V', 'V7', 'v', 'VII', 'bII', 'III7']),
    MapEntry(_Role.color, ['bVI', 'bIII', 'bII', 'ivadd9', 'VI', 'iv6']),
  ];

  /// Mayor (escala mayor + intercambio modal + dominantes secundarias).
  static const List<MapEntry<_Role, List<String>>> _majorVocab = [
    MapEntry(_Role.tonic, ['I', 'I6', 'Iadd9', 'Imaj7', 'vi', 'vi7', 'iii']),
    MapEntry(_Role.subdominant, ['IV', 'IVmaj7', 'ii', 'ii7', 'bVII', 'iv']),
    MapEntry(_Role.dominant, [
      'V',
      'V7',
      'Vadd9',
      'II7',
      'III7',
      'VI7',
      'vii°',
    ]),
    MapEntry(_Role.color, ['bVI', 'bIII', 'bII', 'vi', 'II', 'bVII7']),
  ];

  /// Transiciones entre funciones (peso base del destino).
  static const Map<_Role, Map<_Role, double>> _transitions = {
    _Role.tonic: {
      _Role.subdominant: 2.0,
      _Role.dominant: 1.0,
      _Role.color: 0.8,
      _Role.tonic: 0.45,
    },
    _Role.subdominant: {
      _Role.dominant: 2.2,
      _Role.tonic: 0.9,
      _Role.subdominant: 0.45,
      _Role.color: 0.7,
    },
    _Role.dominant: {
      _Role.tonic: 2.6,
      _Role.color: 0.55,
      _Role.subdominant: 0.35,
      _Role.dominant: 0.15,
    },
    _Role.color: {
      _Role.tonic: 1.5,
      _Role.subdominant: 1.1,
      _Role.dominant: 1.0,
      _Role.color: 0.3,
    },
  };

  /// Genera una progresión nueva.
  ///
  /// [minor] elige el vocabulario; [energy] (0..1) simplifica o enriquece;
  /// [contrast] arranca en subdominante/color (para estribillos/puentes);
  /// [avoidRecent] activa el historial anti-repetición (generación libre);
  /// [avoidRoman] evita devolver exactamente esa progresión.
  GeneratedProgression generate({
    required StyleDef style,
    required bool minor,
    double energy = 0.5,
    bool contrast = false,
    bool avoidRecent = true,
    String? avoidRoman,
    int? forceLength,
  }) {
    final key = '${style.id}|${minor ? 'm' : 'M'}';
    final recent =
        avoidRecent ? (_history[key] ?? const <String>[]) : const <String>[];
    final vocab = minor ? _minorVocab : _majorVocab;

    GeneratedProgression best = _generateOnce(
      style: style,
      vocab: vocab,
      minor: minor,
      energy: energy,
      contrast: contrast,
      forceLength: forceLength,
    );
    for (var attempt = 0; attempt < 6; attempt++) {
      final roman = best.roman;
      final repeated =
          recent.contains(roman) || (avoidRoman != null && roman == avoidRoman);
      if (!repeated) break;
      best = _generateOnce(
        style: style,
        vocab: vocab,
        minor: minor,
        energy: energy,
        contrast: contrast,
        forceLength: forceLength,
      );
    }
    // Si aun así repite, muta una nota interior para forzar variedad.
    var roman = best.roman;
    if ((avoidRecent && recent.contains(roman)) ||
        (avoidRoman != null && roman == avoidRoman)) {
      roman = _mutate(roman, vocab, style);
    }
    _remember(key, roman);
    return GeneratedProgression(roman, contrast: contrast);
  }

  GeneratedProgression _generateOnce({
    required StyleDef style,
    required List<MapEntry<_Role, List<String>>> vocab,
    required bool minor,
    required double energy,
    required bool contrast,
    int? forceLength,
  }) {
    final profile = style.toneProfile;
    final roleWeights = _roleWeights[profile] ?? _roleWeights['pop']!;

    // Longitud: orquestal tiende a frases largas; hiphop/electrónica a loops.
    final int length =
        forceLength ??
        switch (profile) {
          'orchestral' => rng.pick([4, 6, 6, 8, 8]),
          'acoustic' => rng.pick([4, 4, 6, 8]),
          'hiphop' => rng.pick([2, 4, 4, 4, 6]),
          'electronic' => rng.pick([4, 4, 4, 6, 8]),
          _ => rng.pick([4, 4, 4, 6, 8]),
        };

    // Acorde inicial: contraste arranca lejos de la tónica.
    final startRole =
        contrast
            ? rng.pickWeighted([
              _Role.subdominant,
              _Role.color,
              _Role.dominant,
            ], (r) => r == _Role.subdominant ? 1.2 : 1.0)!
            : rng.pickWeighted([
              _Role.tonic,
              _Role.subdominant,
              _Role.color,
            ], (r) => r == _Role.tonic ? 2.2 : 1.0)!;

    final roles = <_Role>[startRole];
    while (roles.length < length) {
      final from = roles.last;
      final options = _transitions[from]!;
      final next =
          rng.pickWeighted(options.keys.toList(), (to) {
            var w = options[to]!;
            w *= roleWeights[to] ?? 1.0;
            // Energía alta → más dominante directa; baja → más color.
            if (to == _Role.dominant) w *= 0.8 + energy * 0.7;
            if (to == _Role.color) w *= 1.25 - energy * 0.5;
            return w;
          })!;
      roles.add(next);
    }

    // Cadencia: la mayoría de las frases cierran en tónica (o dominante
    // abierta). Una progresión que no vuelve a casa suena a error.
    if (length >= 3) {
      roles[roles.length - 1] =
          rng.chance(0.78)
              ? _Role.tonic
              : (rng.chance(0.6) ? _Role.dominant : _Role.color);
    }
    // Evita dos funciones iguales seguidas salvo pedal deliberado (baja
    // probabilidad), que es lo que hace sonar a loop mecánico.
    for (var i = 1; i < roles.length; i++) {
      if (roles[i] == roles[i - 1] && !rng.chance(0.12)) {
        final options =
            _transitions[roles[i - 1]]!.keys
                .where((r) => r != roles[i - 1])
                .toList();
        if (options.isNotEmpty) roles[i] = rng.pick(options);
      }
    }

    final tokens = <String>[];
    final trueTonic = _trueTonicPool(minor);
    for (var i = 0; i < roles.length; i++) {
      final pool = _chordsFor(vocab, roles[i]);
      final isLast = i == roles.length - 1;
      final isFirst = i == 0;
      var token = rng.pick(pool);
      // Aterrizaje: la frase debe cerrar en la tónica REAL (i/I), no en un
      // sustituto (III/VI) ni en un color, para que suene resuelta.
      if (isLast && roles[i] == _Role.tonic && rng.chance(0.78)) {
        token = rng.pick(trueTonic);
      }
      if (isFirst && roles[i] == _Role.tonic && rng.chance(0.6)) {
        token = rng.pick(trueTonic);
      }
      // No repetir el mismo token exacto seguido (vamp infinito).
      var guard = 0;
      while (tokens.isNotEmpty && token == tokens.last && guard++ < 4) {
        token = rng.pick(pool);
      }
      tokens.add(_decorate(token, style, energy));
    }
    return GeneratedProgression(tokens.join('-'));
  }

  /// Acordes que son la tónica de verdad en el modo (cierres resueltos).
  static List<String> _trueTonicPool(bool minor) =>
      minor
          ? const ['i', 'i7', 'iadd9', 'isus4']
          : const ['I', 'I6', 'Iadd9', 'Imaj7'];

  List<String> _chordsFor(
    List<MapEntry<_Role, List<String>>> vocab,
    _Role role,
  ) {
    for (final entry in vocab) {
      if (entry.key == role) return entry.value;
    }
    return vocab.first.value;
  }

  /// Añade color armónico (7ª, add9, sus…) según perfil y energía.
  String _decorate(String token, StyleDef style, double energy) {
    // Los tokens que ya llevan calidad no se decoran.
    if (RegExp(r'[0-9°ø]|sus|dim').hasMatch(token)) return token;
    final chance =
        (_extensionChance[style.toneProfile] ?? 0.2) * (1.15 - energy * 0.3);
    if (!rng.chance(chance)) return token;
    final extensions = _extensions[style.toneProfile] ?? const ['7', 'add9'];
    return '$token${rng.pick(extensions)}';
  }

  /// Rompe una repetición cambiando un acorde interior por una coloratura
  /// que no esté ya en la progresión.
  String _mutate(
    String roman,
    List<MapEntry<_Role, List<String>>> vocab,
    StyleDef style,
  ) {
    final tokens = roman.split('-');
    if (tokens.length < 2) return roman;
    final used = tokens.toSet();
    final colors =
        _chordsFor(vocab, _Role.color)
            .map((t) => _decorate(t, style, 0.4))
            .where((t) => !used.contains(t))
            .toList();
    final pool =
        colors.isNotEmpty
            ? colors
            : _chordsFor(vocab, _Role.subdominant)
                .map((t) => _decorate(t, style, 0.4))
                .where((t) => !used.contains(t))
                .toList();
    if (pool.isEmpty) return roman;
    final index =
        1 + rng.nextInt(tokens.length - 2 > 0 ? tokens.length - 2 : 1);
    tokens[index] = rng.pick(pool);
    return tokens.join('-');
  }

  void _remember(String key, String roman) {
    final list = _history.putIfAbsent(key, () => <String>[]);
    list.add(roman);
    while (list.length > maxHistory) {
      list.removeAt(0);
    }
  }
}
