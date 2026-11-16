import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/models/project_document.dart';
import '../data/rag/project_knowledge_service.dart';
import '../logic/project_files/project_files_cubit.dart';

typedef ProjectPdfPicker = Future<ProjectPdfFile?> Function({
  required FileType type,
  required List<String> allowedExtensions,
});

class ProjectPdfFile {
  const ProjectPdfFile({required this.name, required this.bytes});

  final String name;
  final Uint8List? bytes;
}

class ProjectFilesScreen extends StatelessWidget {
  const ProjectFilesScreen({
    super.key,
    required this.projectId,
    this.pdfPicker,
  });

  final String projectId;
  final ProjectPdfPicker? pdfPicker;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sources')),
    body: ProjectFilesPanel(key: ValueKey(projectId), pdfPicker: pdfPicker),
  );
}

class ProjectFilesPanel extends StatefulWidget {
  const ProjectFilesPanel({super.key, this.pdfPicker});

  final ProjectPdfPicker? pdfPicker;

  @override
  State<ProjectFilesPanel> createState() => _ProjectFilesPanelState();
}

class _ProjectFilesPanelState extends State<ProjectFilesPanel> {
  @override
  void initState() {
    super.initState();
    context.read<ProjectFilesCubit>().load();
  }

  Future<void> _addPdf() async {
    final cubit = context.read<ProjectFilesCubit>();
    final picker = widget.pdfPicker ?? _pickPdf;
    try {
      final file = await picker(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      if (!mounted || file == null) return;
      final bytes = file.bytes;
      if (bytes == null) {
        cubit.reportError('Could not read the selected PDF. Please try again.');
        return;
      }
      if (!file.name.toLowerCase().endsWith('.pdf')) {
        cubit.reportError('Choose a PDF file.');
        return;
      }
      await cubit.importPdf(fileName: file.name, bytes: bytes);
    } on StateError catch (error) {
      if (mounted) cubit.reportError('Could not choose a PDF: $error');
    } on UnsupportedError catch (error) {
      if (mounted) cubit.reportError('Could not choose a PDF: $error');
    } on Exception catch (error) {
      if (mounted) cubit.reportError('Could not choose a PDF: $error');
    }
  }

  Future<ProjectPdfFile?> _pickPdf({
    required FileType type,
    required List<String> allowedExtensions,
  }) async {
    final result = await FilePicker.pickFile(
      type: type,
      allowedExtensions: allowedExtensions,
    );
    if (result == null) return null;
    return ProjectPdfFile(name: result.name, bytes: await result.readAsBytes());
  }

  Future<void> _remove(ProjectDocument document) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove ${document.name}?'),
        content: const Text(
          'The PDF and its searchable passages will be removed from this project.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove PDF'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await context.read<ProjectFilesCubit>().removeDocument(document.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final knowledge = context.read<ProjectKnowledgeService>();
    return Column(
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: knowledge.reducedMode,
          builder: (context, reducedMode, _) => reducedMode
              ? const MaterialBanner(
                  content: Text(
                    'Keyword search is available, but semantic search is unavailable.',
                  ),
                  leading: Icon(Icons.info_outline),
                  actions: [SizedBox.shrink()],
                )
              : const SizedBox.shrink(),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('PDFs and extracted text stay on this device.'),
          ),
        ),
        BlocBuilder<ProjectFilesCubit, ProjectFilesState>(
          builder: (context, state) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  key: const Key('addProjectPdfButton'),
                  onPressed:
                      state.importing ||
                          state.loading ||
                          state.removingDocumentId != null
                      ? null
                      : _addPdf,
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Add PDF'),
                ),
                if (state.importing) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  const Text('Adding and indexing PDF…'),
                ],
                if (state.notice case final notice?) ...[
                  const SizedBox(height: 12),
                  Text(notice, key: const Key('projectFilesNotice')),
                ],
                if (state.error case final error?) ...[
                  const SizedBox(height: 12),
                  Text(error, key: const Key('projectFilesError')),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: BlocBuilder<ProjectFilesCubit, ProjectFilesState>(
            builder: (context, state) {
              if (state.loading) {
                return const Center(child: CircularProgressIndicator());
              }
              if (state.documents.isEmpty) {
                return Center(
                  child: Text(
                    state.error == null
                        ? 'No PDFs in this project yet.'
                        : 'Could not load project PDFs.',
                  ),
                );
              }
              return ListView(
                children: [
                  for (final document in state.documents)
                    ListTile(
                      leading: const Icon(Icons.picture_as_pdf_outlined),
                      title: Text(document.name),
                      subtitle: Text(
                        [
                          '${document.pageCount} ${document.pageCount == 1 ? 'page' : 'pages'}',
                          _statusLabel(document.status),
                          ?document.errorText,
                        ].join(' · '),
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove ${document.name}',
                        onPressed:
                            state.importing ||
                                state.loading ||
                                state.removingDocumentId != null
                            ? null
                            : () => _remove(document),
                        icon: state.removingDocumentId == document.id
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.delete_outline),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  String _statusLabel(ProjectDocumentStatus status) => switch (status) {
    ProjectDocumentStatus.processing => 'Indexing',
    ProjectDocumentStatus.ready => 'Ready',
    ProjectDocumentStatus.unsupported => 'Needs OCR',
    ProjectDocumentStatus.failed => 'Could not index',
  };
}
