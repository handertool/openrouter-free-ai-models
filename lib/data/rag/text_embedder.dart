import 'package:flutter/foundation.dart';

enum EmbeddingStatus { loading, ready, unavailable }

class EmbeddingReadiness {
  const EmbeddingReadiness({required this.status, this.error});

  final EmbeddingStatus status;
  final String? error;
}

abstract interface class TextEmbedder {
  ValueListenable<EmbeddingReadiness> get readiness;

  Future<int> countWordPieces(String text);

  Future<List<double>> embed(String text);

  Future<void> initialize();

  Future<void> close();
}
