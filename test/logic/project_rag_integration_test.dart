import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/chat_context_budget.dart';
import 'package:openrouter_free_ai_models/data/models/ai_model.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/chat_message.dart';
import 'package:openrouter_free_ai_models/data/models/project.dart';
import 'package:openrouter_free_ai_models/data/models/project_document.dart';
import 'package:openrouter_free_ai_models/data/pdf/pdfrx_text_extractor.dart';
import 'package:openrouter_free_ai_models/data/pdf/project_pdf_store.dart';
import 'package:openrouter_free_ai_models/data/rag/project_knowledge_service.dart';
import 'package:openrouter_free_ai_models/data/rag/text_embedder.dart';
import 'package:openrouter_free_ai_models/data/storage/provider_chat_repository.dart';
import 'package:openrouter_free_ai_models/logic/chat/chat_bloc.dart';
import 'package:pdfrx/pdfrx.dart';

import '../helpers/fakes.dart';

void main() {
  setUpAll(() async {
    Pdfrx.cacheDirectoryPath = Directory.systemTemp.path;
    await PdfrxTextExtractor.initialize();
  });

  test(
    'imports local PDFs and sends only bounded, consented project evidence',
    () async {
      final raw = InMemoryChatRepository();
      final now = DateTime.utc(2026);
      for (final (id, provider) in [
        ('alpha', AiProvider.openRouter),
        ('beta', AiProvider.openRouter),
        ('gemini', AiProvider.gemini),
      ]) {
        await raw.saveProject(
          Project(
            id: id,
            name: id,
            provider: provider,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }

      final openRouterRepository = ProviderChatRepository(
        repository: raw,
        provider: AiProvider.openRouter,
      );
      final geminiRepository = ProviderChatRepository(
        repository: raw,
        provider: AiProvider.gemini,
      );
      final store = _MemoryPdfStore();
      final extractor = PdfrxTextExtractor();
      final openRouterEmbedder = _IntegrationEmbedder();
      final geminiEmbedder = _IntegrationEmbedder();
      final openRouterKnowledge = ProjectKnowledgeService(
        repository: openRouterRepository,
        pdfStore: store,
        extractor: extractor,
        embedder: openRouterEmbedder,
      );
      final geminiKnowledge = ProjectKnowledgeService(
        repository: geminiRepository,
        pdfStore: store,
        extractor: extractor,
        embedder: geminiEmbedder,
      );

      final alpha = await openRouterKnowledge.importPdf(
        projectId: 'alpha',
        fileName: 'alpha.pdf',
        bytes: _pdfWithPages([
          for (var page = 1; page <= 8; page++)
            'openrouter alpha evidence page $page '
                '${List.filled(36, 'reference').join(' ')}',
        ]),
      );
      final beta = await openRouterKnowledge.importPdf(
        projectId: 'beta',
        fileName: 'beta.pdf',
        bytes: _pdfWithPages([
          'openrouter beta evidence '
              '${List.filled(36, 'reference').join(' ')}',
        ]),
      );
      final gemini = await geminiKnowledge.importPdf(
        projectId: 'gemini',
        fileName: 'gemini.pdf',
        bytes: _pdfWithPages([
          'gemini provider evidence '
              '${List.filled(36, 'reference').join(' ')}',
        ]),
      );
      expect([
        alpha.status,
        beta.status,
        gemini.status,
      ], everyElement(ProjectDocumentStatus.ready));
      await openRouterRepository.setProjectPdfConsent('alpha', true);
      await openRouterRepository.setProjectPdfConsent('beta', true);
      await geminiRepository.setProjectPdfConsent('gemini', true);

      final client = FakeOpenRouterClient(models: testModels);
      final alphaReply = await _askProject(
        client: client,
        repository: openRouterRepository,
        knowledge: openRouterKnowledge,
        projectId: 'alpha',
        question: 'Summarize the alpha evidence',
      );
      final alphaContext = client.requestedSystemContexts[0]!;
      expect(alphaContext, contains('openrouter alpha evidence'));
      expect(alphaContext, isNot(contains('openrouter beta evidence')));
      expect(alphaContext, isNot(contains('gemini provider evidence')));
      final alphaRequestTokens =
          16 +
          ChatContextBudget.estimateTokens(alphaContext) +
          12 +
          client.requestedMessages[0].fold<int>(
            0,
            (total, message) =>
                total +
                ChatContextBudget.estimateTokens(message['content'] ?? '') +
                12,
          );
      expect(alphaRequestTokens, lessThanOrEqualTo(1700));
      expect(alphaReply.documentCitations, isNotEmpty);
      expect(alphaReply.documentCitations.length, lessThan(8));
      expect(
        alphaReply.documentCitations.map((citation) => citation.documentName),
        everyElement('alpha.pdf'),
      );
      expect(
        raw.allMessages.last.documentCitations,
        alphaReply.documentCitations,
      );
      expect(
        client.requestedMessages[0].last['content'],
        'Summarize the alpha evidence',
      );

      final betaReply = await _askProject(
        client: client,
        repository: openRouterRepository,
        knowledge: openRouterKnowledge,
        projectId: 'beta',
        question: 'Summarize the beta evidence',
      );
      final betaContext = client.requestedSystemContexts[1]!;
      expect(betaContext, contains('openrouter beta evidence'));
      expect(betaContext, isNot(contains('openrouter alpha evidence')));
      expect(betaReply.documentCitations.map((item) => item.documentName), [
        'beta.pdf',
      ]);

      await _askProject(
        client: client,
        repository: openRouterRepository,
        knowledge: openRouterKnowledge,
        projectId: null,
        question: 'What is in General?',
      );
      expect(client.requestedSystemContexts[2], isNull);
      expect(
        client.requestedMessages[2].last['content'],
        'What is in General?',
      );

      final geminiReply = await _askProject(
        client: client,
        repository: geminiRepository,
        knowledge: geminiKnowledge,
        projectId: 'gemini',
        question: 'Summarize Gemini evidence',
      );
      final geminiContext = client.requestedSystemContexts[3]!;
      expect(geminiContext, contains('gemini provider evidence'));
      expect(geminiContext, isNot(contains('openrouter alpha evidence')));
      expect(geminiContext, isNot(contains('openrouter beta evidence')));
      expect(geminiReply.documentCitations.map((item) => item.documentName), [
        'gemini.pdf',
      ]);

      openRouterKnowledge.dispose();
      geminiKnowledge.dispose();
      await openRouterEmbedder.close();
      await geminiEmbedder.close();
    },
  );
}

Future<ChatMessage> _askProject({
  required FakeOpenRouterClient client,
  required ProviderChatRepository repository,
  required ProjectKnowledgeService knowledge,
  required String? projectId,
  required String question,
}) async {
  final bloc = ChatBloc(
    client: client,
    repository: repository,
    apiKey: () => 'test-key',
    idPrefix: repository.provider == AiProvider.gemini ? 'gemini:' : '',
    projectKnowledge: knowledge,
    activeProjectId: () async => projectId,
    contextBudget: const ChatContextBudget(
      maxInputTokens: 1700,
      maxOutputTokens: 300,
      safetyTokens: 50,
    ),
    modelMetadata: (_) => const AiModel(
      id: 'a/alpha:free',
      name: 'Alpha',
      contextLength: 3000,
      maxCompletionTokens: 300,
    ),
  );
  bloc.add(ChatMessageSent(text: question, modelId: 'a/alpha:free'));
  final completed = await bloc.stream.firstWhere(
    (state) =>
        !state.isGenerating &&
        state.messages.length == 2 &&
        state.messages.last.role == ChatRole.assistant &&
        state.messages.last.status == MessageStatus.complete,
  );
  final reply = completed.messages.last;
  await bloc.close();
  return reply;
}

Uint8List _pdfWithPages(List<String> pageTexts) {
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids '
        '[${[for (var index = 0; index < pageTexts.length; index++) '${4 + index * 2} 0 R'].join(' ')}] '
        '/Count ${pageTexts.length} >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  for (var index = 0; index < pageTexts.length; index++) {
    final pageObject = 4 + index * 2;
    final contentObject = pageObject + 1;
    final content =
        'BT /F1 12 Tf 72 720 Td (${_escapePdfString(pageTexts[index])}) Tj ET';
    objects.add(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] '
      '/Resources << /Font << /F1 3 0 R >> >> /Contents $contentObject 0 R >>',
    );
    objects.add(
      '<< /Length ${utf8.encode(content).length} >>\n'
      'stream\n$content\nendstream',
    );
  }
  final output = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[0];
  for (var index = 0; index < objects.length; index++) {
    offsets.add(utf8.encode(output.toString()).length);
    output.write('${index + 1} 0 obj\n${objects[index]}\nendobj\n');
  }
  final xrefOffset = utf8.encode(output.toString()).length;
  output
    ..write('xref\n0 ${objects.length + 1}\n')
    ..write('0000000000 65535 f \n');
  for (final offset in offsets.skip(1)) {
    output.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  output.write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
    'startxref\n$xrefOffset\n%%EOF',
  );
  return Uint8List.fromList(utf8.encode(output.toString()));
}

String _escapePdfString(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)');

class _MemoryPdfStore implements ProjectPdfStore {
  final Map<String, Uint8List> _files = {};

  @override
  Future<String> save({
    required String projectId,
    required String documentId,
    required Uint8List bytes,
  }) async {
    final reference = '$projectId/$documentId.pdf';
    _files[reference] = Uint8List.fromList(bytes);
    return reference;
  }

  @override
  Future<Uint8List?> read(String storageReference) async =>
      _files[storageReference];

  @override
  Future<void> delete(String storageReference) async {
    _files.remove(storageReference);
  }
}

class _IntegrationEmbedder implements TextEmbedder {
  final ValueNotifier<EmbeddingReadiness> _readiness = ValueNotifier(
    const EmbeddingReadiness(status: EmbeddingStatus.ready),
  );

  @override
  ValueListenable<EmbeddingReadiness> get readiness => _readiness;

  @override
  Future<int> countWordPieces(String text) async =>
      text.trim().split(RegExp(r'\s+')).length + 2;

  @override
  Future<List<double>> embed(String text) async => [
    for (var index = 0; index < 384; index++) index == 0 ? 1 : 0,
  ];

  @override
  Future<void> initialize() async {}

  @override
  Future<void> close() async {
    _readiness.dispose();
  }
}
