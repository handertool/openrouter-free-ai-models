import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:openrouter_free_ai_models/data/models/ai_profile.dart';
import 'package:openrouter_free_ai_models/data/models/chat_message.dart';
import 'package:openrouter_free_ai_models/data/models/conversation.dart';
import 'package:openrouter_free_ai_models/data/models/document_citation.dart';
import 'package:openrouter_free_ai_models/data/models/web_source.dart';
import 'package:openrouter_free_ai_models/data/storage/chat_repository.dart';

void main() {
  late SqfliteChatRepository repo;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    repo = await SqfliteChatRepository.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
  });

  tearDown(() => repo.close());

  final t0 = DateTime.fromMillisecondsSinceEpoch(1000);
  final t1 = DateTime.fromMillisecondsSinceEpoch(2000);

  ChatMessage msg(String id, String conv, DateTime at) => ChatMessage(
    id: id,
    conversationId: conv,
    role: ChatRole.user,
    content: 'text $id',
    createdAt: at,
  );

  test('orders conversations by last update and messages by time', () async {
    await repo.saveConversation(
      Conversation(id: 'c1', title: 'One', createdAt: t0, updatedAt: t0),
    );
    await repo.saveConversation(
      Conversation(id: 'c2', title: 'Two', createdAt: t0, updatedAt: t1),
    );
    await repo.saveMessage(msg('m2', 'c1', t1));
    await repo.saveMessage(msg('m1', 'c1', t0));

    expect((await repo.conversations()).map((c) => c.id), ['c2', 'c1']);
    expect((await repo.messages('c1')).map((m) => m.id), ['m1', 'm2']);
  });

  test('saveMessage upserts and round-trips all fields', () async {
    await repo.saveConversation(
      Conversation(id: 'c', title: 'T', createdAt: t0, updatedAt: t0),
    );
    final reply = ChatMessage(
      id: 'r',
      conversationId: 'c',
      role: ChatRole.assistant,
      content: '',
      createdAt: t0,
      modelId: 'a/alpha:free',
      status: MessageStatus.streaming,
    );
    await repo.saveMessage(reply);
    await repo.saveMessage(
      reply.copyWith(
        content: 'done',
        status: MessageStatus.error,
        errorText: 'boom',
        note: 'Switched',
      ),
    );

    final stored = await repo.messages('c');
    expect(stored, hasLength(1));
    expect(stored.single.content, 'done');
    expect(stored.single.status, MessageStatus.error);
    expect(stored.single.errorText, 'boom');
    expect(stored.single.note, 'Switched');
    expect(stored.single.modelId, 'a/alpha:free');
  });

  test('re-saving a conversation keeps its messages', () async {
    final c = Conversation(id: 'c', title: 'T', createdAt: t0, updatedAt: t0);
    await repo.saveConversation(c);
    await repo.saveMessage(msg('m1', 'c', t0));
    await repo.saveMessage(msg('m2', 'c', t1));

    // Every send/reply bumps updatedAt; this must not delete messages.
    await repo.saveConversation(c.copyWith(updatedAt: t1, title: 'Renamed'));

    expect((await repo.messages('c')).map((m) => m.id), ['m1', 'm2']);
    final stored = await repo.conversation('c');
    expect(stored!.title, 'Renamed');
    expect(stored.updatedAt, t1);
    expect(await repo.conversations(), hasLength(1));
  });

  test('deleting a conversation cascades to its messages', () async {
    await repo.saveConversation(
      Conversation(id: 'c', title: 'T', createdAt: t0, updatedAt: t0),
    );
    await repo.saveMessage(msg('m', 'c', t0));

    await repo.deleteConversation('c');

    expect(await repo.conversations(), isEmpty);
    expect(await repo.messages('c'), isEmpty);
  });

  test('stores live-data flag and cited sources', () async {
    await repo.saveConversation(
      Conversation(id: 'c', title: 'T', createdAt: t0, updatedAt: t0),
    );
    final reply = ChatMessage(
      id: 'r',
      conversationId: 'c',
      role: ChatRole.assistant,
      content: 'Answer',
      createdAt: t0,
      liveData: true,
      sources: const [
        WebSource(url: 'https://en.wikipedia.org/wiki/Gotham', title: 'Gotham'),
      ],
      documentCitations: const [
        DocumentCitation(
          documentId: 'project-paper',
          documentName: 'paper.pdf',
          pageNumber: 3,
          passageId: 'passage',
        ),
      ],
    );
    await repo.saveMessage(reply);
    expect((await repo.messages('c')).single, reply);
  });

  test('upgrades a version 1 database without losing chats', () async {
    final dir = await Directory.systemTemp.createTemp('chat_v1');
    final path = '${dir.path}/chat.db';
    final v1 = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE conversations (id TEXT PRIMARY KEY, title TEXT NOT '
            'NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE messages (id TEXT PRIMARY KEY, conversation_id TEXT '
            'NOT NULL REFERENCES conversations(id) ON DELETE CASCADE, role '
            'TEXT NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT '
            'NULL, model_id TEXT, status TEXT NOT NULL, error_text TEXT, '
            'note TEXT)',
          );
          await db.execute(
            'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
        },
      ),
    );
    await v1.insert('conversations', {
      'id': 'old',
      'title': 'Old chat',
      'created_at': 1,
      'updated_at': 1,
    });
    await v1.insert('messages', {
      'id': 'm',
      'conversation_id': 'old',
      'role': 'user',
      'content': 'Hello from v1',
      'created_at': 1,
      'status': 'complete',
    });
    await v1.close();

    final upgraded = await SqfliteChatRepository.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    final messages = await upgraded.messages('old');
    expect(messages.single.content, 'Hello from v1');
    expect(messages.single.liveData, isFalse);
    expect(messages.single.sources, isEmpty);
    await upgraded.close();
    await dir.delete(recursive: true);
  });

  test('upgrades a version 3 database with project memory storage', () async {
    final dir = await Directory.systemTemp.createTemp('project_memory_v3');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/chat.db';
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, _) async {
          await db.execute('''CREATE TABLE conversations (
              id TEXT PRIMARY KEY, title TEXT NOT NULL,
              created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
              project_id TEXT
            )''');
          await db.execute('''CREATE TABLE messages (
              id TEXT PRIMARY KEY, conversation_id TEXT NOT NULL,
              role TEXT NOT NULL, content TEXT NOT NULL,
              created_at INTEGER NOT NULL, model_id TEXT,
              status TEXT NOT NULL, error_text TEXT, note TEXT,
              live_data INTEGER NOT NULL DEFAULT 0, sources TEXT
            )''');
          await db.execute('''CREATE TABLE projects (
              id TEXT PRIMARY KEY, name TEXT NOT NULL, provider TEXT NOT NULL,
              created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
            )''');
          await db.execute(
            'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
          await db.insert('projects', {
            'id': 'existing-project',
            'name': 'Existing project',
            'provider': 'openRouter',
            'created_at': 1,
            'updated_at': 1,
          });
        },
      ),
    );
    await old.close();

    final upgraded = await SqfliteChatRepository.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(upgraded.close);
    final memory = UserMemory(
      id: 'new-memory',
      text: 'Saved after migration',
      createdAt: t0,
      updatedAt: t0,
    );
    await upgraded.saveProjectMemory('existing-project', memory);

    expect(await upgraded.projectMemories('existing-project'), [memory]);
  });

  test('settings round-trip and overwrite', () async {
    expect(await repo.getSetting('k'), isNull);
    await repo.setSetting('k', 'v1');
    await repo.setSetting('k', 'v2');
    expect(await repo.getSetting('k'), 'v2');
  });
}
