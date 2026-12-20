// Parseo del HTML de DuckDuckGo Lite + lectura de páginas para la
// investigación del agente (web_search / web_fetch / research_reference).
import 'dart:io';

import 'package:cadence_ui/ai/web_search_service.dart';
import 'package:flutter_test/flutter_test.dart';

const _ddgHtml = '''
<table>
<tr><td>1.</td><td><a rel="nofollow" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fen.wikipedia.org%2Fwiki%2FMade_in_Abyss&amp;rut=abc">Made in Abyss - Wikipedia</a></td></tr>
<tr><td class="result-snippet">Made in Abyss is a Japanese anime series with an emotional orchestral soundtrack by Kevin Penkin.</td></tr>
<tr><td>2.</td><td><a rel="nofollow" href="https://www.google.com/search?q=kevin+penkin">Kevin Penkin - Google Search</a></td></tr>
<tr><td class="result-snippet">Kevin Penkin is an Australian composer known for delicate piano and strings.</td></tr>
</table>
''';

const _articleHtml = '''
<html><head><title>Made in Abyss — análisis</title>
<style>.hidden{display:none}</style>
<script>var tracking = "no debe salir";</script></head>
<body>
<h1>Estructura</h1>
<p>La banda sonora usa piano, cuerdas y coro etéreo.</p>
<p>El tema principal está en <b>Mi menor</b> a 62 BPM.</p>
<div>Motivo ascendente de cuarta y descenso por grados conjuntos.</div>
<p>La instrumentación combina caja de música, celesta, arpa y cuerdas suaves.</p>
<p>La forma alterna introducción, tema, desarrollo y reexposición con un clímax.</p>
<p>La producción busca intimidad: dinámicas suaves, reverb amplia y pocas capas.</p>
<noscript>ignorar</noscript>
</body></html>
''';

/// MIDI mínimo pero válido: 2 negras C5/E5 en Do mayor (tempo por defecto).
List<int> _midiBytes() {
  const tpq = 480;
  const pitches = [72, 74, 76, 77, 79, 81, 83, 84];
  final body = <int>[];
  for (var i = 0; i < pitches.length; i++) {
    body.addAll([i == 0 ? 0x00 : 0x60, 0x90, pitches[i], 100]);
    body.addAll([0x60, 0x80, pitches[i], 0x00]);
  }
  body.addAll([0x00, 0xFF, 0x2F, 0x00]);
  final bytes = <int>[
    ...'MThd'.codeUnits,
    0,
    0,
    0,
    6,
    0,
    1,
    0,
    1,
    (tpq >> 8) & 0xFF,
    tpq & 0xFF,
    ...'MTrk'.codeUnits,
    (body.length >> 24) & 0xFF,
    (body.length >> 16) & 0xFF,
    (body.length >> 8) & 0xFF,
    body.length & 0xFF,
    ...body,
  ];
  return bytes;
}

void main() {
  test(
    'searchMidi parsea BitMIDI y fetchMidiSummary lee el .mid real',
    () async {
      final server = await HttpServer.bind('127.0.0.1', 0);
      final bitmidiHtml = '''
<html><body>
<h2 class="f4">Genshin Impact - Main Theme.mid</h2><a href="/genshin-impact-main-theme-mid">ver</a>
<h2 class="f4">Otra cosa.mid</h2><a href="/otra-cosa-mid">ver</a>
</body></html>
''';
      final detailHtml =
          '<html><body><a href="/uploads/99.mid">descargar</a></body></html>';
      server.listen((request) async {
        await request.drain<void>();
        final path = request.uri.path;
        if (path.startsWith('/search')) {
          request.response.headers.contentType = ContentType.html;
          request.response.write(bitmidiHtml);
        } else if (path == '/redir.mid' || path == '/old-detail-mid') {
          request.response.statusCode = HttpStatus.found;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            path == '/redir.mid'
                ? '/uploads/99.mid'
                : '/genshin-impact-main-theme-mid',
          );
        } else if (path.contains('-mid')) {
          request.response.headers.contentType = ContentType.html;
          request.response.write(detailHtml);
        } else if (path.startsWith('/uploads/')) {
          request.response.headers.contentType = ContentType.binary;
          request.response.add(_midiBytes());
        }
        await request.response.close();
      });
      WebSearchService.allowLocalNetworkForTests = true;
      addTearDown(() async {
        WebSearchService.midiSearchEndpoint = null;
        WebSearchService.overrideEndpoint = null;
        WebSearchService.allowLocalNetworkForTests = false;
        await server.close(force: true);
      });
      final base = 'http://127.0.0.1:${server.port}';
      WebSearchService.midiSearchEndpoint = base;
      WebSearchService.overrideEndpoint = '$base/lite/';

      final candidates = await WebSearchService.searchMidi('genshin theme');
      expect(candidates, isNotEmpty);
      expect(candidates.first['url'], '$base/genshin-impact-main-theme-mid');

      // La página de detalle se resuelve hasta el .mid y se analiza.
      final summary = await WebSearchService.fetchMidiSummary(
        '$base/genshin-impact-main-theme-mid',
      );
      expect(summary['error'], isNull, reason: '\$summary');
      expect(summary['ok'], isTrue);
      // El motivo sale en grados relativos: escala de Do mayor completa.
      expect((summary['motivo'] as List), [0, 1, 2, 3, 4, 5, 6, 7]);

      // Una redirección HTTP también se sigue al descargar el .mid.
      final redirected = await WebSearchService.fetchMidiSummary(
        '$base/redir.mid',
      );
      expect(redirected['error'], isNull, reason: '$redirected');
      expect(redirected['ok'], isTrue);

      // Y al resolver una página de detalle redirigida.
      final redirectedDetail = await WebSearchService.fetchMidiSummary(
        '$base/old-detail-mid',
      );
      expect(redirectedDetail['error'], isNull, reason: '$redirectedDetail');
      expect(redirectedDetail['ok'], isTrue);
    },
  );

  test('parseWebResults extrae títulos, urls decodificadas y snippets', () {
    final results = WebSearchService.parseWebResults(_ddgHtml);
    expect(results, hasLength(2));
    expect(results.first['title'], 'Made in Abyss - Wikipedia');
    expect(results.first['url'], startsWith('https://en.wikipedia.org'));
    expect(results.first['snippet'], contains('Kevin Penkin'));
    expect(results.last['url'], 'https://www.google.com/search?q=kevin+penkin');
    expect(results.last['snippet'], contains('delicate piano'));
  });

  test('descarta enlaces internos de duckduckgo', () {
    final html =
        '<a rel="nofollow" '
        'href="https://duckduckgo.com/l/?uddg=x&amp;rut=y">internal</a>';
    expect(WebSearchService.parseWebResults(html), isEmpty);
  });

  test('htmlToText quita scripts/estilos y conserva el contenido', () {
    final text = WebSearchService.htmlToText(_articleHtml);
    expect(text, contains('piano, cuerdas y coro etéreo'));
    expect(text, contains('Mi menor'));
    expect(text, contains('Motivo ascendente'));
    expect(text, isNot(contains('tracking')));
    expect(text, isNot(contains('display:none')));
    expect(text, isNot(contains('<b>')));
  });

  test(
    'fetchPage lee una página real (servidor local) y devuelve texto',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (request.uri.path == '/redirige') {
          request.response.statusCode = HttpStatus.found;
          request.response.headers.set(HttpHeaders.locationHeader, '/analisis');
        } else if (request.uri.path == '/redirige-file') {
          request.response.statusCode = HttpStatus.found;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            'file:///etc/passwd',
          );
        } else {
          request.response.headers.contentType = ContentType.html;
          request.response.write(_articleHtml);
        }
        await request.response.close();
      });
      WebSearchService.allowLocalNetworkForTests = true;
      try {
        final page = await WebSearchService.fetchPage(
          'http://127.0.0.1:${server.port}/analisis',
        );
        expect(page['title'], contains('Made in Abyss'));
        expect(page['text'], contains('Mi menor'));
        expect(page['text'], isNot(contains('tracking')));

        final redirected = await WebSearchService.fetchPage(
          'http://127.0.0.1:${server.port}/redirige',
        );
        expect(redirected['error'], isNull, reason: '$redirected');
        expect(redirected['title'], contains('Made in Abyss'));
        expect(redirected['text'], contains('Mi menor'));

        final blocked = await WebSearchService.fetchPage(
          'http://127.0.0.1:${server.port}/redirige-file',
        );
        expect(blocked['error'], contains('no permitida'));
      } finally {
        WebSearchService.allowLocalNetworkForTests = false;
        await server.close(force: true);
      }
    },
  );

  test('fetchPage rechaza urls que no son http(s)', () async {
    final page = await WebSearchService.fetchPage('file:///etc/passwd');
    expect(page['error'], contains('url no válida'));
  });

  test(
    'fetchMidiSummary rechaza SSRF a loopback y metadatos privados',
    () async {
      WebSearchService.allowLocalNetworkForTests = false;
      final loopback = await WebSearchService.fetchMidiSummary(
        'http://127.0.0.1:8765/pista.mid',
      );
      expect(loopback['error'], contains('no permitida'));
      final metadata = await WebSearchService.fetchPage(
        'http://169.254.169.254/latest/meta-data',
      );
      expect(metadata['error'], contains('no permitida'));
    },
  );

  test('researchReference agrega búsquedas y lee las fuentes', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final base = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      if (request.uri.path == '/search/') {
        request.response.headers.contentType = ContentType.html;
        // Dos resultados: una "partitura" y un análisis.
        request.response.write('''
<a rel="nofollow" href="$base/musescore">Made in Abyss — MuseScore</a>
<a rel="nofollow" href="$base/analisis">Made in Abyss — análisis</a>
<td class="result-snippet">piano strings choir</td>
''');
      } else {
        request.response.headers.contentType = ContentType.html;
        request.response.write(_articleHtml);
      }
      await request.response.close();
    });
    WebSearchService.overrideEndpoint = '$base/search/';
    WebSearchService.allowLocalNetworkForTests = true;
    try {
      final research = await WebSearchService.researchReference(
        'Kevin Penkin — Made in Abyss',
      );
      expect(research['reference'], 'Kevin Penkin — Made in Abyss');
      final results = research['results'] as List;
      expect(results, isNotEmpty);
      final pages = research['pages'] as List;
      expect(
        pages,
        isNotEmpty,
        reason: 'debe LEER las fuentes, no quedarse en el snippet',
      );
      expect((pages.first as Map)['text'], contains('Mi menor'));
    } finally {
      WebSearchService.overrideEndpoint = null;
      WebSearchService.allowLocalNetworkForTests = false;
      await server.close(force: true);
    }
  });
}
