import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'app.dart';
import 'data/gemini/gemini_client.dart';
import 'data/groq/groq_client.dart';
import 'data/openrouter/openrouter_client.dart';
import 'data/storage/api_key_storage.dart';
import 'data/storage/chat_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // On the web, sqflite runs SQLite as WebAssembly persisted to IndexedDB.
  // Requires web/sqlite3.wasm and web/sqflite_sw.js
  // (`dart run sqflite_common_ffi_web:setup`).
  final repository = await SqfliteChatRepository.open(
    factory: kIsWeb ? databaseFactoryFfiWeb : null,
    path: kIsWeb ? 'chat_history.db' : null,
  );
  runApp(
    FreeChatApp(
      client: OpenRouterClient(),
      geminiClient: GeminiClient(),
      groqClient: GroqClient(),
      keyStorage: ApiKeyStorage(),
      repository: repository,
    ),
  );
}
