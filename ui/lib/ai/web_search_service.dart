/// Búsqueda web para el agente: DuckDuckGo Lite (sin API key).
///
/// Devuelve hasta [maxResults] resultados {title, snippet, url} para que el
/// modelo traduzca referencias culturales (artistas, bandas sonoras,
/// subgéneros) a intención musical. Fallos de red → lista vacía + nota,
/// nunca una excepción que tumbe el turno.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:cadence_brain/cadence_brain.dart' show summarizeMidi;

class WebSearchService {
  WebSearchService._();

  /// Tests: apunta a un servidor local mock en vez de DuckDuckGo.
  static String? overrideEndpoint;

  /// Tests: base de BitMIDI sustituible por un servidor local mock.
  static String? midiSearchEndpoint;

  /// Solo tests: permite peticiones a loopback/red privada para mocks locales.
  static bool allowLocalNetworkForTests = false;

  static const _endpoint = 'https://lite.duckduckgo.com/lite/';
  static const int _maxResults = 5;
  static const int _maxChars = 20000;
  static const int _maxPageChars = 7000;
  static const int _maxFetchBytes = 2 * 1024 * 1024;
  static const String _userAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36';

  static bool _isPrivateV4(List<int> b) {
    final b0 = b[0], b1 = b[1], b2 = b[2];
    return b0 == 0 ||
        b0 == 10 ||
        (b0 == 100 && b1 >= 64 && b1 <= 127) ||
        b0 == 127 ||
        (b0 == 169 && b1 == 254) ||
        (b0 == 172 && b1 >= 16 && b1 <= 31) ||
        (b0 == 192 && b1 == 168) ||
        (b0 == 192 && b1 == 0 && (b2 == 0 || b2 == 2)) ||
        (b0 == 198 && (b1 == 18 || b1 == 19)) ||
        (b0 == 198 && b1 == 51 && b2 == 100) ||
        (b0 == 203 && b1 == 0 && b2 == 113) ||
        b0 >= 224;
  }

  static bool _isPrivateIp(InternetAddress ip) {
    final b = ip.rawAddress;
    if (b.length == 4) return _isPrivateV4(b);
    if (b.length == 16) {
      if (b.sublist(0, 12).every((x) => x == 0)) return true;
      final mappedV4 =
          b.sublist(0, 10).every((x) => x == 0) &&
          b[10] == 0xff &&
          b[11] == 0xff;
      if (mappedV4) return _isPrivateV4(b.sublist(12));
      final uniqueLocal = (b[0] & 0xfe) == 0xfc;
      final linkLocal = b[0] == 0xfe && (b[1] & 0xc0) == 0x80;
      final siteLocal = b[0] == 0xfe && (b[1] & 0xc0) == 0xc0;
      final multicast = b[0] == 0xff;
      return uniqueLocal || linkLocal || siteLocal || multicast;
    }
    return true;
  }

  /// Valida esquema y destino resolviendo DNS para bloquear SSRF a loopback,
  /// metadatos cloud y rangos privados (incluidos IPv4 mapeados en IPv6).
  static Future<bool> _isAllowedTarget(String value) async {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return false;
    }
    if (allowLocalNetworkForTests) return true;
    var host = uri.host.toLowerCase();
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    if (host.isEmpty ||
        host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local') ||
        host.endsWith('.internal')) {
      return false;
    }
    final literal = InternetAddress.tryParse(host);
    if (literal != null) return !_isPrivateIp(literal);
    try {
      final addresses = await InternetAddress.lookup(host);
      return addresses.isNotEmpty &&
          addresses.every((address) => !_isPrivateIp(address));
    } catch (_) {
      return false;
    }
  }

  static Future<String?> _readText(
    HttpClientResponse response,
    int maxBytes,
  ) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 20))) {
      builder.add(chunk);
      if (builder.length > maxBytes) return null;
    }
    return const Utf8Decoder(
      allowMalformed: true,
    ).convert(builder.takeBytes());
  }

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
      final uri = Uri.parse('$endpoint?q=${Uri.encodeQueryComponent(q)}');
      final request = await http.getUrl(uri);
      request.headers.set('User-Agent', _userAgent);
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
      final html =
          body.length > _maxChars ? body.substring(0, _maxChars) : body;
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

  /// Lee una URL y devuelve su texto limpio (para leer partituras,
  /// análisis, Wikipedia, IMSLP… tras una búsqueda).
  static Future<Map<String, dynamic>> fetchPage(
    String url, {
    HttpClient? client,
  }) async {
    final target = url.trim();
    if (!target.startsWith('http://') && !target.startsWith('https://')) {
      return {'url': target, 'error': 'url no válida (usa http/https)'};
    }
    if (!await _isAllowedTarget(target)) {
      return {'url': target, 'error': 'url no permitida'};
    }
    final owns = client == null;
    final http = client ?? HttpClient();
    try {
      final request = await http.getUrl(Uri.parse(target));
      request.followRedirects = false;
      request.headers.set('User-Agent', _userAgent);
      request.headers.set('Accept', 'text/html,text/plain,*/*');
      final response = await request.close().timeout(
        const Duration(seconds: 20),
        onTimeout: () => throw Exception('página sin respuesta (20s)'),
      );
      if (response.statusCode != 200) {
        await response.drain<void>();
        return {'url': target, 'error': 'HTTP ${response.statusCode}'};
      }
      final body = await _readText(response, _maxFetchBytes).timeout(
        const Duration(seconds: 20),
        onTimeout: () => throw Exception('lectura sin respuesta (20s)'),
      );
      if (body == null) {
        return {'url': target, 'error': 'respuesta demasiado grande'};
      }
      final titleMatch = RegExp(
        r'<title[^>]*>([^<]*)</title>',
        caseSensitive: false,
      ).firstMatch(body);
      var text = htmlToText(body);
      if (text.length > _maxPageChars) {
        text = text.substring(0, _maxPageChars);
      }
      return {
        'url': target,
        'title': _htmlUnescape(titleMatch?.group(1) ?? ''),
        'text': text,
      };
    } catch (error) {
      return {'url': target, 'error': 'no se pudo leer: $error'};
    } finally {
      if (owns) http.close(force: true);
    }
  }

  /// Investigación de una referencia musical (autor, obra, BSO, proyecto):
  /// lanza búsquedas dirigidas (estructura, instrumentación, partituras,
  /// armonía) y LEE las fuentes más relevantes. Devuelve hechos listos para
  /// traducir a modo, estructura, acordes y motivo melódico.
  static Future<Map<String, dynamic>> researchReference(
    String reference, {
    HttpClient? client,
  }) async {
    final ref = reference.trim();
    if (ref.isEmpty) return {'error': 'falta la referencia a investigar'};
    final owns = client == null;
    final http = client ?? HttpClient();
    final queries = [
      '$ref structure form sections analysis',
      '$ref instrumentation orchestration instruments',
      // Bases de partituras/melodías públicas: consultas dirigidas.
      '$ref main theme sheet music site:musescore.com',
      '$ref chords harmony site:hooktheory.com',
      '$ref theme analysis imslp',
      '$ref partitura análisis musical',
    ];
    try {
      final searches = await Future.wait(
        queries.map((q) => search(q, client: http)),
      );
      final results = <Map<String, String>>[];
      final seen = <String>{};
      for (final search in searches) {
        for (final raw in (search['results'] as List? ?? const [])) {
          if (raw is! Map) continue;
          final url = raw['url']?.toString() ?? '';
          if (url.isEmpty || !seen.add(url)) continue;
          results.add({
            'title': raw['title']?.toString() ?? '',
            'url': url,
            'snippet': raw['snippet']?.toString() ?? '',
          });
        }
      }
      int score(Map<String, String> result) {
        final url = result['url']!.toLowerCase();
        var value = 0;
        if (url.contains('musescore')) value += 5;
        if (url.contains('hooktheory')) value += 5;
        if (url.contains('imslp')) value += 4;
        if (url.contains('wikipedia')) value += 3;
        if (url.contains('midi')) value += 2;
        if (url.contains('youtube')) value -= 2;
        return value;
      }

      results.sort((a, b) => score(b).compareTo(score(a)));
      final top = results.take(8).toList();
      final pages = <Map<String, String>>[];
      for (final result in top.take(3)) {
        final page = await fetchPage(result['url']!, client: http);
        var text = page['text']?.toString() ?? '';
        if (text.length < 200) continue;
        // Recorta para no inflar el contexto del modelo (3 fuentes).
        if (text.length > 4500) text = text.substring(0, 4500);
        pages.add({
          'url': result['url']!,
          'title': page['title']?.toString() ?? result['title']!,
          'text': text,
        });
      }
      return {
        'reference': ref,
        'queries': queries,
        'results': top,
        'pages': pages,
        if (pages.isEmpty && results.isEmpty)
          'nota': 'sin resultados de red; usa tu conocimiento interno y dilo',
      };
    } catch (error) {
      return {
        'reference': ref,
        'results': const [],
        'pages': const [],
        'nota': 'investigación no disponible: $error',
      };
    } finally {
      if (owns) http.close(force: true);
    }
  }

  /// HTML → texto legible: quita scripts/estilos/etiquetas y normaliza.
  /// Función pura (testeable sin red).
  /// Busca archivos MIDI de una referencia: BitMIDI dedicado + resultados
  /// generales con .mid (DuckDuckGo). Devuelve candidatos {titulo, url,
  /// directa}.
  static Future<List<Map<String, dynamic>>> searchMidi(
    String query, {
    HttpClient? client,
  }) async {
    final q = query.trim();
    final candidates = <Map<String, dynamic>>[];
    final seen = <String>{};
    void add(String title, String url, {bool direct = false}) {
      if (url.isEmpty || !seen.add(url)) return;
      candidates.add({'titulo': title.trim(), 'url': url, 'directa': direct});
    }

    final owns = client == null;
    final http = client ?? HttpClient();
    try {
      // 1) BitMIDI (catálogo dedicado de .mid libres).
      final bitBase = midiSearchEndpoint ?? 'https://bitmidi.com';
      final bitHtml = await _get(
        http,
        '$bitBase/search?q=${Uri.encodeQueryComponent(q)}',
        accept: 'text/html,*/*',
      );
      if (bitHtml != null) {
        final titles =
            RegExp(r'<h2[^>]*>([^<]*)</h2>').allMatches(bitHtml).toList();
        final slugs =
            RegExp(
              r'href="(/[a-z0-9-]+-mid)"',
              caseSensitive: false,
            ).allMatches(bitHtml).toList();
        for (var i = 0; i < slugs.length; i++) {
          final slug = slugs[i].group(1)!;
          final title =
              i < titles.length
                  ? _htmlUnescape(titles[i].group(1) ?? '')
                  : slug;
          add(title, '$bitBase$slug');
        }
      }
      // 2) Búsqueda general: enlaces .mid directos o páginas de descarga.
      final results = await search('$q midi download');
      for (final r in results['results'] as List? ?? const []) {
        final url = (r['url'] ?? '').toString();
        final title = (r['title'] ?? '').toString();
        if (url.toLowerCase().contains('.mid')) {
          add(title, url, direct: true);
        }
      }
    } catch (_) {
      // Sin red o sin resultados: devuelve lo que haya.
    } finally {
      if (owns) http.close();
    }
    return candidates.take(8).toList();
  }

  /// Descarga y analiza un .mid (o una página de detalle que lo enlaza).
  static Future<Map<String, dynamic>> fetchMidiSummary(
    String url, {
    HttpClient? client,
  }) async {
    var target = url.trim();
    if (!target.startsWith('http://') && !target.startsWith('https://')) {
      return {'error': 'url no válida'};
    }
    if (!await _isAllowedTarget(target)) {
      return {'error': 'url no permitida'};
    }
    final owns = client == null;
    final http = client ?? HttpClient();
    try {
      // Página de detalle (p. ej. BitMIDI /slug-mid): extrae el enlace real.
      if (!RegExp(r'\.mid($|\?)', caseSensitive: false).hasMatch(target)) {
        final html = await _get(http, target, accept: 'text/html,*/*');
        if (html == null) return {'error': 'no pude leer la página'};
        final link = RegExp(
          r'href="([^"]+\.mid)"',
          caseSensitive: false,
        ).firstMatch(html)?.group(1);
        if (link == null) {
          return {'error': 'la página no enlaza ningún .mid'};
        }
        target =
            link.startsWith('http')
                ? link
                : Uri.parse(target).resolve(link).toString();
        if (!await _isAllowedTarget(target)) {
          return {'error': 'url no permitida'};
        }
      }
      final request = await http.getUrl(Uri.parse(target));
      request.followRedirects = false;
      request.headers.set('User-Agent', _userAgent);
      request.headers.set('Accept', 'audio/midi,audio/*,*/*');
      final response = await request.close().timeout(
        const Duration(seconds: 30),
        onTimeout: () => throw Exception('descarga sin respuesta (30s)'),
      );
      if (response.statusCode != 200) {
        await response.drain<void>();
        return {'error': 'HTTP ${response.statusCode} al bajar el .mid'};
      }
      final bytes = await () async {
        final builder = BytesBuilder(copy: false);
        await for (final chunk in response.timeout(
          const Duration(seconds: 30),
        )) {
          builder.add(chunk);
          if (builder.length > 3 * 1024 * 1024) return null;
        }
        return builder.takeBytes();
      }().timeout(const Duration(seconds: 30));
      if (bytes == null) return {'error': 'el .mid supera 3 MB'};
      if (bytes.length < 14 || bytes[0] != 0x4D || bytes[1] != 0x54) {
        return {'error': 'la url no devolvió un MIDI (¿HTML/Cloudflare?)'};
      }
      final summary = summarizeMidi(bytes);
      final json = summary.toJson();
      json['url'] = target;
      return json;
    } catch (error) {
      return {'error': '$error'};
    } finally {
      if (owns) http.close();
    }
  }

  static Future<String?> _get(
    HttpClient http,
    String url, {
    String accept = '*/*',
  }) async {
    try {
      final request = await http.getUrl(Uri.parse(url));
      request.followRedirects = false;
      request.headers.set('User-Agent', _userAgent);
      request.headers.set('Accept', accept);
      final response = await request.close().timeout(
        const Duration(seconds: 20),
        onTimeout: () => throw Exception('sin respuesta'),
      );
      if (response.statusCode != 200) {
        await response.drain<void>();
        return null;
      }
      return await _readText(response, _maxFetchBytes).timeout(
        const Duration(seconds: 20),
        onTimeout: () => throw Exception('lectura sin respuesta (20s)'),
      );
    } catch (_) {
      return null;
    }
  }

  static String htmlToText(String html) {
    var text = html
        .replaceAll(
          RegExp(
            r'<(script|style|noscript|svg|iframe)[^>]*>[\s\S]*?</\1>',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'</?(p|div|br|li|tr|h[1-6]|section|article|header|footer|table|ul|ol|td|th)[^>]*>',
            caseSensitive: false,
          ),
          '\n',
        )
        .replaceAll(RegExp(r'<[^>]+>'), ' ');
    text =
        _htmlUnescape(text)
            .replaceAll(RegExp(r'[ \t]+'), ' ')
            .replaceAll(RegExp(r'\n\s*\n+'), '\n')
            .trim();
    return text;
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
    final snippets =
        snippetRegExp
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
          if (snippetIndex < snippets.length) 'snippet': snippets[snippetIndex],
        });
      }
      snippetIndex++;
      if (results.length >= _maxResults) break;
    }
    return results;
  }

  static String _stripTags(String html) {
    final noTags = html.replaceAll(RegExp(r'<[^>]+>'), ' ');
    return _htmlUnescape(noTags).replaceAll(RegExp(r'\s+'), ' ').trim();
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
