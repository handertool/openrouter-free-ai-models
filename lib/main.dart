import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'app.dart';
import 'data/gemini/gemini_client.dart';
import 'data/groq/groq_client.dart';
import 'data/openrouter/openrouter_client.dart';
import 'data/pdf/pdfrx_text_extractor.dart';
import 'data/rag/minilm_text_embedder.dart';
import 'data/storage/api_key_storage.dart';
import 'data/storage/chat_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await PdfrxTextExtractor.initialize();
  } on Exception catch (error, stackTrace) {
    debugPrint('PDF text extraction initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
  try {
    await MiniLmTextEmbedder.initializeRuntime();
  } on StateError catch (error, stackTrace) {
    debugPrint('Local embedding runtime initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  } on Exception catch (error, stackTrace) {
    debugPrint('Local embedding runtime initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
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
