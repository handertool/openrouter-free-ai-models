import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/conversation.dart';
import '../../data/storage/chat_repository.dart';

class ConversationsCubit extends Cubit<List<Conversation>> {
  ConversationsCubit({required this._repository}) : super(const []);

  final ChatRepository _repository;

  Future<void> load() async => emit(await _repository.conversations());

  Future<void> delete(String id) async {
    // Remove optimistically so swipe-to-dismiss never sees a stale item.
    emit(state.where((c) => c.id != id).toList());
    await _repository.deleteConversation(id);
    await load();
  }
}
