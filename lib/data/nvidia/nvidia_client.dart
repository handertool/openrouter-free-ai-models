import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/ai_model.dart';
import '../openrouter/openrouter_client.dart';
import '../openrouter/openrouter_exception.dart';

class NvidiaClient implements ChatClient {
  NvidiaClient({
    http.Client Function()? clientFactory,
    this.baseUrl = 'https://integrate.api.nvidia.com/v1',
    this.connectTimeout = const Duration(seconds: 60),
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final http.Client Function() _clientFactory;
  final String baseUrl;
  final Duration connectTimeout;

  static final _nonChatPattern = RegExp(
    r'embed|rerank|reward|guard|safety|parse|deplot|nvclip|starcoder|gliner|pii|'
    r'translat|speech|audio|tts|detector|ising',
    caseSensitive: false,
  );

  Map<String, String> _headers(String apiKey) => {
    'Authorization': 'Bearer $apiKey',
    'Content-Type': 'application/json',
  };

  @override
  Future<List<AiModel>> listFreeModels({String? apiKey}) async {
    if (apiKey == null || apiKey.isEmpty) {
      throw const OpenRouterException(
        'A NVIDIA API key is required to load models.',
        statusCode: 401,
      );
    }
    final client = _clientFactory();
    try {
      final response = await client
          .get(Uri.parse('$baseUrl/models'), headers: _headers(apiKey))
          .timeout(connectTimeout);
      if (response.statusCode != 200) {
        throw OpenRouterException.fromResponse(
          response.statusCode,
          response.body,
          headers: response.headers,
        );
      }
      final json = _object(response.body);
      final entries = json['data'];
      if (entries is! List) throw const FormatException('Missing model list');
      final models = <AiModel>[];
      for (final entry in entries) {
        if (entry is! Map<String, dynamic> || entry['id'] is! String) {
          throw const FormatException('Invalid model entry');
        }
        final id = entry['id'] as String;
        if (id.isEmpty ||
            _nonChatPattern.hasMatch(id) ||
            entry['active'] == false) {
          continue;
        }
        models.add(
          AiModel(
            id: id,
            name: entry['name'] is String ? entry['name'] as String : id,
            contextLength:
                (entry['context_length'] as num?)?.toInt() ??
                (entry['context_window'] as num?)?.toInt(),
            maxCompletionTokens: (entry['max_completion_tokens'] as num?)
                ?.toInt(),
            supportedParameters: const [],
          ),
        );
      }
      if (models.isEmpty) {
        throw const OpenRouterException(
          'NVIDIA returned no chat models. Try refreshing the model list.',
          statusCode: 404,
        );
      }
      return models;
    } on TimeoutException {
      throw const OpenRouterException.network('request timed out');
    } on http.ClientException catch (e) {
      throw OpenRouterException.network(e.message);
    } on FormatException {
      throw const OpenRouterException('NVIDIA returned an invalid model list.');
    } on TypeError {
      throw const OpenRouterException(
        'NVIDIA returned invalid model metadata.',
      );
    } finally {
      client.close();
    }
  }

  Future<void> validateApiKey(String apiKey) async {
    final timeout = Stopwatch()..start();
    final models = await listFreeModels(apiKey: apiKey);
    final preferredIndex = models.indexWhere(
      (model) => model.id == 'meta/llama-3.1-8b-instruct',
    );
    final candidates = preferredIndex < 0
        ? models
        : [
            models[preferredIndex],
            ...models.take(preferredIndex),
            ...models.skip(preferredIndex + 1),
          ];
    // The catalog is public; only an inference request checks credentials.
    final client = _clientFactory();
    try {
      for (var index = 0; index < candidates.length; index++) {
        final remaining = connectTimeout - timeout.elapsed;
        if (remaining <= Duration.zero) {
          throw TimeoutException('NVIDIA key verification timed out');
        }
        final response = await client
            .post(
              Uri.parse('$baseUrl/chat/completions'),
              headers: _headers(apiKey),
              body: jsonEncode({
                'model': candidates[index].id,
                'messages': [
                  {'role': 'user', 'content': 'Hi'},
                ],
                'max_tokens': 1,
                'stream': false,
              }),
            )
            .timeout(remaining);
        if (response.statusCode != 200) {
          if (response.statusCode == 404 && index < candidates.length - 1) {
            continue;
          }
          throw OpenRouterException.fromResponse(
            response.statusCode,
            response.body,
            headers: response.headers,
          );
        }
        final json = _object(response.body);
        if (json['error'] != null) {
          throw OpenRouterException.fromErrorJson(json['error']);
        }
        if (json['choices'] is! List || (json['choices'] as List).isEmpty) {
          throw const FormatException('Missing completion');
        }
        return;
      }
    } on TimeoutException {
      throw const OpenRouterException.network('request timed out');
    } on http.ClientException catch (e) {
      throw OpenRouterException.network(e.message);
    } on FormatException {
      throw const OpenRouterException(
        'NVIDIA returned an invalid verification response.',
      );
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
  }) {
    final client = _clientFactory();
    var cancelled = false;
    late final StreamController<ChatChunk> controller;
    controller = StreamController<ChatChunk>(
      onListen: () => _streamResponse(
        client: client,
        apiKey: apiKey,
        model: model,
        messages: messages,
        systemContext: systemContext,
        maxOutputTokens: maxOutputTokens,
        controller: controller,
        isCancelled: () => cancelled,
      ),
      onCancel: () {
        cancelled = true;
        client.close();
      },
    );
    return controller.stream;
  }

  Future<void> _streamResponse({
    required http.Client client,
    required String apiKey,
    required String model,
    required List<Map<String, String>> messages,
    required String? systemContext,
    required int? maxOutputTokens,
    required StreamController<ChatChunk> controller,
    required bool Function() isCancelled,
  }) async {
    try {
      final request =
          http.Request('POST', Uri.parse('$baseUrl/chat/completions'))
            ..headers.addAll(_headers(apiKey))
            ..body = jsonEncode({
              'model': model,
              'max_tokens': ?maxOutputTokens,
              'messages': [
                if (systemContext?.trim().isNotEmpty == true)
                  {'role': 'system', 'content': systemContext!.trim()},
                ...messages,
              ],
              'stream': true,
            });
      final response = await client.send(request).timeout(connectTimeout);
      if (response.statusCode != 200) {
        throw OpenRouterException.fromResponse(
          response.statusCode,
          await response.stream.bytesToString(),
          headers: response.headers,
        );
      }
      final lines = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trim();
        if (data == '[DONE]') break;
        if (data.isEmpty) continue;
        final json = _object(data);
        if (json['error'] != null) {
          throw OpenRouterException.fromErrorJson(json['error']);
        }
        final choices = json['choices'];
        if (choices is! List) {
          throw const FormatException('Missing choices');
        }
        if (choices.isEmpty) continue;
        final choice = choices.first;
        if (choice is! Map<String, dynamic>) {
          throw const FormatException('Invalid choice');
        }
        final delta = choice['delta'];
        if (delta is! Map<String, dynamic>) {
          throw const FormatException('Missing delta');
        }
        final content = delta['content'] as String? ?? '';
        if (isCancelled()) break;
        if (content.isNotEmpty) {
          controller.add(
            ChatChunk(content: content, model: json['model'] as String?),
          );
        }
      }
    } catch (error, stack) {
      if (!isCancelled()) {
        final failure = switch (error) {
          TimeoutException() => const OpenRouterException.network(
            'request timed out',
          ),
          http.ClientException() => OpenRouterException.network(error.message),
          FormatException() => const OpenRouterException(
            'NVIDIA returned an invalid streaming response.',
          ),
          TypeError() => const OpenRouterException(
            'NVIDIA returned invalid completion data.',
          ),
          _ => error,
        };
        controller.addError(failure, stack);
      }
    } finally {
      client.close();
      await controller.close();
    }
  }

  static Map<String, dynamic> _object(String body) {
    final json = jsonDecode(body);
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Expected object');
    }
    return json;
  }
}
