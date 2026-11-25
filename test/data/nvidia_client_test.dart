import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openrouter_free_ai_models/data/nvidia/nvidia_client.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_exception.dart';

class _TrackingClient extends MockClient {
  _TrackingClient(super.handler);
  bool closed = false;

  @override
  void close() {
    closed = true;
    super.close();
  }
}

class _StallingClient extends http.BaseClient {
  _StallingClient({required this.stallHeaders});
  final bool stallHeaders;
  final started = Completer<void>();
  final headers = Completer<http.StreamedResponse>();
  final body = StreamController<List<int>>();
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    started.complete();
    return stallHeaders
        ? headers.future
        : Future.value(http.StreamedResponse(body.stream, 200));
  }

  @override
  void close() {
    if (closed) return;
    closed = true;
    if (stallHeaders && !headers.isCompleted) {
      headers.completeError(http.ClientException('Aborted'));
    } else {
      body.addError(http.ClientException('Aborted'));
    }
  }
}

void main() {
  for (final stallHeaders in [true, false]) {
    test(
      'cancelling closes HTTP immediately when headers stalled: $stallHeaders',
      () async {
        final httpClient = _StallingClient(stallHeaders: stallHeaders);
        final client = NvidiaClient(clientFactory: () => httpClient);
        final subscription = client
            .streamChat(
              apiKey: 'key',
              model: 'model',
              messages: const [
                {'role': 'user', 'content': 'Hi'},
              ],
            )
            .listen((_) {});
        await httpClient.started.future;
        await Future<void>.delayed(Duration.zero);
        var cancelled = false;
        Object? cancellationError;
        final cancellation = subscription.cancel().then<void>(
          (_) => cancelled = true,
          onError: (Object error) {
            cancellationError = error;
            cancelled = true;
          },
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final closedImmediately = httpClient.closed;
        final cancelledImmediately = cancelled;
        if (!httpClient.closed) httpClient.close();
        await cancellation;
        if (!stallHeaders) await httpClient.body.close();
        expect(closedImmediately, isTrue);
        expect(cancelledImmediately, isTrue);
        expect(cancellationError, isNull);
      },
    );
  }

  test(
    'accepts a successful inference verification and closes its client',
    () async {
      final clients = <_TrackingClient>[];
      final client = NvidiaClient(
        clientFactory: () {
          final client = _TrackingClient(
            (request) async => http.Response(
              request.method == 'GET'
                  ? '{"data":[{"id":"meta/llama-3.1-8b-instruct"}]}'
                  : '{"choices":[{"message":{"role":"assistant","content":"Hi"}}]}',
              200,
            ),
          );
          clients.add(client);
          return client;
        },
      );
      await client.validateApiKey('nvapi-test');
      expect(clients, hasLength(2));
      expect(clients.every((client) => client.closed), isTrue);
    },
  );

  test('surfaces server-side stream errors', () async {
    final client = NvidiaClient(
      clientFactory: () => MockClient.streaming(
        (_, _) async => http.StreamedResponse(
          Stream.value(
            utf8.encode(
              'data: {"error":{"message":"Overloaded","code":503}}\n',
            ),
          ),
          200,
        ),
      ),
    );
    await expectLater(
      client
          .streamChat(apiKey: 'key', model: 'model', messages: const [])
          .toList(),
      throwsA(
        isA<OpenRouterException>().having(
          (error) => error.statusCode,
          'status',
          503,
        ),
      ),
    );
  });

  test(
    'discovers chat models without inventing missing context limits',
    () async {
      final client = NvidiaClient(
        clientFactory: () => MockClient((request) async {
          expect(request.url.path, '/v1/models');
          expect(request.headers['authorization'], 'Bearer nvapi-test');
          return http.Response(
            jsonEncode({
              'object': 'list',
              'data': [
                {'id': 'bigcode/starcoder2-15b'},
                {
                  'id': 'meta/llama-3.1-8b-instruct',
                  'object': 'model',
                  'owned_by': 'meta',
                },
                {
                  'id': 'nvidia/nemotron-4-340b-instruct',
                  'context_length': 4096,
                },
                {'id': 'nvidia/nv-embedqa-mistral-7b-v2'},
                {'id': 'nvidia/nemotron-4-340b-reward'},
                {'id': 'nvidia/nemotron-parse'},
                {'id': 'google/deplot'},
                {'id': 'meta/llama-guard-4-12b'},
                {'id': 'nvidia/riva-translate-4b-instruct'},
              ],
            }),
            200,
          );
        }),
      );
      final models = await client.listFreeModels(apiKey: 'nvapi-test');
      expect(models.map((model) => model.id), [
        'meta/llama-3.1-8b-instruct',
        'nvidia/nemotron-4-340b-instruct',
      ]);
      expect(models.first.contextLength, isNull);
      expect(models.last.contextLength, 4096);
      expect(models.every((model) => !model.supportsTools), isTrue);
    },
  );

  test('validates using inference because model discovery is public', () async {
    final paths = <String>[];
    String? requestedModel;
    final client = NvidiaClient(
      clientFactory: () => MockClient((request) async {
        paths.add(request.url.path);
        expect(request.url.query, isEmpty);
        if (request.method == 'GET') {
          return http.Response(
            '{"data":[{"id":"bigcode/starcoder2-15b"},'
            '{"id":"deepseek-ai/deepseek-v4.1-flash"}]}',
            200,
          );
        }
        expect(request.headers['authorization'], 'Bearer invalid-key');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requestedModel = body['model'] as String?;
        expect(body['max_tokens'], 1);
        expect(body['stream'], isFalse);
        return requestedModel == 'deepseek-ai/deepseek-v4.1-flash'
            ? http.Response('{"error":{"message":"Invalid key"}}', 401)
            : http.Response('404 page not found', 404);
      }),
    );
    await expectLater(
      client.validateApiKey('invalid-key'),
      throwsA(
        isA<OpenRouterException>().having((e) => e.statusCode, 'status', 401),
      ),
    );
    expect(paths, ['/v1/models', '/v1/chat/completions']);
    expect(requestedModel, 'deepseek-ai/deepseek-v4.1-flash');
  });

  test('tries another listed model when the first model returns 404', () async {
    final attemptedModels = <String>[];
    final client = NvidiaClient(
      clientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(
            '{"data":[{"id":"meta/llama-3.1-8b-instruct"},'
            '{"id":"google/gemma-3-12b-it"}]}',
            200,
          );
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final model = body['model'] as String;
        attemptedModels.add(model);
        if (model == 'meta/llama-3.1-8b-instruct') {
          return http.Response('model not found', 404);
        }
        return http.Response(
          '{"choices":[{"message":{"role":"assistant","content":"Hi"}}]}',
          200,
        );
      }),
    );

    await client.validateApiKey('nvapi-test');

    expect(attemptedModels, [
      'meta/llama-3.1-8b-instruct',
      'google/gemma-3-12b-it',
    ]);
  });

  test('skips extraction-only models during API key validation', () async {
    String? requestedModel;
    final client = NvidiaClient(
      clientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(
            '{"data":[{"id":"fastino/gliner2-pii"},'
            '{"id":"google/gemma-3-12b-it"}]}',
            200,
          );
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requestedModel = body['model'] as String?;
        if (requestedModel == 'fastino/gliner2-pii') {
          return http.Response(
            '{"error":{"message":"invalid extraction request; check model, messages, labels and parameters"}}',
            400,
          );
        }
        return http.Response(
          '{"choices":[{"message":{"role":"assistant","content":"Hi"}}]}',
          200,
        );
      }),
    );

    await client.validateApiKey('nvapi-test');

    expect(requestedModel, 'google/gemma-3-12b-it');
  });

  test('bounds all validation model attempts by one timeout budget', () async {
    final client = NvidiaClient(
      connectTimeout: const Duration(milliseconds: 90),
      clientFactory: () => MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(
            '{"data":[{"id":"model-one"},{"id":"model-two"}]}',
            200,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 60));
        return http.Response('model not found', 404);
      }),
    );

    await expectLater(
      client.validateApiKey('nvapi-test'),
      throwsA(
        isA<OpenRouterException>().having(
          (error) => error.isNetwork,
          'network error',
          isTrue,
        ),
      ),
    );
  });

  test('streams content with bounded output and separate personalization', () async {
    final history = [
      {'role': 'user', 'content': 'Hello'},
    ];
    final client = NvidiaClient(
      clientFactory: () => MockClient.streaming((request, body) async {
        expect(request.url.path, '/v1/chat/completions');
        expect(request.headers['authorization'], 'Bearer nvapi-test');
        final sent =
            jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
        expect(sent['max_tokens'], 1200);
        expect(sent['messages'], [
          {'role': 'system', 'content': 'Use examples'},
          ...history,
        ]);
        expect(sent.containsKey('tools'), isFalse);
        return http.StreamedResponse(
          Stream.value(
            utf8.encode(
              ': keepalive\n'
              'data: {"choices":[{"delta":{"reasoning_content":"Thinking"}}]}\n'
              'data: {"model":"meta/llama","choices":[{"delta":{"content":"Hello"}}]}\n'
              'data: [DONE]\n'
              'data: {"choices":[{"delta":{"content":"ignored"}}]}\n',
            ),
          ),
          200,
        );
      }),
    );
    final chunks = await client
        .streamChat(
          apiKey: 'nvapi-test',
          model: 'meta/llama',
          messages: history,
          systemContext: 'Use examples',
          maxOutputTokens: 1200,
        )
        .toList();
    expect(chunks.map((chunk) => chunk.content).join(), 'Hello');
    expect(chunks.last.model, 'meta/llama');
    expect(history, [
      {'role': 'user', 'content': 'Hello'},
    ]);
  });

  test('malformed discovery and streaming responses fail explicitly', () async {
    final client = NvidiaClient(
      clientFactory: () =>
          MockClient((_) async => http.Response('{"data":"invalid"}', 200)),
    );
    await expectLater(
      client.listFreeModels(apiKey: 'key'),
      throwsA(isA<OpenRouterException>()),
    );
    final streaming = NvidiaClient(
      clientFactory: () => MockClient.streaming(
        (_, _) async => http.StreamedResponse(
          Stream.value(utf8.encode('data: broken\n')),
          200,
        ),
      ),
    );
    await expectLater(
      streaming
          .streamChat(apiKey: 'key', model: 'model', messages: const [])
          .toList(),
      throwsA(isA<OpenRouterException>()),
    );
  });
}
