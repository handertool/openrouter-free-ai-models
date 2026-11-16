import 'dart:typed_data';

import 'package:equatable/equatable.dart';

class DocumentPassage extends Equatable {
  const DocumentPassage({
    required this.id,
    required this.documentId,
    required this.pageNumber,
    required this.ordinal,
    required this.text,
    this.embeddingBytes,
    this.embeddingVersion,
  });

  final String id;
  final String documentId;
  final int pageNumber;
  final int ordinal;
  final String text;
  final Uint8List? embeddingBytes;
  final String? embeddingVersion;

  Map<String, Object?> toRow() => {
    'id': id,
    'document_id': documentId,
    'page_number': pageNumber,
    'ordinal': ordinal,
    'text': text,
    'embedding_bytes': embeddingBytes,
    'embedding_version': embeddingVersion,
  };

  factory DocumentPassage.fromRow(Map<String, Object?> row) => DocumentPassage(
    id: row['id'] as String,
    documentId: row['document_id'] as String,
    pageNumber: row['page_number'] as int,
    ordinal: row['ordinal'] as int,
    text: row['text'] as String,
    embeddingBytes: row['embedding_bytes'] as Uint8List?,
    embeddingVersion: row['embedding_version'] as String?,
  );

  @override
  List<Object?> get props => [
    id,
    documentId,
    pageNumber,
    ordinal,
    text,
    embeddingBytes,
    embeddingVersion,
  ];
}
