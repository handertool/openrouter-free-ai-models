import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:openrouter_free_ai_models/data/storage/chat_repository.dart';
import 'package:openrouter_free_ai_models/logic/chat/chat_bloc.dart';

import '../helpers/fakes.dart';

/// End-to-end: chat bloc + the real SQLite repository, as used by the app.
void main() {
  late SqfliteChatRepository repo;
  late FakeOpenRouterClient client;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    repo = await SqfliteChatRepository.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    client = FakeOpenRouterClient(models: testModels);
  });

  tearDown(() => repo.close());

  Future<void> send(ChatBloc bloc, String text) async {
    final before = bloc.state.messages.length;
    bloc.add(ChatMessageSent(text: text, modelId: 'a/alpha:free'));
    await bloc.stream.firstWhere(
      (s) => !s.isGenerating && s.messages.length == before + 2,
    );
  }

  test('switching chats keeps each chat\'s full history', () async {
    final bloc = ChatBloc(client: client, repository: repo, apiKey: () => 'k');

    await send(bloc, 'First question in A');
    await send(bloc, 'Second question in A');
    final chatA = bloc.state.conversation!.id;

    bloc.add(const ChatConversationOpened(null));
    await bloc.stream.firstWhere((s) => s.conversation == null);
    await send(bloc, 'Only question in B');
    final chatB = bloc.state.conversation!.id;

    bloc.add(ChatConversationOpened(chatA));
    await bloc.stream.firstWhere((s) => s.conversation?.id == chatA);
    expect(bloc.state.messages.map((m) => m.content), [
      'First question in A',
      'Reply from a/alpha:free',
      'Second question in A',
      'Reply from a/alpha:free',
    ]);

    bloc.add(ChatConversationOpened(chatB));
    await bloc.stream.firstWhere((s) => s.conversation?.id == chatB);
    expect(bloc.state.messages.map((m) => m.content), [
      'Only question in B',
      'Reply from a/alpha:free',
    ]);

    // Survives an app restart (a fresh bloc over the same database).
    await bloc.close();
    final restarted = ChatBloc(
      client: client,
      repository: repo,
      apiKey: () => 'k',
    );
    restarted.add(ChatConversationOpened(chatA));
    await restarted.stream.firstWhere((s) => s.conversation?.id == chatA);
    expect(restarted.state.messages, hasLength(4));
    await restarted.close();
  });
}
