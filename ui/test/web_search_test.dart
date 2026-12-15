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

void main() {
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
    final html = '<a rel="nofollow" '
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

  test('fetchPage lee una página real (servidor local) y devuelve texto',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.headers.contentType = ContentType.html;
      request.response.write(_articleHtml);
      await request.response.close();
    });
    try {
      final page = await WebSearchService.fetchPage(
        'http://127.0.0.1:${server.port}/analisis',
      );
      expect(page['title'], contains('Made in Abyss'));
      expect(page['text'], contains('Mi menor'));
      expect(page['text'], isNot(contains('tracking')));
    } finally {
      await server.close(force: true);
    }
  });

  test('fetchPage rechaza urls que no son http(s)', () async {
    final page = await WebSearchService.fetchPage('file:///etc/passwd');
    expect(page['error'], contains('url no válida'));
  });

  test('researchReference agrega búsquedas y lee las fuentes',
      () async {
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
    try {
      final research = await WebSearchService.researchReference(
        'Kevin Penkin — Made in Abyss',
      );
      expect(research['reference'], 'Kevin Penkin — Made in Abyss');
      final results = research['results'] as List;
      expect(results, isNotEmpty);
      final pages = research['pages'] as List;
      expect(pages, isNotEmpty,
          reason: 'debe LEER las fuentes, no quedarse en el snippet');
      expect((pages.first as Map)['text'], contains('Mi menor'));
    } finally {
      WebSearchService.overrideEndpoint = null;
      await server.close(force: true);
    }
  });
}
