// Effect knowledge: the built-in EZ effects, their real parameter ids,
// ranges and choices (mirroring engine/src/ez*.cpp exactly), what each is
// for, and production recipes per instrument role and master tone profile.
//
// Recipes are pure data. Adapters that turn them into engine actions
// (insert add + parameter set / mix moves) live in the control layer.
library;

import 'instruments.dart';

enum ParamKind { float, choice, bool_ }

class ParamSpec {
  const ParamSpec(
    this.id,
    this.kind, {
    this.min,
    this.max,
    this.def,
    this.unit,
    this.choices = const [],
  });

  final String id;
  final ParamKind kind;
  final double? min;
  final double? max;
  final double? def; // for choices: the default index
  final String? unit;
  final List<String> choices;

  /// Accepts numbers in range for floats, index or label for choices,
  /// booleans (0/1) for bools.
  bool acceptsValue(Object value) {
    switch (kind) {
      case ParamKind.float:
        final v = value is num ? value.toDouble() : double.tryParse('$value');
        if (v == null) return false;
        return v >= (min ?? -1e9) && v <= (max ?? 1e9);
      case ParamKind.choice:
        if (value is int) return value >= 0 && value < choices.length;
        return choices.contains('$value');
      case ParamKind.bool_:
        return value is bool || value == 0 || value == 1 || value == '0' || value == '1';
    }
  }
}

class EffectSchema {
  const EffectSchema({
    required this.id,
    required this.name,
    required this.kind,
    required this.purpose,
    required this.params,
  });

  final String id; // insert/plugin name as the engine knows it
  final String name;
  final String kind; // 'audio' | 'midi'
  final String purpose;
  final Map<String, ParamSpec> params;

  /// Validates a parameter set against the schema; returns error strings.
  List<String> validateParams(Map<String, Object> values) {
    final errors = <String>[];
    values.forEach((paramId, value) {
      final spec = params[paramId];
      if (spec == null) {
        errors.add('$paramId: unknown parameter of $id');
      } else if (!spec.acceptsValue(value)) {
        errors.add('$id.$paramId: value $value outside ${spec.min}..${spec.max}');
      }
    });
    return errors;
  }
}

// ---------------------------------------------------------------------------
// Real schemas (parameter ids, ranges, defaults and choice lists verbatim
// from the engine sources; EZQ4 band init values from ezq4.cpp kInitFreq/Ty)
// ---------------------------------------------------------------------------

EffectSchema _eqSchema() {
  const bandTypes = ['Bell', 'Low cut', 'Low shelf', 'High shelf', 'High cut', 'Notch'];
  const initFreq = [40, 150, 900, 5000, 300, 2500, 9000, 16000];
  const initType = [1, 0, 0, 0, 0, 0, 3, 4];
  final params = <String, ParamSpec>{
    'out': const ParamSpec('out', ParamKind.float, min: -12, max: 12, def: 0, unit: 'dB'),
    'byp': const ParamSpec('byp', ParamKind.bool_, def: 0),
  };
  for (var b = 0; b < 8; b++) {
    params['b${b}en'] = ParamSpec('b${b}en', ParamKind.bool_, def: b < 4 ? 1 : 0);
    params['b${b}ty'] = ParamSpec('b${b}ty', ParamKind.choice, def: initType[b].toDouble(), choices: bandTypes);
    params['b${b}f'] = ParamSpec('b${b}f', ParamKind.float, min: 20, max: 20000, def: initFreq[b].toDouble(), unit: 'Hz');
    params['b${b}g'] = ParamSpec('b${b}g', ParamKind.float, min: -24, max: 24, def: 0, unit: 'dB');
    params['b${b}q'] = ParamSpec('b${b}q', ParamKind.float, min: 0.1, max: 8, def: 0.7);
  }
  return EffectSchema(
    id: 'EZQ4',
    name: 'EZQ4',
    kind: 'audio',
    purpose: '8-band parametric EQ: tone shaping, cuts and mask resolution.',
    params: params,
  );
}

final Map<String, EffectSchema> effectSchemas = {
  'EZQ4': _eqSchema(),
  'EZCompressor': const EffectSchema(
    id: 'EZCompressor',
    name: 'EZ Compressor',
    kind: 'audio',
    purpose: 'Dynamics control: even levels, punch, glue.',
    params: {
      'thr': ParamSpec('thr', ParamKind.float, min: -60, max: 0, def: -18, unit: 'dB'),
      'rat': ParamSpec('rat', ParamKind.float, min: 1, max: 20, def: 3, unit: ':1'),
      'att': ParamSpec('att', ParamKind.float, min: 0.1, max: 200, def: 10, unit: 'ms'),
      'rel': ParamSpec('rel', ParamKind.float, min: 5, max: 1000, def: 120, unit: 'ms'),
      'kne': ParamSpec('kne', ParamKind.float, min: 0, max: 24, def: 6, unit: 'dB'),
      'mak': ParamSpec('mak', ParamKind.float, min: -12, max: 24, def: 0, unit: 'dB'),
      'mix': ParamSpec('mix', ParamKind.float, min: 0, max: 100, def: 100, unit: '%'),
      'byp': ParamSpec('byp', ParamKind.bool_, def: 0),
    },
  ),
  'EZLimiter': const EffectSchema(
    id: 'EZLimiter',
    name: 'EZ Limiter',
    kind: 'audio',
    purpose: 'Look-ahead brick-wall peak control, master bus.',
    params: {
      'in': ParamSpec('in', ParamKind.float, min: -12, max: 24, def: 0, unit: 'dB'),
      'cei': ParamSpec('cei', ParamKind.float, min: -20, max: 0, def: -1, unit: 'dB'),
      'rel': ParamSpec('rel', ParamKind.float, min: 10, max: 500, def: 80, unit: 'ms'),
      'look': ParamSpec('look', ParamKind.float, min: 0, max: 10, def: 3, unit: 'ms'),
      'byp': ParamSpec('byp', ParamKind.bool_, def: 0),
    },
  ),
  'EZReverb': const EffectSchema(
    id: 'EZReverb',
    name: 'EZ Reverb',
    kind: 'audio',
    purpose: 'Space and depth: halls, rooms, plates.',
    params: {
      'mix': ParamSpec('mix', ParamKind.float, min: 0, max: 100, def: 32, unit: '%'),
      'pre': ParamSpec('pre', ParamKind.float, min: 0, max: 200, def: 22, unit: 'ms'),
      'dec': ParamSpec('dec', ParamKind.float, min: 0.2, max: 12, def: 2.8, unit: 's'),
      'siz': ParamSpec('siz', ParamKind.float, min: 20, max: 100, def: 62, unit: '%'),
      'dmp': ParamSpec('dmp', ParamKind.float, min: 0, max: 100, def: 45, unit: '%'),
      'lcf': ParamSpec('lcf', ParamKind.float, min: 20, max: 1000, def: 90, unit: 'Hz'),
      'hcf': ParamSpec('hcf', ParamKind.float, min: 1000, max: 20000, def: 12000, unit: 'Hz'),
      'wid': ParamSpec('wid', ParamKind.float, min: 0, max: 100, def: 100, unit: '%'),
      'mod': ParamSpec('mod', ParamKind.float, min: 0, max: 100, def: 22, unit: '%'),
      'erl': ParamSpec('erl', ParamKind.float, min: 0, max: 100, def: 0, unit: '%'),
      'dif': ParamSpec('dif', ParamKind.float, min: 0, max: 100, def: 70, unit: '%'),
      'out': ParamSpec('out', ParamKind.float, min: -24, max: 12, def: 0, unit: 'dB'),
      'mode': ParamSpec('mode', ParamKind.choice, def: 0, choices: ['Hall', 'Room', 'Plate']),
      'frz': ParamSpec('frz', ParamKind.bool_, def: 0),
      'byp': ParamSpec('byp', ParamKind.bool_, def: 0),
    },
  ),
  'EZDelay': const EffectSchema(
    id: 'EZDelay',
    name: 'EZ Delay',
    kind: 'audio',
    purpose: 'Echoes, width and rhythmic play; tempo sync available.',
    params: {
      'sync': ParamSpec('sync', ParamKind.bool_, def: 1),
      'div': ParamSpec('div', ParamKind.choice, def: 3,
          choices: ['1/1', '1/2', '1/4', '1/8', '1/16', '1/32', '1/4 D', '1/8 D', '1/4 T', '1/8 T']),
      'tim': ParamSpec('tim', ParamKind.float, min: 1, max: 2000, def: 375, unit: 'ms'),
      'fbk': ParamSpec('fbk', ParamKind.float, min: 0, max: 95, def: 36, unit: '%'),
      'ste': ParamSpec('ste', ParamKind.float, min: 0, max: 100, def: 8, unit: '%'),
      'lcf': ParamSpec('lcf', ParamKind.float, min: 20, max: 2000, def: 120, unit: 'Hz'),
      'hcf': ParamSpec('hcf', ParamKind.float, min: 1000, max: 20000, def: 9000, unit: 'Hz'),
      'mix': ParamSpec('mix', ParamKind.float, min: 0, max: 100, def: 30, unit: '%'),
      'out': ParamSpec('out', ParamKind.float, min: -24, max: 12, def: 0, unit: 'dB'),
      'png': ParamSpec('png', ParamKind.bool_, def: 0),
      'frz': ParamSpec('frz', ParamKind.bool_, def: 0),
      'byp': ParamSpec('byp', ParamKind.bool_, def: 0),
    },
  ),
  'EZAutoFilter': const EffectSchema(
    id: 'EZAutoFilter',
    name: 'EZ AutoFilter',
    kind: 'audio',
    purpose: 'Movement and sweeps: resonant filter with envelope/LFO.',
    params: {
      'mix': ParamSpec('mix', ParamKind.float, min: 0, max: 100, def: 100, unit: '%'),
      'cut': ParamSpec('cut', ParamKind.float, min: 20, max: 20000, def: 1200, unit: 'Hz'),
      'res': ParamSpec('res', ParamKind.float, min: 0, max: 100, def: 25, unit: '%'),
      'mode': ParamSpec('mode', ParamKind.choice, def: 0,
          choices: ['Low-pass 12', 'Low-pass 24', 'Band-pass', 'High-pass']),
      'drv': ParamSpec('drv', ParamKind.float, min: 0, max: 24, def: 0, unit: 'dB'),
      'env': ParamSpec('env', ParamKind.float, min: -100, max: 100, def: 0, unit: '%'),
      'atk': ParamSpec('atk', ParamKind.float, min: 0.5, max: 200, def: 8, unit: 'ms'),
      'rel': ParamSpec('rel', ParamKind.float, min: 5, max: 2000, def: 180, unit: 'ms'),
      'lfo': ParamSpec('lfo', ParamKind.float, min: 0.05, max: 10, def: 0.35, unit: 'Hz'),
      'lam': ParamSpec('lam', ParamKind.float, min: 0, max: 100, def: 0, unit: '%'),
      'lsh': ParamSpec('lsh', ParamKind.choice, def: 0,
          choices: ['Sine', 'Triangle', 'Saw', 'Square']),
      'out': ParamSpec('out', ParamKind.float, min: -24, max: 12, def: 0, unit: 'dB'),
      'byp': ParamSpec('byp', ParamKind.bool_, def: 0),
    },
  ),
  'EZChorus': const EffectSchema(
    id: 'EZChorus',
    name: 'EZ Chorus',
    kind: 'audio',
    purpose: 'Widening and thickening; flanger and ensemble modes.',
    params: {
      'mix': ParamSpec('mix', ParamKind.float, min: 0, max: 100, def: 40, unit: '%'),
      'rate': ParamSpec('rate', ParamKind.float, min: 0.05, max: 5, def: 0.8, unit: 'Hz'),
      'dep': ParamSpec('dep', ParamKind.float, min: 0, max: 100, def: 45, unit: '%'),
      'fbk': ParamSpec('fbk', ParamKind.float, min: -95, max: 95, def: 10, unit: '%'),
      'wid': ParamSpec('wid', ParamKind.float, min: 0, max: 200, def: 100, unit: '%'),
      'dly': ParamSpec('dly', ParamKind.float, min: 2, max: 30, def: 10, unit: 'ms'),
      'voc': ParamSpec('voc', ParamKind.choice, def: 1,
          choices: ['2 voices', '3 voices', '4 voices']),
      'mode': ParamSpec('mode', ParamKind.choice, def: 0,
          choices: ['Chorus', 'Flanger', 'Ensemble']),
      'out': ParamSpec('out', ParamKind.float, min: -24, max: 12, def: 0, unit: 'dB'),
      'byp': ParamSpec('byp', ParamKind.bool_, def: 0),
    },
  ),
  'EZDrive': const EffectSchema(
    id: 'EZDrive',
    name: 'EZ Drive',
    kind: 'audio',
    purpose: 'Saturation: warmth, edge, character.',
    params: {
      'drv': ParamSpec('drv', ParamKind.float, min: 0, max: 36, def: 12, unit: 'dB'),
      'ton': ParamSpec('ton', ParamKind.float, min: -100, max: 100, def: 0, unit: '%'),
      'bia': ParamSpec('bia', ParamKind.float, min: -50, max: 50, def: 0, unit: '%'),
      'mode': ParamSpec('mode', ParamKind.choice, def: 0, choices: ['Soft', 'Hard', 'Tube', 'Fold']),
      'lcf': ParamSpec('lcf', ParamKind.float, min: 20, max: 500, def: 30, unit: 'Hz'),
      'mix': ParamSpec('mix', ParamKind.float, min: 0, max: 100, def: 100, unit: '%'),
      'out': ParamSpec('out', ParamKind.float, min: -24, max: 12, def: 0, unit: 'dB'),
      'byp': ParamSpec('byp', ParamKind.bool_, def: 0),
    },
  ),
  'EZUtility': const EffectSchema(
    id: 'EZUtility',
    name: 'EZ Utility',
    kind: 'audio',
    purpose: 'Gain, balance, width, mono, phase, low/high cuts.',
    params: {
      'gain': ParamSpec('gain', ParamKind.float, min: -24, max: 24, def: 0, unit: 'dB'),
      'pan': ParamSpec('pan', ParamKind.float, min: -100, max: 100, def: 0, unit: '%'),
      'wid': ParamSpec('wid', ParamKind.float, min: 0, max: 200, def: 100, unit: '%'),
      'lcf': ParamSpec('lcf', ParamKind.float, min: 20, max: 500, def: 20, unit: 'Hz'),
      'hcf': ParamSpec('hcf', ParamKind.float, min: 1000, max: 20000, def: 20000, unit: 'Hz'),
      'mono': ParamSpec('mono', ParamKind.bool_, def: 0),
      'invl': ParamSpec('invl', ParamKind.bool_, def: 0),
      'invr': ParamSpec('invr', ParamKind.bool_, def: 0),
      'byp': ParamSpec('byp', ParamKind.bool_, def: 0),
    },
  ),
  'EZArpeggiator': const EffectSchema(
    id: 'EZArpeggiator',
    name: 'EZArpeggiator',
    kind: 'midi',
    purpose: 'Turns held notes into arpeggios locked to the transport.',
    params: {},
  ),
};

EffectSchema? schemaFor(String effectId) => effectSchemas[effectId];

// ---------------------------------------------------------------------------
// Recipes
// ---------------------------------------------------------------------------

/// One insert on a channel: which effect and with which parameter values.
class FxInsert {
  const FxInsert(this.effect, this.params);
  final String effect;
  final Map<String, Object> params;

  Map<String, dynamic> toJson() => {'effect': effect, 'params': params};

  static FxInsert fromJson(Map<String, dynamic> json) => FxInsert(
        json['effect'] as String,
        (json['params'] as Map<String, dynamic>).cast<String, Object>(),
      );
}

/// An ordered chain of inserts for one channel or the master bus.
class FxRecipe {
  const FxRecipe({required this.target, required this.inserts, this.note = ''});

  /// Instrument role, 'master', or a custom label.
  final String target;
  final List<FxInsert> inserts;
  final String note;

  Map<String, dynamic> toJson() => {
        'target': target,
        if (note.isNotEmpty) 'note': note,
        'inserts': inserts.map((i) => i.toJson()).toList(),
      };

  /// Every parameter must exist in the schema and accept the value.
  List<String> validate() {
    final errors = <String>[];
    for (final insert in inserts) {
      final schema = effectSchemas[insert.effect];
      if (schema == null) {
        errors.add('${insert.effect}: unknown effect');
        continue;
      }
      errors.addAll(schema.validateParams(insert.params));
    }
    return errors;
  }
}

/// Mix starting point per role, tuned for the app's built-in effects.
/// Values are conservative and musical; the mix assistant refines from there.
FxRecipe recipeForRole(InstrumentRole role) {
  switch (role) {
    case InstrumentRole.drums:
      return const FxRecipe(target: 'drums', note: 'Tight drums: clean low end', inserts: [
        FxInsert('EZUtility', {'lcf': 30, 'hcf': 17000}),
        FxInsert('EZCompressor', {'thr': -12, 'rat': 2, 'att': 15, 'rel': 120, 'kne': 8}),
      ]);
    case InstrumentRole.bass:
    case InstrumentRole.percussion:
      return const FxRecipe(target: 'bass', note: 'Solid mono low end', inserts: [
        FxInsert('EZUtility', {'lcf': 25, 'mono': true}),
        FxInsert('EZCompressor', {'thr': -14, 'rat': 3, 'att': 8, 'rel': 150, 'mak': 2}),
      ]);
    case InstrumentRole.chords:
      return const FxRecipe(target: 'chords', note: 'Present but behind the lead', inserts: [
        FxInsert('EZQ4', {'b0en': true, 'b0ty': 'Low cut', 'b0f': 90}),
        FxInsert('EZCompressor', {'thr': -16, 'rat': 2.5, 'att': 12, 'rel': 180}),
        FxInsert('EZReverb', {'mix': 18, 'mode': 'Plate', 'dec': 1.6, 'hcf': 7000, 'pre': 15}),
      ]);
    case InstrumentRole.pad:
      return const FxRecipe(target: 'pad', note: 'Wide, behind everything', inserts: [
        FxInsert('EZUtility', {'lcf': 110, 'wid': 130}),
        FxInsert('EZChorus', {'mix': 25, 'rate': 0.6, 'dep': 35}),
        FxInsert('EZReverb', {'mix': 35, 'mode': 'Hall', 'dec': 4, 'hcf': 6500, 'pre': 40}),
      ]);
    case InstrumentRole.melody:
      return const FxRecipe(target: 'melody', note: 'Forward lead with depth', inserts: [
        FxInsert('EZQ4', {
          'b0en': true, 'b0ty': 'Low cut', 'b0f': 100,
          'b6en': true, 'b6ty': 'High shelf', 'b6f': 9000, 'b6g': 1.5,
        }),
        FxInsert('EZCompressor', {'thr': -14, 'rat': 3, 'att': 6, 'rel': 120, 'mak': 2}),
        FxInsert('EZDelay', {'mix': 14, 'sync': true, 'div': '1/8 D', 'fbk': 30, 'png': true}),
        FxInsert('EZReverb', {'mix': 16, 'mode': 'Plate', 'dec': 1.4, 'pre': 30, 'hcf': 8000}),
      ]);
    case InstrumentRole.arp:
      return const FxRecipe(target: 'arp', note: 'Rhythmic movement around the center', inserts: [
        FxInsert('EZUtility', {'lcf': 130, 'pan': 15, 'wid': 115}),
        FxInsert('EZDelay', {'mix': 18, 'sync': true, 'div': '1/8 T', 'fbk': 35}),
      ]);
    case InstrumentRole.texture:
    case InstrumentRole.fx:
      return const FxRecipe(target: 'texture', note: 'Ambience layer, mostly sides', inserts: [
        FxInsert('EZUtility', {'lcf': 200, 'wid': 150}),
        FxInsert('EZReverb', {'mix': 55, 'mode': 'Hall', 'dec': 7, 'pre': 60, 'hcf': 5500}),
      ]);
    case InstrumentRole.strings:
      return const FxRecipe(target: 'strings', note: 'Orchestral depth', inserts: [
        FxInsert('EZQ4', {'b0en': true, 'b0ty': 'Low cut', 'b0f': 85}),
        FxInsert('EZReverb', {'mix': 30, 'mode': 'Hall', 'dec': 3.5, 'pre': 35, 'hcf': 7000}),
      ]);
    case InstrumentRole.brass:
      return const FxRecipe(target: 'brass', note: 'Punchy brass', inserts: [
        FxInsert('EZCompressor', {'thr': -12, 'rat': 3, 'att': 10, 'rel': 100}),
        FxInsert('EZReverb', {'mix': 22, 'mode': 'Hall', 'dec': 2.6, 'pre': 30}),
      ]);
    case InstrumentRole.woodwinds:
      return const FxRecipe(target: 'woodwinds', note: 'Intimate winds', inserts: [
        FxInsert('EZReverb', {'mix': 24, 'mode': 'Room', 'dec': 2, 'pre': 25, 'hcf': 7500}),
      ]);
    case InstrumentRole.other:
      return const FxRecipe(target: 'other', inserts: []);
  }
}

/// Master-bus starting chain per tone profile (mixai-compatible labels).
FxRecipe masterRecipe(String toneProfile) {
  switch (toneProfile) {
    case 'electronic':
    case 'hiphop':
      return const FxRecipe(target: 'master', note: 'Loud, controlled low end', inserts: [
        FxInsert('EZQ4', {
          'b0en': true, 'b0ty': 'Low shelf', 'b0f': 45, 'b0g': 1.5,
          'b6en': true, 'b6ty': 'High shelf', 'b6f': 9000, 'b6g': 1,
        }),
        FxInsert('EZCompressor', {'thr': -10, 'rat': 2, 'att': 30, 'rel': 200, 'kne': 10}),
        FxInsert('EZLimiter', {'cei': -1, 'rel': 80}),
      ]);
    case 'rock':
      return const FxRecipe(target: 'master', note: 'Forward mids, glued', inserts: [
        FxInsert('EZQ4', {
          'b1en': true, 'b1ty': 'Bell', 'b1f': 350, 'b1g': 1.2,
          'b5en': true, 'b5ty': 'Bell', 'b5f': 3000, 'b5g': 1,
        }),
        FxInsert('EZCompressor', {'thr': -9, 'rat': 2, 'att': 25, 'rel': 180, 'kne': 12}),
        FxInsert('EZLimiter', {'cei': -1, 'rel': 100}),
      ]);
    case 'orchestral':
      return const FxRecipe(target: 'master', note: 'Natural dynamics, hall glue', inserts: [
        FxInsert('EZQ4', {'b0en': true, 'b0ty': 'Low shelf', 'b0f': 50, 'b0g': 1}),
        FxInsert('EZLimiter', {'cei': -1.5, 'rel': 150}),
      ]);
    case 'acoustic':
      return const FxRecipe(target: 'master', note: 'Open and natural', inserts: [
        FxInsert('EZQ4', {
          'b0en': true, 'b0ty': 'Low shelf', 'b0f': 55, 'b0g': 0.8,
          'b6en': true, 'b6ty': 'High shelf', 'b6f': 10000, 'b6g': 1,
        }),
        FxInsert('EZCompressor', {'thr': -12, 'rat': 1.8, 'att': 30, 'rel': 250, 'kne': 12}),
        FxInsert('EZLimiter', {'cei': -1, 'rel': 120}),
      ]);
    case 'pop':
    default:
      return const FxRecipe(target: 'master', note: 'Balanced modern pop master', inserts: [
        FxInsert('EZQ4', {
          'b0en': true, 'b0ty': 'Low shelf', 'b0f': 60, 'b0g': 1,
          'b5en': true, 'b5ty': 'Bell', 'b5f': 2800, 'b5g': 0.8,
        }),
        FxInsert('EZCompressor', {'thr': -10, 'rat': 2, 'att': 25, 'rel': 200, 'kne': 10}),
        FxInsert('EZLimiter', {'cei': -1, 'rel': 90}),
      ]);
  }
}
