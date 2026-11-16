import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'project_pdf_store.dart';

class WebProjectPdfStore implements ProjectPdfStore {
  static const _databaseName = 'project-pdf-files';
  static const _storeName = 'pdfs';
  static final _safeId = RegExp(r'^[A-Za-z0-9_-]+$');

  @override
  Future<String> save({
    required String projectId,
    required String documentId,
    required Uint8List bytes,
  }) async {
    _validateId(projectId);
    _validateId(documentId);
    final key = '$projectId/$documentId';
    await _run<void>('readwrite', (store) async {
      await _request(store.add(base64Encode(bytes).toJS, key.toJS), (_) {});
    });
    return 'project-pdf:$key';
  }

  @override
  Future<Uint8List?> read(String storageReference) async {
    final key = _keyForReference(storageReference);
    if (key == null) return null;
    return _run<Uint8List?>('readonly', (store) async {
      final result = await _request<JSAny?>(
        store.get(key.toJS),
        (value) => value,
      );
      if (result.isUndefinedOrNull) return null;
      return Uint8List.fromList(base64Decode((result as JSString).toDart));
    });
  }

  @override
  Future<void> delete(String storageReference) async {
    final key = _keyForReference(storageReference);
    if (key == null) return;
    await _run<void>('readwrite', (store) async {
      await _request(store.delete(key.toJS), (_) {});
    });
  }

  Future<T> _run<T>(
    String mode,
    Future<T> Function(web.IDBObjectStore store) action,
  ) async {
    final database = await _openDatabase();
    try {
      final transaction = database.transaction(_storeName.toJS, mode);
      return await action(transaction.objectStore(_storeName));
    } finally {
      database.close();
    }
  }

  Future<web.IDBDatabase> _openDatabase() {
    final request = web.window.indexedDB.open(_databaseName, 1);
    final result = Completer<web.IDBDatabase>();
    request.onupgradeneeded = ((web.Event _) {
      final database = request.result as web.IDBDatabase;
      if (!database.objectStoreNames.contains(_storeName)) {
        database.createObjectStore(_storeName);
      }
    }).toJS;
    request.onsuccess = ((web.Event _) {
      if (!result.isCompleted) {
        result.complete(request.result as web.IDBDatabase);
      }
    }).toJS;
    request.onerror = ((web.Event _) {
      if (!result.isCompleted) {
        result.completeError(
          StateError(request.error?.message ?? 'Could not open PDF storage.'),
        );
      }
    }).toJS;
    return result.future;
  }

  Future<T> _request<T>(
    web.IDBRequest request,
    T Function(JSAny? value) convert,
  ) {
    final result = Completer<T>();
    request.onsuccess = ((web.Event _) {
      if (!result.isCompleted) result.complete(convert(request.result));
    }).toJS;
    request.onerror = ((web.Event _) {
      if (!result.isCompleted) {
        result.completeError(
          StateError(request.error?.message ?? 'PDF storage request failed.'),
        );
      }
    }).toJS;
    return result.future;
  }

  String? _keyForReference(String reference) {
    if (!reference.startsWith('project-pdf:')) return null;
    final parts = reference.substring('project-pdf:'.length).split('/');
    if (parts.length != 2 ||
        !_safeId.hasMatch(parts[0]) ||
        !_safeId.hasMatch(parts[1])) {
      return null;
    }
    return '${parts[0]}/${parts[1]}';
  }

  void _validateId(String id) {
    if (!_safeId.hasMatch(id)) {
      throw ArgumentError.value(
        id,
        'id',
        'Must contain only letters, digits, _ or -.',
      );
    }
  }
}

ProjectPdfStore createProjectPdfStore() => WebProjectPdfStore();
