import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/ai_model.dart';
import '../models/key_info.dart';
import '../models/web_source.dart';
import 'live_tools.dart';
import 'openrouter_exception.dart';
import 'rate_limit.dart';

class ChatChunk {
  const ChatChunk({
    this.content = '',
    this.reasoning = '',
    this.model,
    this.sources = const [],
  });

  final String content;
  final String reasoning;

  /// The model that actually served the request (useful for the auto router).
  final String? model;

  /// Pages cited via `url_citation` annotations.
  final List<WebSource> sources;
}

abstract interface class ChatClient {
  Future<List<AiModel>> listFreeModels({String? apiKey});

  Stream<ChatChunk> streamChat({
    required String apiKey,
    required String model,
    required List<Map<String, String>> messages,
    bool liveData = false,
    String? systemContext,
    int? maxOutputTokens,
  });
}

class OpenRouterClient implements ChatClient {
  OpenRouterClient({
    http.Client Function()? clientFactory,
    this.baseUrl = 'https://openrouter.ai/api/v1',
    this.appTitle = 'Free Models Chat',
    this.connectTimeout = const Duration(seconds: 60),
    RateLimitTracker? rateLimits,
    DateTime Function()? clock,
  }) : _clientFactory = clientFactory ?? http.Client.new,
       _clock = clock ?? DateTime.now,
       rateLimits = rateLimits ?? RateLimitTracker(clock: clock);

  /// Per-minute free-model usage, learned from OpenRouter's 429 headers.
  final RateLimitTracker rateLimits;

  final http.Client Function() _clientFactory;
  final DateTime Function() _clock;
  final String baseUrl;
  final String appTitle;
  final Duration connectTimeout;

  Map<String, String> _headers(String? apiKey) => {
    if (apiKey != null) 'Authorization': 'Bearer $apiKey',
    'Content-Type': 'application/json',
    'X-Title': appTitle,
  };

  /// Lists free text-output chat models by OpenRouter's weekly token ranking.
  /// The auto router stays first.
  @override
  Future<List<AiModel>> listFreeModels({String? apiKey}) async {
    final json = await _getJson(
      '/models?sort=top-weekly&max_price=0&output_modalities=text&limit=1000',
      apiKey: null,
    );
    final data = (json['data'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    final models = data
        .where(AiModel.isFreeChatModel)
        .map(AiModel.fromJson)
        .toList();
    return [
      ...models.where((model) => model.isAutoRouter),
      ...models.where((model) => !model.isAutoRouter),
    ];
  }

  Future<KeyInfo> getKeyInfo(String apiKey) async =>
      KeyInfo.fromJson(await _getJson('/key', apiKey: apiKey));

  Future<Map<String, dynamic>> _getJson(
    String path, {
    required String? apiKey,
  }) async {
    final client = _clientFactory();
    try {
      final response = await client
          .get(Uri.parse('$baseUrl$path'), headers: _headers(apiKey))
          .timeout(connectTimeout);
      if (response.statusCode != 200) {
        throw OpenRouterException.fromResponse(
          response.statusCode,
          response.body,
          headers: response.headers,
        );
      }
      return jsonDecode(response.body) as Map<String, dynamic>;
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

  /// Streams a chat completion. Cancelling the subscription closes the HTTP
  /// connection, which stops generation on providers that support it.
  ///
  /// With [liveData], the free datetime and web-fetch server tools are
  /// attached (see [LiveTools]); paid web search is never requested.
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
              'max_tokens': ?maxOutputTokens,
              'messages': [
                if (liveData || systemContext?.trim().isNotEmpty == true)
                  {
                    'role': 'system',
                    'content': [
                      if (liveData) LiveTools.systemPrompt(_clock()),
                      if (systemContext?.trim().isNotEmpty == true) systemContext!.trim(),
                    ].join('\n\n'),
                  },
                ...messages,
              ],
              if (liveData) 'tools': LiveTools.tools(),
              'stream': true,
            });

      final isFreeModel =
          model.endsWith(':free') || model == AiModel.autoRouterId;
      if (isFreeModel) rateLimits.recordRequest();

      final http.StreamedResponse response;
      try {
        response = await client.send(request).timeout(connectTimeout);
      } on TimeoutException {
        throw const OpenRouterException.network('request timed out');
      } on http.ClientException catch (e) {
        throw OpenRouterException.network(e.message);
      }

      if (response.statusCode != 200) {
        final error = OpenRouterException.fromResponse(
          response.statusCode,
          await response.stream.bytesToString(),
          headers: response.headers,
          now: _clock(),
        );
        if (isFreeModel && error.isMinuteRateLimit) {
          rateLimits.recordLimitHit(
            error.rateLimit ??
                RateLimitHeaders(remaining: 0, resetAt: error.limitResetsAt),
          );
        }
        throw error;
      }

      final lines = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        // SSE comments (": OPENROUTER PROCESSING") and blank lines are keep-alives.
        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trim();
        if (data == '[DONE]') break;
        if (data.isEmpty) continue;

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
        final reasoning = delta['reasoning'] as String? ?? '';
        final sources = [
          ..._citations(delta['annotations']),
          ..._citations(
            (choice['message'] as Map<String, dynamic>?)?['annotations'],
          ),
        ];
        if (content.isEmpty && reasoning.isEmpty && sources.isEmpty) {
          continue;
        }
        yield ChatChunk(
          content: content,
          reasoning: reasoning,
          model: json['model'] as String?,
          sources: sources,
        );
      }
    } on http.ClientException catch (e) {
      throw OpenRouterException.network(e.message);
    } finally {
      client.close();
    }
  }

  static List<WebSource> _citations(Object? annotations) {
    if (annotations is! List) return const [];
    return [
      for (final a in annotations)
        if (a is Map<String, dynamic> && a['type'] == 'url_citation')
          if ((a['url_citation'] as Map<String, dynamic>?)?['url']
              case final String url when url.isNotEmpty)
            WebSource(
              url: url,
              title:
                  (a['url_citation'] as Map<String, dynamic>)['title']
                      as String?,
            ),
    ];
  }
}
