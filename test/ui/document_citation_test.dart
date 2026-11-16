import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/chat_message.dart';
import 'package:openrouter_free_ai_models/data/models/document_citation.dart';
import 'package:openrouter_free_ai_models/data/models/web_source.dart';
import 'package:openrouter_free_ai_models/data/pdf/pdfrx_text_extractor.dart';
import 'package:openrouter_free_ai_models/data/rag/project_knowledge_service.dart';
import 'package:openrouter_free_ai_models/ui/message_bubble.dart';
import 'package:openrouter_free_ai_models/ui/pdf_document_screen.dart';
import 'package:pdfrx/pdfrx.dart';

import '../helpers/fakes.dart';

void main() {
  late InMemoryChatRepository repository;
  late FakeProjectKnowledgeService knowledge;
  late ChatMessage reply;

  setUpAll(() async {
    Pdfrx.cacheDirectoryPath = Directory.systemTemp.path;
    await PdfrxTextExtractor.initialize();
  });

  setUp(() {
    repository = InMemoryChatRepository();
    knowledge = FakeProjectKnowledgeService(repository: repository);
    reply = ChatMessage(
      id: 'reply',
      conversationId: 'chat',
      role: ChatRole.assistant,
      content: 'The paper supports this answer.',
      createdAt: DateTime(2026),
      documentCitations: const [
        DocumentCitation(
          documentId: 'doc',
          documentName: 'research.pdf',
          pageNumber: 2,
          passageId: 'passage',
        ),
      ],
    );
  });

  Future<void> pumpReply(WidgetTester tester) async {
    await tester.pumpWidget(
      RepositoryProvider<ProjectKnowledgeService>.value(
        value: knowledge,
        child: MaterialApp(
          home: Scaffold(
            body: MessageBubble(message: reply, projectId: 'project'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('PDF citation opens the cited document page', (tester) async {
    knowledge.readPdfHandler = (_, _) async => _pdfWithPages(2);
    reply = reply.copyWith(
      sources: const [WebSource(url: 'https://example.com')],
    );
    await pumpReply(tester);

    expect(find.text('research.pdf · p. 2'), findsOneWidget);
    expect(find.text('SOURCES'), findsOneWidget);
    expect(find.text('PDF CITATIONS'), findsOneWidget);
    await tester.tap(find.byKey(const Key('documentCitation-doc-2')));
    await tester.pumpAndSettle();

    final screen = tester.widget<PdfDocumentScreen>(
      find.byType(PdfDocumentScreen),
    );
    expect(screen.projectId, 'project');
    expect(screen.documentId, 'doc');
    expect(screen.pageNumber, 2);
    expect(find.text('research.pdf · Page 2'), findsOneWidget);
    expect(
      tester.widget<PdfViewer>(find.byType(PdfViewer)).initialPageNumber,
      2,
    );
  });

  testWidgets('missing local PDFs retain the citation label and explain why', (
    tester,
  ) async {
    knowledge.readPdfHandler = (_, _) async => null;
    await pumpReply(tester);
    await tester.tap(find.byKey(const Key('documentCitation-doc-2')));
    await tester.pumpAndSettle();

    expect(find.text('research.pdf · Page 2'), findsOneWidget);
    expect(
      find.text('This PDF is no longer available on this device.'),
      findsOneWidget,
    );
  });
}

Uint8List _pdfWithPages(int pageCount) {
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids ['
        '${List.generate(pageCount, (index) => '${index + 3} 0 R').join(' ')}'
        '] /Count $pageCount >>',
    for (var index = 0; index < pageCount; index++)
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >>',
  ];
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
