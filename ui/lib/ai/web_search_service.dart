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

class _UrlNotAllowedException implements Exception {
  const _UrlNotAllowedException();

  @override
  String toString() => 'url no permitida';
}

class _SafeResponse {
  const _SafeResponse(this.uri, this.response);

  final Uri uri;
  final HttpClientResponse response;
}

class _FetchedText {
  const _FetchedText(this.uri, this.text);

  final Uri uri;
  final String text;
}

/// Direcciones validadas vivas solo mientras las peticiones que las
/// resolvieron siguen abiertas. El contador de leases permite compartir un
/// HttpClient entre peticiones concurrentes sin dejar entradas obsoletas.
class _ValidatedAddressBook {
  final Map<String, List<InternetAddress>> _addresses = {};
  final Map<String, int> _leases = {};

  void hold(String key, List<InternetAddress> addresses) {
    _addresses[key] = addresses;
    _leases[key] = (_leases[key] ?? 0) + 1;
  }

  List<InternetAddress>? lookup(String key) => _addresses[key];

  void release(String key) {
    final remaining = (_leases[key] ?? 0) - 1;
    if (remaining > 0) {
      _leases[key] = remaining;
      return;
    }
    _leases.remove(key);
    _addresses.remove(key);
  }
}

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

  /// Direcciones ya validadas por hop para cada HttpClient. La fábrica de
  /// conexión las consume directamente, sin volver a resolver DNS, y se
  /// liberan al terminar la petición que las resolvió.
  static final Expando<_ValidatedAddressBook> _validatedHosts =
      Expando<_ValidatedAddressBook>('validatedHosts');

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

  /// Resuelve y valida un destino HTTP(S). Devuelve solo direcciones
  /// permitidas; si alguna dirección resuelta es privada se rechaza todo el
  /// host para evitar respuestas DNS mixtas.
  static Future<List<InternetAddress>> _resolveAllowedTargetUri(Uri uri) async {
    if ((uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      return const [];
    }
    var host = uri.host.toLowerCase();
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    if (host.isEmpty) return const [];
    if (!allowLocalNetworkForTests &&
        (host == 'localhost' ||
            host.endsWith('.localhost') ||
            host.endsWith('.local') ||
            host.endsWith('.internal'))) {
      return const [];
    }
    final literal = InternetAddress.tryParse(host);
    List<InternetAddress> addresses;
    if (literal != null) {
      addresses = [literal];
    } else {
      try {
        addresses = await InternetAddress.lookup(
          host,
        ).timeout(const Duration(seconds: 10));
      } catch (_) {
        return const [];
      }
    }
    if (addresses.isEmpty) return const [];
    if (!allowLocalNetworkForTests &&
        addresses.any((address) => _isPrivateIp(address))) {
      return const [];
    }
    return addresses;
  }

  static _ValidatedAddressBook _validatedFor(HttpClient http) =>
      _validatedHosts[http] ??= _ValidatedAddressBook();

  static String _targetKey(Uri uri) {
    var host = uri.host.toLowerCase();
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    final port =
        uri.port == 0
            ? (uri.scheme == 'https'
                ? HttpClient.defaultHttpsPort
                : HttpClient.defaultHttpPort)
            : uri.port;
    return '${uri.scheme}://$host:$port';
  }

  /// Fuerza conexiones directas al IP validado (sin proxy ni segunda
  /// resolución DNS que permita DNS rebinding).
  static void _configureHttp(HttpClient http) {
    final validated = _validatedFor(http);
    http.findProxy = (_) => 'DIRECT';
    http.connectionFactory =
        (uri, proxyHost, proxyPort) =>
            _pinnedConnection(validated, uri, proxyHost, proxyPort);
    http.connectionTimeout = const Duration(seconds: 15);
  }

  static Future<ConnectionTask<Socket>> _pinnedConnection(
    _ValidatedAddressBook validated,
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    if (proxyHost != null || proxyPort != null) {
      throw SocketException('proxy no permitido');
    }
    final addresses = validated.lookup(_targetKey(uri));
    if (addresses == null || addresses.isEmpty) {
      throw const _UrlNotAllowedException();
    }
    final port =
        uri.port == 0
            ? (uri.scheme == 'https'
                ? HttpClient.defaultHttpsPort
                : HttpClient.defaultHttpPort)
            : uri.port;
    Object? lastError;
    for (final address in addresses) {
      Socket? raw;
      try {
        raw = await Socket.connect(
          address,
          port,
          timeout: const Duration(seconds: 15),
        );
        if (uri.scheme == 'https') {
          // Con connectionFactory, dart:io NO envuelve el socket en TLS:
          // debemos devolver el SecureSocket ya cifrado (SNI y verificación
          // de certificado contra el host original).
          final socket = raw;
          final secure = await SecureSocket.secure(
            socket,
            host: uri.host,
          ).timeout(
            const Duration(seconds: 15),
            onTimeout: () {
              socket.destroy();
              throw Exception('TLS sin respuesta');
            },
          );
          return ConnectionTask.fromSocket<Socket>(
            Future<Socket>.value(secure),
            () {
              secure.destroy();
            },
          );
        }
        final socket = raw;
        return ConnectionTask.fromSocket<Socket>(
          Future<Socket>.value(socket),
          () {
            socket.destroy();
          },
        );
      } catch (error) {
        raw?.destroy();
        lastError = error;
      }
    }
    throw lastError ?? SocketException('sin conexión');
  }

  static bool _isRedirectStatus(int status) =>
      status == 301 ||
      status == 302 ||
      status == 303 ||
      status == 307 ||
      status == 308;

  /// Abre una petición GET siguiendo redirecciones manualmente y
  /// revalidando cada salto (sin proxy y con la IP ya validada fijada).
  static Future<_SafeResponse> _openSafe(
    HttpClient http,
    Uri uri, {
    String accept = '*/*',
    Duration timeout = const Duration(seconds: 20),
    int maxRedirects = 8,
  }) async {
    final validated = _validatedFor(http);
    _configureHttp(http);
    final heldKeys = <String>[];
    try {
      var current = uri.removeFragment();
      for (var redirects = 0; ; redirects++) {
        if ((current.scheme != 'http' && current.scheme != 'https') ||
            current.host.isEmpty) {
          throw const _UrlNotAllowedException();
        }
        final addresses = await _resolveAllowedTargetUri(current);
        if (addresses.isEmpty) throw const _UrlNotAllowedException();
        final key = _targetKey(current);
        validated.hold(key, addresses);
        heldKeys.add(key);
        final request = await http
            .getUrl(current)
            .timeout(
              timeout,
              onTimeout: () => throw Exception('sin respuesta'),
            );
        request.followRedirects = false;
        request.headers.set('User-Agent', _userAgent);
        request.headers.set('Accept', accept);
        final response = await request.close().timeout(
          timeout,
          onTimeout: () => throw Exception('sin respuesta'),
        );
        if (_isRedirectStatus(response.statusCode)) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          try {
            await response.drain<void>().timeout(const Duration(seconds: 5));
          } catch (_) {}
          if (location == null || location.trim().isEmpty) {
            throw Exception('redirección sin Location');
          }
          if (redirects >= maxRedirects) {
            throw Exception('demasiadas redirecciones');
          }
          final next = current.resolve(location.trim());
          if ((next.scheme != 'http' && next.scheme != 'https') ||
              next.host.isEmpty) {
            throw const _UrlNotAllowedException();
          }
          current = next.removeFragment();
          continue;
        }
        return _SafeResponse(current, response);
      }
    } finally {
      for (final key in heldKeys) {
        validated.release(key);
      }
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
    return const Utf8Decoder(allowMalformed: true).convert(builder.takeBytes());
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
      final safe = await _openSafe(
        http,
        uri,
        accept: 'text/html,*/*',
        timeout: const Duration(seconds: 15),
      );
      final response = safe.response;
      if (response.statusCode != 200) {
        await response.drain<void>();
        return {
          'query': q,
          'results': const [],
          'nota': 'búsqueda no disponible (HTTP ${response.statusCode})',
        };
      }
      final body = await _readText(response, _maxFetchBytes).timeout(
        const Duration(seconds: 15),
        onTimeout: () => throw Exception('lectura sin respuesta (15s)'),
      );
      if (body == null) {
        return {
          'query': q,
          'results': const [],
          'nota': 'búsqueda no disponible (respuesta demasiado grande)',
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
    final owns = client == null;
    final http = client ?? HttpClient();
    try {
      final safe = await _openSafe(
        http,
        Uri.parse(target),
        accept: 'text/html,text/plain,*/*',
        timeout: const Duration(seconds: 20),
      );
      final response = safe.response;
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
    } on _UrlNotAllowedException {
      return {'url': target, 'error': 'url no permitida'};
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
    final owns = client == null;
    final http = client ?? HttpClient();
    try {
      // Página de detalle (p. ej. BitMIDI /slug-mid): extrae el enlace real.
      if (!RegExp(r'\.mid($|\?)', caseSensitive: false).hasMatch(target)) {
        final page = await _getText(http, target, accept: 'text/html,*/*');
        if (page == null) return {'error': 'no pude leer la página'};
        final link = RegExp(
          r'href="([^"]+\.mid)"',
          caseSensitive: false,
        ).firstMatch(page.text)?.group(1);
        if (link == null) {
          return {'error': 'la página no enlaza ningún .mid'};
        }
        target = page.uri.resolve(link).toString();
      }
      final safe = await _openSafe(
        http,
        Uri.parse(target),
        accept: 'audio/midi,audio/*,*/*',
        timeout: const Duration(seconds: 30),
      );
      target = safe.uri.toString();
      final response = safe.response;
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
    } on _UrlNotAllowedException {
      return {'error': 'url no permitida'};
    } catch (error) {
      return {'error': '$error'};
    } finally {
      if (owns) http.close();
    }
  }

  static Future<_FetchedText?> _getText(
    HttpClient http,
    String url, {
    String accept = '*/*',
  }) async {
    try {
      final safe = await _openSafe(
        http,
        Uri.parse(url),
        accept: accept,
        timeout: const Duration(seconds: 20),
      );
      final response = safe.response;
      if (response.statusCode != 200) {
        try {
          await response.drain<void>().timeout(const Duration(seconds: 5));
        } catch (_) {}
        return null;
      }
      final text = await _readText(response, _maxFetchBytes).timeout(
        const Duration(seconds: 20),
        onTimeout: () => throw Exception('lectura sin respuesta (20s)'),
      );
      if (text == null) return null;
      return _FetchedText(safe.uri, text);
    } on _UrlNotAllowedException {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _get(
    HttpClient http,
    String url, {
    String accept = '*/*',
  }) async {
    try {
      return (await _getText(http, url, accept: accept))?.text;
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
