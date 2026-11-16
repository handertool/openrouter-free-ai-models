import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/project_document.dart';
import '../../data/rag/project_knowledge_service.dart';
import '../../data/storage/chat_repository.dart';

class ProjectFilesState extends Equatable {
  const ProjectFilesState({
    this.documents = const [],
    this.loading = false,
    this.importing = false,
    this.removingDocumentId,
    this.error,
    this.notice,
  });

  final List<ProjectDocument> documents;
  final bool loading;
  final bool importing;
  final String? removingDocumentId;
  final String? error;
  final String? notice;

  @override
  List<Object?> get props => [
    documents,
    loading,
    importing,
    removingDocumentId,
    error,
    notice,
  ];

  ProjectFilesState copyWith({
    List<ProjectDocument>? documents,
    bool? loading,
    bool? importing,
    String? removingDocumentId,
    bool clearRemovingDocumentId = false,
    String? error,
    bool clearError = false,
    String? notice,
    bool clearNotice = false,
  }) => ProjectFilesState(
    documents: documents ?? this.documents,
    loading: loading ?? this.loading,
    importing: importing ?? this.importing,
    removingDocumentId: clearRemovingDocumentId
        ? null
        : removingDocumentId ?? this.removingDocumentId,
    error: clearError ? null : error ?? this.error,
    notice: clearNotice ? null : notice ?? this.notice,
  );
}

class ProjectFilesCubit extends Cubit<ProjectFilesState> {
  ProjectFilesCubit({
    required this.projectId,
    required this.repository,
    required this.knowledge,
  }) : super(const ProjectFilesState());

  final String projectId;
  final ChatRepository repository;
  final ProjectKnowledgeService knowledge;

  Future<void> load() async {
    emit(state.copyWith(loading: true, clearError: true, clearNotice: true));
    try {
      final documents = await repository.projectDocuments(projectId);
      if (!isClosed) {
        emit(state.copyWith(documents: documents, loading: false));
      }
    } on StateError catch (error) {
      _loadFailed(error);
    } on UnsupportedError catch (error) {
      _loadFailed(error);
    } on Exception catch (error) {
      _loadFailed(error);
    }
  }

  Future<void> importPdf({
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (state.importing || state.loading || state.removingDocumentId != null) {
      return;
    }
    final previousIds = state.documents.map((document) => document.id).toSet();
    emit(state.copyWith(importing: true, clearError: true, clearNotice: true));
    try {
      final document = await knowledge.importPdf(
        projectId: projectId,
        fileName: fileName,
        bytes: bytes,
      );
      final documents = await repository.projectDocuments(projectId);
      final notice = previousIds.contains(document.id)
          ? 'This PDF is already in this project.'
          : null;
      if (!isClosed) {
        emit(
          state.copyWith(
            documents: documents,
            importing: false,
            notice: notice,
            clearNotice: notice == null,
          ),
        );
      }
    } on StateError catch (error) {
      _importFailed(error);
    } on UnsupportedError catch (error) {
      _importFailed(error);
    } on Exception catch (error) {
      _importFailed(error);
    }
  }

  Future<void> removeDocument(String documentId) async {
    if (state.importing || state.loading || state.removingDocumentId != null) {
      return;
    }
    emit(
      state.copyWith(
        removingDocumentId: documentId,
        clearError: true,
        clearNotice: true,
      ),
    );
    try {
      await knowledge.remove(projectId: projectId, documentId: documentId);
      final documents = await repository.projectDocuments(projectId);
      if (!isClosed) {
        emit(
          state.copyWith(documents: documents, clearRemovingDocumentId: true),
        );
      }
    } on StateError catch (error) {
      _removeFailed(error);
    } on UnsupportedError catch (error) {
      _removeFailed(error);
    } on Exception catch (error) {
      _removeFailed(error);
    }
  }

  void reportError(String message) {
    emit(state.copyWith(error: message));
  }

  void _loadFailed(Object error) {
    if (!isClosed) {
      emit(
        state.copyWith(
          loading: false,
          error: 'Could not load project PDFs: $error',
        ),
      );
    }
  }

  void _importFailed(Object error) {
    if (!isClosed) {
      emit(
        state.copyWith(importing: false, error: 'Could not add PDF: $error'),
      );
    }
  }

  void _removeFailed(Object error) {
    if (!isClosed) {
      emit(
        state.copyWith(
          clearRemovingDocumentId: true,
          error: 'Could not remove PDF: $error',
        ),
      );
    }
  }
}
