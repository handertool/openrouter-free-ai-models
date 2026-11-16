import 'package:equatable/equatable.dart';

const _unchangedProject = Object();

class Conversation extends Equatable {
  const Conversation({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    this.projectId,
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? projectId;

  Conversation copyWith({
    String? title,
    DateTime? updatedAt,
    Object? projectId = _unchangedProject,
  }) => Conversation(
    id: id,
    title: title ?? this.title,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    projectId: identical(projectId, _unchangedProject)
        ? this.projectId
        : projectId as String?,
  );

  Map<String, Object?> toRow() => {
    'id': id,
    'title': title,
    'created_at': createdAt.millisecondsSinceEpoch,
    'updated_at': updatedAt.millisecondsSinceEpoch,
    'project_id': projectId,
  };

  factory Conversation.fromRow(Map<String, Object?> row) => Conversation(
    id: row['id'] as String,
    title: row['title'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
    projectId: row['project_id'] as String?,
  );

  @override
  List<Object?> get props => [id, title, createdAt, updatedAt, projectId];
}
