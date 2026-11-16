import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/ai_profile.dart';
import '../models/ai_provider.dart';
import '../models/chat_message.dart';
import '../models/conversation.dart';
import '../models/document_passage.dart';
import '../models/project.dart';
import '../models/project_document.dart';

abstract class ChatRepository {
  Future<List<Conversation>> conversations();
  Future<List<Project>> projects({AiProvider? provider});
  Future<Project?> project(String id);
  Future<void> saveProject(Project project);
  Future<void> deleteProject(String id);
  Future<List<UserMemory>> projectMemories(String projectId);
  Future<void> saveProjectMemory(String projectId, UserMemory memory);
  Future<void> deleteProjectMemory(String projectId, String memoryId);
  Future<List<ProjectDocument>> projectDocuments(String projectId);
  Future<ProjectDocument?> projectDocument(String projectId, String documentId);
  Future<void> saveProjectDocument(ProjectDocument document);
  Future<void> deleteProjectDocument(String projectId, String documentId);
  Future<void> replaceProjectPassages(
    String projectId,
    String documentId,
    List<DocumentPassage> passages,
  );
  Future<List<DocumentPassage>> projectPassages(String projectId);
  Future<bool> hasProjectPdfConsent(String projectId);
  Future<void> setProjectPdfConsent(String projectId, bool consented);

  /// Changes a saved conversation's project without changing its messages.
  Future<void> moveConversationToProject(
    String conversationId,
    String? projectId,
  );
  Future<Conversation?> conversation(String id);
  Future<List<ChatMessage>> messages(String conversationId);

  /// Creates a conversation or updates its metadata, preserving existing membership.
  Future<void> saveConversation(Conversation conversation);
  Future<void> saveMessage(ChatMessage message);
  Future<void> deleteMessage(String id);
  Future<void> deleteConversation(String id);
  Future<String?> getSetting(String key);
  Future<void> setSetting(String key, String value);
}

class SqfliteChatRepository implements ChatRepository {
  SqfliteChatRepository._(this._db);

  final Database _db;

  static Future<SqfliteChatRepository> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final dbPath =
        path ?? p.join(await dbFactory.getDatabasesPath(), 'chat_history.db');
    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 5,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onUpgrade: (db, oldVersion, _) async {
          if (oldVersion < 2) {
            await db.execute(
              'ALTER TABLE messages '
              'ADD COLUMN live_data INTEGER NOT NULL DEFAULT 0',
            );
            await db.execute('ALTER TABLE messages ADD COLUMN sources TEXT');
          }
          if (oldVersion < 3) {
            await db.execute(
              'ALTER TABLE conversations ADD COLUMN project_id TEXT',
            );
            await db.execute('''CREATE TABLE projects (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              provider TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL
            )''');
            await db.execute(
              'CREATE INDEX idx_projects_provider_updated '
              'ON projects(provider, updated_at DESC)',
            );
            await db.execute(
              'CREATE INDEX idx_conversations_project_updated '
              'ON conversations(project_id, updated_at DESC)',
            );
          }
          if (oldVersion < 4) {
            await _createProjectMemories(db);
          }
          if (oldVersion < 5) {
            await db.execute(
              'ALTER TABLE messages ADD COLUMN document_sources TEXT',
            );
            await _createProjectDocuments(db);
          }
        },
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE conversations (
              id TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              project_id TEXT
            )''');
          await db.execute('''
            CREATE TABLE messages (
              id TEXT PRIMARY KEY,
              conversation_id TEXT NOT NULL
                REFERENCES conversations(id) ON DELETE CASCADE,
              role TEXT NOT NULL,
              content TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              model_id TEXT,
              status TEXT NOT NULL,
              error_text TEXT,
              note TEXT,
              live_data INTEGER NOT NULL DEFAULT 0,
              sources TEXT,
              document_sources TEXT
            )''');
          await db.execute(
            'CREATE INDEX idx_messages_conversation '
            'ON messages(conversation_id, created_at)',
          );
          await db.execute('''CREATE TABLE projects (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            provider TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          )''');
          await db.execute(
            'CREATE INDEX idx_projects_provider_updated '
            'ON projects(provider, updated_at DESC)',
          );
          await _createProjectMemories(db);
          await _createProjectDocuments(db);
          await db.execute(
            'CREATE INDEX idx_conversations_project_updated '
            'ON conversations(project_id, updated_at DESC)',
          );
          await db.execute(
            'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
        },
      ),
    );
    return SqfliteChatRepository._(db);
  }

  Future<void> close() => _db.close();

  static Future<void> _createProjectMemories(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE project_memories (
      id TEXT NOT NULL,
      project_id TEXT NOT NULL
        REFERENCES projects(id) ON DELETE CASCADE,
      memory_json TEXT NOT NULL,
      updated_at INTEGER NOT NULL,
      PRIMARY KEY (project_id, id)
    )''');
    await db.execute(
      'CREATE INDEX idx_project_memories_project_updated '
      'ON project_memories(project_id, updated_at DESC)',
    );
  }

  static Future<void> _createProjectDocuments(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE project_documents (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL
        REFERENCES projects(id) ON DELETE CASCADE,
      name TEXT NOT NULL,
      content_hash TEXT NOT NULL,
      storage_reference TEXT NOT NULL,
      page_count INTEGER NOT NULL,
      status TEXT NOT NULL,
      error_text TEXT,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )''');
    await db.execute(
      'CREATE INDEX idx_project_documents_project_created '
      'ON project_documents(project_id, created_at DESC)',
    );
    await db.execute('''CREATE TABLE project_document_passages (
      id TEXT PRIMARY KEY,
      document_id TEXT NOT NULL
        REFERENCES project_documents(id) ON DELETE CASCADE,
      page_number INTEGER NOT NULL,
      ordinal INTEGER NOT NULL,
      text TEXT NOT NULL,
      embedding_bytes BLOB,
      embedding_version TEXT
    )''');
    await db.execute(
      'CREATE INDEX idx_project_document_passages_document_order '
      'ON project_document_passages(document_id, page_number, ordinal)',
    );
  }

  @override
  Future<List<Conversation>> conversations() async {
    final rows = await _db.query('conversations', orderBy: 'updated_at DESC');
    return rows.map(Conversation.fromRow).toList();
  }

  @override
  Future<List<Project>> projects({AiProvider? provider}) async {
    final rows = await _db.query(
      'projects',
      where: provider == null ? null : 'provider = ?',
      whereArgs: provider == null ? null : [provider.name],
      orderBy: 'updated_at DESC, name COLLATE NOCASE ASC',
    );
    return rows.map(Project.fromRow).toList();
  }

  @override
  Future<Project?> project(String id) async {
    final rows = await _db.query('projects', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Project.fromRow(rows.first);
  }

  @override
  Future<void> saveProject(Project project) => _db.transaction((txn) async {
    final row = project.toRow();
    final updated = await txn.update(
      'projects',
      row,
      where: 'id = ?',
      whereArgs: [project.id],
    );
    if (updated == 0) await txn.insert('projects', row);
  });

  @override
  Future<void> deleteProject(String id) => _db.transaction((txn) async {
    await txn.update(
      'conversations',
      {'project_id': null},
      where: 'project_id = ?',
      whereArgs: [id],
    );
    await txn.delete(
      'settings',
      where: 'key = ?',
      whereArgs: ['project_pdf_consent_$id'],
    );
    await txn.delete('projects', where: 'id = ?', whereArgs: [id]);
  });

  @override
  Future<List<UserMemory>> projectMemories(String projectId) async {
    final rows = await _db.query(
      'project_memories',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'updated_at DESC, rowid DESC',
    );
    return [
      for (final row in rows)
        UserMemory.fromJson(
          Map<String, dynamic>.from(
            jsonDecode(row['memory_json'] as String) as Map,
          ),
        ),
    ];
  }

  @override
  Future<void> saveProjectMemory(String projectId, UserMemory memory) =>
      _db.transaction((txn) async {
        await _ensureProjectExists(txn, projectId);
        await txn.insert('project_memories', {
          'id': memory.id,
          'project_id': projectId,
          'memory_json': jsonEncode(memory.toJson()),
          'updated_at': memory.updatedAt.millisecondsSinceEpoch,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      });

  @override
  Future<void> deleteProjectMemory(String projectId, String memoryId) =>
      _db.delete(
        'project_memories',
        where: 'project_id = ? AND id = ?',
        whereArgs: [projectId, memoryId],
      );

  @override
  Future<List<ProjectDocument>> projectDocuments(String projectId) async {
    final rows = await _db.query(
      'project_documents',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'created_at DESC, rowid DESC',
    );
    return rows.map(ProjectDocument.fromRow).toList();
  }

  @override
  Future<ProjectDocument?> projectDocument(
    String projectId,
    String documentId,
  ) async {
    final rows = await _db.query(
      'project_documents',
      where: 'project_id = ? AND id = ?',
      whereArgs: [projectId, documentId],
      limit: 1,
    );
    return rows.isEmpty ? null : ProjectDocument.fromRow(rows.first);
  }

  @override
  Future<void> saveProjectDocument(ProjectDocument document) =>
      _db.transaction((txn) async {
        await _ensureProjectExists(txn, document.projectId);
        final existing = await txn.query(
          'project_documents',
          columns: ['project_id'],
          where: 'id = ?',
          whereArgs: [document.id],
          limit: 1,
        );
        if (existing.isNotEmpty &&
            existing.first['project_id'] != document.projectId) {
          throw StateError('Document is already owned by another project.');
        }
        final row = document.toRow();
        final updated = await txn.update(
          'project_documents',
          row,
          where: 'id = ?',
          whereArgs: [document.id],
        );
        if (updated == 0) await txn.insert('project_documents', row);
      });

  @override
  Future<void> deleteProjectDocument(String projectId, String documentId) =>
      _db.transaction((txn) async {
        await txn.delete(
          'project_documents',
          where: 'project_id = ? AND id = ?',
          whereArgs: [projectId, documentId],
        );
      });

  @override
  Future<void> replaceProjectPassages(
    String projectId,
    String documentId,
    List<DocumentPassage> passages,
  ) => _db.transaction((txn) async {
    final documents = await txn.query(
      'project_documents',
      columns: ['id'],
      where: 'project_id = ? AND id = ?',
      whereArgs: [projectId, documentId],
      limit: 1,
    );
    if (documents.isEmpty) throw StateError('Project document not found.');
    if (passages.any((passage) => passage.documentId != documentId)) {
      throw ArgumentError(
        'Every passage must belong to the requested document.',
      );
    }
    await txn.delete(
      'project_document_passages',
      where: 'document_id = ?',
      whereArgs: [documentId],
    );
    for (final passage in passages) {
      await txn.insert('project_document_passages', passage.toRow());
    }
  });

  @override
  Future<List<DocumentPassage>> projectPassages(String projectId) async {
    final rows = await _db.rawQuery(
      '''SELECT passages.*
         FROM project_document_passages AS passages
         INNER JOIN project_documents AS documents
           ON documents.id = passages.document_id
         WHERE documents.project_id = ?
         ORDER BY passages.page_number, passages.ordinal''',
      [projectId],
    );
    return rows.map(DocumentPassage.fromRow).toList();
  }

  @override
  Future<bool> hasProjectPdfConsent(String projectId) async =>
      await getSetting('project_pdf_consent_$projectId') == 'true';

  @override
  Future<void> setProjectPdfConsent(String projectId, bool consented) =>
      _db.transaction((txn) async {
        await _ensureProjectExists(txn, projectId);
        await txn.insert('settings', {
          'key': 'project_pdf_consent_$projectId',
          'value': '$consented',
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      });

  @override
  Future<void> moveConversationToProject(
    String conversationId,
    String? projectId,
  ) => _db.transaction((txn) async {
    await _ensureProjectExists(txn, projectId);
    final updated = await txn.update(
      'conversations',
      {'project_id': projectId},
      where: 'id = ?',
      whereArgs: [conversationId],
    );
    if (updated == 0) throw StateError('Conversation not found.');
  });

  Future<void> _ensureProjectExists(
    DatabaseExecutor database,
    String? projectId,
  ) async {
    if (projectId == null) return;
    final projects = await database.query(
      'projects',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [projectId],
      limit: 1,
    );
    if (projects.isEmpty) throw StateError('Project not found.');
  }

  @override
  Future<Conversation?> conversation(String id) async {
    final rows = await _db.query(
      'conversations',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : Conversation.fromRow(rows.first);
  }

  @override
  Future<List<ChatMessage>> messages(String conversationId) async {
    final rows = await _db.query(
      'messages',
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
      orderBy: 'created_at ASC, rowid ASC',
    );
    return rows.map(ChatMessage.fromRow).toList();
  }

  // Never INSERT OR REPLACE here: REPLACE deletes the existing row first,
  // and with `ON DELETE CASCADE` that deletes every message in the chat.
  @override
  Future<void> saveConversation(Conversation conversation) =>
      _db.transaction((txn) async {
        final row = conversation.toRow();
        final metadata = Map<String, Object?>.of(row)..remove('project_id');
        final updated = await txn.update(
          'conversations',
          metadata,
          where: 'id = ?',
          whereArgs: [conversation.id],
        );
        if (updated == 0) {
          await _ensureProjectExists(txn, conversation.projectId);
          await txn.insert('conversations', row);
        }
      });

  // Upsert without REPLACE so the row keeps its rowid (used as a sort
  // tie-breaker) and REPLACE's implicit delete never fires cascades.
  @override
  Future<void> saveMessage(ChatMessage message) async {
    final row = message.toRow();
    final updated = await _db.update(
      'messages',
      row,
      where: 'id = ?',
      whereArgs: [message.id],
    );
    if (updated == 0) await _db.insert('messages', row);
  }

  @override
  Future<void> deleteMessage(String id) =>
      _db.delete('messages', where: 'id = ?', whereArgs: [id]);

  @override
  Future<void> deleteConversation(String id) =>
      _db.delete('conversations', where: 'id = ?', whereArgs: [id]);

  @override
  Future<String?> getSetting(String key) async {
    final rows = await _db.query(
      'settings',
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  @override
  Future<void> setSetting(String key, String value) => _db.insert('settings', {
    'key': key,
    'value': value,
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}
