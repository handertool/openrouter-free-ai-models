import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/project.dart';
import 'package:openrouter_free_ai_models/data/models/project_document.dart';
import 'package:openrouter_free_ai_models/data/rag/project_knowledge_service.dart';
import 'package:openrouter_free_ai_models/data/storage/chat_repository.dart';
import 'package:openrouter_free_ai_models/logic/project_files/project_files_cubit.dart';
import 'package:openrouter_free_ai_models/ui/project_files_screen.dart';

import '../helpers/fakes.dart';

typedef PdfPicker = Future<ProjectPdfFile?> Function({
  required FileType type,
  required List<String> allowedExtensions,
});

void main() {
  late InMemoryChatRepository repository;
  late FakeProjectKnowledgeService knowledge;

  setUp(() async {
    repository = InMemoryChatRepository();
    final now = DateTime(2026);
    await repository.saveProject(
      Project(
        id: 'project',
        name: 'Research',
        provider: AiProvider.openRouter,
        createdAt: now,
        updatedAt: now,
      ),
    );
    knowledge = FakeProjectKnowledgeService(repository: repository);
  });

  Future<void> pumpFiles(WidgetTester tester, {PdfPicker? picker}) async {
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<ChatRepository>.value(value: repository),
          RepositoryProvider<ProjectKnowledgeService>.value(value: knowledge),
        ],
        child: BlocProvider(
          create: (_) => ProjectFilesCubit(
            projectId: 'project',
            repository: repository,
            knowledge: knowledge,
          ),
          child: MaterialApp(
            home: ProjectFilesScreen(projectId: 'project', pdfPicker: picker),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('picks PDFs with bytes and exposes import progress', (
    tester,
  ) async {
    final pending = Completer<ProjectDocument>();
    var pickerType = FileType.any;
    var pickerExtensions = <String>[];
    knowledge.importHandler = (projectId, fileName, bytes) => pending.future;
    Future<ProjectPdfFile?> picker({
      required FileType type,
      required List<String> allowedExtensions,
    }) async {
      pickerType = type;
      pickerExtensions = allowedExtensions;
      return ProjectPdfFile(
        name: 'notes.pdf',
        bytes: Uint8List.fromList([1, 2, 3]),
      );
    }

    await pumpFiles(tester, picker: picker);
    await tester.tap(find.byKey(const Key('addProjectPdfButton')));
    await tester.pump();

    expect(pickerType, FileType.custom);
    expect(pickerExtensions, ['pdf']);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    final document = _document(name: 'notes.pdf');
    await repository.saveProjectDocument(document);
    pending.complete(document);
    await tester.pumpAndSettle();
    expect(find.text('notes.pdf'), findsOneWidget);
    expect(find.textContaining('Ready'), findsOneWidget);
  });

  testWidgets('reports a duplicate upload without adding another row', (
    tester,
  ) async {
    final document = _document(name: 'notes.pdf');
    await repository.saveProjectDocument(document);
    knowledge.importHandler = (_, _, _) async => document;

    await pumpFiles(
      tester,
      picker: _picker(
        ProjectPdfFile(name: 'copy.pdf', bytes: Uint8List.fromList([1])),
      ),
    );
    await tester.tap(find.byKey(const Key('addProjectPdfButton')));
    await tester.pumpAndSettle();

    expect(find.text('This PDF is already in this project.'), findsOneWidget);
    expect(find.text('notes.pdf'), findsOneWidget);
    expect(find.byType(ListTile), findsOneWidget);
  });

  testWidgets('explains that scanned PDFs need OCR', (tester) async {
    knowledge.importHandler = (_, fileName, _) async {
      final document = _document(
        name: fileName,
        status: ProjectDocumentStatus.unsupported,
        errorText: 'No searchable text was found. Scanned PDFs require OCR, which is not available.',
      );
      await repository.saveProjectDocument(document);
      return document;
    };

    await pumpFiles(
      tester,
      picker: _picker(
        ProjectPdfFile(name: 'scan.pdf', bytes: Uint8List.fromList([1])),
      ),
    );
    await tester.tap(find.byKey(const Key('addProjectPdfButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Needs OCR'), findsOneWidget);
    expect(find.textContaining('Scanned PDFs require OCR'), findsOneWidget);
  });

  testWidgets('shows an explicit empty or malformed PDF failure', (
    tester,
  ) async {
    knowledge.importHandler = (_, fileName, _) async {
      final document = _document(
        name: fileName,
        status: ProjectDocumentStatus.failed,
        errorText: 'The PDF contains no readable pages.',
      );
      await repository.saveProjectDocument(document);
      return document;
    };

    await pumpFiles(
      tester,
      picker: _picker(ProjectPdfFile(name: 'empty.pdf', bytes: Uint8List(0))),
    );
    await tester.tap(find.byKey(const Key('addProjectPdfButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not index'), findsOneWidget);
    expect(
      find.textContaining('The PDF contains no readable pages.'),
      findsOneWidget,
    );
  });

  testWidgets('surfaces import exceptions instead of hiding them', (
    tester,
  ) async {
    knowledge.importHandler = (_, _, _) async =>
        throw StateError('Storage is unavailable.');

    await pumpFiles(
      tester,
      picker: _picker(
        ProjectPdfFile(name: 'notes.pdf', bytes: Uint8List.fromList([1])),
      ),
    );
    await tester.tap(find.byKey(const Key('addProjectPdfButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Storage is unavailable.'), findsOneWidget);
  });

  testWidgets('confirms removal and keeps the file when cancelled', (
    tester,
  ) async {
    final document = _document(name: 'notes.pdf');
    await repository.saveProjectDocument(document);
    knowledge.removeHandler = (projectId, documentId) async {
      await repository.deleteProjectDocument(projectId, documentId);
    };

    await pumpFiles(tester);
    await tester.tap(find.byTooltip('Remove notes.pdf'));
    await tester.pumpAndSettle();
    expect(find.text('Remove notes.pdf?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await repository.projectDocument('project', document.id), isNotNull);

    await tester.tap(find.byTooltip('Remove notes.pdf'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove PDF'));
    await tester.pumpAndSettle();
    expect(await repository.projectDocument('project', document.id), isNull);
    expect(find.text('No PDFs in this project yet.'), findsOneWidget);
  });

  testWidgets('surfaces local storage errors when removing a PDF', (
    tester,
  ) async {
    final document = _document(name: 'notes.pdf');
    await repository.saveProjectDocument(document);
    knowledge.removeHandler = (_, _) async =>
        throw StateError('Storage is unavailable.');

    await pumpFiles(tester);
    await tester.tap(find.byTooltip('Remove notes.pdf'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove PDF'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Storage is unavailable.'), findsOneWidget);
    expect(await repository.projectDocument('project', document.id), isNotNull);
  });

  testWidgets('shows the keyword-only retrieval notice', (tester) async {
    knowledge.reducedModeNotifier.value = true;

    await pumpFiles(tester);

    expect(find.textContaining('Keyword search is available'), findsOneWidget);
  });
}

PdfPicker _picker(ProjectPdfFile file) =>
    ({required FileType type, required List<String> allowedExtensions}) async =>
        file;

ProjectDocument _document({
  required String name,
  ProjectDocumentStatus status = ProjectDocumentStatus.ready,
  String? errorText,
}) {
  final now = DateTime(2026);
  return ProjectDocument(
    id: 'doc-${name.toLowerCase()}',
    projectId: 'project',
    name: name,
    contentHash: 'hash-$name',
    storageReference: 'ref-$name',
    pageCount: 2,
    status: status,
    errorText: errorText,
    createdAt: now,
    updatedAt: now,
  );
}
