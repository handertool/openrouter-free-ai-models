import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_embeddings/flutter_edge_ai_embeddings.dart';
import 'package:flutter_edge_ai_embeddings/wordpiece_embedding_tokenizer.dart';
import 'package:flutter_edge_ai_onnx/flutter_edge_ai_onnx.dart';
import 'package:http/http.dart' as http;

import 'text_embedder.dart';

abstract interface class MiniLmRuntime {
  int get dimension;

  Future<void> initializeBackend();

  Future<void> installModel();

  Future<void> loadModel();

  Future<int> countWordPieces(String text);

  Future<List<double>> embed(String text);

  Future<void> close();
}

class MiniLmTextEmbedder implements TextEmbedder {
  MiniLmTextEmbedder({MiniLmRuntime? runtime})
    : _runtime = runtime ?? _FlutterEdgeAiMiniLmRuntime();

  static const modelRevision = '1110a243fdf4706b3f48f1d95db1a4f5529b4d41';
  static const modelUrl =
      'https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/'
      'resolve/$modelRevision/onnx/model.onnx';
  static const tokenizerUrl =
      'https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/'
      'resolve/$modelRevision/tokenizer.json';
  static const modelFilename = 'all-MiniLM-L6-v2-$modelRevision.onnx';
  static const tokenizerFilename =
      'all-MiniLM-L6-v2-tokenizer-$modelRevision.json';
  static const embeddingVersion =
      'all-MiniLM-L6-v2:$modelRevision:wordpiece-v1:l2-v1:pdf-chunk-v1';

  static Future<void>? _runtimeInitialization;

  static Future<void> initializeRuntime() =>
      _runtimeInitialization ??= FlutterEdgeAi.initialize(
        embeddingBackends: const [OnnxEmbeddingBackend()],
        embeddingTokenizers: [GemmaEmbeddingTokenizers()],
      );

  final MiniLmRuntime _runtime;
  final ValueNotifier<EmbeddingReadiness> _readiness = ValueNotifier(
    const EmbeddingReadiness(status: EmbeddingStatus.loading),
  );
  Future<void>? _initialization;
  bool _closed = false;

  @override
  ValueListenable<EmbeddingReadiness> get readiness => _readiness;

  @override
  Future<void> initialize() {
    if (_closed) {
      return Future.error(StateError('The MiniLM embedder is closed.'));
    }
    return _initialization ??= _initialize();
  }

  Future<void> _initialize() async {
    _readiness.value = const EmbeddingReadiness(
      status: EmbeddingStatus.loading,
    );
    try {
      await _runtime.initializeBackend();
      await _runtime.installModel();
      await _runtime.loadModel();
      if (_runtime.dimension != 384) {
        _setUnavailable(
          StateError(
            'The MiniLM model returned dimension ${_runtime.dimension}; '
            'expected 384.',
          ),
        );
        return;
      }
      _readiness.value = const EmbeddingReadiness(
        status: EmbeddingStatus.ready,
      );
    } on StateError catch (error) {
      _setUnavailable(error);
    } on UnsupportedError catch (error) {
      _setUnavailable(error);
    } on Exception catch (error) {
      _setUnavailable(error);
    }
  }

  @override
  Future<int> countWordPieces(String text) async {
    await initialize();
    _requireReady();
    try {
      return await _runtime.countWordPieces(text);
    } on StateError catch (error) {
      _setUnavailable(error);
      rethrow;
    } on UnsupportedError catch (error) {
      _setUnavailable(error);
      rethrow;
    } on Exception catch (error) {
      _setUnavailable(error);
      rethrow;
    }
  }

  @override
  Future<List<double>> embed(String text) async {
    await initialize();
    _requireReady();
    try {
      final vector = await _runtime.embed(text);
      if (vector.length != 384) {
        final error = StateError(
          'The MiniLM model returned dimension ${vector.length}; expected 384.',
        );
        _setUnavailable(error);
        throw error;
      }
      return vector;
    } on StateError catch (error) {
      if (_readiness.value.status != EmbeddingStatus.unavailable) {
        _setUnavailable(error);
      }
      rethrow;
    } on UnsupportedError catch (error) {
      _setUnavailable(error);
      rethrow;
    } on Exception catch (error) {
      _setUnavailable(error);
      rethrow;
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _runtime.close();
    _setUnavailable(StateError('The MiniLM embedder has been closed.'));
  }

  void _requireReady() {
    if (_readiness.value.status != EmbeddingStatus.ready) {
      throw StateError(
        _readiness.value.error ?? 'The MiniLM embedding model is unavailable.',
      );
    }
  }

  void _setUnavailable(Object error) {
    _readiness.value = EmbeddingReadiness(
      status: EmbeddingStatus.unavailable,
      error: error.toString(),
    );
  }
}

class _FlutterEdgeAiMiniLmRuntime implements MiniLmRuntime {
  _FlutterEdgeAiMiniLmRuntime({http.Client? httpClient})
    : _httpClient = httpClient ?? http.Client(),
      _ownsHttpClient = httpClient == null;

  final http.Client _httpClient;
  final bool _ownsHttpClient;
  EmbeddingModel? _model;
  WordPieceEmbeddingTokenizer? _tokenizer;

  @override
  int get dimension => _model?.dimension ?? 0;

  @override
  Future<void> initializeBackend() => MiniLmTextEmbedder.initializeRuntime();

  @override
  Future<void> installModel() async {
    await FlutterEdgeAi.installEmbedder()
        .modelFromNetwork(
          MiniLmTextEmbedder.modelUrl,
          filename: MiniLmTextEmbedder.modelFilename,
        )
        .tokenizerFromNetwork(
          MiniLmTextEmbedder.tokenizerUrl,
          filename: MiniLmTextEmbedder.tokenizerFilename,
        )
        .install();
  }

  @override
  Future<void> loadModel() async {
    _model = await FlutterEdgeAi.getActiveEmbedder();
    final manager = FlutterEdgeAiPlugin.instance.modelManager;
    await manager.ensureInitialized();
    final spec = manager.activeEmbeddingModel;
    if (spec == null) {
      throw StateError('The installed MiniLM embedding model is unavailable.');
    }
    final paths = await manager.getModelFilePaths(spec);
    final tokenizerPath = paths?[spec.files.last.prefsKey];
    if (tokenizerPath == null) {
      throw StateError('The installed MiniLM tokenizer file is unavailable.');
    }
    if (kIsWeb) {
      final response = await _httpClient.get(Uri.parse(tokenizerPath));
      if (response.statusCode != 200) {
        throw StateError(
          'Could not load the installed MiniLM tokenizer '
          '(HTTP ${response.statusCode}).',
        );
      }
      _tokenizer = WordPieceEmbeddingTokenizer.fromJsonString(response.body);
    } else {
      _tokenizer = await WordPieceEmbeddingTokenizer.fromPath(tokenizerPath);
    }
  }

  @override
  Future<int> countWordPieces(String text) async =>
      _tokenizer!.encode('', text).ids.length;

  @override
  Future<List<double>> embed(String text) =>
      _model!.embed(EmbeddingInput.text(text), taskType: TaskType.none);

  @override
  Future<void> close() async {
    final model = _model;
    _model = null;
    _tokenizer = null;
    if (model != null) await model.close();
    if (_ownsHttpClient) _httpClient.close();
  }
}
