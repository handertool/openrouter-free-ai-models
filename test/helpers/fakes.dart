import 'dart:async';

import 'package:openrouter_free_ai_models/data/models/ai_model.dart';
import 'package:openrouter_free_ai_models/data/models/chat_message.dart';
import 'package:openrouter_free_ai_models/data/models/conversation.dart';
import 'package:openrouter_free_ai_models/data/models/key_info.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_client.dart';
import 'package:openrouter_free_ai_models/data/storage/chat_repository.dart';

class InMemoryChatRepository implements ChatRepository {
  final Map<String, Conversation> conversationsById = {};
  final List<ChatMessage> allMessages = [];
  final Map<String, String> settings = {};

  @override
  Future<List<Conversation>> conversations() async =>
      conversationsById.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  @override
  Future<Conversation?> conversation(String id) async => conversationsById[id];

  @override
  Future<List<ChatMessage>> messages(String conversationId) async =>
      allMessages.where((m) => m.conversationId == conversationId).toList();

  @override
  Future<void> saveConversation(Conversation conversation) async =>
      conversationsById[conversation.id] = conversation;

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
  }) {
    requestedModels.add(model);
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
