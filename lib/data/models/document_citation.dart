import 'package:equatable/equatable.dart';

class DocumentCitation extends Equatable {
  const DocumentCitation({
    required this.documentId,
    required this.documentName,
    required this.pageNumber,
    required this.passageId,
  });

  final String documentId;
  final String documentName;
  final int pageNumber;
  final String passageId;

  Map<String, Object?> toJson() => {
    'documentId': documentId,
    'documentName': documentName,
    'pageNumber': pageNumber,
    'passageId': passageId,
  };

  factory DocumentCitation.fromJson(Map<String, dynamic> json) =>
      DocumentCitation(
        documentId: json['documentId'] as String,
        documentName: json['documentName'] as String,
        pageNumber: json['pageNumber'] as int,
        passageId: json['passageId'] as String,
      );

  @override
  List<Object?> get props => [documentId, documentName, pageNumber, passageId];
}
