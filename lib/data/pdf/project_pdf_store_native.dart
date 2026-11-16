import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'project_pdf_store.dart';

class FileProjectPdfStore implements ProjectPdfStore {
  FileProjectPdfStore({this.rootDirectory});

  final Directory? rootDirectory;

  static final _safeId = RegExp(r'^[A-Za-z0-9_-]+$');

  @override
  Future<String> save({
    required String projectId,
    required String documentId,
    required Uint8List bytes,
  }) async {
    _validateId(projectId);
    _validateId(documentId);
    final reference = 'project-pdfs/$projectId/$documentId.pdf';
    final file = await _fileForReference(reference);
    await file.parent.create(recursive: true);
    try {
      await file.create(exclusive: true);
    } on FileSystemException {
      if (await file.exists()) {
        throw StateError('A PDF with this document ID is already stored.');
      }
      rethrow;
    }
    try {
      await file.writeAsBytes(bytes, flush: true);
    } on FileSystemException catch (error, stackTrace) {
      if (await file.exists()) await file.delete();
      Error.throwWithStackTrace(error, stackTrace);
    }
    return reference;
  }

  @override
  Future<Uint8List?> read(String storageReference) async {
    final file = await _fileForReferenceOrNull(storageReference);
    if (file == null || !await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> delete(String storageReference) async {
    final file = await _fileForReferenceOrNull(storageReference);
    if (file != null && await file.exists()) await file.delete();
  }

  Future<File> _fileForReference(String reference) async {
    final file = await _fileForReferenceOrNull(reference);
    if (file == null) throw ArgumentError.value(reference, 'reference');
    return file;
  }

  Future<File?> _fileForReferenceOrNull(String reference) async {
    final parts = reference.split('/');
    if (parts.length != 3 ||
        parts[0] != 'project-pdfs' ||
        !_safeId.hasMatch(parts[1]) ||
        !parts[2].endsWith('.pdf')) {
      return null;
    }
    final documentId = parts[2].substring(0, parts[2].length - 4);
    if (!_safeId.hasMatch(documentId)) return null;
    final baseDirectory =
        rootDirectory ?? await getApplicationSupportDirectory();
    return File(p.join(baseDirectory.path, parts[0], parts[1], parts[2]));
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

ProjectPdfStore createProjectPdfStore() => FileProjectPdfStore();
