// Effect knowledge tests: schemas mirror the engine exactly and recipes are
// always valid against those schemas.
import 'package:cadence_brain/cadence_brain.dart';
import 'package:test/test.dart';

void main() {
  group('schemas', () {
    test('all ten built-ins are known', () {
      const expected = [
        'EZQ4', 'EZCompressor', 'EZLimiter', 'EZReverb', 'EZDelay',
        'EZAutoFilter', 'EZChorus', 'EZDrive', 'EZUtility', 'EZArpeggiator',
      ];
      for (final id in expected) {
        expect(effectSchemas[id], isNotNull, reason: id);
      }
      expect(effectSchemas.length, expected.length);
    });

    test('EZQ4 has 8 bands with engine defaults', () {
      final eq = effectSchemas['EZQ4']!;
      expect(eq.params, hasLength(2 + 8 * 5));
      expect(eq.params['b0ty']!.choices, ['Bell', 'Low cut', 'Low shelf', 'High shelf', 'High cut', 'Notch']);
      expect(eq.params['b0f']!.def, 40);
      expect(eq.params['b7f']!.def, 16000);
      expect(eq.params['b3f']!.def, 5000);
      expect(eq.params['b0en']!.def, 1);
      expect(eq.params['b4en']!.def, 0);
      expect(eq.params['out']!.max, 12);
    });

    test('EZCompressor matches the engine', () {
      final comp = effectSchemas['EZCompressor']!;
      expect(comp.params['thr']!.def, -18);
      expect(comp.params['rat']!.max, 20);
      expect(comp.params['att']!.min, 0.1);
      expect(comp.params['rel']!.max, 1000);
      expect(comp.params['kne']!.max, 24);
      expect(comp.params['mak']!.max, 24);
      expect(comp.params['mix']!.max, 100);
    });

    test('EZReverb matches the engine', () {
      final reverb = effectSchemas['EZReverb']!;
      expect(reverb.params['dec']!.max, 12);
      expect(reverb.params['siz']!.min, 20);
      expect(reverb.params['mode']!.choices, ['Hall', 'Room', 'Plate']);
      expect(reverb.params['hcf']!.min, 1000);
      expect(reverb.params['out']!.max, 12);
    });

    test('EZDelay divisions match the engine', () {
      final delay = effectSchemas['EZDelay']!;
      expect(delay.params['div']!.choices,
          ['1/1', '1/2', '1/4', '1/8', '1/16', '1/32', '1/4 D', '1/8 D', '1/4 T', '1/8 T']);
      expect(delay.params['tim']!.min, 1);
      expect(delay.params['tim']!.max, 2000);
      expect(delay.params['fbk']!.max, 95);
    });

    test('parameter validation accepts and rejects', () {
      final reverb = effectSchemas['EZReverb']!;
      expect(reverb.validateParams({'mix': 30, 'mode': 'Plate'}), isEmpty);
      expect(reverb.validateParams({'mix': 30.5}), isEmpty);
      expect(reverb.validateParams({'dec': 30}), hasLength(1)); // > max 12
      expect(reverb.validateParams({'mode': 'Cathedral'}), hasLength(1));
      expect(reverb.validateParams({'nonexistent': 1}), hasLength(1));

      final delay = effectSchemas['EZDelay']!;
      expect(delay.validateParams({'div': 7}), isEmpty); // '1/8 D'
      expect(delay.validateParams({'div': 10}), hasLength(1)); // out of range
      expect(delay.validateParams({'sync': true}), isEmpty);
      expect(delay.validateParams({'sync': 1}), isEmpty);
    });
  });

  group('recipes', () {
    test('every role recipe validates against the schemas', () {
      for (final role in InstrumentRole.values) {
        final recipe = recipeForRole(role);
        expect(recipe.validate(), isEmpty, reason: 'role ${recipe.target}');
      }
    });

    test('key roles have chains', () {
      expect(recipeForRole(InstrumentRole.melody).inserts, hasLength(4));
      expect(recipeForRole(InstrumentRole.bass).inserts.first.effect, 'EZUtility');
      expect(recipeForRole(InstrumentRole.drums).inserts, isNotEmpty);
    });

    test('master recipes for every tone profile validate', () {
      for (final profile in ['pop', 'electronic', 'hiphop', 'rock', 'acoustic', 'orchestral']) {
        final recipe = masterRecipe(profile);
        expect(recipe.validate(), isEmpty, reason: profile);
        expect(recipe.inserts.last.effect, 'EZLimiter', reason: profile);
      }
    });

    test('recipes serialize and round-trip', () {
      final recipe = recipeForRole(InstrumentRole.melody);
      final json = recipe.toJson();
      final restored = FxRecipe(
        target: json['target'] as String,
        note: json['note'] as String,
        inserts: (json['inserts'] as List)
            .map((e) => FxInsert.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
      expect(restored.validate(), isEmpty);
      expect(restored.inserts.length, recipe.inserts.length);
    });

    test('EZUtility values respect the -100..100 pan range', () {
      final schema = effectSchemas['EZUtility']!;
      expect(schema.validateParams({'pan': 15, 'wid': 130, 'mono': true}), isEmpty);
      expect(schema.validateParams({'pan': 150}), hasLength(1)); // out of range
      expect(schema.validateParams({'lcf': 2000}), hasLength(1)); // max 500
    });
  });
}
