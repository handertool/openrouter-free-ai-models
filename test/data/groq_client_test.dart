import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openrouter_free_ai_models/data/groq/groq_client.dart';

void main() {
  test('serializes an explicit reply cap', () async {
    final mock = MockClient.streaming((request, body) async {
      final sent = jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
      expect(sent['max_completion_tokens'], 1200);
      return http.StreamedResponse(Stream.value(utf8.encode('data: [DONE]\n')), 200);
    });
    await GroqClient(clientFactory: () => mock).streamChat(apiKey: 'key', model: 'llama',
      messages: const [{'role': 'user', 'content': 'Hello'}], maxOutputTokens: 1200).toList();
  });
  test('personalization is separate system context and never changes history', () async {
    final mock = MockClient.streaming((request, body) async {
      final sent = jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
      expect(sent['messages'], [
        {'role': 'system', 'content': 'Use worked examples'},
        {'role': 'user', 'content': 'Hello'},
      ]);
      return http.StreamedResponse(Stream.value(utf8.encode('data: [DONE]\n')), 200);
    });
    await GroqClient(clientFactory: () => mock).streamChat(apiKey: 'key', model: 'llama',
      messages: const [{'role': 'user', 'content': 'Hello'}], systemContext: 'Use worked examples').toList();
  });

  test('loads active chat models with context and output limits', () async {
    final mock = MockClient((request) async {
      expect(request.url.path, '/openai/v1/models');
      expect(request.headers['authorization'], 'Bearer gsk-test');
      return http.Response(
        jsonEncode({
          'data': [
            {
              'id': 'llama-3.3-70b-versatile',
              'active': true,
              'context_window': 131072,
              'max_completion_tokens': 32768,
            },
            {'id': 'whisper-large-v3', 'active': true, 'context_window': 448},
            {'id': 'llama-guard-4-12b', 'active': true},
            {'id': 'inactive-model', 'active': false},
          ],
        }),
        200,
        headers: {
          'x-ratelimit-limit-requests': '14400',
          'x-ratelimit-remaining-requests': '14000',
          'x-ratelimit-limit-tokens': '18000',
          'x-ratelimit-remaining-tokens': '17900',
        },
      );
    });
    final client = GroqClient(clientFactory: () => mock);

    final models = await client.listFreeModels(apiKey: 'gsk-test');

    expect(models, hasLength(1));
    expect(models.single.id, 'llama-3.3-70b-versatile');
    expect(models.single.contextLength, 131072);
    expect(models.single.maxCompletionTokens, 32768);
    expect(models.single.supportsTools, isFalse);
    expect(client.rateLimits.value?.requestsPerDay, 14400);
    expect(client.rateLimits.value?.requestsRemaining, 14000);
    expect(client.rateLimits.value?.tokensPerMinute, 18000);
    expect(client.rateLimits.value?.tokensRemaining, 17900);
  });

  test('validates keys without putting them in the URL', () async {
    final mock = MockClient((request) async {
      expect(request.url.query, isEmpty);
      expect(request.headers['authorization'], 'Bearer gsk-test');
      return http.Response('{"data":[]}', 200);
    });

    await GroqClient(clientFactory: () => mock).validateApiKey('gsk-test');
  });

  test('streams OpenAI-compatible Groq chat completions', () async {
    final mock = MockClient.streaming((request, body) async {
      expect(request.url.path, '/openai/v1/chat/completions');
      expect(request.headers['authorization'], 'Bearer gsk-test');
      final sent =
          jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
      expect(sent['model'], 'llama-3.3-70b-versatile');
      expect(sent['stream'], isTrue);
      expect(sent['messages'], [
        {'role': 'user', 'content': 'Hello'},
      ]);
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(
            'data: {"model":"llama-3.3-70b-versatile","choices":'
            '[{"delta":{"content":"Hello"}}]}\n'
            'data: [DONE]\n',
          ),
        ),
        200,
        headers: {
          'x-ratelimit-limit-requests': '100',
          'x-ratelimit-remaining-requests': '99',
          'x-ratelimit-limit-tokens': '6000',
          'x-ratelimit-remaining-tokens': '5900',
        },
      );
    });
    final client = GroqClient(clientFactory: () => mock);

    final chunks = await client
        .streamChat(
          apiKey: 'gsk-test',
          model: 'llama-3.3-70b-versatile',
          messages: const [
            {'role': 'user', 'content': 'Hello'},
          ],
        )
        .toList();

    expect(chunks.map((chunk) => chunk.content), ['Hello']);
    expect(client.rateLimits.value?.requestsPerDay, 100);
    expect(client.rateLimits.value?.tokensPerMinute, 6000);
  });
}
