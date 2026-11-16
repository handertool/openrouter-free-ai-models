import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openrouter_free_ai_models/data/models/ai_model.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_client.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_exception.dart';

Map<String, dynamic> _model(
  String id, {
  String prompt = '0',
  List<String> output = const ['text'],
  List<String> input = const ['text'],
  String? name,
}) => {
  'id': id,
  'name': name ?? id,
  'context_length': 131072,
  'architecture': {'input_modalities': input, 'output_modalities': output},
  'pricing': {'prompt': prompt, 'completion': prompt},
};

OpenRouterClient _clientFor(MockClient mock) =>
    OpenRouterClient(clientFactory: () => mock);

MockClient _sse(List<String> lines, {int status = 200}) =>
    MockClient.streaming((request, body) async {
      return http.StreamedResponse(
        Stream.value(utf8.encode(lines.join('\n'))),
        status,
      );
    });

void main() {
  test('serializes an explicit reply cap', () async {
    final mock = MockClient.streaming((request, body) async {
      final sent = jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
      expect(sent['max_tokens'], 1200);
      return http.StreamedResponse(Stream.value(utf8.encode('data: [DONE]\n')), 200);
    });
    await _clientFor(mock).streamChat(apiKey: 'key', model: 'openrouter/free',
      messages: const [{'role': 'user', 'content': 'Hello'}], maxOutputTokens: 1200).toList();
  });
  test('personalization coexists with live instructions and null adds nothing', () async {
    for (final context in [null, 'Use worked examples']) {
      final mock = MockClient.streaming((request, body) async {
        final sent = jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
        final messages = sent['messages'] as List;
        expect(messages.last, {'role': 'user', 'content': 'Hello'});
        expect(messages.first['role'], 'system');
        expect(messages.first['content'], contains('current local time'));
        if (context != null) expect(messages.first['content'], contains(context));
        expect(messages, hasLength(2));
        return http.StreamedResponse(Stream.value(utf8.encode('data: [DONE]\n')), 200);
      });
      await _clientFor(mock).streamChat(apiKey: 'key', model: 'openrouter/free',
        messages: const [{'role': 'user', 'content': 'Hello'}], liveData: true, systemContext: context).toList();
    }
  });

  group('listFreeModels', () {
    test(
      'filters free chat models and preserves weekly ranking after the router',
      () async {
        final mock = MockClient((request) async {
          expect(request.url.path, '/api/v1/models');
          expect(request.url.queryParameters['sort'], 'top-weekly');
          expect(request.url.queryParameters['max_price'], '0');
          expect(request.url.queryParameters['output_modalities'], 'text');
          expect(request.url.queryParameters['limit'], '1000');
          return http.Response(
            jsonEncode({
              'data': [
                _model('z/zeta:free', name: 'Zeta'),
                _model('paid/model', prompt: '0.000001'),
                _model('google/lyria-3-pro-preview', output: ['text', 'audio']),
                _model('nvidia/nemotron-3.5-content-safety:free'),
                _model('x/image-out:free', output: ['image']),
                _model('a/alpha:free', name: 'Alpha', input: ['text', 'image']),
                _model(AiModel.autoRouterId, name: 'Router'),
              ],
            }),
            200,
          );
        });

        final models = await _clientFor(mock).listFreeModels();

        expect(models.map((m) => m.id), [
          AiModel.autoRouterId,
          'z/zeta:free',
          'a/alpha:free',
        ]);
        expect(models[2].inputModalities, ['text', 'image']);
      },
    );

    test('maps HTTP errors to OpenRouterException', () async {
      final mock = MockClient(
        (_) async =>
            http.Response('{"error":{"code":503,"message":"down"}}', 503),
      );
      expect(
        _clientFor(mock).listFreeModels(),
        throwsA(
          isA<OpenRouterException>()
              .having((e) => e.statusCode, 'status', 503)
              .having((e) => e.message, 'message', 'down'),
        ),
      );
    });
  });

  test('getKeyInfo parses daily free-model quota', () async {
    final mock = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer sk-test');
      return http.Response(
        jsonEncode({
          'data': {
            'label': 'phone',
            'is_free_tier': true,
            'free_model_daily_requests': {
              'used': 12,
              'limit': 50,
              'remaining': 38,
            },
          },
        }),
        200,
      );
    });

    final info = await _clientFor(mock).getKeyInfo('sk-test');

    expect(info.freeRequestsRemaining, 38);
    expect(info.freeRequestsLimit, 50);
    expect(info.isQuotaExhausted, isFalse);
  });

  group('streamChat', () {
    test('parses SSE deltas, skips comments, and stops at [DONE]', () async {
      final mock = _sse([
        ': OPENROUTER PROCESSING',
        '',
        'data: {"model":"m:free","choices":[{"delta":{"reasoning":"hmm"}}]}',
        'data: {"model":"m:free","choices":[{"delta":{"content":"Hel"}}]}',
        'data: {"model":"m:free","choices":[{"delta":{"content":"lo"}}]}',
        'data: {"choices":[{"delta":{},"finish_reason":"stop"}],"usage":{}}',
        'data: [DONE]',
        'data: {"choices":[{"delta":{"content":"ignored"}}]}',
      ]);

      final chunks = await _clientFor(mock)
          .streamChat(apiKey: 'k', model: 'm:free', messages: const [])
          .toList();

      expect(chunks.map((c) => c.reasoning).join(), 'hmm');
      expect(chunks.map((c) => c.content).join(), 'Hello');
      expect(chunks.last.model, 'm:free');
    });

    test('sends model, messages, and stream flag', () async {
      late Map<String, dynamic> sent;
      final mock = MockClient.streaming((request, body) async {
        sent = jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
        return http.StreamedResponse(
          Stream.value(utf8.encode('data: [DONE]')),
          200,
        );
      });

      await _clientFor(mock)
          .streamChat(
            apiKey: 'k',
            model: 'a/alpha:free',
            messages: const [
              {'role': 'user', 'content': 'hi'},
            ],
          )
          .drain<void>();

      expect(sent['model'], 'a/alpha:free');
      expect(sent['stream'], isTrue);
      expect(sent['messages'], [
        {'role': 'user', 'content': 'hi'},
      ]);
    });

    test('daily quota 429 is not eligible for model fallback', () async {
      final mock = _sse([
        '{"error":{"code":429,"message":"Rate limit exceeded: free-models-per-day"}}',
      ], status: 429);

      await expectLater(
        _clientFor(mock)
            .streamChat(apiKey: 'k', model: 'm', messages: const [])
            .toList(),
        throwsA(
          isA<OpenRouterException>()
              .having((e) => e.isDailyQuotaExhausted, 'daily', isTrue)
              .having((e) => e.allowsModelFallback, 'fallback', isFalse),
        ),
      );
    });

    test('provider 429 and mid-stream errors allow fallback', () async {
      final upstream = _sse([
        '{"error":{"code":429,"message":"Provider returned error",'
            '"metadata":{"raw":"temporarily rate-limited upstream"}}}',
      ], status: 429);
      await expectLater(
        _clientFor(upstream)
            .streamChat(apiKey: 'k', model: 'm', messages: const [])
            .toList(),
        throwsA(
          isA<OpenRouterException>()
              .having((e) => e.allowsModelFallback, 'fallback', isTrue)
              .having((e) => e.message, 'message', contains('upstream')),
        ),
      );

      final midStream = _sse([
        'data: {"choices":[{"delta":{"content":"par"}}]}',
        'data: {"error":{"code":"server_error","message":"Provider disconnected"},'
            '"choices":[{"delta":{"content":""},"finish_reason":"error"}]}',
      ]);
      final received = <String>[];
      await expectLater(
        _clientFor(midStream)
            .streamChat(apiKey: 'k', model: 'm', messages: const [])
            .map((c) => received.add(c.content))
            .toList(),
        throwsA(
          isA<OpenRouterException>()
              .having((e) => e.statusCode, 'status', 502)
              .having((e) => e.allowsModelFallback, 'fallback', isTrue),
        ),
      );
      expect(received, ['par']);
    });

    test('per-minute 429 headers are learned and block fallback', () async {
      final now = DateTime.utc(2026, 10, 26, 10);
      final reset = now.add(const Duration(seconds: 37));
      final mock = MockClient.streaming(
        (request, body) async => http.StreamedResponse(
          Stream.value(
            utf8.encode(
              '{"error":{"code":429,'
              '"message":"Rate limit exceeded: free-models-per-min."}}',
            ),
          ),
          429,
          headers: {
            'x-ratelimit-limit': '20',
            'x-ratelimit-remaining': '0',
            'x-ratelimit-reset': '${reset.millisecondsSinceEpoch}',
          },
        ),
      );
      final client = OpenRouterClient(
        clientFactory: () => mock,
        clock: () => now,
      );

      await expectLater(
        client
            .streamChat(apiKey: 'k', model: 'a/alpha:free', messages: const [])
            .toList(),
        throwsA(
          isA<OpenRouterException>()
              .having((e) => e.isMinuteRateLimit, 'minute', isTrue)
              .having((e) => e.allowsModelFallback, 'fallback', isFalse)
              .having((e) => e.friendlyMessage, 'friendly', contains('37s')),
        ),
      );

      final minute = client.rateLimits.snapshot();
      expect(minute.isBlocked, isTrue);
      expect(minute.limit, 20);
      expect(minute.isLimitReported, isTrue);
      expect(minute.resetsAt, reset);
    });

    test('counts only free-model chat requests', () async {
      final mock = _sse(['data: [DONE]']);
      final client = _clientFor(mock);
      await client
          .streamChat(apiKey: 'k', model: 'a/alpha:free', messages: const [])
          .drain<void>();
      await client
          .streamChat(apiKey: 'k', model: 'paid/model', messages: const [])
          .drain<void>();
      expect(client.rateLimits.snapshot().remaining, 19);
    });

    test('401 is reported as an invalid key', () async {
      final mock = _sse([
        '{"error":{"code":401,"message":"No auth"}}',
      ], status: 401);
      await expectLater(
        _clientFor(mock)
            .streamChat(apiKey: 'bad', model: 'm', messages: const [])
            .toList(),
        throwsA(
          isA<OpenRouterException>()
              .having((e) => e.isUnauthorized, 'unauthorized', isTrue)
              .having((e) => e.allowsModelFallback, 'fallback', isFalse),
        ),
      );
    });
  });
}
