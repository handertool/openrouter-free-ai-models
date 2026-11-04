import '../models/ai_provider.dart';
import '../models/chat_message.dart';
import '../models/conversation.dart';
import 'chat_repository.dart';

class ProviderChatRepository implements ChatRepository {
  ProviderChatRepository({required this.repository, required this.provider});

  static const _geminiIdPrefix = 'gemini:';
  static const _groqIdPrefix = 'groq:';

  final ChatRepository repository;
  final AiProvider provider;

  bool _owns(String id) => switch (provider) {
    AiProvider.openRouter =>
      !id.startsWith(_geminiIdPrefix) && !id.startsWith(_groqIdPrefix),
    AiProvider.gemini => id.startsWith(_geminiIdPrefix),
    AiProvider.groq => id.startsWith(_groqIdPrefix),
  };

  String _settingKey(String key) => switch (provider) {
    AiProvider.openRouter => key,
    AiProvider.gemini => 'gemini_$key',
    AiProvider.groq => 'groq_$key',
  };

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
  Future<void> saveConversation(Conversation conversation) {
    if (!_owns(conversation.id)) {
      throw StateError('Conversation does not belong to $provider.');
    }
    return repository.saveConversation(conversation);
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
