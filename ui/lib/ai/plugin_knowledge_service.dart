/// Knowledge base de efectos para el agente (F2/F3/F4 de
/// docs/brain-knowledge-analysis.md).
///
/// Capas:
///   L1 — la verdad la da el engine (`aiContextJson` → builtin_fx con
///        parámetros reales, vst_effects por nombre).
///   L2 — fichas: curadas para los built-ins EZ (kBuiltinFxDocs) y
///        GENERADAS con el LLM para efectos externos, cacheadas en
///        `~/Library/Cadence/brain/plugin_kb.json` y regeneradas solo
///        cuando cambia el set de plugins.
///   L3 — el system prompt recibe una línea por efecto; la ficha completa
///        va bajo demanda con la tool plugin_info.
///
/// Nunca bloquea la app: se lanza en background al inicio; si el usuario
/// abre Brain mientras enriquece, el panel muestra progreso.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';
import 'package:flutter/foundation.dart';

import '../app_paths.dart';
import '../engine/engine_service.dart';
import 'ai_settings.dart';

enum PluginKnowledgePhase { idle, scanning, enriching, ready, error }

class PluginKnowledgeService extends ChangeNotifier {
  PluginKnowledgeService(this._engine);

  final EngineService _engine;

  PluginKnowledgePhase _phase = PluginKnowledgePhase.idle;
  int _done = 0;
  int _total = 0;
  String? _error;

  // uid → ficha. Curados + generados.
  final Map<String, Map<String, dynamic>> _entries = {};
  // nombre (normalizado) → uid, para resolver por nombre.
  final Map<String, String> _nameToUid = {};

  PluginKnowledgePhase get phase => _phase;
  int get done => _done;
  int get total => _total;
  String? get error => _error;
  bool get isWorking =>
      _phase == PluginKnowledgePhase.scanning ||
      _phase == PluginKnowledgePhase.enriching;

  static File _cacheFile() =>
      File('${cadenceConfigDirectory().path}/brain/plugin_kb.json');

  /// Lanza la carga si procede (idempotente). Nunca lanza.
  Future<void> start() async {
    if (_phase != PluginKnowledgePhase.idle) return;
    _phase = PluginKnowledgePhase.scanning;
    _notify();
    try {
      await _loadCache();
      await _scanAndMerge();
      _phase = PluginKnowledgePhase.ready;
      _notify();
      // Enriquecimiento LLM de lo que falte, sin bloquear el prompt actual.
      unawaited(_enrichMissing());
    } catch (error) {
      _error = '$error';
      _phase = PluginKnowledgePhase.ready; // L0+L1 siguen disponibles
      _notify();
    }
  }

  /// Líneas de UNA línea por efecto para el system prompt (L3).
  List<String> pluginLines() {
    final lines = <String>[];
    for (final entry in _entries.values) {
      final summary = entry['summary'];
      if (summary is String && summary.isNotEmpty) {
        lines.add('· ${entry['name']}: $summary');
      }
    }
    return lines;
  }

  /// Ficha completa para la tool plugin_info. Si trackId+slot vienen,
  /// añade los valores VIVOS del engine.
  Future<Map<String, dynamic>> info(
    String name,
    int? trackId,
    int? slot,
  ) async {
    final uid = _nameToUid[_normalize(name)];
    final entry = uid != null ? _entries[uid] : null;
    final result = <String, dynamic>{
      if (entry != null) ...entry,
      if (entry == null)
        'nota': 'sin ficha; usa catalog para ver sus parámetros reales',
    };
    if (trackId != null && slot != null) {
      try {
        result['valores_actuales'] = jsonDecode(
          _engine.engine.trackFxParams(trackId, slot),
        );
      } catch (_) {
        // Sin instancia viva (slot vacío): no pasa nada.
      }
    }
    return result;
  }

  // ------------------------------------------------------------------

  void _notify() {
    if (hasListeners) notifyListeners();
  }

  Future<void> _loadCache() async {
    final file = _cacheFile();
    if (!file.existsSync()) return;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return;
      final entries = decoded['entries'];
      if (entries is Map) {
        entries.forEach((uid, entry) {
          if (entry is Map && entry['source'] == 'llm') {
            _entries[uid as String] = Map<String, dynamic>.from(entry);
          }
        });
      }
    } catch (_) {
      // Caché corrupta: se regenera.
    }
  }

  /// Lee el catálogo del engine y fusiona curados + caché; calcula qué falta.
  Future<void> _scanAndMerge() async {
    final context = jsonDecode(_engine.aiContextJson()) as Map<String, dynamic>;
    final available = context['available_instruments'];
    if (available is! Map) return;

    void register(String uid, Map<String, dynamic> entry) {
      _entries.putIfAbsent(uid, () => entry);
      final name = _normalize(entry['name'] as String? ?? '');
      if (name.isNotEmpty) _nameToUid[name] = uid;
    }

    // Built-ins: ficha curada + parámetros REALES del catálogo.
    for (final fx
        in (available['builtin_fx'] as List? ?? const []).whereType<Map>()) {
      final name = fx['name'] as String? ?? '';
      final uid = fx['id'] as String? ?? name;
      final doc = kBuiltinFxDocs[name] ?? const {};
      register(uid, {
        'name': name,
        'uid': uid,
        'summary': doc['resumen'] ?? 'Efecto interno del programa',
        'usos': doc['usos'] ?? const [],
        'claves': doc['claves'] ?? const [],
        'source': 'curado',
        'params_catalogo': fx['params'],
      });
    }
    // Externos: nombre/catálogo; ficha solo si está cacheada.
    for (final fx
        in (available['vst_effects'] as List? ?? const []).whereType<Map>()) {
      final name = fx['name'] as String? ?? '';
      final uid = fx['uid'] as String? ?? name;
      register(uid, {
        'name': name,
        'uid': uid,
        'manufacturer': fx['manufacturer'],
        'category': fx['category'],
        if (_entries[uid]?['summary'] != null)
          'summary': _entries[uid]!['summary'],
        'source': _entries[uid]?['source'] ?? 'sin ficha',
      });
    }
  }

  /// Genera fichas para efectos externos sin ficha (en lotes).
  Future<void> _enrichMissing() async {
    if (!AiSettings.hasKey || AiSettings.baseUrl.isEmpty) return;
    final missing =
        _entries.values
            .where(
              (e) =>
                  e['source'] != 'curado' &&
                  (e['summary'] == null || e['summary'].toString().isEmpty),
            )
            .toList();
    if (missing.isEmpty) return;

    _phase = PluginKnowledgePhase.enriching;
    _total = missing.length;
    _done = 0;
    _notify();

    const batchSize = 5;
    try {
      for (var i = 0; i < missing.length; i += batchSize) {
        final batch = missing.sublist(
          i,
          (i + batchSize).clamp(0, missing.length),
        );
        final generated = await completeText(
          config: AgentConfig(
            baseUrl: AiSettings.baseUrl,
            model: AiSettings.model,
            apiKey: AiSettings.apiKey,
            temperature: 0.2,
            maxTokens: 1200,
            timeoutSeconds: AiSettings.timeoutSeconds,
          ),
          messages: [
            const AgentMessage(
              role: 'system',
              content:
                  'Eres un ingeniero de mezcla experto. Para cada efecto te doy '
                  'nombre, fabricante y categoría. Devuelve SOLO JSON válido '
                  '(sin texto extra): {"<nombre exacto>": {"resumen": "qué es '
                  'y para qué, ≤25 palabras", "usos": ["2-3 usos típicos"], '
                  '"claves": ["2-3 pistas de uso"]}}. Español. No inventes '
                  'parámetros que no te haya dado.',
            ),
            AgentMessage(
              role: 'user',
              content: batch
                  .map(
                    (e) =>
                        '- ${e['name']} '
                        '(${e['manufacturer'] ?? '?'}, '
                        '${e['category'] ?? 'Effect'})',
                  )
                  .join('\n'),
            ),
          ],
        );
        _mergeGenerated(generated, batch);
        _done = (i + batch.length).clamp(0, missing.length);
        _notify();
      }
      await _saveCache();
      _phase = PluginKnowledgePhase.ready;
      _notify();
    } catch (error) {
      _error = '$error';
      _phase = PluginKnowledgePhase.ready; // lo generado queda cacheado
      _notify();
    }
  }

  void _mergeGenerated(String raw, List<Map<String, dynamic>> batch) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return;
    final Map<String, dynamic> decoded;
    try {
      decoded =
          jsonDecode(raw.substring(start, end + 1)) as Map<String, dynamic>;
    } catch (_) {
      return; // respuesta no parseable: se reintenta la próxima vez
    }
    for (final entry in batch) {
      final name = entry['name'] as String? ?? '';
      final ficha = decoded[name];
      if (ficha is! Map) continue;
      _entries[entry['uid'] as String] = {
        ...entry,
        'summary': ficha['resumen']?.toString() ?? '',
        'usos': ficha['usos'] ?? const [],
        'claves': ficha['claves'] ?? const [],
        'source': 'llm',
      };
    }
  }

  Future<void> _saveCache() async {
    final file = _cacheFile();
    file.parent.createSync(recursive: true);
    final onlyLlm = _entries.values
        .where((e) => e['source'] == 'llm')
        .map((e) => [e['uid'], e])
        .fold<Map<String, dynamic>>({}, (map, pair) {
          map[pair[0] as String] = pair[1];
          return map;
        });
    file.writeAsStringSync(jsonEncode({'version': 1, 'entries': onlyLlm}));
  }

  static String _normalize(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
