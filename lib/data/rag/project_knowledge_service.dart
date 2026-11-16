import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/document_passage.dart';
import '../models/project_document.dart';
import '../pdf/pdf_text_extractor.dart';
import '../pdf/project_pdf_store.dart';
import '../storage/chat_repository.dart';
import 'minilm_text_embedder.dart';
import 'pdf_chunker.dart';
import 'text_embedder.dart';

class ProjectKnowledgeService {
  ProjectKnowledgeService({
    required this._repository,
    required this._pdfStore,
    required this._extractor,
    required TextEmbedder embedder,
    this._chunker = const PdfChunker(),
    this._uuid = const Uuid(),
  }) : _embedder = embedder,
       _reducedMode = ValueNotifier(
         embedder.readiness.value.status == EmbeddingStatus.unavailable,
       ) {
    _embedder.readiness.addListener(_syncReadiness);
    _syncReadiness();
  }

  static const embeddingVersion = MiniLmTextEmbedder.embeddingVersion;

  final ChatRepository _repository;
  final ProjectPdfStore _pdfStore;
  final PdfTextExtractor _extractor;
  final TextEmbedder _embedder;
  final PdfChunker _chunker;
  final Uuid _uuid;
  final ValueNotifier<bool> _reducedMode;
  String? _reducedModeReason;
  bool _disposed = false;

  ValueListenable<bool> get reducedMode => _reducedMode;
  String? get reducedModeReason => _reducedModeReason;

  Future<ProjectDocument> importPdf({
    required String projectId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (await _repository.project(projectId) == null) {
      throw StateError('Project not found.');
    }
    final contentHash = sha256.convert(bytes).toString();
    final existing = (await _repository.projectDocuments(projectId))
        .where((document) => document.contentHash == contentHash)
        .firstOrNull;
    if (existing != null) return existing;

    final documentId = _uuid.v4();
    final storageReference = await _pdfStore.save(
      projectId: projectId,
      documentId: documentId,
      bytes: bytes,
    );
    final now = DateTime.now();
    var document = ProjectDocument(
      id: documentId,
      projectId: projectId,
      name: fileName,
      contentHash: contentHash,
      storageReference: storageReference,
      pageCount: 0,
      status: ProjectDocumentStatus.processing,
      createdAt: now,
      updatedAt: now,
    );

    var recordSaved = false;
    try {
      await _repository.saveProjectDocument(document);
      recordSaved = true;
    } finally {
      if (!recordSaved) await _pdfStore.delete(storageReference);
    }

    try {
      final extraction = await _extractor.extract(bytes);
      document = await _saveDocumentState(
        document,
        pageCount: extraction.pageCount,
        status: ProjectDocumentStatus.processing,
      );
      if (!_hasSearchableText(extraction)) {
        return await _saveDocumentState(
          document,
          pageCount: extraction.pageCount,
          status: ProjectDocumentStatus.unsupported,
          errorText: 'No searchable text was found. Scanned PDFs require OCR, which is not available.',
        );
      }

      final canEmbed = await _initializeEmbedder();
      final chunks = await _chunker.chunk(
        extraction,
        documentId: documentId,
        embedder: _embedder,
      );
      if (chunks.isEmpty) {
        return await _saveDocumentState(
          document,
          pageCount: extraction.pageCount,
          status: ProjectDocumentStatus.unsupported,
          errorText: 'No searchable text was found in this PDF.',
        );
      }

      final indexedPassages = await _embedPassages(chunks, canEmbed: canEmbed);
      await _repository.replaceProjectPassages(
        projectId,
        documentId,
        indexedPassages,
      );
      document = await _saveDocumentState(
        document,
        pageCount: extraction.pageCount,
        status: ProjectDocumentStatus.ready,
      );
      return document;
    } on PdfTextExtractionException catch (error) {
      return _markFailed(document, error);
    } on StateError catch (error) {
      return _markFailed(document, error);
    } on UnsupportedError catch (error) {
      return _markFailed(document, error);
    } on Exception catch (error) {
      return _markFailed(document, error);
    }
  }

  Future<List<DocumentPassage>> retrieve({
    required String projectId,
    required String query,
    required int maxPassages,
  }) async {
    if (maxPassages <= 0 || query.trim().isEmpty) return const [];
    final documents = await _repository.projectDocuments(projectId);
    final readyIds = {
      for (final document in documents)
        if (document.status == ProjectDocumentStatus.ready) document.id,
    };
    if (readyIds.isEmpty) return const [];

    final passages = (await _repository.projectPassages(projectId))
        .where((passage) => readyIds.contains(passage.documentId))
        .toList();
    if (passages.isEmpty) return const [];

    List<double>? queryVector;
    final canEmbed = await _initializeEmbedder();
    if (canEmbed) {
      try {
        queryVector = _normalize(await _embedder.embed(query));
      } on StateError catch (error) {
        _setReducedMode(error.toString());
      } on UnsupportedError catch (error) {
        _setReducedMode(error.toString());
      } on Exception catch (error) {
        _setReducedMode(error.toString());
      }
    }

    final lexicalScores = _lexicalScores(query, passages);
    final scored = <({DocumentPassage passage, double score, int index})>[];
    var allPassagesHaveEmbeddings = true;
    for (var index = 0; index < passages.length; index++) {
      final passage = passages[index];
      final vector = _decodeEmbedding(passage);
      if (vector == null) allPassagesHaveEmbeddings = false;
      final semanticScore = queryVector == null || vector == null
          ? null
          : _cosine(queryVector, vector);
      final lexicalScore = lexicalScores[index];
      final score = semanticScore == null
          ? lexicalScore
          : 0.65 * semanticScore + 0.35 * lexicalScore;
      scored.add((passage: passage, score: score, index: index));
    }

    if (queryVector == null || !allPassagesHaveEmbeddings) {
      _setReducedMode(
        _embedder.readiness.value.error ??
            _reducedModeReason ??
            'Some project passages are available only for keyword search.',
      );
    } else {
      _setReducedMode(null);
    }
    scored.sort((left, right) {
      final byScore = right.score.compareTo(left.score);
      return byScore != 0 ? byScore : left.index.compareTo(right.index);
    });
    return scored.take(maxPassages).map((item) => item.passage).toList();
  }

  Future<void> remove({
    required String projectId,
    required String documentId,
  }) async {
    final document = await _repository.projectDocument(projectId, documentId);
    if (document == null) return;
    await _pdfStore.delete(document.storageReference);
    await _repository.deleteProjectDocument(projectId, documentId);
  }

  Future<Uint8List?> readPdf({
    required String projectId,
    required String documentId,
  }) async {
    final document = await _repository.projectDocument(projectId, documentId);
    if (document == null) return null;
    return _pdfStore.read(document.storageReference);
  }

  Future<void> removeProjectDocuments(String projectId) async {
    final documents = await _repository.projectDocuments(projectId);
    for (final document in documents) {
      await _pdfStore.delete(document.storageReference);
    }
    for (final document in documents) {
      await _repository.deleteProjectDocument(projectId, document.id);
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _embedder.readiness.removeListener(_syncReadiness);
    _reducedMode.dispose();
  }

  Future<bool> _initializeEmbedder() async {
    var failed = false;
    try {
      await _embedder.initialize();
    } on StateError catch (error) {
      _setReducedMode(error.toString());
      failed = true;
    } on UnsupportedError catch (error) {
      _setReducedMode(error.toString());
      failed = true;
    } on Exception catch (error) {
      _setReducedMode(error.toString());
      failed = true;
    }
    if (!failed) {
      _syncReadiness();
    }
    return !failed && _embedder.readiness.value.status == EmbeddingStatus.ready;
  }

  Future<List<DocumentPassage>> _embedPassages(
    List<DocumentPassage> passages, {
    required bool canEmbed,
  }) async {
    if (!canEmbed) {
      if (!_reducedMode.value) {
        _setReducedMode(
          _embedder.readiness.value.error ??
              'Semantic embeddings are unavailable; using keyword search.',
        );
      }
      return passages;
    }
    try {
      final vectors = <Uint8List>[];
      for (final passage in passages) {
        vectors.add(_encodeEmbedding(await _embedder.embed(passage.text)));
      }
      _setReducedMode(null);
      return [
        for (var index = 0; index < passages.length; index++)
          _copyPassage(
            passages[index],
            embeddingBytes: vectors[index],
            embeddingVersion: embeddingVersion,
          ),
      ];
    } on StateError catch (error) {
      _setReducedMode(error.toString());
    } on UnsupportedError catch (error) {
      _setReducedMode(error.toString());
    } on Exception catch (error) {
      _setReducedMode(error.toString());
    }
    return passages;
  }

  Future<ProjectDocument> _markFailed(
    ProjectDocument document,
    Object error,
  ) async {
    await _repository.replaceProjectPassages(
      document.projectId,
      document.id,
      const [],
    );
    return _saveDocumentState(
      document,
      pageCount: document.pageCount,
      status: ProjectDocumentStatus.failed,
      errorText: error.toString(),
    );
  }

  Future<ProjectDocument> _saveDocumentState(
    ProjectDocument document, {
    required int pageCount,
    required ProjectDocumentStatus status,
    String? errorText,
  }) async {
    final updated = ProjectDocument(
      id: document.id,
      projectId: document.projectId,
      name: document.name,
      contentHash: document.contentHash,
      storageReference: document.storageReference,
      pageCount: pageCount,
      status: status,
      errorText: errorText,
      createdAt: document.createdAt,
      updatedAt: DateTime.now(),
    );
    await _repository.saveProjectDocument(updated);
    return updated;
  }

  bool _hasSearchableText(PdfExtraction extraction) =>
      extraction.pages.any((page) => page.text.trim().isNotEmpty);

  List<double> _lexicalScores(String query, List<DocumentPassage> passages) {
    final queryTerms = _terms(query).toSet();
    if (queryTerms.isEmpty) return List.filled(passages.length, 0);
    final documents = passages
        .map((passage) => _termFrequencies(passage.text))
        .toList();
    final documentFrequency = <String, int>{};
    for (final terms in documents) {
      for (final term in queryTerms) {
        if ((terms[term] ?? 0) > 0) {
          documentFrequency.update(
            term,
            (count) => count + 1,
            ifAbsent: () => 1,
          );
        }
      }
    }
    final averageLength =
        documents.fold<int>(
          0,
          (total, terms) =>
              total + terms.values.fold(0, (sum, count) => sum + count),
        ) /
        documents.length;
    final rawScores = <double>[];
    for (final terms in documents) {
      final length = terms.values.fold<int>(0, (sum, count) => sum + count);
      var score = 0.0;
      for (final term in queryTerms) {
        final frequency = terms[term] ?? 0;
        if (frequency == 0) continue;
        final frequencyInDocuments = documentFrequency[term] ?? 0;
        final inverseDocumentFrequency = math.log(
          1 +
              (documents.length - frequencyInDocuments + 0.5) /
                  (frequencyInDocuments + 0.5),
        );
        const k1 = 1.2;
        const b = 0.75;
        final denominator =
            frequency + k1 * (1 - b + b * length / averageLength);
        score += inverseDocumentFrequency * frequency * (k1 + 1) / denominator;
      }
      rawScores.add(score);
    }
    final maximum = rawScores.fold<double>(0, math.max);
    if (maximum == 0) return List.filled(passages.length, 0);
    return rawScores.map((score) => score / maximum).toList();
  }

  Map<String, int> _termFrequencies(String text) {
    final frequencies = <String, int>{};
    for (final term in _terms(text)) {
      frequencies.update(term, (count) => count + 1, ifAbsent: () => 1);
    }
    return frequencies;
  }

  Iterable<String> _terms(String text) => RegExp(
    r'[\p{L}\p{N}]+',
    unicode: true,
  ).allMatches(text.toLowerCase()).map((match) => match[0]!);

  Uint8List _encodeEmbedding(List<double> vector) {
    if (vector.length != 384) {
      throw StateError(
        'The MiniLM model returned dimension ${vector.length}; expected 384.',
      );
    }
    final normalized = _normalize(vector);
    final bytes = Uint8List(normalized.length * 4);
    final data = ByteData.sublistView(bytes);
    for (var index = 0; index < normalized.length; index++) {
      data.setFloat32(index * 4, normalized[index], Endian.little);
    }
    return bytes;
  }

  List<double>? _decodeEmbedding(DocumentPassage passage) {
    final bytes = passage.embeddingBytes;
    if (bytes == null ||
        passage.embeddingVersion != embeddingVersion ||
        bytes.length != 384 * 4) {
      return null;
    }
    final data = ByteData.sublistView(bytes);
    return List.generate(
      384,
      (index) => data.getFloat32(index * 4, Endian.little),
    );
  }

  List<double> _normalize(List<double> vector) {
    if (vector.isEmpty || vector.any((value) => !value.isFinite)) {
      throw StateError('The MiniLM model returned an invalid embedding.');
    }
    final norm = math.sqrt(
      vector.fold<double>(0, (sum, value) => sum + value * value),
    );
    if (norm == 0 || !norm.isFinite) {
      throw StateError('The MiniLM model returned a zero-length embedding.');
    }
    return vector.map((value) => value / norm).toList();
  }

  double _cosine(List<double> left, List<double> right) {
    if (left.length != right.length) return 0;
    var dot = 0.0;
    for (var index = 0; index < left.length; index++) {
      dot += left[index] * right[index];
    }
    return dot.clamp(0, 1);
  }

  DocumentPassage _copyPassage(
    DocumentPassage passage, {
    required Uint8List embeddingBytes,
    required String embeddingVersion,
  }) => DocumentPassage(
    id: passage.id,
    documentId: passage.documentId,
    pageNumber: passage.pageNumber,
    ordinal: passage.ordinal,
    text: passage.text,
    embeddingBytes: embeddingBytes,
    embeddingVersion: embeddingVersion,
  );

  void _syncReadiness() {
    final readiness = _embedder.readiness.value;
    if (readiness.status == EmbeddingStatus.unavailable) {
      _setReducedMode(
        readiness.error ?? 'Semantic search is unavailable; using keywords.',
      );
    } else if (readiness.status == EmbeddingStatus.ready) {
      _setReducedMode(null);
    }
  }

  void _setReducedMode(String? reason) {
    _reducedModeReason = reason;
    if (!_disposed && _reducedMode.value != (reason != null)) {
      _reducedMode.value = reason != null;
    }
  }
}
