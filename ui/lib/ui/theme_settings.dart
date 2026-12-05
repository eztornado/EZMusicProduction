// Tema visual de la interfaz, persistido en ui_settings.json.
//
// Es configuración SOLO de interfaz: el motor no la lee. La paleta activa se
// aplica a AppColors antes de construir MaterialApp; el ValueNotifier hace que
// la ventana principal (y las sub-ventanas que lo escuchen) se reconstruya al
// cambiar de tema.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../app_paths.dart';
import 'design.dart';

/// Tema activo. Rojo oscuro es el valor por defecto para instalaciones nuevas
/// y para ficheros de configuración que todavía no tienen la clave `theme`.
final ValueNotifier<AppThemeId> appTheme = ValueNotifier<AppThemeId>(
  AppThemeId.red,
);

class ThemeStore {
  ThemeStore._();

  static File? _file;
  static File? _override;

  /// Solo para tests: usa otro fichero en vez de ui_settings.json.
  @visibleForTesting
  static void overrideFile(File? f) {
    _override = f;
    _file = null;
  }

  static File get file {
    if (_override != null) return _override!;
    _file ??= cadenceConfigFile('ui_settings.json');
    return _file!;
  }

  /// Lee `theme` y aplica la paleta. Se llama al arrancar en TODOS los
  /// procesos (ventana principal y sub-ventanas).
  static void load() {
    var id = AppThemeId.red;
    try {
      final f = file;
      if (f.existsSync()) {
        final raw = f.readAsStringSync();
        if (raw.trim().isNotEmpty) {
          final data = jsonDecode(raw);
          if (data is Map) {
            final value = data['theme'];
            if (value is String) {
              for (final candidate in AppThemeId.values) {
                if (candidate.name == value) {
                  id = candidate;
                  break;
                }
              }
            }
          }
        }
      }
    } catch (e) {
      // Un ui_settings.json corrupto no debe impedir arrancar.
      debugPrint('ThemeStore.load: $e');
    }
    _apply(id);
  }

  /// Cambia el tema inmediatamente y lo guarda conservando el resto de
  /// secciones del fichero compartido.
  static void save(AppThemeId id) {
    _apply(id);
    try {
      final f = file;
      f.parent.createSync(recursive: true);
      Map<String, dynamic> data = <String, dynamic>{};
      if (f.existsSync()) {
        try {
          final decoded = jsonDecode(f.readAsStringSync());
          if (decoded is Map) data = Map<String, dynamic>.from(decoded);
        } catch (_) {
          // Un fichero roto se regenera; el resto de la app hace lo mismo.
        }
      }
      data['theme'] = id.name;
      const encoder = JsonEncoder.withIndent('  ');
      f.writeAsStringSync('${encoder.convert(data)}\n');
    } catch (e) {
      debugPrint('ThemeStore.save: $e');
    }
  }

  static void _apply(AppThemeId id) {
    AppColors.apply(AppPalettes.forId(id));
    appTheme.value = id;
  }
}
