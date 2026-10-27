import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/models/conversation.dart';
import '../logic/api_key/api_key_cubit.dart';
import '../logic/chat/chat_bloc.dart';
import '../logic/conversations/conversations_cubit.dart';
import '../logic/models/models_cubit.dart';
import '../logic/usage/usage_cubit.dart';
import 'api_key_sheet.dart';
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentId = context.select(
      (ChatBloc bloc) => bloc.state.conversation?.id,
    );
    final all = context.watch<ConversationsCubit>().state;
    final q = _query.toLowerCase();
    final filtered = q.isEmpty
        ? all
        : all.where((c) => c.title.toLowerCase().contains(q)).toList();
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
                padding: const EdgeInsets.symmetric(horizontal: Insets.md),
                sliver: SliverToBoxAdapter(
                  child: FilledButton.icon(
                    key: const Key('newChatButton'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                    ),
                    onPressed: () => _open(null),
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
              if (filtered.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(Insets.xl),
                    child: Text(
                      all.isEmpty ? 'Your chats will appear here' : 'No match',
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
                              context.read<ChatBloc>().add(
                                const ChatConversationOpened(null),
                              );
                            }
                            await context.read<ConversationsCubit>().delete(
                              c.id,
                            );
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
  });

  final Conversation conversation;
  final bool selected;
  final VoidCallback onTap;
  final Future<void> Function() onDelete;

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
          onSelected: (_) async {
            if (await _confirmDelete(context, conversation.title)) {
              await onDelete();
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'delete', child: Text('Delete')),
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
