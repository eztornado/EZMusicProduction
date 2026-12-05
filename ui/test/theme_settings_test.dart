// The interface palette is persisted in ui_settings.json and applied before
// MaterialApp starts. These tests pin the default (red), the four palettes and
// the fact that saving the theme preserves the other interface settings.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cadence_ui/ui/design.dart';
import 'package:cadence_ui/ui/theme_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late File settings;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('cadence_theme_test');
    settings = File('${temp.path}/ui_settings.json');
    ThemeStore.overrideFile(settings);
  });

  tearDown(() {
    AppColors.apply(AppPalettes.red);
    appTheme.value = AppThemeId.red;
    ThemeStore.overrideFile(null);
    temp.deleteSync(recursive: true);
  });

  test('defaults to dark red when the setting is absent', () {
    ThemeStore.load();
    expect(appTheme.value, AppThemeId.red);
    expect(AppColors.accent, AppPalettes.red.accent);
    expect(AppColors.bgDeep, AppPalettes.red.bgDeep);
    expect(AppColors.isLight, isFalse);
  });

  test('saves and reloads every palette', () {
    for (final id in AppThemeId.values) {
      ThemeStore.save(id);
      final data = jsonDecode(settings.readAsStringSync()) as Map;
      expect(data['theme'], id.name);
      expect(appTheme.value, id);
      expect(AppColors.palette.id, id);

      AppColors.apply(AppPalettes.blue);
      appTheme.value = AppThemeId.blue;
      ThemeStore.load();
      expect(appTheme.value, id);
      expect(AppColors.palette.id, id);
    }
  });

  test('preserves unrelated ui_settings keys', () {
    settings.writeAsStringSync(
      jsonEncode(<String, dynamic>{
        'locale': 'en',
        'debug': <String, dynamic>{'enabled': true},
      }),
    );
    ThemeStore.save(AppThemeId.white);
    final data = jsonDecode(settings.readAsStringSync()) as Map;
    expect(data['theme'], 'white');
    expect(data['locale'], 'en');
    expect(data['debug'], <String, dynamic>{'enabled': true});
  });

  test('light theme exposes light surfaces and dark text', () {
    ThemeStore.save(AppThemeId.white);
    expect(AppColors.isLight, isTrue);
    expect(AppColors.bgDeep.computeLuminance(), greaterThan(0.8));
    expect(AppColors.text.computeLuminance(), lessThan(0.2));
  });

  test('unknown stored theme falls back to red', () {
    settings.writeAsStringSync(jsonEncode(<String, dynamic>{'theme': 'neon'}));
    ThemeStore.load();
    expect(appTheme.value, AppThemeId.red);
  });
}
