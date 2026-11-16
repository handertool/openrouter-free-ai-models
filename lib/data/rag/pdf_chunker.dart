import '../models/document_passage.dart';
import '../pdf/pdf_text_extractor.dart';
import 'text_embedder.dart';

class PdfChunker {
  const PdfChunker({
    this.maxWordPieces = 256,
    this.overlapWordPieces = 32,
  }) : assert(maxWordPieces > 0),
       assert(overlapWordPieces >= 0),
       assert(overlapWordPieces < maxWordPieces);

  final int maxWordPieces;
  final int overlapWordPieces;

  Future<List<DocumentPassage>> chunk(
    PdfExtraction extraction, {
    required String documentId,
    required TextEmbedder embedder,
  }) async {
    final passages = <DocumentPassage>[];
    var ordinal = 0;
    for (final page in extraction.pages) {
      final normalizedText = page.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (normalizedText.isEmpty) continue;

      final words = normalizedText.split(' ');
      var start = 0;
      while (start < words.length) {
        var bestEnd = start;
        for (var end = start + 1; end <= words.length; end++) {
          final candidate = words.sublist(start, end).join(' ');
          if (await _count(candidate, embedder) > maxWordPieces) break;
          bestEnd = end;
        }

        if (bestEnd == start) {
          final splitWord = await _splitOversizedWord(words[start], embedder);
          words.replaceRange(start, start + 1, splitWord);
          continue;
        }

        passages.add(
          DocumentPassage(
            id: '$documentId-$ordinal',
            documentId: documentId,
            pageNumber: page.pageNumber,
            ordinal: ordinal,
            text: words.sublist(start, bestEnd).join(' '),
          ),
        );
        ordinal++;
        if (bestEnd == words.length) break;

        var overlapStart = bestEnd;
        while (overlapStart > start) {
          final overlap = words.sublist(overlapStart - 1, bestEnd).join(' ');
          if (await _count(overlap, embedder) > overlapWordPieces) break;
          overlapStart--;
        }
        start = overlapStart < bestEnd ? overlapStart : bestEnd;
      }
    }
    return passages;
  }

  Future<List<String>> _splitOversizedWord(
    String word,
    TextEmbedder embedder,
  ) async {
    final characters = word.runes.toList();
    final segments = <String>[];
    var offset = 0;
    while (offset < characters.length) {
      var low = 1;
      var high = characters.length - offset;
      var bestLength = 0;
      while (low <= high) {
        final middle = (low + high) ~/ 2;
        final candidate = String.fromCharCodes(
          characters.sublist(offset, offset + middle),
        );
        if (await _count(candidate, embedder) <= maxWordPieces) {
          bestLength = middle;
          low = middle + 1;
        } else {
          high = middle - 1;
        }
      }
      if (bestLength == 0) {
        throw StateError('A PDF text segment exceeds the model input limit.');
      }
      segments.add(
        String.fromCharCodes(characters.sublist(offset, offset + bestLength)),
      );
      offset += bestLength;
    }
    return segments;
  }

  Future<int> _count(String text, TextEmbedder embedder) async {
    if (embedder.readiness.value.status == EmbeddingStatus.unavailable) {
      return text.runes.length + 2;
    }
    try {
      return await embedder.countWordPieces(text);
    } on StateError {
      return text.runes.length + 2;
    } on UnsupportedError {
      return text.runes.length + 2;
    } on Exception {
      return text.runes.length + 2;
    }
  }
}
