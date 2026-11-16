import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pdfrx/pdfrx.dart';

import '../data/rag/project_knowledge_service.dart';

class PdfDocumentScreen extends StatefulWidget {
  const PdfDocumentScreen({
    super.key,
    required this.projectId,
    required this.documentId,
    required this.documentName,
    required this.pageNumber,
  });

  final String projectId;
  final String documentId;
  final String documentName;
  final int pageNumber;

  @override
  State<PdfDocumentScreen> createState() => _PdfDocumentScreenState();
}

class _PdfDocumentScreenState extends State<PdfDocumentScreen> {
  late final Future<Uint8List?> _pdf;

  @override
  void initState() {
    super.initState();
    _pdf = context.read<ProjectKnowledgeService>().readPdf(
      projectId: widget.projectId,
      documentId: widget.documentId,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.documentName} · Page ${widget.pageNumber}'),
      ),
      body: FutureBuilder<Uint8List?>(
        future: _pdf,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Text(
                'Could not open ${widget.documentName}: ${snapshot.error}',
              ),
            );
          }
          final bytes = snapshot.data;
          if (bytes == null) {
            return const Center(
              child: Text('This PDF is no longer available on this device.'),
            );
          }
          return PdfViewer.data(
            bytes,
            sourceName: '${widget.projectId}/${widget.documentId}',
            initialPageNumber: widget.pageNumber,
          );
        },
      ),
    );
  }
}
