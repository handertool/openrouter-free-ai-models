import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_profile.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/chat_message.dart';
import 'package:openrouter_free_ai_models/data/models/conversation.dart';
import 'package:openrouter_free_ai_models/data/models/document_citation.dart';
import 'package:openrouter_free_ai_models/data/models/document_passage.dart';
import 'package:openrouter_free_ai_models/data/models/project.dart';
import 'package:openrouter_free_ai_models/data/models/project_document.dart';
import 'package:openrouter_free_ai_models/data/storage/chat_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late SqfliteChatRepository repository;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    repository = await SqfliteChatRepository.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
  });

  tearDown(() => repository.close());

  final createdAt = DateTime.fromMillisecondsSinceEpoch(1000);
  final updatedAt = DateTime.fromMillisecondsSinceEpoch(2000);

  Project project(String id) => Project(
    id: id,
    name: 'Project $id',
    provider: AiProvider.openRouter,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );

  ProjectDocument document(String id, String projectId) => ProjectDocument(
    id: id,
    projectId: projectId,
    name: '$id.pdf',
    contentHash: 'hash-$id',
    storageReference: 'local://$id',
    pageCount: 2,
    status: ProjectDocumentStatus.ready,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );

  DocumentPassage passage(
    String id,
    String documentId, {
    required int page,
    Uint8List? embeddingBytes,
    String? embeddingVersion,
  }) => DocumentPassage(
    id: id,
    documentId: documentId,
    pageNumber: page,
    ordinal: 0,
    text: 'Text for $id',
    embeddingBytes: embeddingBytes,
    embeddingVersion: embeddingVersion,
  );

  test('round-trips documents and embedded or lexical-only passages', () async {
    await repository.saveProject(project('project'));
    final pdf = document('doc', 'project');
    final passages = [
      passage(
        'embedded',
        'doc',
        page: 1,
        embeddingBytes: Uint8List.fromList([0, 0, 128, 63]),
        embeddingVersion: 'minilm-revision-chunk-v1',
      ),
      passage('lexical', 'doc', page: 2),
    ];

    await repository.saveProjectDocument(pdf);
    await repository.replaceProjectPassages('project', 'doc', passages);

    expect(await repository.projectDocuments('project'), [pdf]);
    expect(await repository.projectDocument('project', 'doc'), pdf);
    final stored = await repository.projectPassages('project');
    expect(stored.map((item) => item.id), ['embedded', 'lexical']);
    expect(stored.first.embeddingBytes, [0, 0, 128, 63]);
    expect(stored.first.embeddingVersion, 'minilm-revision-chunk-v1');
    expect(stored.last.embeddingBytes, isNull);
    expect(stored.last.embeddingVersion, isNull);
  });

  test('deleting a project cascades document records and passages', () async {
    await repository.saveProject(project('project'));
    await repository.saveProjectDocument(document('doc', 'project'));
    await repository.replaceProjectPassages('project', 'doc', [
      passage('passage', 'doc', page: 1),
    ]);
    await repository.saveConversation(
      Conversation(
        id: 'chat',
        title: 'Chat',
        createdAt: createdAt,
        updatedAt: updatedAt,
        projectId: 'project',
      ),
    );

    await repository.deleteProject('project');

    expect(await repository.projectDocuments('project'), isEmpty);
    expect(await repository.projectPassages('project'), isEmpty);
    expect((await repository.conversation('chat'))?.projectId, isNull);
  });

  test('project PDF consent defaults off and persists when enabled', () async {
    await repository.saveProject(project('project'));

    expect(await repository.hasProjectPdfConsent('project'), isFalse);
    await repository.setProjectPdfConsent('project', true);
    expect(await repository.hasProjectPdfConsent('project'), isTrue);
    await repository.setProjectPdfConsent('project', false);
    expect(await repository.hasProjectPdfConsent('project'), isFalse);
  });

  test('upgrades a version 4 database without losing chats or memories', () async {
    final directory = await Directory.systemTemp.createTemp('project_pdf_v4');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/chat.db';
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, _) async {
          await db.execute('''CREATE TABLE conversations (
              id TEXT PRIMARY KEY, title TEXT NOT NULL,
              created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
              project_id TEXT
            )''');
          await db.execute('''CREATE TABLE messages (
              id TEXT PRIMARY KEY,
              conversation_id TEXT NOT NULL REFERENCES conversations(id)
                ON DELETE CASCADE,
              role TEXT NOT NULL, content TEXT NOT NULL,
              created_at INTEGER NOT NULL, model_id TEXT,
              status TEXT NOT NULL, error_text TEXT, note TEXT,
              live_data INTEGER NOT NULL DEFAULT 0, sources TEXT
            )''');
          await db.execute('''CREATE TABLE projects (
              id TEXT PRIMARY KEY, name TEXT NOT NULL, provider TEXT NOT NULL,
              created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
            )''');
          await db.execute('''CREATE TABLE project_memories (
              id TEXT NOT NULL,
              project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
              memory_json TEXT NOT NULL, updated_at INTEGER NOT NULL,
              PRIMARY KEY (project_id, id)
            )''');
          await db.execute(
            'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
          await db.insert('projects', {
            'id': 'existing-project',
            'name': 'Existing project',
            'provider': AiProvider.openRouter.name,
            'created_at': 1,
            'updated_at': 1,
          });
          await db.insert('conversations', {
            'id': 'existing-chat',
            'title': 'Existing chat',
            'created_at': 1,
            'updated_at': 1,
            'project_id': 'existing-project',
          });
          await db.insert('messages', {
            'id': 'existing-message',
            'conversation_id': 'existing-chat',
            'role': ChatRole.user.name,
            'content': 'Old message',
            'created_at': 1,
            'status': MessageStatus.complete.name,
          });
        },
      ),
    );
    final memory = UserMemory(
      id: 'existing-memory',
      text: 'Old project memory',
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
    await old.insert('project_memories', {
      'id': memory.id,
      'project_id': 'existing-project',
      'memory_json': jsonEncode(memory.toJson()),
      'updated_at': memory.updatedAt.millisecondsSinceEpoch,
    });
    await old.close();

    final upgraded = await SqfliteChatRepository.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(upgraded.close);

    expect(
      (await upgraded.conversation('existing-chat'))?.title,
      'Existing chat',
    );
    expect(
      (await upgraded.messages('existing-chat')).single.content,
      'Old message',
    );
    expect(await upgraded.projectMemories('existing-project'), [memory]);
    expect(await upgraded.projectDocuments('existing-project'), isEmpty);
    await upgraded.saveProjectDocument(document('new-doc', 'existing-project'));
    expect(
      (await upgraded.projectDocuments('existing-project')).single.id,
      'new-doc',
    );
  });

  test('chat message stores PDF citations without replacing web sources', () {
    final message = ChatMessage(
      id: 'reply',
      conversationId: 'chat',
      role: ChatRole.assistant,
      content: 'Answer',
      createdAt: createdAt,
      sources: const [],
      documentCitations: const [
        DocumentCitation(
          documentId: 'doc',
          documentName: 'paper.pdf',
          pageNumber: 2,
          passageId: 'passage',
        ),
      ],
    );

    final restored = ChatMessage.fromRow(message.toRow());

    expect(restored.documentCitations, message.documentCitations);
    expect(restored.sources, isEmpty);
  });
}
