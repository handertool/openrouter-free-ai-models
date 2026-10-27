import 'dart:convert';

import 'package:equatable/equatable.dart';

import 'web_source.dart';

enum ChatRole { user, assistant }

enum MessageStatus { complete, streaming, error, stopped }

class ChatMessage extends Equatable {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.role,
    required this.content,
    required this.createdAt,
    this.modelId,
    this.status = MessageStatus.complete,
    this.errorText,
    this.note,
    this.liveData = false,
    this.sources = const [],
  });

  final String id;
  final String conversationId;
  final ChatRole role;
  final String content;
  final DateTime createdAt;
  final String? modelId;
  final MessageStatus status;
  final String? errorText;

  /// Informational text such as an automatic model fallback.
  final String? note;

  /// Whether the reply was generated with live-data tools enabled.
  final bool liveData;

  /// Pages the reply cited.
  final List<WebSource> sources;

  bool get isUser => role == ChatRole.user;

  ChatMessage copyWith({
    String? content,
    String? modelId,
    MessageStatus? status,
    String? errorText,
    String? note,
    List<WebSource>? sources,
  }) {
    return ChatMessage(
      id: id,
      conversationId: conversationId,
      role: role,
      content: content ?? this.content,
      createdAt: createdAt,
      modelId: modelId ?? this.modelId,
      status: status ?? this.status,
      errorText: errorText ?? this.errorText,
      note: note ?? this.note,
      liveData: liveData,
      sources: sources ?? this.sources,
    );
  }

  Map<String, Object?> toRow() => {
    'id': id,
    'conversation_id': conversationId,
    'role': role.name,
    'content': content,
    'created_at': createdAt.millisecondsSinceEpoch,
    'model_id': modelId,
    'status': status.name,
    'error_text': errorText,
    'note': note,
    'live_data': liveData ? 1 : 0,
    'sources': sources.isEmpty
        ? null
        : jsonEncode([for (final s in sources) s.toJson()]),
  };

  factory ChatMessage.fromRow(Map<String, Object?> row) => ChatMessage(
    id: row['id'] as String,
    conversationId: row['conversation_id'] as String,
    role: ChatRole.values.byName(row['role'] as String),
    content: row['content'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    modelId: row['model_id'] as String?,
    status: MessageStatus.values.byName(row['status'] as String),
    errorText: row['error_text'] as String?,
    note: row['note'] as String?,
    liveData: (row['live_data'] as int? ?? 0) == 1,
    sources: _decodeSources(row['sources'] as String?),
  );

  static List<WebSource> _decodeSources(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      return [
        for (final s in jsonDecode(raw) as List<dynamic>)
          WebSource.fromJson(s as Map<String, dynamic>),
      ];
    } on Object {
      return const [];
    }
  }

  @override
  List<Object?> get props => [
    id,
    conversationId,
    role,
    content,
    createdAt,
    modelId,
    status,
    errorText,
    note,
    liveData,
    sources,
  ];
}
