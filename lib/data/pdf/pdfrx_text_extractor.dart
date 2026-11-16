import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart' as pdfrx;

import 'pdf_text_extractor.dart';

class PdfrxTextExtractor implements PdfTextExtractor {
  static Future<void>? _initialization;

  static Future<void> initialize() =>
      _initialization ??= pdfrx.pdfrxFlutterInitialize();

  @override
  Future<PdfExtraction> extract(Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw const PdfTextExtractionException('The PDF file is empty.');
    }

    await initialize();
    late final pdfrx.PdfDocument document;
    try {
      document = await pdfrx.PdfDocument.openData(bytes);
    } on Exception catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PdfTextExtractionException('Could not open the PDF.', cause: error),
        stackTrace,
      );
    }

    try {
      final pages = <PdfPageText>[];
      for (var index = 0; index < document.pages.length; index++) {
        final text = await document.pages[index].loadText();
        pages.add(
          PdfPageText(pageNumber: index + 1, text: text?.fullText ?? ''),
        );
      }
      return PdfExtraction(pageCount: document.pages.length, pages: pages);
    } on Exception catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PdfTextExtractionException(
          'Could not extract PDF page text.',
          cause: error,
        ),
        stackTrace,
      );
    } finally {
      await document.dispose();
    }
  }
}
