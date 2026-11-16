import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openrouter_free_ai_models/data/gemini/gemini_client.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_exception.dart';

void main() {
  test('loads output token limits for reply budgeting', () async {
    final mock = MockClient((request) async => http.Response(jsonEncode({
      'models': [{
        'name': 'models/gemini-3.8-flash',
        'inputTokenLimit': 8000,
        'outputTokenLimit': 256,
        'supportedGenerationMethods': ['generateContent'],
      }],
    }), 200));
    final models = await GeminiClient(clientFactory: () => mock).listFreeModels(apiKey: 'key');
    expect(models.single.maxCompletionTokens, 256);
  });
  test('reply cap preserves Gemma thinking configuration', () async {
    for (final model in ['gemini-3.8-flash', 'gemma-4-31b-it']) {
      final mock = MockClient.streaming((request, body) async {
        final sent = jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
        expect(sent['generationConfig']['maxOutputTokens'], 1200);
        if (model.startsWith('gemma')) {
          expect(sent['generationConfig']['thinkingConfig']['thinkingLevel'], 'minimal');
        }
        return http.StreamedResponse(Stream.value(utf8.encode('data: {"candidates":[]}\n')), 200);
      });
      await GeminiClient(clientFactory: () => mock).streamChat(apiKey: 'key', model: model,
        messages: const [{'role': 'user', 'content': 'Hello'}], maxOutputTokens: 1200).toList();
    }
  });
  test('personalization uses Gemini systemInstruction and Gemma user context', () async {
    for (final model in ['gemini-3.8-flash', 'gemma-4-31b-it']) {
      final mock = MockClient.streaming((request, body) async {
        final sent = jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
        final contents = sent['contents'] as List;
        expect(contents.last['role'], 'user');
        expect(contents.last['parts'][0]['text'], 'Hello');
        if (model.startsWith('gemma')) {
          expect(sent.containsKey('systemInstruction'), isFalse);
          expect(contents.first['parts'][0]['text'], contains('Use worked examples'));
        } else {
          expect(sent['systemInstruction'], {'parts': [{'text': 'Use worked examples'}]});
          expect(contents, hasLength(1));
        }
        return http.StreamedResponse(Stream.value(utf8.encode('data: {"candidates":[]}\n')), 200);
      });
      await GeminiClient(clientFactory: () => mock).streamChat(apiKey: 'key', model: model,
        messages: const [{'role': 'user', 'content': 'Hello'}], systemContext: 'Use worked examples').toList();
    }
  });

  test(
    'pages through the catalog and keeps only verified free chat models',
    () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/v1beta/models');
        expect(request.headers['x-goog-api-key'], 'AIza-test');
        expect(request.url.queryParameters['pageSize'], '1000');
        final pageToken = request.url.queryParameters['pageToken'];
        if (pageToken == null) {
          return http.Response(
            jsonEncode({
              'models': [
                {
                  'name': 'models/gemini-3.8-flash',
                  'displayName': 'Gemini Flash (current name)',
                  'inputTokenLimit': 1000000,
                  'supportedGenerationMethods': ['generateContent'],
                },
                {
                  'name': 'models/gemini-paid-model',
                  'displayName': 'Paid Gemini',
                  'inputTokenLimit': 128000,
                  'supportedGenerationMethods': ['generateContent'],
                },
                {
                  'name': 'models/gemini-3.6-flash',
                  'displayName': 'Gemini Flash 3.6',
                  'inputTokenLimit': 1000000,
                  'supportedGenerationMethods': ['generateContent'],
                },
                {
                  'name': 'models/gemma-4-31b-it',
                  'displayName': 'Gemma 4 31B',
                  'inputTokenLimit': 1000000,
                  'supportedGenerationMethods': ['generateContent'],
                },
                {
                  'name': 'models/gemini-3.5-flash-lite',
                  'displayName': 'Gemini Flash-Lite 3.5',
                  'inputTokenLimit': 1000000,
                  'supportedGenerationMethods': ['generateContent'],
                },
                {
                  'name': 'models/gemini-3.1-flash-lite',
                  'displayName': 'Gemini Flash-Lite 3.1',
                  'inputTokenLimit': 1000000,
                  'supportedGenerationMethods': ['generateContent'],
                },
                {
                  'name': 'models/gemini-3.8-flash',
                  'displayName': 'Gemini Flash without chat support',
                  'supportedGenerationMethods': ['countTokens'],
                },
              ],
              'nextPageToken': 'page-2',
            }),
            200,
          );
        }
        expect(pageToken, 'page-2');
        return http.Response(
          jsonEncode({
            'models': [
              {
                'baseModelId': 'gemini-3.8-flash',
                'displayName': 'Duplicate Gemini Flash',
                'inputTokenLimit': 500000,
                'supportedGenerationMethods': ['generateContent'],
              },
            ],
          }),
          200,
        );
      });

      final models = await GeminiClient(clientFactory: () => client)
          .listFreeModels(apiKey: 'AIza-test');

      expect(models.map((model) => model.id), [
        'gemini-3.8-flash',
        'gemini-3.6-flash',
        'gemma-4-31b-it',
        'gemini-3.5-flash-lite',
        'gemini-3.1-flash-lite',
      ]);
      expect(models.first.name, 'Gemini Flash (current name)');
      expect(models.first.contextLength, 1000000);
    },
  );

  test('validates keys without putting them in the URL', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/v1beta/models');
      expect(request.url.query, isEmpty);
      expect(request.headers['x-goog-api-key'], 'AIza-test');
      return http.Response('{"models":[]}', 200);
    });

    await GeminiClient(clientFactory: () => client).validateApiKey('AIza-test');
  });

  test('reports catalog model ids when no verified free model is available', () {
    final client = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'models': [
            {
              'name': 'models/gemini-paid-model',
              'displayName': 'Paid Gemini',
              'supportedGenerationMethods': ['generateContent'],
            },
          ],
        }),
        200,
      );
    });

    expect(
      GeminiClient(clientFactory: () => client).listFreeModels(
        apiKey: 'AIza-test',
      ),
      throwsA(
        isA<OpenRouterException>().having(
          (error) => error.message,
          'message',
          contains('gemini-paid-model'),
        ),
      ),
    );
  });

  test('parses Gemini streaming text and maps model roles', () async {
    final client = MockClient.streaming((request, bodyStream) async {
      expect(
        request.url.path,
        '/v1beta/models/gemini-3.8-flash:streamGenerateContent',
      );
      expect(request.url.queryParameters['alt'], 'sse');
      expect(request.headers['x-goog-api-key'], 'AIza-test');
      final body = jsonDecode(await utf8.decoder.bind(bodyStream).join());
      expect(body['contents'], [
        {
          'role': 'user',
          'parts': [
            {'text': 'Hello'},
          ],
        },
        {
          'role': 'model',
          'parts': [
            {'text': 'Hi'},
          ],
        },
      ]);
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(
            'data: {"candidates":[{"content":{"parts":[{"text":"Hello"}]}}]}\n'
            'data: {"candidates":[{"content":{"parts":[{"text":" there"}]}}]}\n',
          ),
        ),
        200,
      );
    });

    final chunks = await GeminiClient(clientFactory: () => client)
        .streamChat(
          apiKey: 'AIza-test',
          model: 'gemini-3.8-flash',
          messages: const [
            {'role': 'user', 'content': 'Hello'},
            {'role': 'assistant', 'content': 'Hi'},
          ],
        )
        .toList();

    expect(chunks.map((chunk) => chunk.content), ['Hello', ' there']);
    expect(chunks.map((chunk) => chunk.model), [
      'gemini-3.8-flash',
      'gemini-3.8-flash',
    ]);
  });

  test('disables Gemma thinking and omits thought-marked parts', () async {
    final client = MockClient.streaming((request, bodyStream) async {
      expect(
        request.url.path,
        '/v1beta/models/gemma-4-31b-it:streamGenerateContent',
      );
      final body = jsonDecode(await utf8.decoder.bind(bodyStream).join());
      expect(body['generationConfig'], {
        'thinkingConfig': {'thinkingLevel': 'minimal'},
      });
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(
            'data: {"candidates":[{"content":{"parts":['
            '{"text":"internal reasoning","thought":true},'
            '{"text":"Here is the answer."}]}}]}\n',
          ),
        ),
        200,
      );
    });

    final chunks = await GeminiClient(clientFactory: () => client)
        .streamChat(
          apiKey: 'AIza-test',
          model: 'gemma-4-31b-it',
          messages: const [
            {'role': 'user', 'content': 'Tell me something interesting.'},
          ],
        )
        .toList();

    expect(chunks.map((chunk) => chunk.content), ['Here is the answer.']);
  });

  test('turns Gemini HTTP errors into friendly provider exceptions', () async {
    final client = MockClient.streaming(
      (_, _) async => http.StreamedResponse(
        Stream.value(
          utf8.encode('{"error":{"code":429,"message":"quota exceeded"}}'),
        ),
        429,
      ),
    );

    await expectLater(
      GeminiClient(clientFactory: () => client)
          .streamChat(
            apiKey: 'AIza-test',
            model: 'gemini-3.8-flash',
            messages: const [],
          )
          .toList(),
      throwsA(
        isA<OpenRouterException>()
            .having((error) => error.statusCode, 'status', 429)
            .having((error) => error.message, 'message', 'quota exceeded'),
      ),
    );
  });
}
