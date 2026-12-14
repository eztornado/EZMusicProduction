/// Búsqueda web para el agente: DuckDuckGo Lite (sin API key).
///
/// Devuelve hasta [maxResults] resultados {title, snippet, url} para que el
/// modelo traduzca referencias culturales (artistas, bandas sonoras,
/// subgéneros) a intención musical. Fallos de red → lista vacía + nota,
/// nunca una excepción que tumbe el turno.
library;

import 'dart:convert';
import 'dart:io';

class WebSearchService {
  WebSearchService._();

  /// Tests: apunta a un servidor local mock en vez de DuckDuckGo.
  static String? overrideEndpoint;

  static const _endpoint = 'https://lite.duckduckgo.com/lite/';
  static const int _maxResults = 5;
  static const int _maxChars = 20000;

  /// Busca y devuelve {query, results: [{title, snippet, url}], nota?}.
  static Future<Map<String, dynamic>> search(
    String query, {
    HttpClient? client,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return {'query': q, 'results': const []};
    final endpoint = overrideEndpoint ?? _endpoint;
    final owns = client == null;
    final http = client ?? HttpClient();
    try {
      final uri = Uri.parse(
          '$endpoint?q=${Uri.encodeQueryComponent(q)}');
      final request = await http.getUrl(uri);
      request.headers.set('User-Agent',
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
          'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36');
      final response = await request.close().timeout(
            const Duration(seconds: 15),
            onTimeout: () => throw Exception('búsqueda sin respuesta (15s)'),
          );
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        return {
          'query': q,
          'results': const [],
          'nota': 'búsqueda no disponible (HTTP ${response.statusCode})',
        };
      }
      final html = body.length > _maxChars
          ? body.substring(0, _maxChars)
          : body;
      return {'query': q, 'results': parseWebResults(html)};
    } catch (error) {
      return {
        'query': q,
        'results': const [],
        'nota': 'búsqueda no disponible: $error',
      };
    } finally {
      if (owns) http.close(force: true);
    }
  }

  /// Parse del HTML de DuckDuckGo Lite: enlaces de resultado + snippets.
  /// Función pura (testeable sin red).
  static List<Map<String, String>> parseWebResults(String html) {
    final results = <Map<String, String>>[];
    final linkRegExp = RegExp(
      r'<a[^>]+rel="nofollow"[^>]+href="([^"]+)"[^>]*>([^<]+)</a>',
      caseSensitive: false,
    );
    final snippetRegExp = RegExp(
      r'class="result-snippet"[^>]*>(.*?)</td>',
      caseSensitive: false,
      dotAll: true,
    );
    final snippets = snippetRegExp
        .allMatches(html)
        .map((m) => _stripTags(m.group(1) ?? ''))
        .toList();

    var snippetIndex = 0;
    for (final match in linkRegExp.allMatches(html)) {
      var url = _htmlUnescape(match.group(1) ?? '');
      final title = _stripTags(_htmlUnescape(match.group(2) ?? ''));
      if (url.startsWith('//')) url = 'https:$url';
      // DuckDuckGo envuelve algunos enlaces en /l/?uddg=<url codificada>.
      final uddg = RegExp(r'[?&]uddg=([^&]+)').firstMatch(url);
      if (uddg != null) {
        url = Uri.decodeComponent(uddg.group(1)!);
      }
      if (url.startsWith('http') &&
          title.isNotEmpty &&
          !url.contains('duckduckgo.com')) {
        results.add({
          'title': title,
          'url': url,
          if (snippetIndex < snippets.length)
            'snippet': snippets[snippetIndex],
        });
      }
      snippetIndex++;
      if (results.length >= _maxResults) break;
    }
    return results;
  }

  static String _stripTags(String html) {
    final noTags = html.replaceAll(RegExp(r'<[^>]+>'), ' ');
    return _htmlUnescape(noTags)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _htmlUnescape(String text) => text
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#x27;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ');
}
