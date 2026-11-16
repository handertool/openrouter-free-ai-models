import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/storage/chat_repository.dart';
import '../data/models/conversation.dart';
import '../data/models/project.dart';
import '../logic/api_key/api_key_cubit.dart';
import '../logic/chat/chat_bloc.dart';
import '../logic/context/context_cubit.dart';
import '../logic/conversations/conversations_cubit.dart';
import '../logic/models/models_cubit.dart';
import '../logic/memory/memory_cubit.dart';
import '../logic/memory/project_memory_cubit.dart';
import '../logic/projects/projects_cubit.dart';
import '../logic/usage/usage_cubit.dart';
import 'api_key_sheet.dart';
import 'ai_profile_screen.dart';
import 'context_settings_screen.dart';
import 'provider_settings_screen.dart';
import 'theme.dart';
import 'widgets/bat_signal.dart';

/// Chat history with search and date groups, plus settings. Used as the
/// drawer on phones and as a permanent side panel on wide screens.
class ConversationsPanel extends StatefulWidget {
  const ConversationsPanel({super.key, this.closeOnSelect = true});

  /// Pops the enclosing drawer after an action.
  final bool closeOnSelect;

  @override
  State<ConversationsPanel> createState() => _ConversationsPanelState();
}

class _ConversationsPanelState extends State<ConversationsPanel> {
  String _query = '';

  void _close() {
    if (widget.closeOnSelect) Navigator.of(context).maybePop();
  }

  void _open(String? id) {
    context.read<ChatBloc>().add(ChatConversationOpened(id));
    _close();
  }

  Future<String?> _projectNameDialog({String? initialName}) async {
    var name = initialName ?? '';
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(initialName == null ? 'New project' : 'Rename project'),
          content: TextFormField(
            key: const Key('projectNameField'),
            initialValue: initialName ?? '',
            onChanged: (value) => setDialogState(() => name = value),
            autofocus: true,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Project name'),
            onFieldSubmitted: (_) => Navigator.pop(dialogContext, name),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('saveProjectButton'),
              onPressed: () => Navigator.pop(dialogContext, name),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectProject(String? id) async {
    final projects = context.read<ProjectsCubit>();
    final chat = context.read<ChatBloc>();
    final conversations = context.read<ConversationsCubit>();
    final navigator = Navigator.of(context);
    try {
      await projects.select(id);
    } on Exception {
      if (mounted) {
        _showProjectError('Could not switch projects. Please try again.');
      }
      return;
    } on StateError {
      if (mounted) {
        _showProjectError('Could not switch projects. Please try again.');
      }
      return;
    }
    if (!mounted || !navigator.mounted) return;
    chat.add(ChatProjectChanged(id));
    await conversations.load();
    if (widget.closeOnSelect) await navigator.maybePop();
  }

  Future<void> _handleProjectAction(String action) async {
    if (context.read<ChatBloc>().isBusy) {
      _showProjectError(
        'Wait for the current message to finish before switching projects.',
      );
      return;
    }
    if (action == 'general') {
      await _selectProject(null);
      return;
    }
    final projectsCubit = context.read<ProjectsCubit>();
    final chat = context.read<ChatBloc>();
    final conversations = context.read<ConversationsCubit>();
    final navigator = Navigator.of(context);
    final active = projectsCubit.state.activeProject;
    if (action == 'create') {
      final name = await _projectNameDialog();
      if (name == null || !mounted) return;
      if (name.trim().isEmpty) {
        _showProjectError('Project names must be 1 to 60 characters.');
        return;
      }
      try {
        final project = await projectsCubit.create(name);
        if (!mounted) return;
        chat.add(ChatProjectChanged(project.id));
        await conversations.load();
        if (widget.closeOnSelect) navigator.maybePop();
      } on ProjectCreatedButNotSelected {
        if (mounted) {
          _showProjectError(
            'Project created, but could not be selected. Please choose it again.',
          );
        }
      } on ArgumentError {
        if (mounted) {
          _showProjectError('Project names must be 1 to 60 characters.');
        }
      } on Exception {
        if (mounted) {
          _showProjectError('Could not create the project. Please try again.');
        }
      } on StateError {
        if (mounted) {
          _showProjectError('Could not create the project. Please try again.');
        }
      }
      return;
    }
    if (projectsCubit.state.projects.any((project) => project.id == action)) {
      await _selectProject(action);
    }
    if (action == 'rename' && active != null) {
      final name = await _projectNameDialog(initialName: active.name);
      if (name == null || !mounted) return;
      if (name.trim().isEmpty) {
        _showProjectError('Project names must be 1 to 60 characters.');
        return;
      }
      try {
        await projectsCubit.rename(active.id, name);
      } on ArgumentError {
        if (mounted) {
          _showProjectError('Project names must be 1 to 60 characters.');
        }
      } on Exception {
        if (mounted) {
          _showProjectError('Could not rename the project. Please try again.');
        }
      } on StateError {
        if (mounted) {
          _showProjectError('Could not rename the project. Please try again.');
        }
      }
      return;
    }
    if (action == 'delete' && active != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Delete ${active.name}?'),
          content: const Text('Its conversations will stay saved in General.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete project'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      var selectionSaved = true;
      try {
        await projectsCubit.delete(active.id);
      } on ProjectDeletedButSelectionNotSaved {
        selectionSaved = false;
      } on UnsupportedError {
        if (mounted) {
          _showProjectError('Could not delete the project. Please try again.');
        }
        return;
      } on Exception {
        if (mounted) {
          _showProjectError('Could not delete the project. Please try again.');
        }
        return;
      } on StateError {
        if (mounted) {
          _showProjectError('Could not delete the project. Please try again.');
        }
        return;
      }
      chat.add(ChatProjectChanged(projectsCubit.state.activeProjectId));
      await conversations.load();
      if (!selectionSaved && mounted) {
        _showProjectError(
          'Project deleted, but the selection could not be saved.',
        );
      }
      return;
    }
  }

  void _showProjectError(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentId = context.select(
      (ChatBloc bloc) => bloc.state.conversation?.id,
    );
    final all = context.watch<ConversationsCubit>().state;
    final projectState = context.watch<ProjectsCubit>().state;
    final visibleConversations = projectState.loaded
        ? all
              .where(
                (conversation) =>
                    conversation.projectId == projectState.activeProjectId,
              )
              .toList()
        : <Conversation>[];
    final generating = context.select(
      (ChatBloc bloc) => bloc.state.isGenerating,
    );
    final projectsCubit = context.read<ProjectsCubit>();
    final conversationsCubit = context.read<ConversationsCubit>();
    final chatBloc = context.read<ChatBloc>();
    final q = _query.toLowerCase();
    final filtered = q.isEmpty
        ? visibleConversations
        : visibleConversations
              .where((c) => c.title.toLowerCase().contains(q))
              .toList();
    final groups = _groupByDate(filtered, DateTime.now());

    final muted = theme.colorScheme.onSurfaceVariant;

    // One scroll view for everything so nothing overflows on short screens
    // or with large text; settings stay pinned to the bottom when there is
    // room.
    final settings = _SettingsSection(closeDrawer: widget.closeOnSelect);
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          // Pin settings to the bottom only when they clearly fit; otherwise they
          // scroll with the list.
          // The phone drawer is narrower, so its settings wrap sooner.
          final maxScale = widget.closeOnSelect ? 1.0 : 1.3;
          final pinSettings = scale <= maxScale && constraints.maxHeight >= 560;
          final list = CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  Insets.lg,
                  Insets.lg,
                  Insets.lg,
                  Insets.md,
                ),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      const BatSignal(size: 34, beam: false),
                      const SizedBox(width: Insets.md),
                      Expanded(
                        child: Text(
                          'Free Chat',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  Insets.md,
                  Insets.sm,
                  Insets.md,
                  Insets.xs,
                ),
                sliver: SliverToBoxAdapter(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: Insets.sm,
                    runSpacing: Insets.xs,
                    children: [
                      Text('Projects', style: theme.textTheme.titleSmall),
                      TextButton.icon(
                        key: const Key('createProjectButton'),
                        onPressed: projectState.loaded && !generating
                            ? () => _handleProjectAction('create')
                            : null,
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('New project'),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Insets.sm),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    ListTile(
                      key: const Key('projectRow_general'),
                      dense: true,
                      selected:
                          projectState.loaded &&
                          projectState.activeProject == null,
                      leading: const Icon(Icons.chat_bubble_outline_rounded),
                      title: const Text('General'),
                      onTap: projectState.loaded && !generating
                          ? () => _handleProjectAction('general')
                          : null,
                    ),
                    for (final project in projectState.projects)
                      ListTile(
                        key: Key('projectRow_${project.id}'),
                        dense: true,
                        selected: project.id == projectState.activeProjectId,
                        leading: const Icon(Icons.folder_outlined),
                        title: Text(
                          project.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: project.id == projectState.activeProjectId
                            ? PopupMenuButton<String>(
                                key: const Key('activeProjectMenu'),
                                tooltip: 'Project actions',
                                enabled: projectState.loaded && !generating,
                                onSelected: _handleProjectAction,
                                itemBuilder: (context) => const [
                                  PopupMenuItem<String>(
                                    value: 'rename',
                                    child: Text('Rename project'),
                                  ),
                                  PopupMenuItem<String>(
                                    value: 'delete',
                                    child: Text('Delete project'),
                                  ),
                                ],
                              )
                            : null,
                        onTap: projectState.loaded && !generating
                            ? () => _handleProjectAction(project.id)
                            : null,
                      ),
                  ]),
                ),
              ),
              if (projectState.error != null)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: Insets.md),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(child: Text(projectState.error!)),
                        TextButton(
                          key: const Key('retryProjectsButton'),
                          onPressed: () => context.read<ProjectsCubit>().load(),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Insets.md),
                sliver: SliverToBoxAdapter(
                  child: FilledButton.icon(
                    key: const Key('newChatButton'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                    ),
                    onPressed: projectState.loaded ? () => _open(null) : null,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('New chat'),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  Insets.md,
                  Insets.md,
                  Insets.md,
                  Insets.xs,
                ),
                sliver: SliverToBoxAdapter(
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: 'Search chats',
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
              ),
              if (projectState.loaded && filtered.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(Insets.xl),
                    child: Text(
                      visibleConversations.isEmpty
                          ? (projectState.activeProject == null
                                ? 'Your chats will appear here'
                                : 'No chats in this project')
                          : 'No match',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                    ),
                  ),
                ),
              for (final entry in groups.entries) ...[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    Insets.xl,
                    Insets.lg,
                    Insets.xl,
                    Insets.xs,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Text(
                      entry.key.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w600,
                        color: muted,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: Insets.sm),
                  sliver: SliverList.list(
                    children: [
                      for (final c in entry.value)
                        _ConversationTile(
                          conversation: c,
                          selected: c.id == currentId,
                          onTap: () => _open(c.id),
                          onDelete: () async {
                            if (c.id == currentId) {
                              chatBloc.add(const ChatConversationOpened(null));
                            }
                            await conversationsCubit.delete(c.id);
                          },
                          projects: projectState.projects,
                          allowMove: c.id != currentId || !generating,
                          onMove: (projectId) async {
                            if (c.id == chatBloc.state.conversation?.id &&
                                chatBloc.isBusy) {
                              if (mounted) {
                                _showProjectError(
                                  'Wait for the current message to finish before moving this chat.',
                                );
                              }
                              return;
                            }
                            try {
                              await projectsCubit.moveConversation(
                                c.id,
                                projectId,
                              );
                            } on Exception {
                              if (mounted) {
                                _showProjectError(
                                  'Could not move the chat. Please try again.',
                                );
                              }
                              return;
                            } on StateError {
                              if (mounted) {
                                _showProjectError(
                                  'Could not move the chat. Please try again.',
                                );
                              }
                              return;
                            }
                            if (!conversationsCubit.isClosed) {
                              await conversationsCubit.load();
                            }
                            if (!chatBloc.isClosed &&
                                !projectsCubit.isClosed &&
                                c.id == chatBloc.state.conversation?.id) {
                              chatBloc.add(
                                ChatProjectChanged(
                                  projectsCubit.state.activeProjectId,
                                ),
                              );
                            }
                          },
                        ),
                    ],
                  ),
                ),
              ],
              if (!pinSettings)
                SliverToBoxAdapter(
                  child: Column(
                    children: [
                      const SizedBox(height: Insets.lg),
                      const Divider(),
                      settings,
                    ],
                  ),
                ),
            ],
          );
          if (!pinSettings) return list;
          return Column(
            children: [
              Expanded(child: list),
              const Divider(),
              settings,
            ],
          );
        },
      ),
    );
  }

  static Map<String, List<Conversation>> _groupByDate(
    List<Conversation> conversations,
    DateTime now,
  ) {
    final today = DateTime(now.year, now.month, now.day);
    final groups = <String, List<Conversation>>{};
    for (final c in conversations) {
      final d = c.updatedAt;
      final day = DateTime(d.year, d.month, d.day);
      final diff = today.difference(day).inDays;
      final label = switch (diff) {
        <= 0 => 'Today',
        1 => 'Yesterday',
        < 7 => 'Previous 7 days',
        < 30 => 'Previous 30 days',
        _ => 'Older',
      };
      groups.putIfAbsent(label, () => []).add(c);
    }
    return groups;
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.conversation,
    required this.selected,
    required this.onTap,
    required this.onDelete,
    required this.projects,
    required this.allowMove,
    required this.onMove,
  });

  final Conversation conversation;
  final bool selected;
  final VoidCallback onTap;
  final Future<void> Function() onDelete;
  final List<Project> projects;
  final bool allowMove;
  final Future<void> Function(String?) onMove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey(conversation.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
      ),
      confirmDismiss: (_) => _confirmDelete(context, conversation.title),
      onDismissed: (_) => onDelete(),
      child: ListTile(
        dense: true,
        selected: selected,
        selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.5),
        contentPadding: const EdgeInsets.only(left: Insets.md),
        horizontalTitleGap: Insets.md,
        leading: Icon(
          selected ? Icons.chat_bubble_rounded : Icons.chat_bubble_outline,
          size: 18,
        ),
        title: Text(
          conversation.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: onTap,
        trailing: PopupMenuButton<String>(
          tooltip: 'More',
          icon: const Icon(Icons.more_horiz, size: 18),
          onSelected: (action) async {
            if (action == 'delete') {
              if (await _confirmDelete(context, conversation.title)) {
                await onDelete();
              }
            } else if (action == 'move_general') {
              await onMove(null);
            } else if (action.startsWith('move_')) {
              await onMove(action.substring('move_'.length));
            }
          },
          itemBuilder: (_) => [
            if (allowMove && conversation.projectId != null)
              const PopupMenuItem(
                value: 'move_general',
                child: Text('Move to General'),
              ),
            for (final project in projects)
              if (allowMove && project.id != conversation.projectId)
                PopupMenuItem(
                  value: 'move_${project.id}',
                  child: Text('Move to ${project.name}'),
                ),
            const PopupMenuItem(value: 'delete', child: Text('Delete chat')),
          ],
        ),
      ),
    );
  }
}

Future<bool> _confirmDelete(BuildContext context, String title) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.delete_outline),
      title: const Text('Delete chat?'),
      content: Text('"$title" will be removed from this device.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return result ?? false;
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.closeDrawer});

  final bool closeDrawer;

  @override
  Widget build(BuildContext context) {
    final autoFallback = context.select(
      (ModelsCubit cubit) => cubit.state.autoFallback,
    );
    final maskedKey = context.select(
      (ApiKeyCubit cubit) => cubit.state.maskedKey,
    );
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Insets.sm,
        vertical: Insets.sm,
      ),
      child: Column(
        children: [
          SwitchListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: Insets.md),
            secondary: Icon(Icons.alt_route_rounded, color: muted),
            title: const Text('Auto-switch models'),
            subtitle: const Text('When a model fails'),
            value: autoFallback,
            onChanged: (v) => context.read<ModelsCubit>().setAutoFallback(v),
          ),
          ListTile(
            key: const Key('providerSettingsTile'),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: Insets.md),
            leading: Icon(Icons.hub_outlined, color: muted),
            title: const Text('Providers'),
            trailing: Icon(Icons.chevron_right_rounded, color: muted),
            onTap: () {
              final navigator = Navigator.of(context);
              if (closeDrawer) navigator.pop();
              openProviderSettings(navigator.context);
            },
          ),
          ListTile(
            key: const Key('contextSettingsTile'),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: Insets.md),
            leading: Icon(Icons.tune_rounded, color: muted),
            title: const Text('Context'),
            trailing: Icon(Icons.chevron_right_rounded, color: muted),
            onTap: () {
              final settings = context.read<ContextCubit>();
              final models = context.read<ModelsCubit>();
              final provider = context.read<ApiKeyCubit>().state.provider;
              final navigator = Navigator.of(context);
              if (closeDrawer) navigator.pop();
              navigator.push<void>(
                MaterialPageRoute(
                  builder: (_) => MultiBlocProvider(
                    providers: [
                      BlocProvider.value(value: settings),
                      BlocProvider.value(value: models),
                    ],
                    child: ContextSettingsScreen(provider: provider),
                  ),
                ),
              );
            },
          ),
          ListTile(
            key: const Key('aiProfileTile'),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: Insets.md),
            leading: Icon(Icons.manage_accounts_outlined, color: muted),
            title: const Text('AI profile'),
            trailing: Icon(Icons.chevron_right_rounded, color: muted),
            onTap: () async {
              final memory = context.read<MemoryCubit>();
              final provider = context.read<ApiKeyCubit>().state.provider;
              final project = context.read<ProjectsCubit>().state.activeProject;
              final repository = context.read<ChatRepository>();
              final navigator = Navigator.of(context);
              if (closeDrawer) navigator.pop();
              if (!memory.state.loaded || memory.state.busy) {
                await memory.load();
              }
              if (!navigator.mounted || memory.isClosed) return;
              if (!memory.state.loaded) {
                ScaffoldMessenger.of(navigator.context).showSnackBar(
                  SnackBar(
                    content: Text(
                      memory.state.error ?? 'Could not load your AI profile.',
                    ),
                  ),
                );
                return;
              }
              await navigator.push<void>(
                MaterialPageRoute(
                  builder: (_) => MultiBlocProvider(
                    providers: [
                      BlocProvider.value(value: memory),
                      if (project != null)
                        BlocProvider(
                          create: (_) => ProjectMemoryCubit(
                            repository: repository,
                            projectId: project.id,
                          )..load(),
                        ),
                    ],
                    child: AiProfileScreen(
                      provider: provider,
                      project: project,
                    ),
                  ),
                ),
              );
            },
          ),
          ListTile(
            key: const Key('apiKeyTile'),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: Insets.md),
            leading: Icon(Icons.key_rounded, color: muted),
            title: const Text('API key'),
            subtitle: Text(
              maskedKey ?? '—',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontFamilyFallback: ['Menlo', 'Consolas', 'Roboto Mono'],
              ),
            ),
            trailing: Icon(Icons.chevron_right_rounded, color: muted),
            onTap: () {
              final usage = context.read<UsageCubit>();
              final navigator = Navigator.of(context);
              if (closeDrawer) navigator.pop();
              showApiKeySheet(navigator.context, usage: usage);
            },
          ),
        ],
      ),
    );
  }
}
