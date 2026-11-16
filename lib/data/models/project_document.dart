import 'package:equatable/equatable.dart';

enum ProjectDocumentStatus { processing, ready, unsupported, failed }

class ProjectDocument extends Equatable {
  const ProjectDocument({
    required this.id,
    required this.projectId,
    required this.name,
    required this.contentHash,
    required this.storageReference,
    required this.pageCount,
    required this.status,
    this.errorText,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String projectId;
  final String name;
  final String contentHash;
  final String storageReference;
  final int pageCount;
  final ProjectDocumentStatus status;
  final String? errorText;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toRow() => {
    'id': id,
    'project_id': projectId,
    'name': name,
    'content_hash': contentHash,
    'storage_reference': storageReference,
    'page_count': pageCount,
    'status': status.name,
    'error_text': errorText,
    'created_at': createdAt.millisecondsSinceEpoch,
    'updated_at': updatedAt.millisecondsSinceEpoch,
  };

  factory ProjectDocument.fromRow(Map<String, Object?> row) => ProjectDocument(
    id: row['id'] as String,
    projectId: row['project_id'] as String,
    name: row['name'] as String,
    contentHash: row['content_hash'] as String,
    storageReference: row['storage_reference'] as String,
    pageCount: row['page_count'] as int,
    status: ProjectDocumentStatus.values.byName(row['status'] as String),
    errorText: row['error_text'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
  );

  @override
  List<Object?> get props => [
    id,
    projectId,
    name,
    contentHash,
    storageReference,
    pageCount,
    status,
    errorText,
    createdAt,
    updatedAt,
  ];
}
