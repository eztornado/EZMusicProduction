// Deterministic RNG (splitmix64 over native 64-bit ints): same seed -> same
// music, every time. The composer never touches dart:math.Random.
library;

class Rng {
  Rng(int seed) : _state = _mix64(seed == 0 ? 0x2545F4914F6CDD1D : seed);

  int _state;

  static int _mix64(int x) {
    x = ((x ^ (x >>> 30)) * 0xBF58476D1CE4E5B9) & 0x7FFFFFFFFFFFFFFF;
    x = ((x ^ (x >>> 27)) * 0x94D049BB133111EB) & 0x7FFFFFFFFFFFFFFF;
    return x ^ (x >>> 31);
  }

  int _next() {
    _state = (_state + 0x9E3779B1) & 0x7FFFFFFFFFFFFFFF;
    return _mix64(_state);
  }

  /// Uniform double in [0, 1).
  double next() => _next() / 0x7FFFFFFFFFFFFFFF;

  /// Uniform integer in [0, maxExclusive).
  int nextInt(int maxExclusive) => maxExclusive <= 0 ? 0 : _next() % maxExclusive;

  /// True with probability [probability].
  bool chance(double probability) => next() < probability;

  /// Pick from a non-empty list.
  T pick<T>(List<T> items) => items[nextInt(items.length)];

  /// Weighted pick from a list. Returns null when the list is empty.
  T? pickWeighted<T>(List<T> items, double Function(T) weightOf) {
    if (items.isEmpty) return null;
    var total = 0.0;
    for (final item in items) {
      total += weightOf(item).clamp(0, 1e9);
    }
    if (total <= 0) return items[nextInt(items.length)];
    var roll = next() * total;
    for (final item in items) {
      roll -= weightOf(item).clamp(0, 1e9);
      if (roll <= 0) return item;
    }
    return items.last;
  }

  /// Jitter in [-amount, +amount].
  double jitter(double amount) => (next() * 2 - 1) * amount;

  /// Stable shuffle.
  void shuffle(List items) {
    for (var i = items.length - 1; i > 0; i--) {
      final j = nextInt(i + 1);
      final tmp = items[i];
      items[i] = items[j];
      items[j] = tmp;
    }
  }

  /// Derive an independent stream.
  Rng fork(int salt) => Rng(_state ^ (salt + 0x9E3779B1));

  /// Stable seed from any string (prompts).
  static int seedFromString(String text) {
    var hash = 0x2545F4914F6CDD1D;
    for (final code in text.codeUnits) {
      hash = ((hash ^ code) * 0x100000001B3) & 0x7FFFFFFFFFFFFFFF;
    }
    return hash;
  }

  /// Clamp helper used by humanization paths.
  static double clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);
}
