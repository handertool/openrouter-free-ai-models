import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/models/ai_profile.dart';
import '../data/models/ai_provider.dart';
import '../data/models/project.dart';
import '../logic/memory/project_memory_cubit.dart';
import 'memory_editor_dialog.dart';
import 'theme.dart';

class ProjectMemorySection extends StatelessWidget {
  const ProjectMemorySection({
    super.key,
    required this.project,
    required this.provider,
  });

  final Project project;
  final AiProvider provider;

  Future<void> _editMemory(BuildContext context, [UserMemory? existing]) async {
    final memory = await showDialog<UserMemory>(
      context: context,
      builder: (_) => MemoryEditorDialog(
        existing: existing,
        title: existing == null ? 'Add project memory' : 'Edit project memory',
        textFieldKey: const Key('projectMemoryTextField'),
        saveButtonKey: const Key('saveProjectMemory'),
      ),
    );
    if (memory != null && context.mounted) {
      await context.read<ProjectMemoryCubit>().saveMemory(memory);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BlocBuilder<ProjectMemoryCubit, ProjectMemoryState>(
      builder: (context, state) {
        final cubit = context.read<ProjectMemoryCubit>();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: Insets.lg),
            Text('Project memories', style: theme.textTheme.titleMedium),
            Text(project.name, style: theme.textTheme.titleSmall),
            const SizedBox(height: Insets.xs),
            Text(
              'Enabled memories are stored on this device and shared with '
              '${provider.label} only when chatting in this project.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: Insets.md),
            if (state.busy) const LinearProgressIndicator(),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: Insets.sm),
                child: Text(
                  state.error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            if (!state.loaded && state.error != null)
              TextButton(
                key: const Key('retryProjectMemories'),
                onPressed: state.busy ? null : cubit.load,
                child: const Text('Retry loading'),
              ),
            if (state.loaded)
              for (final memory in state.memories)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Insets.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SwitchListTile(
                        key: Key('projectMemoryEnabled_${memory.id}'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(memory.text),
                        subtitle: memory.category == null
                            ? null
                            : Text(memory.category!.label),
                        value: memory.enabled,
                        onChanged: state.busy
                            ? null
                            : (enabled) {
                                cubit.setMemoryEnabled(memory.id, enabled);
                              },
                      ),
                      Wrap(
                        alignment: WrapAlignment.end,
                        children: [
                          IconButton(
                            key: Key('editProjectMemory_${memory.id}'),
                            tooltip: 'Edit project memory',
                            onPressed: state.busy
                                ? null
                                : () => _editMemory(context, memory),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          IconButton(
                            key: Key('deleteProjectMemory_${memory.id}'),
                            tooltip: 'Delete project memory',
                            onPressed: state.busy
                                ? null
                                : () => cubit.deleteMemory(memory.id),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            OutlinedButton.icon(
              key: const Key('addProjectMemory'),
              onPressed: !state.loaded || state.busy
                  ? null
                  : () => _editMemory(context),
              icon: const Icon(Icons.add),
              label: const Text('Add project memory'),
            ),
          ],
        );
      },
    );
  }
}
