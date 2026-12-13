// Minimal LLM HTTP transport kept for the AI settings dialog's
// "test connection" button.
//
// The real agent transport is AgentLoop (package:cadence_brain): tool
// calling, history and retries live there. This class only pings
// /chat/completions so the user can verify endpoint/model/key before
// opening the copilot.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

class LlmException implements Exception {
  LlmException(this.message);
  final String message;

  @override
  String toString() => message;
}

class LlmClient {
  LlmClient({
    required String baseUrl,
    required String model,
    String? apiKey,
    this.temperature = 0.8,
    this.maxTokens = 8192,
    this.timeoutSeconds = 180,
  })  : _baseUrl = baseUrl,
        _model = model,
        _apiKey = apiKey ?? '';

  final String _baseUrl;
  final String _model;
  final String _apiKey;
  final double temperature;
  final int maxTokens;
  final int timeoutSeconds;

  final HttpClient _client = HttpClient();
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    _client.close(force: true);
  }

  /// Pings chat/completions with a tiny prompt. Throws [LlmException] with
  /// a user-presentable message on anything that is not a valid completion.
  Future<void> testConnection() async {
    final uri = Uri.parse('${_baseUrl.replaceAll(RegExp(r'/\$'), '')}/chat/completions');
    final request = await _client.postUrl(uri).timeout(
          Duration(seconds: timeoutSeconds),
          onTimeout: () => throw LlmException('sin respuesta en ${timeoutSeconds}s'),
        );
    request.headers.set('Content-Type', 'application/json');
    if (_apiKey.isNotEmpty) {
      request.headers.set('Authorization', 'Bearer $_apiKey');
    }
    request.add(utf8.encode(jsonEncode({
      'model': _model,
      'messages': [
        {'role': 'user', 'content': 'Responde exactamente: OK'},
      ],
      'max_tokens': maxTokens > 0 ? (maxTokens < 16 ? maxTokens : 16) : 16,
      'temperature': 0,
    })));
    final response = await request.close().timeout(
          Duration(seconds: timeoutSeconds),
          onTimeout: () => throw LlmException('sin respuesta en ${timeoutSeconds}s'),
        );
    final text = await response.transform(utf8.decoder).join();
    if (_cancelled) return;
    if (response.statusCode != 200) {
      throw LlmException(
          'HTTP ${response.statusCode}: ${text.length > 200 ? text.substring(0, 200) : text}');
    }
    try {
      final decoded = jsonDecode(text) as Map<String, dynamic>;
      final choices = decoded['choices'] as List?;
      if (choices == null || choices.isEmpty) {
        throw LlmException('la respuesta no contiene choices');
      }
    } on FormatException {
      throw LlmException('respuesta no JSON del endpoint');
    }
  }
}
