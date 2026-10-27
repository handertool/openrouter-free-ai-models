import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/chat_message.dart';
import '../models/conversation.dart';

abstract class ChatRepository {
  Future<List<Conversation>> conversations();
  Future<Conversation?> conversation(String id);
  Future<List<ChatMessage>> messages(String conversationId);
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
        version: 2,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onUpgrade: (db, oldVersion, _) async {
          if (oldVersion < 2) {
            await db.execute(
              'ALTER TABLE messages '
              'ADD COLUMN live_data INTEGER NOT NULL DEFAULT 0',
            );
            await db.execute('ALTER TABLE messages ADD COLUMN sources TEXT');
          }
        },
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE conversations (
              id TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL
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
              sources TEXT
            )''');
          await db.execute(
            'CREATE INDEX idx_messages_conversation '
            'ON messages(conversation_id, created_at)',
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

  @override
  Future<List<Conversation>> conversations() async {
    final rows = await _db.query('conversations', orderBy: 'updated_at DESC');
    return rows.map(Conversation.fromRow).toList();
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
        final updated = await txn.update(
          'conversations',
          row,
          where: 'id = ?',
          whereArgs: [conversation.id],
        );
        if (updated == 0) await txn.insert('conversations', row);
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
