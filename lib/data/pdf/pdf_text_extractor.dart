import 'dart:typed_data';

class PdfPageText {
  const PdfPageText({required this.pageNumber, required this.text});

  final int pageNumber;
  final String text;
}

class PdfExtraction {
  const PdfExtraction({required this.pageCount, required this.pages});

  final int pageCount;
  final List<PdfPageText> pages;
}

abstract interface class PdfTextExtractor {
  Future<PdfExtraction> extract(Uint8List bytes);
}

class PdfTextExtractionException implements Exception {
  const PdfTextExtractionException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => cause == null
      ? 'PdfTextExtractionException: $message'
      : 'PdfTextExtractionException: $message ($cause)';
}
