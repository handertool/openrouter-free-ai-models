import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/ai_model.dart';
import '../openrouter/openrouter_client.dart';
import '../openrouter/openrouter_exception.dart';

class GeminiClient implements ChatClient {
  GeminiClient({
    http.Client Function()? clientFactory,
    this.baseUrl = 'https://generativelanguage.googleapis.com/v1beta',
    this.connectTimeout = const Duration(seconds: 60),
  }) : _clientFactory = clientFactory ?? http.Client.new;

  static const _verifiedFreeModelIds = {
    'gemini-3.8-flash',
    'gemini-3.6-flash',
    'gemini-3.5-flash-lite',
    'gemini-3.1-flash-lite',
    'gemma-4-31b-it',
  };

  final http.Client Function() _clientFactory;
  final String baseUrl;
  final Duration connectTimeout;

  @override
  Future<List<AiModel>> listFreeModels({String? apiKey}) async {
    if (apiKey == null || apiKey.isEmpty) {
      throw const OpenRouterException(
        'A Gemini API key is required to load models.',
        statusCode: 401,
      );
    }

    final client = _clientFactory();
    final models = <String, AiModel>{};
    var modelEntryCount = 0;
    final modelEntryFields = <String>{};
    final catalogModelIds = <String>{};
    final generateContentModelIds = <String>{};
    final seenPageTokens = <String>{};
    String? pageToken;
    try {
      do {
        final uri = Uri.parse('$baseUrl/models').replace(
          queryParameters: {'pageSize': '1000', 'pageToken': ?pageToken},
        );
        final response = await client
            .get(uri, headers: {'x-goog-api-key': apiKey})
            .timeout(connectTimeout);
        if (response.statusCode != 200) {
          throw OpenRouterException.fromResponse(
            response.statusCode,
            response.body,
          );
        }

        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final entries = json['models'] as List<dynamic>? ?? const [];
        for (final entry in entries) {
          if (entry is! Map<String, dynamic>) continue;
          modelEntryCount++;
          modelEntryFields.addAll(entry.keys);
          final id = _modelId(entry);
          final methods =
              entry['supportedGenerationMethods'] as List<dynamic>? ?? const [];
          if (id != null) {
            catalogModelIds.add(id);
            if (methods.contains('generateContent')) {
              generateContentModelIds.add(id);
            }
          }
          if (id == null ||
              !_verifiedFreeModelIds.contains(id) ||
              !methods.contains('generateContent')) {
            continue;
          }
          models.putIfAbsent(
            id,
            () => AiModel(
              id: id,
              name: (entry['displayName'] as String?)?.trim().isNotEmpty == true
                  ? (entry['displayName'] as String).trim()
                  : id,
              contextLength: (entry['inputTokenLimit'] as num?)?.toInt(),
              maxCompletionTokens: (entry['outputTokenLimit'] as num?)?.toInt(),
              inputModalities: const ['text'],
              supportedParameters: const [],
            ),
          );
        }

        final nextPageToken = json['nextPageToken'] as String?;
        if (nextPageToken != null && !seenPageTokens.add(nextPageToken)) {
          throw const OpenRouterException(
            'Gemini returned a repeated model-list page token.',
            statusCode: 502,
          );
        }
        pageToken = nextPageToken;
      } while (pageToken != null && pageToken.isNotEmpty);
      if (models.isEmpty) {
        final availableIds = generateContentModelIds.take(12).join(', ');
        final moreCount = generateContentModelIds.length - 12;
        throw OpenRouterException(
          'Google returned $modelEntryCount model entries; '
          '${catalogModelIds.length} had a usable model ID. None matched the '
          'verified free Gemini chat-model list. Models supporting '
          'generateContent: ${availableIds.isEmpty ? 'none' : availableIds}'
          '${moreCount > 0 ? ', and $moreCount more' : ''}.'
          '${modelEntryCount > 0 && catalogModelIds.isEmpty ? ' Model entry '
                'fields: ${modelEntryFields.join(', ')}.' : ''}',
          statusCode: 404,
        );
      }
      return models.values.toList();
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

  String? _modelId(Map<String, dynamic> entry) {
    final baseModelId = entry['baseModelId'];
    if (baseModelId is String && baseModelId.isNotEmpty) return baseModelId;

    final name = entry['name'];
    const resourcePrefix = 'models/';
    if (name is! String || !name.startsWith(resourcePrefix)) return null;
    final id = name.substring(resourcePrefix.length);
    return id.isEmpty ? null : id;
  }

  Future<void> validateApiKey(String apiKey) async {
    final client = _clientFactory();
    try {
      final response = await client
          .get(
            Uri.parse('$baseUrl/models'),
            headers: {'x-goog-api-key': apiKey},
          )
          .timeout(connectTimeout);
      if (response.statusCode != 200) {
        throw OpenRouterException.fromResponse(
          response.statusCode,
          response.body,
        );
      }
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
          http.Request(
              'POST',
              Uri.parse('$baseUrl/models/$model:streamGenerateContent?alt=sse'),
            )
            ..headers.addAll({
              'Content-Type': 'application/json',
              'x-goog-api-key': apiKey,
            })
            ..body = jsonEncode({
              if (!model.startsWith('gemma') && systemContext?.trim().isNotEmpty == true)
                'systemInstruction': {'parts': [{'text': systemContext!.trim()}]},
              'contents': [
                if (model.startsWith('gemma') && systemContext?.trim().isNotEmpty == true)
                  {'role': 'user', 'parts': [{'text': systemContext!.trim()}]},
                for (final message in messages)
                  {
                    'role': message['role'] == 'assistant' ? 'model' : 'user',
                    'parts': [
                      {'text': message['content'] ?? ''},
                    ],
                  },
              ],
            if (model == 'gemma-4-31b-it' || maxOutputTokens != null)
              'generationConfig': {
                'maxOutputTokens': ?maxOutputTokens,
                if (model == 'gemma-4-31b-it')
                  'thinkingConfig': {'thinkingLevel': 'minimal'},
              },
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
        throw OpenRouterException.fromResponse(
          response.statusCode,
          await response.stream.bytesToString(),
        );
      }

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
        final candidates = json['candidates'] as List<dynamic>? ?? const [];
        for (final candidate in candidates) {
          final content =
              (candidate as Map<String, dynamic>)['content']
                  as Map<String, dynamic>? ??
              const {};
          final parts = content['parts'] as List<dynamic>? ?? const [];
          for (final part in parts) {
            if (part is! Map<String, dynamic>) continue;
            if (part['thought'] == true) continue;
            final text = part['text'] as String?;
            if (text == null || text.isEmpty) continue;
            yield ChatChunk(content: text, model: model);
          }
        }
      }
    } on OpenRouterException {
      rethrow;
    } on http.ClientException catch (e) {
      throw OpenRouterException.network(e.message);
    } finally {
      client.close();
    }
  }
}
