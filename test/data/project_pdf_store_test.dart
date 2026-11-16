import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/pdf/project_pdf_store_native.dart';

void main() {
  late Directory root;
  late FileProjectPdfStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('project_pdf_store');
    store = FileProjectPdfStore(rootDirectory: root);
  });

  tearDown(() => root.delete(recursive: true));

  test('saves and reads project PDF bytes across store instances', () async {
    final bytes = Uint8List.fromList([37, 80, 68, 70, 45, 49]);
    final reference = await store.save(
      projectId: 'project-1',
      documentId: 'document-1',
      bytes: bytes,
    );
    final reopened = FileProjectPdfStore(rootDirectory: root);

    expect(await reopened.read(reference), bytes);
  });

  test('deletes saved files and treats missing references as absent', () async {
    final reference = await store.save(
      projectId: 'project-1',
      documentId: 'document-1',
      bytes: Uint8List.fromList([1, 2, 3]),
    );

    await store.delete(reference);

    expect(await store.read(reference), isNull);
    expect(await store.read('${root.path}/missing.pdf'), isNull);
    await expectLater(store.delete('${root.path}/missing.pdf'), completes);
  });

  test(
    'rejects duplicate document IDs without overwriting existing bytes',
    () async {
      final original = Uint8List.fromList([1, 2]);
      final reference = await store.save(
        projectId: 'project-1',
        documentId: 'document-1',
        bytes: original,
      );

      await expectLater(
        store.save(
          projectId: 'project-1',
          documentId: 'document-1',
          bytes: Uint8List.fromList([3, 4]),
        ),
        throwsStateError,
      );
      expect(await store.read(reference), original);
    },
  );

  test('rejects unsafe IDs before writing outside the storage root', () async {
    await expectLater(
      store.save(
        projectId: '../outside',
        documentId: 'document-1',
        bytes: Uint8List.fromList([1]),
      ),
      throwsArgumentError,
    );
    expect(await root.list().toList(), isEmpty);
  });
}
