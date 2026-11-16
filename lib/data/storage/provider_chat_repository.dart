import '../models/ai_profile.dart';
import '../models/ai_provider.dart';
import '../models/chat_message.dart';
import '../models/conversation.dart';
import '../models/document_passage.dart';
import '../models/project.dart';
import '../models/project_document.dart';
import 'chat_repository.dart';

class ProviderChatRepository implements ChatRepository {
  ProviderChatRepository({required this.repository, required this.provider});

  static const _geminiIdPrefix = 'gemini:';
  static const _groqIdPrefix = 'groq:';
  static const _nvidiaIdPrefix = 'nvidia:';

  final ChatRepository repository;
  final AiProvider provider;

  bool _owns(String id) => switch (provider) {
    AiProvider.openRouter =>
      !id.startsWith(_geminiIdPrefix) &&
          !id.startsWith(_groqIdPrefix) &&
          !id.startsWith(_nvidiaIdPrefix),
    AiProvider.gemini => id.startsWith(_geminiIdPrefix),
    AiProvider.groq => id.startsWith(_groqIdPrefix),
    AiProvider.nvidia => id.startsWith(_nvidiaIdPrefix),
  };

  String _settingKey(String key) => switch (provider) {
    AiProvider.openRouter => key,
    AiProvider.gemini => 'gemini_$key',
    AiProvider.groq => 'groq_$key',
    AiProvider.nvidia => 'nvidia_$key',
  };

  @override
  Future<List<Project>> projects({AiProvider? provider}) =>
      repository.projects(provider: this.provider);

  @override
  Future<Project?> project(String id) async {
    final value = await repository.project(id);
    return value?.provider == provider ? value : null;
  }

  @override
  Future<void> saveProject(Project project) async {
    if (project.provider != provider) {
      throw StateError('Project does not belong to $provider.');
    }
    final existing = await repository.project(project.id);
    if (existing != null && existing.provider != provider) {
      throw StateError('Project ID is already owned by another provider.');
    }
    await repository.saveProject(project);
  }

  @override
  Future<void> deleteProject(String id) async {
    if (await project(id) == null) return;
    await repository.deleteProject(id);
  }

  @override
  Future<List<UserMemory>> projectMemories(String projectId) async {
    if (await project(projectId) == null) return const [];
    return repository.projectMemories(projectId);
  }

  @override
  Future<void> saveProjectMemory(String projectId, UserMemory memory) async {
    if (await project(projectId) == null) {
      throw StateError('Project does not belong to $provider.');
    }
    await repository.saveProjectMemory(projectId, memory);
  }

  @override
  Future<void> deleteProjectMemory(String projectId, String memoryId) async {
    if (await project(projectId) == null) return;
    await repository.deleteProjectMemory(projectId, memoryId);
  }

  @override
  Future<List<ProjectDocument>> projectDocuments(String projectId) async {
    if (await project(projectId) == null) return const [];
    return repository.projectDocuments(projectId);
  }

  @override
  Future<ProjectDocument?> projectDocument(
    String projectId,
    String documentId,
  ) async {
    if (await project(projectId) == null) return null;
    return repository.projectDocument(projectId, documentId);
  }

  @override
  Future<void> saveProjectDocument(ProjectDocument document) async {
    if (await project(document.projectId) == null) {
      throw StateError('Project does not belong to $provider.');
    }
    await repository.saveProjectDocument(document);
  }

  @override
  Future<void> deleteProjectDocument(
    String projectId,
    String documentId,
  ) async {
    if (await project(projectId) == null) return;
    await repository.deleteProjectDocument(projectId, documentId);
  }

  @override
  Future<void> replaceProjectPassages(
    String projectId,
    String documentId,
    List<DocumentPassage> passages,
  ) async {
    if (await project(projectId) == null) {
      throw StateError('Project does not belong to $provider.');
    }
    await repository.replaceProjectPassages(projectId, documentId, passages);
  }

  @override
  Future<List<DocumentPassage>> projectPassages(String projectId) async {
    if (await project(projectId) == null) return const [];
    return repository.projectPassages(projectId);
  }

  @override
  Future<bool> hasProjectPdfConsent(String projectId) async {
    if (await project(projectId) == null) return false;
    return repository.hasProjectPdfConsent(projectId);
  }

  @override
  Future<void> setProjectPdfConsent(String projectId, bool consented) async {
    if (await project(projectId) == null) {
      throw StateError('Project does not belong to $provider.');
    }
    await repository.setProjectPdfConsent(projectId, consented);
  }

  @override
  Future<void> moveConversationToProject(
    String conversationId,
    String? projectId,
  ) async {
    if (!_owns(conversationId)) {
      throw StateError('Conversation does not belong to $provider.');
    }
    if (projectId != null && await project(projectId) == null) {
      throw StateError('Project does not belong to $provider.');
    }
    await repository.moveConversationToProject(conversationId, projectId);
  }

  @override
  Future<List<Conversation>> conversations() async => [
    for (final item in await repository.conversations())
      if (_owns(item.id)) item,
  ];

  @override
  Future<Conversation?> conversation(String id) =>
      _owns(id) ? repository.conversation(id) : Future.value(null);

  @override
  Future<List<ChatMessage>> messages(String conversationId) =>
      _owns(conversationId)
      ? repository.messages(conversationId)
      : Future.value(const []);

  @override
  Future<void> saveConversation(Conversation conversation) async {
    if (!_owns(conversation.id)) {
      throw StateError('Conversation does not belong to $provider.');
    }
    if (conversation.projectId != null &&
        await repository.conversation(conversation.id) == null &&
        await project(conversation.projectId!) == null) {
      throw StateError('Project does not belong to $provider.');
    }
    await repository.saveConversation(conversation);
  }

  @override
  Future<void> saveMessage(ChatMessage message) {
    if (!_owns(message.conversationId)) {
      throw StateError('Message does not belong to $provider.');
    }
    return repository.saveMessage(message);
  }

  @override
  Future<void> deleteMessage(String id) =>
      _owns(id) ? repository.deleteMessage(id) : Future.value();

  @override
  Future<void> deleteConversation(String id) =>
      _owns(id) ? repository.deleteConversation(id) : Future.value();

  @override
  Future<String?> getSetting(String key) =>
      repository.getSetting(_settingKey(key));

  @override
  Future<void> setSetting(String key, String value) =>
      repository.setSetting(_settingKey(key), value);
}
