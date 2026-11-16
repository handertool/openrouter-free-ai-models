import 'dart:typed_data';

import 'project_pdf_store_native.dart'
    if (dart.library.js_interop) 'project_pdf_store_web.dart'
    as platform_store;

abstract interface class ProjectPdfStore {
  Future<String> save({
    required String projectId,
    required String documentId,
    required Uint8List bytes,
  });

  Future<Uint8List?> read(String storageReference);

  Future<void> delete(String storageReference);
}

ProjectPdfStore createProjectPdfStore() =>
    platform_store.createProjectPdfStore();
