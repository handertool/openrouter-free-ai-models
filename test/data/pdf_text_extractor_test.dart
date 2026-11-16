import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/pdf/pdf_text_extractor.dart';
import 'package:openrouter_free_ai_models/data/pdf/pdfrx_text_extractor.dart';
import 'package:pdfrx/pdfrx.dart';

void main() {
  late PdfTextExtractor extractor;

  setUpAll(() async {
    Pdfrx.cacheDirectoryPath = Directory.systemTemp.path;
    await PdfrxTextExtractor.initialize();
  });

  setUp(() {
    extractor = PdfrxTextExtractor();
  });

  test('extracts text in page order with one-based page numbers', () async {
    final result = await extractor.extract(
      _pdfWithPages(['First page evidence', 'Second page evidence']),
    );

    expect(result.pageCount, 2);
    expect(result.pages.map((page) => page.pageNumber), [1, 2]);
    expect(result.pages.map((page) => page.text), [
      contains('First page evidence'),
      contains('Second page evidence'),
    ]);
  });

  test('keeps pages with no extractable text as empty results', () async {
    final result = await extractor.extract(
      _pdfWithPages([null, 'Text on page two']),
    );

    expect(result.pageCount, 2);
    expect(result.pages.map((page) => page.pageNumber), [1, 2]);
    expect(result.pages.first.text.trim(), isEmpty);
    expect(result.pages.last.text, contains('Text on page two'));
  });

  test('represents a valid zero-page PDF as an empty extraction', () async {
    final result = await extractor.extract(_pdfWithPages([]));

    expect(result.pageCount, 0);
    expect(result.pages, isEmpty);
  });

  test('reports malformed PDF bytes as an extraction error', () async {
    await expectLater(
      extractor.extract(Uint8List.fromList(utf8.encode('not a PDF'))),
      throwsA(isA<PdfTextExtractionException>()),
    );
  });
}

Uint8List _pdfWithPages(List<String?> pageTexts) {
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids '
        '[${[for (var index = 0; index < pageTexts.length; index++) '${4 + index * 2} 0 R'].join(' ')}] '
        '/Count ${pageTexts.length} >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  for (var index = 0; index < pageTexts.length; index++) {
    final pageObject = 4 + index * 2;
    final contentObject = pageObject + 1;
    final text = pageTexts[index];
    final content = text == null
        ? '0 0 m 100 100 l S'
        : 'BT /F1 12 Tf 72 720 Td (${_escapePdfString(text)}) Tj ET';
    objects.add(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] '
      '/Resources << /Font << /F1 3 0 R >> >> /Contents $contentObject 0 R >>',
    );
    objects.add(
      '<< /Length ${utf8.encode(content).length} >>\n'
      'stream\n$content\nendstream',
    );
  }

  final output = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[0];
  for (var index = 0; index < objects.length; index++) {
    offsets.add(utf8.encode(output.toString()).length);
    output.write('${index + 1} 0 obj\n${objects[index]}\nendobj\n');
  }
  final xrefOffset = utf8.encode(output.toString()).length;
  output
    ..write('xref\n0 ${objects.length + 1}\n')
    ..write('0000000000 65535 f \n');
  for (final offset in offsets.skip(1)) {
    output.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  output.write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
    'startxref\n$xrefOffset\n%%EOF',
  );
  return Uint8List.fromList(utf8.encode(output.toString()));
}

String _escapePdfString(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)');
