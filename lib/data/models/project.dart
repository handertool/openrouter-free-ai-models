import 'package:equatable/equatable.dart';

import 'ai_provider.dart';

class Project extends Equatable {
  const Project({
    required this.id,
    required this.name,
    required this.provider,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final AiProvider provider;
  final DateTime createdAt;
  final DateTime updatedAt;

  Project copyWith({String? name, DateTime? updatedAt}) => Project(
    id: id,
    name: name ?? this.name,
    provider: provider,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, Object?> toRow() => {
    'id': id,
    'name': name,
    'provider': provider.name,
    'created_at': createdAt.millisecondsSinceEpoch,
    'updated_at': updatedAt.millisecondsSinceEpoch,
  };

  factory Project.fromRow(Map<String, Object?> row) => Project(
    id: row['id'] as String,
    name: row['name'] as String,
    provider: AiProvider.values.byName(row['provider'] as String),
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
  );

  @override
  List<Object?> get props => [id, name, provider, createdAt, updatedAt];
}
