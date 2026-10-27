import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/chat_message.dart';
import 'package:openrouter_free_ai_models/data/models/web_source.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_client.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_exception.dart';
import 'package:openrouter_free_ai_models/logic/chat/chat_bloc.dart';

import '../helpers/fakes.dart';

void main() {
  late InMemoryChatRepository repo;
  late FakeOpenRouterClient client;
  var ids = 0;

  ChatBloc buildBloc() => ChatBloc(
    client: client,
    repository: repo,
    apiKey: () => 'sk-test',
    idGenerator: () => 'id${ids++}',
    clock: () => DateTime.fromMillisecondsSinceEpoch(1000 + ids),
  );

  setUp(() {
    ids = 0;
    repo = InMemoryChatRepository();
    client = FakeOpenRouterClient(models: testModels);
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('streams a reply, records the serving model, and persists', () async {
    client.handlers['openrouter/free'] = (_, _) => Stream.fromIterable(const [
      ChatChunk(reasoning: 'thinking'),
      ChatChunk(content: 'Hi ', model: 'a/alpha:free'),
      ChatChunk(content: 'there', model: 'a/alpha:free'),
    ]);
    final bloc = buildBloc();

    bloc.add(
      const ChatMessageSent(text: '  Hello  ', modelId: 'openrouter/free'),
    );
    await expectLater(
      bloc.stream,
      emitsThrough(
        isA<ChatState>().having((s) => s.isGenerating, 'generating', isFalse),
      ),
    );

    final messages = bloc.state.messages;
    expect(messages.map((m) => m.content), ['Hello', 'Hi there']);
    expect(messages.last.modelId, 'a/alpha:free');
    expect(messages.last.status, MessageStatus.complete);
    expect(bloc.state.conversation!.title, 'Hello');
    expect(repo.allMessages, messages);
    expect(client.requestedMessages.single, [
      {'role': 'user', 'content': 'Hello'},
    ]);
    await bloc.close();
  });

  test('sends earlier turns as history and skips failed replies', () async {
    client.handlers['a/alpha:free'] = (_, _) =>
        Stream.error(const OpenRouterException('bad request', statusCode: 400));
    final bloc = buildBloc();

    bloc.add(const ChatMessageSent(text: 'one', modelId: 'b/beta:free'));
    await bloc.stream.firstWhere(
      (s) => !s.isGenerating && s.messages.length == 2,
    );
    bloc.add(const ChatMessageSent(text: 'two', modelId: 'a/alpha:free'));
    await bloc.stream.firstWhere(
      (s) => !s.isGenerating && s.messages.length == 4,
    );
    bloc.add(const ChatMessageSent(text: 'three', modelId: 'b/beta:free'));
    await bloc.stream.firstWhere(
      (s) => !s.isGenerating && s.messages.length == 6,
    );

    expect(client.requestedMessages.last.map((m) => m['content']), [
      'one',
      'Reply from b/beta:free',
      'two',
      'three',
    ]);
    await bloc.close();
  });

  blocTest<ChatBloc, ChatState>(
    'falls back to the next free model when the first is rate limited',
    build: () {
      client.handlers['a/alpha:free'] = (_, _) => Stream.error(
        const OpenRouterException('Provider overloaded', statusCode: 429),
      );
      return buildBloc();
    },
    act: (bloc) => bloc.add(
      const ChatMessageSent(
        text: 'Hello',
        modelId: 'a/alpha:free',
        fallbackModelIds: ['openrouter/free', 'b/beta:free'],
      ),
    ),
    wait: const Duration(milliseconds: 20),
    verify: (bloc) {
      final reply = bloc.state.messages.last;
      expect(client.requestedModels, ['a/alpha:free', 'openrouter/free']);
      expect(reply.content, 'Reply from openrouter/free');
      expect(reply.modelId, 'openrouter/free');
      expect(reply.status, MessageStatus.complete);
      expect(reply.note, contains('switched to a backup model'));
      expect(reply.note, isNot(contains('Provider overloaded')));
    },
  );

  test(
    'fallback failure explains what happened without provider details',
    () async {
      for (final model in ['a/alpha:free', 'b/beta:free']) {
        client.handlers[model] = (_, _) => Stream.error(
          const OpenRouterException(
            'Provider overloaded: upstream capacity exhausted',
            statusCode: 429,
          ),
        );
      }
      final bloc = buildBloc();

      bloc.add(
        const ChatMessageSent(
          text: 'Hello',
          modelId: 'a/alpha:free',
          fallbackModelIds: ['b/beta:free'],
        ),
      );
      await bloc.stream.firstWhere(
        (state) => !state.isGenerating && state.messages.length == 2,
      );

      final reply = bloc.state.messages.last;
      expect(reply.status, MessageStatus.error);
      expect(reply.note, contains('switched to a backup model'));
      expect(
        reply.errorText,
        "The backup model couldn't complete the reply. "
        'Try again or choose another model.',
      );
      expect(reply.errorText, isNot(contains('upstream capacity')));
      await bloc.close();
    },
  );

  blocTest<ChatBloc, ChatState>(
    'falls back on an empty response and gives up after maxFallbacks',
    build: () {
      for (final id in ['a/alpha:free', 'b/beta:free', 'openrouter/free']) {
        client.handlers[id] = (_, _) => const Stream.empty();
      }
      return ChatBloc(
        client: client,
        repository: repo,
        apiKey: () => 'k',
        maxFallbacks: 1,
      );
    },
    act: (bloc) => bloc.add(
      const ChatMessageSent(
        text: 'Hello',
        modelId: 'a/alpha:free',
        fallbackModelIds: ['b/beta:free', 'openrouter/free'],
      ),
    ),
    wait: const Duration(milliseconds: 20),
    verify: (bloc) {
      expect(client.requestedModels, ['a/alpha:free', 'b/beta:free']);
      final reply = bloc.state.messages.last;
      expect(reply.status, MessageStatus.error);
      expect(reply.errorText, contains("backup model couldn't complete"));
      expect(bloc.state.lastReplyFailed, isTrue);
    },
  );

  blocTest<ChatBloc, ChatState>(
    'does not fall back when the daily free quota is exhausted',
    build: () {
      client.handlers['a/alpha:free'] = (_, _) => Stream.error(
        const OpenRouterException(
          'Rate limit exceeded: free-models-per-day',
          statusCode: 429,
        ),
      );
      return buildBloc();
    },
    act: (bloc) => bloc.add(
      const ChatMessageSent(
        text: 'Hello',
        modelId: 'a/alpha:free',
        fallbackModelIds: ['b/beta:free'],
      ),
    ),
    wait: const Duration(milliseconds: 20),
    verify: (bloc) {
      expect(client.requestedModels, ['a/alpha:free']);
      expect(bloc.state.messages.last.errorText, contains('Daily free-model'));
    },
  );

  blocTest<ChatBloc, ChatState>(
    'does not fall back when the per-minute platform limit is hit',
    build: () {
      client.handlers['a/alpha:free'] = (_, _) => Stream.error(
        const OpenRouterException(
          'Rate limit exceeded: free-models-per-min.',
          statusCode: 429,
        ),
      );
      return buildBloc();
    },
    act: (bloc) => bloc.add(
      const ChatMessageSent(
        text: 'Hello',
        modelId: 'a/alpha:free',
        fallbackModelIds: ['b/beta:free'],
      ),
    ),
    wait: const Duration(milliseconds: 20),
    verify: (bloc) {
      expect(client.requestedModels, ['a/alpha:free']);
      expect(bloc.state.messages.last.errorText, contains('Per-minute'));
    },
  );

  blocTest<ChatBloc, ChatState>(
    'does not fall back once partial content has been shown',
    build: () {
      client.handlers['a/alpha:free'] = (_, _) async* {
        yield const ChatChunk(content: 'partial');
        throw const OpenRouterException(
          'Provider disconnected',
          statusCode: 502,
        );
      };
      return buildBloc();
    },
    act: (bloc) => bloc.add(
      const ChatMessageSent(
        text: 'Hello',
        modelId: 'a/alpha:free',
        fallbackModelIds: ['b/beta:free'],
      ),
    ),
    wait: const Duration(milliseconds: 20),
    verify: (bloc) {
      final reply = bloc.state.messages.last;
      expect(client.requestedModels, ['a/alpha:free']);
      expect(reply.content, 'partial');
      expect(reply.status, MessageStatus.error);
    },
  );

  test('stop cancels the stream and keeps partial content', () async {
    final controller = StreamController<ChatChunk>();
    client.handlers['a/alpha:free'] = (_, _) => controller.stream;
    final bloc = buildBloc();

    bloc.add(const ChatMessageSent(text: 'Hello', modelId: 'a/alpha:free'));
    await settle();
    controller.add(const ChatChunk(content: 'Part'));
    await settle();
    bloc.add(const ChatGenerationStopped());
    await settle();
    controller.add(const ChatChunk(content: ' late'));
    await settle();

    expect(controller.hasListener, isFalse);
    expect(bloc.state.isGenerating, isFalse);
    expect(bloc.state.messages.last.content, 'Part');
    expect(bloc.state.messages.last.status, MessageStatus.stopped);
    expect(repo.allMessages.last.status, MessageStatus.stopped);
    await bloc.close();
    await controller.close();
  });

  test('retry replaces the failed reply with a new one', () async {
    client.handlers['a/alpha:free'] = (_, _) =>
        Stream.error(const OpenRouterException('nope', statusCode: 400));
    final bloc = buildBloc();
    bloc.add(const ChatMessageSent(text: 'Hello', modelId: 'a/alpha:free'));
    await bloc.stream.firstWhere((s) => s.lastReplyFailed);
    final failedId = bloc.state.messages.last.id;

    bloc.add(const ChatRetryRequested(modelId: 'b/beta:free'));
    await bloc.stream.firstWhere(
      (s) =>
          !s.isGenerating &&
          s.messages.length == 2 &&
          s.messages.last.id != failedId,
    );

    expect(bloc.state.messages, hasLength(2));
    expect(bloc.state.messages.last.content, 'Reply from b/beta:free');
    expect(repo.allMessages.any((m) => m.id == failedId), isFalse);
    await bloc.close();
  });

  test('regenerate replaces a completed reply using another model', () async {
    final bloc = buildBloc();
    bloc.add(const ChatMessageSent(text: 'Hello', modelId: 'a/alpha:free'));
    await bloc.stream.firstWhere(
      (s) => !s.isGenerating && s.messages.length == 2,
    );
    expect(bloc.state.canRegenerate, isTrue);
    expect(bloc.state.lastReplyFailed, isFalse);

    bloc.add(const ChatRetryRequested(modelId: 'b/beta:free'));
    await bloc.stream.firstWhere(
      (s) =>
          !s.isGenerating &&
          s.messages.length == 2 &&
          s.messages.last.modelId == 'b/beta:free',
    );

    expect(bloc.state.messages.last.content, 'Reply from b/beta:free');
    expect(repo.allMessages, hasLength(2));
    expect(client.requestedMessages.last, [
      {'role': 'user', 'content': 'Hello'},
    ]);
    await bloc.close();
  });

  test('live data reaches the request and the saved reply', () async {
    client.handlers['a/alpha:free'] = (_, _) => Stream.fromIterable(const [
      ChatChunk(content: 'It is sunny. '),
      ChatChunk(
        sources: [WebSource(url: 'https://wttr.in/x', title: 'wttr')],
      ),
      ChatChunk(
        content: 'Source attached.',
        sources: [
          WebSource(url: 'https://wttr.in/x', title: 'wttr'),
          WebSource(url: 'https://en.wikipedia.org/wiki/X'),
        ],
      ),
    ]);
    final bloc = buildBloc();

    bloc.add(
      const ChatMessageSent(
        text: 'Weather?',
        modelId: 'a/alpha:free',
        liveData: true,
      ),
    );
    await bloc.stream.firstWhere(
      (s) => !s.isGenerating && s.messages.length == 2,
    );

    expect(client.requestedLiveData, [true]);
    final reply = bloc.state.messages.last;
    expect(reply.liveData, isTrue);
    expect(reply.content, 'It is sunny. Source attached.');
    expect(reply.sources.map((s) => s.url), [
      'https://wttr.in/x',
      'https://en.wikipedia.org/wiki/X',
    ]);
    expect(repo.allMessages.last, reply);
    await bloc.close();
  });

  test('regenerating keeps or drops live data as requested', () async {
    final bloc = buildBloc();
    bloc.add(const ChatMessageSent(text: 'Hi', modelId: 'a/alpha:free'));
    await bloc.stream.firstWhere(
      (s) => !s.isGenerating && s.messages.length == 2,
    );
    bloc.add(const ChatRetryRequested(modelId: 'b/beta:free', liveData: true));
    await bloc.stream.firstWhere(
      (s) => !s.isGenerating && s.messages.last.modelId == 'b/beta:free',
    );
    expect(client.requestedLiveData, [false, true]);
    expect(bloc.state.messages.last.liveData, isTrue);
    await bloc.close();
  });

  test('opening a saved conversation loads its messages', () async {
    final bloc = buildBloc();
    bloc.add(const ChatMessageSent(text: 'Hello', modelId: 'b/beta:free'));
    await bloc.stream.firstWhere(
      (s) => !s.isGenerating && s.messages.length == 2,
    );
    final id = bloc.state.conversation!.id;

    bloc.add(const ChatConversationOpened(null));
    await bloc.stream.firstWhere((s) => s.conversation == null);
    bloc.add(ChatConversationOpened(id));
    await bloc.stream.firstWhere((s) => s.conversation?.id == id);

    expect(bloc.state.messages.map((m) => m.content), [
      'Hello',
      'Reply from b/beta:free',
    ]);
    await bloc.close();
  });
}
