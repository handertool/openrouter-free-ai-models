import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../data/models/chat_message.dart';
import '../../data/models/conversation.dart';
import '../../data/openrouter/openrouter_client.dart';
import '../../data/openrouter/openrouter_exception.dart';
import '../../data/storage/chat_repository.dart';

sealed class ChatEvent {
  const ChatEvent();
}

/// Opens a saved conversation, or starts a blank one when [id] is null.
final class ChatConversationOpened extends ChatEvent {
  const ChatConversationOpened(this.id);
  final String? id;
}

final class ChatMessageSent extends ChatEvent {
  const ChatMessageSent({
    required this.text,
    required this.modelId,
    this.fallbackModelIds = const [],
    this.liveData = false,
  });
  final String text;
  final String modelId;
  final List<String> fallbackModelIds;

  /// Give the model free live-data tools (date/time, reading web pages).
  final bool liveData;
}

/// Replaces the last assistant reply with a fresh one, optionally from a
/// different model.
final class ChatRetryRequested extends ChatEvent {
  const ChatRetryRequested({
    required this.modelId,
    this.fallbackModelIds = const [],
    this.liveData = false,
  });
  final String modelId;
  final List<String> fallbackModelIds;
  final bool liveData;
}

final class ChatGenerationStopped extends ChatEvent {
  const ChatGenerationStopped();
}

final class _ChunkReceived extends ChatEvent {
  const _ChunkReceived(this.attempt, this.chunk);
  final int attempt;
  final ChatChunk chunk;
}

final class _StreamFailed extends ChatEvent {
  const _StreamFailed(this.attempt, this.error);
  final int attempt;
  final Object error;
}

final class _StreamCompleted extends ChatEvent {
  const _StreamCompleted(this.attempt);
  final int attempt;
}

class ChatState extends Equatable {
  const ChatState({
    this.conversation,
    this.messages = const [],
    this.isGenerating = false,
  });

  final Conversation? conversation;
  final List<ChatMessage> messages;
  final bool isGenerating;

  bool get canRegenerate =>
      !isGenerating && messages.isNotEmpty && !messages.last.isUser;

  bool get lastReplyFailed =>
      canRegenerate &&
      (messages.last.status == MessageStatus.error ||
          messages.last.status == MessageStatus.stopped);

  ChatState copyWith({
    Conversation? conversation,
    List<ChatMessage>? messages,
    bool? isGenerating,
  }) => ChatState(
    conversation: conversation ?? this.conversation,
    messages: messages ?? this.messages,
    isGenerating: isGenerating ?? this.isGenerating,
  );

  @override
  List<Object?> get props => [conversation, messages, isGenerating];
}

class ChatBloc extends Bloc<ChatEvent, ChatState> {
  ChatBloc({
    required this._client,
    required this._repository,
    required this._apiKey,
    this.idPrefix = '',
    this.maxFallbacks = 3,
    DateTime Function()? clock,
    String Function()? idGenerator,
  }) : _clock = clock ?? DateTime.now,
       _newId = idGenerator ?? const Uuid().v4,
       super(const ChatState()) {
    on<ChatConversationOpened>(_onOpened);
    on<ChatMessageSent>(_onSent);
    on<ChatRetryRequested>(_onRetry);
    on<ChatGenerationStopped>(_onStopped);
    on<_ChunkReceived>(_onChunk);
    on<_StreamFailed>(_onFailed);
    on<_StreamCompleted>(_onCompleted);
  }

  static const _activeConversationKey = 'active_conversation_id';

  /// Maximum number of alternative models tried automatically per reply.
  final int maxFallbacks;
  final String idPrefix;

  final ChatClient _client;
  final ChatRepository _repository;

  /// Returns the current API key; read per request so key changes apply.
  final String Function() _apiKey;
  final DateTime Function() _clock;
  final String Function() _newId;

  StreamSubscription<ChatChunk>? _subscription;
  // Incremented per stream so late events from a cancelled stream are ignored.
  int _attempt = 0;
  List<String> _pendingFallbacks = const [];
  bool _liveData = false;
  bool _receivedContent = false;
  bool _sending = false;

  String _createId() => '$idPrefix${_newId()}';

  Future<void> restoreLastConversation() async {
    final id = await _repository.getSetting(_activeConversationKey);
    if (id != null && id.isNotEmpty && !isClosed) {
      add(ChatConversationOpened(id));
    }
  }

  Future<void> _onOpened(
    ChatConversationOpened event,
    Emitter<ChatState> emit,
  ) async {
    await _cancelStream();
    if (state.isGenerating) await _finalizeLast(emit, MessageStatus.stopped);
    if (event.id == null) {
      await _repository.setSetting(_activeConversationKey, '');
      emit(const ChatState());
      return;
    }
    final conversation = await _repository.conversation(event.id!);
    if (conversation == null) {
      await _repository.setSetting(_activeConversationKey, '');
      emit(const ChatState());
      return;
    }
    await _repository.setSetting(_activeConversationKey, conversation.id);
    emit(
      ChatState(
        conversation: conversation,
        messages: await _repository.messages(conversation.id),
      ),
    );
  }

  Future<void> _onSent(ChatMessageSent event, Emitter<ChatState> emit) async {
    final text = event.text.trim();
    if (text.isEmpty || state.isGenerating || _sending) return;
    _sending = true;
    try {
      await _send(text, event, emit);
    } finally {
      _sending = false;
    }
  }

  Future<void> _send(
    String text,
    ChatMessageSent event,
    Emitter<ChatState> emit,
  ) async {
    final now = _clock();
    final conversation =
        state.conversation?.copyWith(updatedAt: now) ??
        Conversation(
          id: _createId(),
          title: _titleFrom(text),
          createdAt: now,
          updatedAt: now,
        );
    await _repository.saveConversation(conversation);
    await _repository.setSetting(_activeConversationKey, conversation.id);

    final userMessage = ChatMessage(
      id: _createId(),
      conversationId: conversation.id,
      role: ChatRole.user,
      content: text,
      createdAt: now,
    );
    await _repository.saveMessage(userMessage);
    emit(
      state.copyWith(
        conversation: conversation,
        messages: [...state.messages, userMessage],
      ),
    );
    await _beginReply(
      emit,
      event.modelId,
      event.fallbackModelIds,
      liveData: event.liveData,
    );
  }

  Future<void> _onRetry(
    ChatRetryRequested event,
    Emitter<ChatState> emit,
  ) async {
    if (!state.canRegenerate) return;
    final failed = state.messages.last;
    await _repository.deleteMessage(failed.id);
    emit(
      state.copyWith(
        messages: state.messages.sublist(0, state.messages.length - 1),
      ),
    );
    await _beginReply(
      emit,
      event.modelId,
      event.fallbackModelIds,
      liveData: event.liveData,
    );
  }

  Future<void> _beginReply(
    Emitter<ChatState> emit,
    String modelId,
    List<String> fallbacks, {
    required bool liveData,
  }) async {
    _liveData = liveData;
    final conversation = state.conversation!;
    final reply = ChatMessage(
      id: _createId(),
      conversationId: conversation.id,
      role: ChatRole.assistant,
      content: '',
      createdAt: _clock(),
      modelId: modelId,
      status: MessageStatus.streaming,
      liveData: liveData,
    );
    _pendingFallbacks = fallbacks
        .where((id) => id != modelId)
        .take(maxFallbacks)
        .toList();
    emit(
      state.copyWith(messages: [...state.messages, reply], isGenerating: true),
    );
    _startStream(modelId);
  }

  void _startStream(String modelId) {
    final attempt = ++_attempt;
    _receivedContent = false;
    final history = [
      for (final m in state.messages)
        if (m.status == MessageStatus.complete && m.content.isNotEmpty)
          {'role': m.role.name, 'content': m.content},
    ];
    _subscription = _client
        .streamChat(
          apiKey: _apiKey(),
          model: modelId,
          messages: history,
          liveData: _liveData,
        )
        .listen(
          (chunk) => add(_ChunkReceived(attempt, chunk)),
          onError: (Object e) => add(_StreamFailed(attempt, e)),
          onDone: () => add(_StreamCompleted(attempt)),
          cancelOnError: true,
        );
  }

  void _onChunk(_ChunkReceived event, Emitter<ChatState> emit) {
    if (event.attempt != _attempt || !state.isGenerating) return;
    final chunk = event.chunk;
    if (chunk.content.isNotEmpty) _receivedContent = true;
    final last = state.messages.last;
    final known = {for (final s in last.sources) s.url};
    final newSources = [
      for (final s in chunk.sources)
        if (known.add(s.url)) s,
    ];
    _replaceLast(
      emit,
      last.copyWith(
        content: last.content + chunk.content,
        modelId: chunk.model,
        sources: newSources.isEmpty ? null : [...last.sources, ...newSources],
      ),
    );
  }

  Future<void> _onFailed(_StreamFailed event, Emitter<ChatState> emit) async {
    if (event.attempt != _attempt || !state.isGenerating) return;
    _subscription = null;
    final error = event.error is OpenRouterException
        ? event.error as OpenRouterException
        : OpenRouterException.network('${event.error}');
    await _handleFailure(emit, error);
  }

  Future<void> _onCompleted(
    _StreamCompleted event,
    Emitter<ChatState> emit,
  ) async {
    if (event.attempt != _attempt || !state.isGenerating) return;
    _subscription = null;
    if (!_receivedContent) {
      await _handleFailure(
        emit,
        const OpenRouterException(
          'The model returned an empty response.',
          statusCode: 502,
        ),
      );
      return;
    }
    await _finalizeLast(emit, MessageStatus.complete);
  }

  Future<void> _handleFailure(
    Emitter<ChatState> emit,
    OpenRouterException error,
  ) async {
    final last = state.messages.last;
    if (!_receivedContent &&
        error.allowsModelFallback &&
        _pendingFallbacks.isNotEmpty) {
      final next = _pendingFallbacks.first;
      _pendingFallbacks = _pendingFallbacks.sublist(1);
      _replaceLast(
        emit,
        ChatMessage(
          id: last.id,
          conversationId: last.conversationId,
          role: last.role,
          content: '',
          createdAt: last.createdAt,
          modelId: next,
          status: MessageStatus.streaming,
          note: _fallbackNote(error),
          liveData: last.liveData,
        ),
      );
      _startStream(next);
      return;
    }
    final errorText = last.note == null
        ? error.friendlyMessage
        : _fallbackFailureMessage(error);
    _replaceLast(emit, last.copyWith(errorText: errorText));
    await _finalizeLast(emit, MessageStatus.error);
  }

  static String _fallbackNote(OpenRouterException error) {
    final reason = switch (error.statusCode) {
      404 => 'The selected model is unavailable',
      408 => 'The selected model took too long to respond',
      429 => 'The selected model is busy',
      final code? when code >= 500 =>
        'The selected model had a temporary issue',
      _ => 'The selected model could not respond',
    };
    return '$reason, so we switched to a backup model.';
  }

  static String _fallbackFailureMessage(OpenRouterException error) {
    if (error.isUnauthorized ||
        error.isDailyQuotaExhausted ||
        error.isMinuteRateLimit) {
      return error.friendlyMessage;
    }
    if (error.isNetwork) {
      return 'The connection was lost while trying a backup model. '
          'Check your internet connection and try again.';
    }
    return "The backup model couldn't complete the reply. "
        'Try again or choose another model.';
  }

  Future<void> _onStopped(
    ChatGenerationStopped event,
    Emitter<ChatState> emit,
  ) async {
    if (!state.isGenerating) return;
    await _cancelStream();
    await _finalizeLast(emit, MessageStatus.stopped);
  }

  Future<void> _finalizeLast(
    Emitter<ChatState> emit,
    MessageStatus status,
  ) async {
    _attempt++;
    final finished = state.messages.last.copyWith(status: status);
    final conversation = state.conversation!.copyWith(updatedAt: _clock());
    emit(
      state.copyWith(
        conversation: conversation,
        messages: [
          ...state.messages.sublist(0, state.messages.length - 1),
          finished,
        ],
        isGenerating: false,
      ),
    );
    await _repository.saveMessage(finished);
    await _repository.saveConversation(conversation);
  }

  void _replaceLast(Emitter<ChatState> emit, ChatMessage message) {
    emit(
      state.copyWith(
        messages: [
          ...state.messages.sublist(0, state.messages.length - 1),
          message,
        ],
      ),
    );
  }

  Future<void> _cancelStream() async {
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
  }

  static String _titleFrom(String text) {
    final singleLine = text.replaceAll(RegExp(r'\s+'), ' ');
    return singleLine.length <= 40
        ? singleLine
        : '${singleLine.substring(0, 40)}…';
  }

  @override
  Future<void> close() async {
    await _cancelStream();
    return super.close();
  }
}
