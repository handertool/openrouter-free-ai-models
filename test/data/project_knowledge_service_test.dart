import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/project.dart';
import 'package:openrouter_free_ai_models/data/models/project_document.dart';
import 'package:openrouter_free_ai_models/data/pdf/pdf_text_extractor.dart';
import 'package:openrouter_free_ai_models/data/pdf/project_pdf_store.dart';
import 'package:openrouter_free_ai_models/data/rag/pdf_chunker.dart';
import 'package:openrouter_free_ai_models/data/rag/project_knowledge_service.dart';
import 'package:openrouter_free_ai_models/data/rag/text_embedder.dart';

import '../helpers/fakes.dart';

void main() {
  final now = DateTime.utc(2026);
  late InMemoryChatRepository repository;
  late _FakePdfStore store;
  late _FakePdfTextExtractor extractor;
  late _FakeTextEmbedder embedder;
  late ProjectKnowledgeService knowledge;
  late List<String> operations;

  Project project(String id) => Project(
    id: id,
    name: id,
    provider: AiProvider.openRouter,
    createdAt: now,
    updatedAt: now,
  );

  setUp(() async {
    operations = [];
    repository = _RecordingChatRepository(operations);
    await repository.saveProject(project('project-a'));
    await repository.saveProject(project('project-b'));
    store = _FakePdfStore(
      onDelete: (reference) => operations.add('file:$reference'),
    );
    extractor = _FakePdfTextExtractor({
      1: _extraction(['photosynthesis turns sunlight into stored energy']),
      2: _extraction(['the exactterm is documented in this reference']),
      3: _extraction(['a passage about an unrelated sports event']),
    });
    embedder = _FakeTextEmbedder();
    knowledge = ProjectKnowledgeService(
      repository: repository,
      pdfStore: store,
      extractor: extractor,
      embedder: embedder,
    );
  });

  test(
    'chunks stay within the tokenizer bound and overlap on their page',
    () async {
      final words = List.generate(600, (index) => 'word$index');
      final chunks = await PdfChunker().chunk(
        PdfExtraction(
          pageCount: 2,
          pages: [
            PdfPageText(pageNumber: 1, text: words.join(' ')),
            const PdfPageText(pageNumber: 2, text: 'second page text'),
          ],
        ),
        documentId: 'document',
        embedder: embedder,
      );

      expect(chunks.map((passage) => passage.pageNumber), [1, 1, 1, 2]);
      for (final passage in chunks) {
        expect(
          await embedder.countWordPieces(passage.text),
          lessThanOrEqualTo(256),
        );
      }
      final firstWords = chunks[0].text.split(' ');
      final secondWords = chunks[1].text.split(' ');
      final overlap = [
        for (var length = 1; length <= firstWords.length; length++)
          if (firstWords.skip(firstWords.length - length).join(' ') ==
              secondWords.take(length).join(' '))
            length,
      ];
      expect(overlap, isNotEmpty);
      expect(chunks.map((passage) => passage.ordinal), [0, 1, 2, 3]);
    },
  );

  test('deduplicates identical PDF bytes within the same project', () async {
    final first = await knowledge.importPdf(
      projectId: 'project-a',
      fileName: 'notes.pdf',
      bytes: Uint8List.fromList([1, 10]),
    );
    final duplicate = await knowledge.importPdf(
      projectId: 'project-a',
      fileName: 'renamed.pdf',
      bytes: Uint8List.fromList([1, 10]),
    );

    expect(duplicate.id, first.id);
    expect(await repository.projectDocuments('project-a'), [first]);
    expect(store.saveCount, 1);
  });

  test('retrieval is isolated to the requested project', () async {
    await knowledge.importPdf(
      projectId: 'project-a',
      fileName: 'a.pdf',
      bytes: Uint8List.fromList([1]),
    );
    await knowledge.importPdf(
      projectId: 'project-b',
      fileName: 'b.pdf',
      bytes: Uint8List.fromList([1]),
    );

    final passages = await knowledge.retrieve(
      projectId: 'project-a',
      query: 'sunlight',
      maxPassages: 10,
    );

    expect(passages, hasLength(1));
    expect(
      (await repository.projectDocument(
        'project-a',
        passages.single.documentId,
      ))?.name,
      'a.pdf',
    );
  });

  test(
    'combines semantic and exact-term relevance in passage ranking',
    () async {
      await knowledge.importPdf(
        projectId: 'project-a',
        fileName: 'semantic.pdf',
        bytes: Uint8List.fromList([1]),
      );
      await knowledge.importPdf(
        projectId: 'project-a',
        fileName: 'keyword.pdf',
        bytes: Uint8List.fromList([2]),
      );
      await knowledge.importPdf(
        projectId: 'project-a',
        fileName: 'unrelated.pdf',
        bytes: Uint8List.fromList([3]),
      );

      final passages = await knowledge.retrieve(
        projectId: 'project-a',
        query: 'solar energy exactterm',
        maxPassages: 3,
      );
      final documents = await repository.projectDocuments('project-a');
      final names = {
        for (final passage in passages)
          passage.text: documents
              .singleWhere((document) => document.id == passage.documentId)
              .name,
      };

      expect(names.values.first, 'semantic.pdf');
      expect(names.values, contains('keyword.pdf'));
      expect(names.values.last, 'unrelated.pdf');
    },
  );

  test('lexically retrieves passages and exposes reduced mode when embeddings fail', () async {
    embedder = _FakeTextEmbedder(available: false);
    knowledge = ProjectKnowledgeService(
      repository: repository,
      pdfStore: store,
      extractor: extractor,
      embedder: embedder,
    );

    final document = await knowledge.importPdf(
      projectId: 'project-a',
      fileName: 'notes.pdf',
      bytes: Uint8List.fromList([1]),
    );
    final passages = await knowledge.retrieve(
      projectId: 'project-a',
      query: 'sunlight',
      maxPassages: 5,
    );

    expect(document.status, ProjectDocumentStatus.ready);
    expect(passages, hasLength(1));
    expect(passages.single.embeddingBytes, isNull);
    expect(knowledge.reducedMode.value, isTrue);
  });

  test(
    'keeps indexing and retrieval lexical after initialization throws',
    () async {
      embedder = _FakeTextEmbedder(
        initializeError: StateError('runtime failed'),
      );
      knowledge = ProjectKnowledgeService(
        repository: repository,
        pdfStore: store,
        extractor: extractor,
        embedder: embedder,
      );

      await knowledge.importPdf(
        projectId: 'project-a',
        fileName: 'notes.pdf',
        bytes: Uint8List.fromList([1]),
      );
      final passages = await knowledge.retrieve(
        projectId: 'project-a',
        query: 'sunlight',
        maxPassages: 5,
      );

      expect(passages, hasLength(1));
      expect(passages.single.embeddingBytes, isNull);
      expect(embedder.embedCount, 0);
      expect(knowledge.reducedMode.value, isTrue);
      expect(knowledge.reducedModeReason, contains('runtime failed'));
    },
  );

  test('removal deletes the local PDF and derived passage records', () async {
    final document = await knowledge.importPdf(
      projectId: 'project-a',
      fileName: 'notes.pdf',
      bytes: Uint8List.fromList([1]),
    );
    expect(await repository.projectPassages('project-a'), isNotEmpty);

    operations.clear();
    await knowledge.remove(projectId: 'project-a', documentId: document.id);

    expect(store.deletedReferences, [document.storageReference]);
    expect(operations, [
      'file:${document.storageReference}',
      'metadata:${document.id}',
    ]);
    expect(store.files, isEmpty);
    expect(await repository.projectDocuments('project-a'), isEmpty);
    expect(await repository.projectPassages('project-a'), isEmpty);
  });

  test('reads saved PDF bytes only through the owning project', () async {
    final document = await knowledge.importPdf(
      projectId: 'project-a',
      fileName: 'notes.pdf',
      bytes: Uint8List.fromList([1, 2, 3]),
    );

    expect(
      await knowledge.readPdf(projectId: 'project-a', documentId: document.id),
      [1, 2, 3],
    );
    expect(
      await knowledge.readPdf(projectId: 'project-b', documentId: document.id),
      isNull,
    );
  });

  test(
    'project removal deletes every local PDF before document metadata',
    () async {
      final first = await knowledge.importPdf(
        projectId: 'project-a',
        fileName: 'first.pdf',
        bytes: Uint8List.fromList([1]),
      );
      final second = await knowledge.importPdf(
        projectId: 'project-a',
        fileName: 'second.pdf',
        bytes: Uint8List.fromList([2]),
      );

      await knowledge.removeProjectDocuments('project-a');

      expect(operations, [
        'file:${first.storageReference}',
        'file:${second.storageReference}',
        'metadata:${first.id}',
        'metadata:${second.id}',
      ]);
      expect(store.deletedReferences, [
        first.storageReference,
        second.storageReference,
      ]);
      expect(await repository.projectDocuments('project-a'), isEmpty);
      expect(await repository.projectPassages('project-a'), isEmpty);
    },
  );
}

PdfExtraction _extraction(List<String> texts) => PdfExtraction(
  pageCount: texts.length,
  pages: [
    for (var index = 0; index < texts.length; index++)
      PdfPageText(pageNumber: index + 1, text: texts[index]),
  ],
);

class _FakePdfTextExtractor implements PdfTextExtractor {
  _FakePdfTextExtractor(this.extractions);

  final Map<int, PdfExtraction> extractions;

  @override
  Future<PdfExtraction> extract(Uint8List bytes) async =>
      extractions[bytes.first]!;
}

class _FakePdfStore implements ProjectPdfStore {
  _FakePdfStore({this.onDelete});

  final void Function(String reference)? onDelete;
  final Map<String, Uint8List> files = {};
  final List<String> deletedReferences = [];
  int saveCount = 0;

  @override
  Future<String> save({
    required String projectId,
    required String documentId,
    required Uint8List bytes,
  }) async {
    saveCount++;
    final reference = 'project-pdfs/$projectId/$documentId.pdf';
    files[reference] = Uint8List.fromList(bytes);
    return reference;
  }

  @override
  Future<Uint8List?> read(String storageReference) async =>
      files[storageReference];

  @override
  Future<void> delete(String storageReference) async {
    deletedReferences.add(storageReference);
    onDelete?.call(storageReference);
    files.remove(storageReference);
  }
}

class _RecordingChatRepository extends InMemoryChatRepository {
  _RecordingChatRepository(this.operations);

  final List<String> operations;

  @override
  Future<void> deleteProjectDocument(String projectId, String documentId) {
    operations.add('metadata:$documentId');
    return super.deleteProjectDocument(projectId, documentId);
  }
}

class _FakeTextEmbedder implements TextEmbedder {
  _FakeTextEmbedder({this.available = true, this.initializeError})
    : _readiness = ValueNotifier(
        EmbeddingReadiness(
          status: available
              ? EmbeddingStatus.ready
              : EmbeddingStatus.unavailable,
          error: available ? null : 'test model unavailable',
        ),
      );

  final bool available;
  final Object? initializeError;
  final ValueNotifier<EmbeddingReadiness> _readiness;
  int embedCount = 0;

  @override
  ValueListenable<EmbeddingReadiness> get readiness => _readiness;

  @override
  Future<int> countWordPieces(String text) async =>
      text.trim().split(RegExp(r'\s+')).length + 2;

  @override
  Future<List<double>> embed(String text) async {
    embedCount++;
    final lower = text.toLowerCase();
    final index = lower.contains('photosynthesis') || lower.contains('solar')
        ? 0
        : lower.contains('exactterm')
        ? 1
        : 2;
    return [for (var i = 0; i < 384; i++) i == index ? 1 : 0];
  }

  @override
  Future<void> initialize() async {
    if (initializeError case final error?) throw error;
  }

  @override
  Future<void> close() async {}
}
