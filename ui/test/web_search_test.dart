// Parseo del HTML de DuckDuckGo Lite para la tool web_search del agente.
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
}
