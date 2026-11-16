import 'dart:io';
import 'dart:math';

import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_embeddings/flutter_edge_ai_embeddings.dart';
import 'package:flutter_edge_ai_onnx/flutter_edge_ai_onnx.dart';
import 'package:flutter_test/flutter_test.dart';

// Spike-only native check. Use the official HF model and tokenizer pinned to
// revision 1110a243fdf4706b3f48f1d95db1a4f5529b4d41.
void main() {
  test(
    'MiniLM creates 384-d vectors and ranks a relevant passage higher',
    () async {
      final modelPath = Platform.environment['ONNX_SMOKE_MINILM_MODEL'];
      final tokenizerPath = Platform.environment['ONNX_SMOKE_MINILM_TOKENIZER'];
      final runtimePath = Platform.environment['FLUTTER_GEMMA_ORT_LIBRARY'];
      if (modelPath == null ||
          tokenizerPath == null ||
          runtimePath == null ||
          !File(modelPath).existsSync() ||
          !File(tokenizerPath).existsSync() ||
          !File(runtimePath).existsSync()) {
        markTestSkipped(
          'Set ONNX_SMOKE_MINILM_MODEL, ONNX_SMOKE_MINILM_TOKENIZER, and '
          'FLUTTER_GEMMA_ORT_LIBRARY to run the local model spike.',
        );
        return;
      }
      await FlutterEdgeAi.initialize(
        embeddingBackends: const [OnnxEmbeddingBackend()],
        embeddingTokenizers: [GemmaEmbeddingTokenizers()],
      );
      final loadTimer = Stopwatch()..start();
      await FlutterEdgeAi.installEmbedder()
          .modelFromFile(modelPath, filename: 'minilm-rag-spike.onnx')
          .tokenizerFromFile(
            tokenizerPath,
            filename: 'minilm-rag-spike-tokenizer.json',
          )
          .install();
      final embedder = await FlutterEdgeAi.getActiveEmbedder();
      loadTimer.stop();
      final inferenceTimer = Stopwatch()..start();
      final query = await embedder.embed(
        EmbeddingInput.text('How do plants use sunlight to make food?'),
        taskType: TaskType.none,
      );
      final relevant = await embedder.embed(
        EmbeddingInput.text(
          'Photosynthesis converts sunlight into chemical energy that plants '
          'use to make sugars from water and carbon dioxide.',
        ),
        taskType: TaskType.none,
      );
      final unrelated = await embedder.embed(
        EmbeddingInput.text(
          'The Eiffel Tower is a wrought-iron lattice tower in Paris.',
        ),
        taskType: TaskType.none,
      );
      inferenceTimer.stop();

      expect(embedder.dimension, 384);
      expect(query, hasLength(384));
      expect(_cosine(query, relevant), greaterThan(_cosine(query, unrelated)));
      // ignore: avoid_print
      print(
        'MiniLM ONNX load: ${loadTimer.elapsed}; '
        'three embeddings: ${inferenceTimer.elapsed}; '
        'relevant cosine: ${_cosine(query, relevant).toStringAsFixed(3)}; '
        'unrelated cosine: ${_cosine(query, unrelated).toStringAsFixed(3)}',
      );
      await embedder.close();
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

double _cosine(List<double> left, List<double> right) {
  var dot = 0.0;
  var leftNorm = 0.0;
  var rightNorm = 0.0;
  for (var index = 0; index < left.length; index++) {
    dot += left[index] * right[index];
    leftNorm += left[index] * left[index];
    rightNorm += right[index] * right[index];
  }
  return dot / (sqrt(leftNorm) * sqrt(rightNorm));
}
