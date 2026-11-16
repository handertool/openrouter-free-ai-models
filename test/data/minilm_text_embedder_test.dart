import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/rag/minilm_text_embedder.dart';
import 'package:openrouter_free_ai_models/data/rag/text_embedder.dart';

void main() {
  test('returns a 384-dimensional vector and reports ready', () async {
    final embedder = MiniLmTextEmbedder(runtime: _FakeMiniLmRuntime());

    await embedder.initialize();
    final vector = await embedder.embed('plants use sunlight');

    expect(vector, hasLength(384));
    expect(await embedder.countWordPieces('plants use sunlight'), 5);
    expect(embedder.readiness.value.status, EmbeddingStatus.ready);
  });

  test(
    'pins the model and tokenizer to the approved Hugging Face revision',
    () {
      expect(
        MiniLmTextEmbedder.modelRevision,
        '1110a243fdf4706b3f48f1d95db1a4f5529b4d41',
      );
      expect(
        MiniLmTextEmbedder.modelUrl,
        contains('/resolve/${MiniLmTextEmbedder.modelRevision}/'),
      );
      expect(
        MiniLmTextEmbedder.tokenizerUrl,
        contains('/resolve/${MiniLmTextEmbedder.modelRevision}/'),
      );
    },
  );

  test('shares one initialization among concurrent callers', () async {
    final gate = Completer<void>();
    final runtime = _FakeMiniLmRuntime(backendGate: gate.future);
    final embedder = MiniLmTextEmbedder(runtime: runtime);

    final initializations = [
      embedder.initialize(),
      embedder.initialize(),
      embedder.initialize(),
    ];

    expect(runtime.backendInitializationCount, 1);
    gate.complete();
    await Future.wait(initializations);

    expect(runtime.installCount, 1);
    expect(runtime.loadCount, 1);
    expect(embedder.readiness.value.status, EmbeddingStatus.ready);
  });

  test('reports model download failure as unavailable readiness', () async {
    final embedder = MiniLmTextEmbedder(
      runtime: _FakeMiniLmRuntime(installError: StateError('download failed')),
    );

    await embedder.initialize();

    expect(embedder.readiness.value.status, EmbeddingStatus.unavailable);
    expect(embedder.readiness.value.error, contains('download failed'));
  });

  test('reports model load failure as unavailable readiness', () async {
    final embedder = MiniLmTextEmbedder(
      runtime: _FakeMiniLmRuntime(loadError: StateError('model load failed')),
    );

    await embedder.initialize();

    expect(embedder.readiness.value.status, EmbeddingStatus.unavailable);
    expect(embedder.readiness.value.error, contains('model load failed'));
  });

  test(
    'reports inference failure and rejects invalid output dimensions',
    () async {
      final runtime = _FakeMiniLmRuntime(
        inferenceError: StateError('inference failed'),
      );
      final embedder = MiniLmTextEmbedder(runtime: runtime);
      await embedder.initialize();

      await expectLater(embedder.embed('a query'), throwsA(isA<StateError>()));
      expect(embedder.readiness.value.status, EmbeddingStatus.unavailable);
      expect(embedder.readiness.value.error, contains('inference failed'));

      final invalid = MiniLmTextEmbedder(
        runtime: _FakeMiniLmRuntime(vector: List.filled(3, 0)),
      );
      await invalid.initialize();
      expect(invalid.readiness.value.status, EmbeddingStatus.ready);
      await expectLater(invalid.embed('a query'), throwsStateError);
      expect(invalid.readiness.value.status, EmbeddingStatus.unavailable);

      final invalidModel = MiniLmTextEmbedder(
        runtime: _FakeMiniLmRuntime(modelDimension: 3),
      );
      await invalidModel.initialize();
      expect(invalidModel.readiness.value.status, EmbeddingStatus.unavailable);
    },
  );
}

class _FakeMiniLmRuntime implements MiniLmRuntime {
  _FakeMiniLmRuntime({
    this.backendGate,
    this.installError,
    this.loadError,
    this.inferenceError,
    this.modelDimension = 384,
    List<double>? vector,
  }) : vector = vector ?? List.filled(384, 0);

  final Future<void>? backendGate;
  final Object? installError;
  final Object? loadError;
  final Object? inferenceError;
  final int modelDimension;
  final List<double> vector;

  int backendInitializationCount = 0;
  int installCount = 0;
  int loadCount = 0;

  @override
  int get dimension => modelDimension;

  @override
  Future<void> initializeBackend() async {
    backendInitializationCount++;
    await backendGate;
  }

  @override
  Future<void> installModel() async {
    installCount++;
    if (installError case final error?) throw error;
  }

  @override
  Future<void> loadModel() async {
    loadCount++;
    if (loadError case final error?) throw error;
  }

  @override
  Future<int> countWordPieces(String text) async => text.split(' ').length + 2;

  @override
  Future<List<double>> embed(String text) async {
    if (inferenceError case final error?) throw error;
    return vector;
  }

  @override
  Future<void> close() async {}
}
