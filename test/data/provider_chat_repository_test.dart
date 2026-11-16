import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/chat_message.dart';
import 'package:openrouter_free_ai_models/data/models/conversation.dart';
import 'package:openrouter_free_ai_models/data/models/document_passage.dart';
import 'package:openrouter_free_ai_models/data/models/project.dart';
import 'package:openrouter_free_ai_models/data/models/project_document.dart';
import 'package:openrouter_free_ai_models/data/storage/provider_chat_repository.dart';

import '../helpers/fakes.dart';

void main() {
  test('keeps provider conversation lists and messages separate', () async {
    final database = InMemoryChatRepository();
    final openRouter = ProviderChatRepository(
      repository: database,
      provider: AiProvider.openRouter,
    );
    final gemini = ProviderChatRepository(
      repository: database,
      provider: AiProvider.gemini,
    );
    final now = DateTime(2026, 10, 28);
    final openRouterConversation = Conversation(
      id: 'openrouter-chat',
      title: 'OpenRouter chat',
      createdAt: now,
      updatedAt: now,
    );
    final geminiConversation = Conversation(
      id: 'gemini:gemini-chat',
      title: 'Gemini chat',
      createdAt: now,
      updatedAt: now,
    );
    await openRouter.saveConversation(openRouterConversation);
    await gemini.saveConversation(geminiConversation);
    await openRouter.saveMessage(
      ChatMessage(
        id: 'openrouter-message',
        conversationId: openRouterConversation.id,
        role: ChatRole.user,
        content: 'OpenRouter only',
        createdAt: now,
      ),
    );
    await gemini.saveMessage(
      ChatMessage(
        id: 'gemini:gemini-message',
        conversationId: geminiConversation.id,
        role: ChatRole.user,
        content: 'Gemini only',
        createdAt: now,
      ),
    );

    expect((await openRouter.conversations()).map((item) => item.title), [
      'OpenRouter chat',
    ]);
    expect((await gemini.conversations()).map((item) => item.title), [
      'Gemini chat',
    ]);
    expect(
      (await openRouter.messages(openRouterConversation.id)).single.content,
      'OpenRouter only',
    );
    expect(
      (await gemini.messages(geminiConversation.id)).single.content,
      'Gemini only',
    );
    expect(await openRouter.conversation(geminiConversation.id), isNull);
    expect(await gemini.conversation(openRouterConversation.id), isNull);

    await gemini.deleteMessage('openrouter-message');
    expect(database.allMessages, hasLength(2));
  });

  test(
    'namespaces provider settings without changing legacy OpenRouter keys',
    () async {
      final database = InMemoryChatRepository();
      final openRouter = ProviderChatRepository(
        repository: database,
        provider: AiProvider.openRouter,
      );
      final gemini = ProviderChatRepository(
        repository: database,
        provider: AiProvider.gemini,
      );

      await openRouter.setSetting('selected_model', 'openrouter/free');
      await gemini.setSetting('selected_model', 'gemini-3.8-flash');

      expect(await openRouter.getSetting('selected_model'), 'openrouter/free');
      expect(await gemini.getSetting('selected_model'), 'gemini-3.8-flash');
      expect(database.settings['selected_model'], 'openrouter/free');
      expect(database.settings['gemini_selected_model'], 'gemini-3.8-flash');
    },
  );

  test('isolates Groq conversations and settings', () async {
    final database = InMemoryChatRepository();
    final openRouter = ProviderChatRepository(
      repository: database,
      provider: AiProvider.openRouter,
    );
    final groq = ProviderChatRepository(
      repository: database,
      provider: AiProvider.groq,
    );
    final now = DateTime(2026, 10, 28);
    final conversation = Conversation(
      id: 'groq:groq-chat',
      title: 'Groq chat',
      createdAt: now,
      updatedAt: now,
    );

    await groq.saveConversation(conversation);
    await groq.setSetting('selected_model', 'llama-3.3-70b-versatile');

    expect((await groq.conversations()).single.title, 'Groq chat');
    expect(await openRouter.conversations(), isEmpty);
    expect(await groq.getSetting('selected_model'), 'llama-3.3-70b-versatile');
    expect(database.settings['groq_selected_model'], 'llama-3.3-70b-versatile');
  });

  test('isolates project documents and passages by provider', () async {
    final database = InMemoryChatRepository();
    final openRouter = ProviderChatRepository(
      repository: database,
      provider: AiProvider.openRouter,
    );
    final gemini = ProviderChatRepository(
      repository: database,
      provider: AiProvider.gemini,
    );
    final now = DateTime(2026, 10, 28);
    await openRouter.saveProject(
      Project(
        id: 'openrouter-project',
        name: 'OpenRouter project',
        provider: AiProvider.openRouter,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await gemini.saveProject(
      Project(
        id: 'gemini-project',
        name: 'Gemini project',
        provider: AiProvider.gemini,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final document = ProjectDocument(
      id: 'paper',
      projectId: 'openrouter-project',
      name: 'paper.pdf',
      contentHash: 'sha256',
      storageReference: 'local://paper',
      pageCount: 1,
      status: ProjectDocumentStatus.ready,
      createdAt: now,
      updatedAt: now,
    );
    await openRouter.saveProjectDocument(document);
    await openRouter.replaceProjectPassages('openrouter-project', 'paper', [
      const DocumentPassage(
        id: 'passage',
        documentId: 'paper',
        pageNumber: 1,
        ordinal: 0,
        text: 'OpenRouter project evidence',
      ),
    ]);

    expect(await openRouter.projectDocuments('openrouter-project'), [document]);
    expect(await gemini.projectDocuments('openrouter-project'), isEmpty);
    expect(await gemini.projectPassages('openrouter-project'), isEmpty);
    await expectLater(gemini.saveProjectDocument(document), throwsStateError);
    await expectLater(
      gemini.replaceProjectPassages('openrouter-project', 'paper', const []),
      throwsStateError,
    );
    expect(await openRouter.projectDocuments('openrouter-project'), [document]);
  });
}
