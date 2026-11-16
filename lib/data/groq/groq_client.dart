import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/ai_model.dart';
import '../openrouter/openrouter_client.dart';
import '../openrouter/openrouter_exception.dart';

class GroqRateLimits {
  const GroqRateLimits({
    this.requestsPerDay,
    this.requestsRemaining,
    this.tokensPerMinute,
    this.tokensRemaining,
    this.requestsReset,
    this.tokensReset,
    required this.updatedAt,
  });

  final int? requestsPerDay;
  final int? requestsRemaining;
  final int? tokensPerMinute;
  final int? tokensRemaining;
  final String? requestsReset;
  final String? tokensReset;
  final DateTime updatedAt;

  static GroqRateLimits? fromHeaders(
    Map<String, String> headers,
    DateTime now,
  ) {
    final requestsPerDay = int.tryParse(
      headers['x-ratelimit-limit-requests'] ?? '',
    );
    final requestsRemaining = int.tryParse(
      headers['x-ratelimit-remaining-requests'] ?? '',
    );
    final tokensPerMinute = int.tryParse(
      headers['x-ratelimit-limit-tokens'] ?? '',
    );
    final tokensRemaining = int.tryParse(
      headers['x-ratelimit-remaining-tokens'] ?? '',
    );
    final requestsReset = headers['x-ratelimit-reset-requests'];
    final tokensReset = headers['x-ratelimit-reset-tokens'];
    if (requestsPerDay == null &&
        requestsRemaining == null &&
        tokensPerMinute == null &&
        tokensRemaining == null &&
        requestsReset == null &&
        tokensReset == null) {
      return null;
    }
    return GroqRateLimits(
      requestsPerDay: requestsPerDay,
      requestsRemaining: requestsRemaining,
      tokensPerMinute: tokensPerMinute,
      tokensRemaining: tokensRemaining,
      requestsReset: requestsReset,
      tokensReset: tokensReset,
      updatedAt: now,
    );
  }
}

class GroqClient implements ChatClient {
  GroqClient({
    http.Client Function()? clientFactory,
    this.baseUrl = 'https://api.groq.com/openai/v1',
    this.connectTimeout = const Duration(seconds: 60),
  }) : _clientFactory = clientFactory ?? http.Client.new;

  static final _nonChatPattern = RegExp(
    r'whisper|orpheus|guard|safety|embed|rerank|transcrib|speech|audio|tts',
    caseSensitive: false,
  );

  final http.Client Function() _clientFactory;
  final String baseUrl;
  final Duration connectTimeout;
  final ValueNotifier<GroqRateLimits?> rateLimits =
      ValueNotifier<GroqRateLimits?>(null);

  void _updateRateLimits(Map<String, String> headers) {
    final next = GroqRateLimits.fromHeaders(headers, DateTime.now());
    if (next != null) rateLimits.value = next;
  }

  Map<String, String> _headers(String apiKey) => {
    'Authorization': 'Bearer $apiKey',
    'Content-Type': 'application/json',
  };

  @override
  Future<List<AiModel>> listFreeModels({String? apiKey}) async {
    if (apiKey == null || apiKey.isEmpty) {
      throw const OpenRouterException(
        'A Groq API key is required to load models.',
        statusCode: 401,
      );
    }

    final client = _clientFactory();
    try {
      final response = await client
          .get(Uri.parse('$baseUrl/models'), headers: _headers(apiKey))
          .timeout(connectTimeout);
      if (response.statusCode != 200) {
        _updateRateLimits(response.headers);
        throw OpenRouterException.fromResponse(
          response.statusCode,
          response.body,
        );
      }

      _updateRateLimits(response.headers);
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final entries = json['data'] as List<dynamic>? ?? const [];
      final models = <AiModel>[];
      for (final entry in entries) {
        if (entry is! Map<String, dynamic>) continue;
        final id = entry['id'];
        if (id is! String ||
            id.isEmpty ||
            _nonChatPattern.hasMatch(id) ||
            entry['active'] == false) {
          continue;
        }
        models.add(
          AiModel(
            id: id,
            name: id,
            contextLength: (entry['context_window'] as num?)?.toInt(),
            maxCompletionTokens: (entry['max_completion_tokens'] as num?)
                ?.toInt(),
            supportedParameters: const [],
          ),
        );
      }
      if (models.isEmpty) {
        throw const OpenRouterException(
          'Groq returned no active chat models for this API key.',
          statusCode: 404,
        );
      }
      return models;
    } on OpenRouterException {
      rethrow;
    } on TimeoutException {
      throw const OpenRouterException.network('request timed out');
    } on http.ClientException catch (e) {
      throw OpenRouterException.network(e.message);
    } on FormatException catch (e) {
      throw OpenRouterException.network('invalid model-list response: $e');
    } finally {
      client.close();
    }
  }

  Future<void> validateApiKey(String apiKey) async {
    final client = _clientFactory();
    try {
      final response = await client
          .get(Uri.parse('$baseUrl/models'), headers: _headers(apiKey))
          .timeout(connectTimeout);
      if (response.statusCode != 200) {
        _updateRateLimits(response.headers);
        throw OpenRouterException.fromResponse(
          response.statusCode,
          response.body,
        );
      }
      _updateRateLimits(response.headers);
    } on OpenRouterException {
      rethrow;
    } on TimeoutException {
      throw const OpenRouterException.network('request timed out');
    } on http.ClientException catch (e) {
      throw OpenRouterException.network(e.message);
    } finally {
      client.close();
    }
  }

  @override
  Stream<ChatChunk> streamChat({
    required String apiKey,
    required String model,
    required List<Map<String, String>> messages,
    bool liveData = false,
    String? systemContext,
    int? maxOutputTokens,
  }) async* {
    final client = _clientFactory();
    try {
      final request =
          http.Request('POST', Uri.parse('$baseUrl/chat/completions'))
            ..headers.addAll(_headers(apiKey))
            ..body = jsonEncode({
              'model': model,
              'max_completion_tokens': ?maxOutputTokens,
              'messages': [
                if (systemContext?.trim().isNotEmpty == true)
                  {'role': 'system', 'content': systemContext!.trim()},
                ...messages,
              ],
              'stream': true,
            });

      final http.StreamedResponse response;
      try {
        response = await client.send(request).timeout(connectTimeout);
      } on TimeoutException {
        throw const OpenRouterException.network('request timed out');
      } on http.ClientException catch (e) {
        throw OpenRouterException.network(e.message);
      }

      if (response.statusCode != 200) {
        _updateRateLimits(response.headers);
        throw OpenRouterException.fromResponse(
          response.statusCode,
          await response.stream.bytesToString(),
          headers: response.headers,
        );
      }
      _updateRateLimits(response.headers);

      final lines = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trim();
        if (data.isEmpty || data == '[DONE]') continue;

        final Map<String, dynamic> json;
        try {
          json = jsonDecode(data) as Map<String, dynamic>;
        } on FormatException {
          continue;
        }
        if (json['error'] != null) {
          throw OpenRouterException.fromErrorJson(json['error']);
        }
        final choices = json['choices'] as List<dynamic>? ?? const [];
        if (choices.isEmpty) continue;
        final choice = choices.first as Map<String, dynamic>;
        final delta = choice['delta'] as Map<String, dynamic>? ?? const {};
        final content = delta['content'] as String? ?? '';
        if (content.isNotEmpty) {
          yield ChatChunk(content: content, model: json['model'] as String?);
        }
      }
    } on http.ClientException catch (e) {
      throw OpenRouterException.network(e.message);
    } finally {
      client.close();
    }
  }
}
