import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:openrouter_free_ai_models/data/models/ai_profile.dart';
import 'package:openrouter_free_ai_models/data/models/ai_model.dart';
import 'package:openrouter_free_ai_models/data/models/chat_message.dart';
import 'package:openrouter_free_ai_models/data/models/conversation.dart';
import 'package:openrouter_free_ai_models/data/models/document_passage.dart';
import 'package:openrouter_free_ai_models/data/models/key_info.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/project.dart';
import 'package:openrouter_free_ai_models/data/models/project_document.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_client.dart';
import 'package:openrouter_free_ai_models/data/pdf/pdf_text_extractor.dart';
import 'package:openrouter_free_ai_models/data/pdf/project_pdf_store.dart';
import 'package:openrouter_free_ai_models/data/rag/project_knowledge_service.dart';
import 'package:openrouter_free_ai_models/data/rag/text_embedder.dart';
import 'package:openrouter_free_ai_models/data/storage/chat_repository.dart';

class InMemoryChatRepository implements ChatRepository {
  final Map<String, Conversation> conversationsById = {};
  final List<ChatMessage> allMessages = [];
  final Map<String, String> settings = {};
  final Map<String, Project> projectsById = {};
  final Map<String, List<UserMemory>> projectMemoriesById = {};
  final Map<String, ProjectDocument> projectDocumentsById = {};
  final Map<String, List<DocumentPassage>> projectPassagesByDocumentId = {};

  @override
  Future<List<Conversation>> conversations() async =>
      conversationsById.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  @override
  Future<List<Project>> projects({AiProvider? provider}) async =>
      projectsById.values
          .where((project) => provider == null || project.provider == provider)
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  @override
  Future<Project?> project(String id) async => projectsById[id];

  @override
  Future<void> saveProject(Project project) async =>
      projectsById[project.id] = project;

  @override
  Future<void> deleteProject(String id) async {
    projectsById.remove(id);
    projectMemoriesById.remove(id);
    for (final document
        in projectDocumentsById.values
            .where((document) => document.projectId == id)
            .toList()) {
      projectDocumentsById.remove(document.id);
      projectPassagesByDocumentId.remove(document.id);
    }
    for (final conversation in conversationsById.values.toList()) {
      if (conversation.projectId == id) {
        conversationsById[conversation.id] = conversation.copyWith(
          projectId: null,
        );
      }
    }
  }

  @override
  Future<List<UserMemory>> projectMemories(String projectId) async =>
      List.unmodifiable(projectMemoriesById[projectId] ?? const []);

  @override
  Future<void> saveProjectMemory(String projectId, UserMemory memory) async {
    if (!projectsById.containsKey(projectId)) {
      throw StateError('Project not found.');
    }
    final memories = projectMemoriesById.putIfAbsent(projectId, () => []);
    final index = memories.indexWhere((item) => item.id == memory.id);
    if (index == -1) {
      memories.add(memory);
    } else {
      memories[index] = memory;
    }
  }

  @override
  Future<void> deleteProjectMemory(String projectId, String memoryId) async {
    projectMemoriesById[projectId]?.removeWhere(
      (memory) => memory.id == memoryId,
    );
  }

  @override
  Future<List<ProjectDocument>> projectDocuments(String projectId) async =>
      projectDocumentsById.values
          .where((document) => document.projectId == projectId)
          .toList();

  @override
  Future<ProjectDocument?> projectDocument(
    String projectId,
    String documentId,
  ) async {
    final document = projectDocumentsById[documentId];
    return document?.projectId == projectId ? document : null;
  }

  @override
  Future<void> saveProjectDocument(ProjectDocument document) async {
    if (!projectsById.containsKey(document.projectId)) {
      throw StateError('Project not found.');
    }
    projectDocumentsById[document.id] = document;
  }

  @override
  Future<void> deleteProjectDocument(
    String projectId,
    String documentId,
  ) async {
    if (await projectDocument(projectId, documentId) == null) return;
    projectDocumentsById.remove(documentId);
    projectPassagesByDocumentId.remove(documentId);
  }

  @override
  Future<void> replaceProjectPassages(
    String projectId,
    String documentId,
    List<DocumentPassage> passages,
  ) async {
    if (await projectDocument(projectId, documentId) == null) {
      throw StateError('Project document not found.');
    }
    projectPassagesByDocumentId[documentId] = List.of(passages);
  }

  @override
  Future<List<DocumentPassage>> projectPassages(String projectId) async => [
    for (final document in await projectDocuments(projectId))
      ...projectPassagesByDocumentId[document.id] ?? const [],
  ];

  @override
  Future<bool> hasProjectPdfConsent(String projectId) async =>
      settings['project_pdf_consent_$projectId'] == 'true';

  @override
  Future<void> setProjectPdfConsent(String projectId, bool consented) async {
    if (!projectsById.containsKey(projectId)) {
      throw StateError('Project not found.');
    }
    settings['project_pdf_consent_$projectId'] = '$consented';
  }

  @override
  Future<void> moveConversationToProject(
    String conversationId,
    String? projectId,
  ) async {
    final conversation = conversationsById[conversationId];
    if (conversation != null) {
      conversationsById[conversationId] = conversation.copyWith(
        projectId: projectId,
      );
    }
  }

  @override
  Future<Conversation?> conversation(String id) async => conversationsById[id];

  @override
  Future<List<ChatMessage>> messages(String conversationId) async =>
      allMessages.where((m) => m.conversationId == conversationId).toList();

  @override
  Future<void> saveConversation(Conversation conversation) async {
    final existing = conversationsById[conversation.id];
    conversationsById[conversation.id] = existing == null
        ? conversation
        : conversation.copyWith(projectId: existing.projectId);
  }

  @override
  Future<void> saveMessage(ChatMessage message) async {
    final i = allMessages.indexWhere((m) => m.id == message.id);
    if (i == -1) {
      allMessages.add(message);
    } else {
      allMessages[i] = message;
    }
  }

  @override
  Future<void> deleteMessage(String id) async =>
      allMessages.removeWhere((m) => m.id == id);

  @override
  Future<void> deleteConversation(String id) async {
    conversationsById.remove(id);
    allMessages.removeWhere((m) => m.conversationId == id);
  }

  @override
  Future<String?> getSetting(String key) async => settings[key];

  @override
  Future<void> setSetting(String key, String value) async =>
      settings[key] = value;
}

class FakeProjectKnowledgeService extends ProjectKnowledgeService {
  FakeProjectKnowledgeService({
    required super.repository,
    this.passages = const [],
  }) : super(
         pdfStore: _UnusedProjectPdfStore(),
         extractor: _UnusedPdfTextExtractor(),
         embedder: _FakeReadyTextEmbedder(),
       );

  List<DocumentPassage> passages;
  final ValueNotifier<bool> reducedModeNotifier = ValueNotifier(false);
  Future<ProjectDocument> Function(
    String projectId,
    String fileName,
    Uint8List bytes,
  )?
  importHandler;
  Future<void> Function(String projectId, String documentId)? removeHandler;
  Future<Uint8List?> Function(String projectId, String documentId)?
  readPdfHandler;
  int retrieveCount = 0;
  String? lastProjectId;
  String? lastQuery;
  int? lastMaxPassages;

  @override
  ValueListenable<bool> get reducedMode => reducedModeNotifier;

  @override
  Future<ProjectDocument> importPdf({
    required String projectId,
    required String fileName,
    required Uint8List bytes,
  }) {
    final handler = importHandler;
    if (handler == null) {
      throw UnsupportedError('PDF import is not configured in this fake.');
    }
    return handler(projectId, fileName, bytes);
  }

  @override
  Future<void> remove({required String projectId, required String documentId}) {
    final handler = removeHandler;
    if (handler == null) {
      throw UnsupportedError('PDF removal is not configured in this fake.');
    }
    return handler(projectId, documentId);
  }

  @override
  Future<Uint8List?> readPdf({
    required String projectId,
    required String documentId,
  }) {
    final handler = readPdfHandler;
    if (handler == null) {
      throw UnsupportedError('PDF reading is not configured in this fake.');
    }
    return handler(projectId, documentId);
  }

  @override
  Future<List<DocumentPassage>> retrieve({
    required String projectId,
    required String query,
    required int maxPassages,
  }) async {
    retrieveCount++;
    lastProjectId = projectId;
    lastQuery = query;
    lastMaxPassages = maxPassages;
    return passages.take(maxPassages).toList();
  }
}

class _UnusedProjectPdfStore implements ProjectPdfStore {
  @override
  Future<String> save({
    required String projectId,
    required String documentId,
    required Uint8List bytes,
  }) async => throw UnsupportedError('Not used by this test fake.');

  @override
  Future<Uint8List?> read(String storageReference) async => null;

  @override
  Future<void> delete(String storageReference) async {}
}

class _UnusedPdfTextExtractor implements PdfTextExtractor {
  @override
  Future<PdfExtraction> extract(Uint8List bytes) async =>
      throw UnsupportedError('Not used by this test fake.');
}

class _FakeReadyTextEmbedder implements TextEmbedder {
  final ValueNotifier<EmbeddingReadiness> _readiness = ValueNotifier(
    const EmbeddingReadiness(status: EmbeddingStatus.ready),
  );

  @override
  ValueListenable<EmbeddingReadiness> get readiness => _readiness;

  @override
  Future<int> countWordPieces(String text) async => text.split(' ').length;

  @override
  Future<List<double>> embed(String text) async => List.filled(384, 1);

  @override
  Future<void> initialize() async {}

  @override
  Future<void> close() async {}
}

typedef StreamHandler = Stream<ChatChunk> Function(
  String model,
  List<Map<String, String>> messages,
);

/// Scriptable client: each model id maps to a stream handler.
class FakeOpenRouterClient extends OpenRouterClient {
  FakeOpenRouterClient({
    this.models = const [],
    this.keyInfo = const KeyInfo(
      isFreeTier: true,
      freeRequestsLimit: 50,
      freeRequestsUsed: 3,
      freeRequestsRemaining: 47,
    ),
    Map<String, StreamHandler>? handlers,
  }) : handlers = handlers ?? {};

  List<AiModel> models;
  KeyInfo keyInfo;
  Object? modelsError;
  Object? keyError;
  final Map<String, StreamHandler> handlers;
  final List<String> requestedModels = [];
  final List<List<Map<String, String>>> requestedMessages = [];
  final List<bool> requestedLiveData = [];
  final List<String?> requestedSystemContexts = [];
  final List<int?> requestedMaxOutputTokens = [];

  @override
  Future<List<AiModel>> listFreeModels({String? apiKey}) async {
    if (modelsError != null) throw modelsError!;
    return models;
  }

  @override
  Future<KeyInfo> getKeyInfo(String apiKey) async {
    if (keyError != null) throw keyError!;
    return keyInfo;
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
    requestedModels.add(model);
    requestedSystemContexts.add(systemContext);
    requestedMaxOutputTokens.add(maxOutputTokens);
    requestedLiveData.add(liveData);
    requestedMessages.add(messages);
    final handler = handlers[model];
    if (handler == null) {
      return Stream.fromIterable([
        ChatChunk(content: 'Reply from $model', model: model),
      ]);
    }
    return handler(model, messages);
  }
}

const testModels = [
  AiModel(id: AiModel.autoRouterId, name: 'Free Models Router'),
  AiModel(id: 'a/alpha:free', name: 'Alpha (free)', contextLength: 128000),
  AiModel(id: 'b/beta:free', name: 'Beta (free)', contextLength: 1000000),
];
