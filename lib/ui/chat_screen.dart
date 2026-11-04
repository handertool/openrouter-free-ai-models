import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../logic/api_key/api_key_cubit.dart';
import '../data/openrouter/openrouter_exception.dart';
import '../data/models/ai_provider.dart';
import '../data/groq/groq_client.dart';
import '../logic/chat/chat_bloc.dart';
import '../logic/conversations/conversations_cubit.dart';
import '../logic/models/models_cubit.dart';
import '../logic/usage/usage_cubit.dart';
import 'api_key_sheet.dart';
import 'conversations_panel.dart';
import 'message_bubble.dart';
import 'model_picker_sheet.dart';
import 'provider_toggle.dart';
import 'theme.dart';
import 'widgets/composer.dart';
import 'widgets/model_avatar.dart';
import 'widgets/quota_ring.dart';
import 'widgets/toast.dart';
import 'widgets/welcome_view.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send([String? text]) {
    final models = context.read<ModelsCubit>().state;
    final modelId = models.selectedId;
    final message = (text ?? _input.text).trim();
    if (modelId == null || message.isEmpty) return;
    if (context.read<ChatBloc>().state.isGenerating) return;
    HapticFeedback.lightImpact();
    final live = models.liveDataFor(modelId);
    context.read<ChatBloc>().add(
      ChatMessageSent(
        text: message,
        modelId: modelId,
        fallbackModelIds: models.fallbackIdsFor(modelId, requireTools: live),
        liveData: live,
      ),
    );
    _input.clear();
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  void _regenerate(String modelId) {
    final models = context.read<ModelsCubit>().state;
    final live = models.liveDataFor(modelId);
    context.read<ChatBloc>().add(
      ChatRetryRequested(
        modelId: modelId,
        fallbackModelIds: models.fallbackIdsFor(modelId, requireTools: live),
        liveData: live,
      ),
    );
  }

  void _newChat() =>
      context.read<ChatBloc>().add(const ChatConversationOpened(null));

  @override
  Widget build(BuildContext context) {
    return BlocListener<ChatBloc, ChatState>(
      listenWhen: (prev, curr) =>
          (prev.isGenerating && !curr.isGenerating) ||
          prev.conversation?.id != curr.conversation?.id,
      listener: (context, state) {
        context.read<ConversationsCubit>().load();
        if (state.isGenerating) return;
        final provider = context.read<ApiKeyCubit>().state.provider;
        if (provider == AiProvider.openRouter) {
          context.read<UsageCubit>().refresh();
        }
        final last = state.messages.isEmpty ? null : state.messages.last;
        if (last?.errorText == OpenRouterException.unauthorizedMessage) {
          showToast(
            context,
            'Your API key was rejected.',
            action: SnackBarAction(
              label: 'Update key',
              onPressed: () => showApiKeySheet(context),
            ),
          );
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= Layout.expandedBreakpoint;
          final scheme = Theme.of(context).colorScheme;
          final conversation = _ConversationArea(
            controller: _scroll,
            input: _input,
            focus: _focus,
            onSend: _send,
            onRegenerate: _regenerate,
            showShortcutHint: wide || (kIsWeb && constraints.maxWidth >= 600),
          );

          if (!wide) {
            return Scaffold(
              drawer: Drawer(
                width: math.min(320, constraints.maxWidth * 0.86),
                child: const ConversationsPanel(),
              ),
              appBar: AppBar(
                titleSpacing: 0,
                title: const _ModelSelector(),
                toolbarHeight: math.max(
                  kToolbarHeight,
                  40 + 24 * MediaQuery.textScalerOf(context).scale(1),
                ),
                actions: [
                  if (context.select(
                    (ApiKeyCubit cubit) =>
                        cubit.state.provider == AiProvider.openRouter,
                  ))
                    QuotaRing(compact: constraints.maxWidth < 420),
                  if (context.select(
                    (ApiKeyCubit cubit) =>
                        cubit.state.provider == AiProvider.groq,
                  ))
                    const GroqLimitsButton(),
                  IconButton(
                    tooltip: 'New chat',
                    icon: const Icon(Icons.edit_square),
                    onPressed: _newChat,
                  ),
                  const SizedBox(width: Insets.xs),
                ],
                bottom: const PreferredSize(
                  preferredSize: Size.fromHeight(56),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: Insets.xs),
                        child: _MobileProviderToggle(),
                      ),
                      Divider(height: 1),
                    ],
                  ),
                ),
              ),
              body: SafeArea(top: false, child: conversation),
            );
          }

          return Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  SizedBox(
                    width: Layout.sidePanelWidth,
                    child: Material(
                      color: scheme.surfaceContainerLow,
                      child: const ConversationsPanel(closeOnSelect: false),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: Column(
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 64),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Insets.lg,
                              vertical: Insets.sm,
                            ),
                            child: Row(
                              children: [
                                const Flexible(
                                  child: _ProviderAndModelSelector(),
                                ),
                                const SizedBox(width: Insets.lg),
                                const Spacer(),
                                if (context.select(
                                  (ApiKeyCubit cubit) =>
                                      cubit.state.provider ==
                                      AiProvider.openRouter,
                                ))
                                  const QuotaRing(),
                                if (context.select(
                                  (ApiKeyCubit cubit) =>
                                      cubit.state.provider == AiProvider.groq,
                                ))
                                  const GroqLimitsButton(),
                              ],
                            ),
                          ),
                        ),
                        const Divider(),
                        Expanded(child: conversation),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class GroqLimitsButton extends StatelessWidget {
  const GroqLimitsButton({super.key});

  @override
  Widget build(BuildContext context) {
    final client = context.read<GroqClient>();
    return ValueListenableBuilder<GroqRateLimits?>(
      valueListenable: client.rateLimits,
      builder: (context, limits, _) => IconButton(
        key: const Key('groqLimitsButton'),
        tooltip: limits == null
            ? 'Groq limits · waiting for API headers'
            : 'Groq limits · ${limits.requestsRemaining ?? '—'}/'
                  '${limits.requestsPerDay ?? '—'} requests today · '
                  '${limits.tokensRemaining ?? '—'}/'
                  '${limits.tokensPerMinute ?? '—'} tokens this minute',
        onPressed: () => _showGroqLimits(context, limits),
        icon: Icon(limits == null ? Icons.bolt_outlined : Icons.bolt_rounded),
      ),
    );
  }

  Future<void> _showGroqLimits(
    BuildContext context,
    GroqRateLimits? limits,
  ) => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (context) {
      final theme = Theme.of(context);
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Groq rate limits', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              limits == null
                  ? 'Groq returns your effective request and token limits in '
                        'API response headers. They will appear after the first '
                        'model-list or chat response.'
                  : 'Latest values from Groq response headers '
                        '(${limits.updatedAt.toLocal()}).',
            ),
            if (limits != null) ...[
              const SizedBox(height: 12),
              _GroqLimitRow(
                'Requests per day',
                limits.requestsRemaining == null ||
                        limits.requestsPerDay == null
                    ? '—'
                    : '${limits.requestsRemaining}/'
                          '${limits.requestsPerDay}',
              ),
              _GroqLimitRow(
                'Tokens per minute',
                limits.tokensRemaining == null || limits.tokensPerMinute == null
                    ? '—'
                    : '${limits.tokensRemaining}/'
                          '${limits.tokensPerMinute}',
              ),
              if (limits.requestsReset != null)
                _GroqLimitRow('Requests reset', limits.requestsReset!),
              if (limits.tokensReset != null)
                _GroqLimitRow('Tokens reset', limits.tokensReset!),
            ],
            const SizedBox(height: 8),
            Text(
              'RPM and exact per-model limits vary by organization. Check '
              'the Groq Console for current limits.',
              style: theme.textTheme.bodySmall,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => launchUrl(
                  Uri.parse('https://console.groq.com/settings/limits'),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Open Groq limits'),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _GroqLimitRow extends StatelessWidget {
  const _GroqLimitRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(value, style: Theme.of(context).textTheme.titleSmall),
      ],
    ),
  );
}

class _MobileProviderToggle extends StatelessWidget {
  const _MobileProviderToggle();

  @override
  Widget build(BuildContext context) {
    final generating = context.select(
      (ChatBloc bloc) => bloc.state.isGenerating,
    );
    return Center(child: ProviderToggle(enabled: !generating));
  }
}

class _ProviderAndModelSelector extends StatelessWidget {
  const _ProviderAndModelSelector();

  @override
  Widget build(BuildContext context) {
    final generating = context.select(
      (ChatBloc bloc) => bloc.state.isGenerating,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProviderToggle(enabled: !generating),
        const _ModelSelector(),
      ],
    );
  }
}

/// Model switcher shown in the top bar: avatar, name, model count.
class _ModelSelector extends StatelessWidget {
  const _ModelSelector();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<ModelsCubit>().state;
    final provider = context.select(
      (ApiKeyCubit cubit) => cubit.state.provider,
    );
    final selected = state.selected;
    final title = switch (state.status) {
      _ when selected != null => modelDisplayName(selected, selected.id),
      ModelsStatus.failure => 'No models',
      _ => 'Loading models…',
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        // Narrow app bars only fit the avatar; the name is in the picker.
        final compact = constraints.maxWidth < 150;
        return Align(
          alignment: Alignment.centerLeft,
          child: InkWell(
            key: const Key('modelButton'),
            borderRadius: BorderRadius.circular(Radii.md),
            onTap: state.models.isEmpty ? null : () => showModelPicker(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Insets.sm,
                vertical: Insets.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ModelAvatar(modelId: selected?.id, size: 30),
                  if (!compact) ...[
                    const SizedBox(width: Insets.md),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                          Text(
                            switch (provider) {
                              AiProvider.openRouter =>
                                '${state.models.length} free models',
                              AiProvider.gemini =>
                                '${state.models.length} Gemini models',
                              AiProvider.groq =>
                                '${state.models.length} Groq models',
                            },
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(width: Insets.xs),
                  Icon(
                    Icons.expand_more_rounded,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Message list (or welcome) above the composer, centred at a readable width.
class _ConversationArea extends StatelessWidget {
  const _ConversationArea({
    required this.controller,
    required this.input,
    required this.focus,
    required this.onSend,
    required this.onRegenerate,
    required this.showShortcutHint,
  });

  final ScrollController controller;
  final TextEditingController input;
  final FocusNode focus;
  final ValueChanged<String?> onSend;
  final ValueChanged<String> onRegenerate;
  final bool showShortcutHint;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const _ModelsErrorBanner(),
        Expanded(
          child: _MessageList(
            controller: controller,
            onSuggestion: onSend,
            onRegenerate: onRegenerate,
          ),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: Layout.contentMaxWidth + 2 * Insets.lg,
            ),
            child: Composer(
              controller: input,
              focusNode: focus,
              onSend: () => onSend(null),
              showShortcutHint: showShortcutHint,
            ),
          ),
        ),
      ],
    );
  }
}

class _ModelsErrorBanner extends StatelessWidget {
  const _ModelsErrorBanner();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ModelsCubit>().state;
    if (state.status != ModelsStatus.failure) return const SizedBox.shrink();
    return MaterialBanner(
      leading: const Icon(Icons.cloud_off_rounded),
      content: Text(state.error ?? 'Could not load models.'),
      actions: [
        TextButton(
          onPressed: () => context.read<ModelsCubit>().load(forceRefresh: true),
          child: const Text('Retry'),
        ),
      ],
    );
  }
}

class _MessageList extends StatefulWidget {
  const _MessageList({
    required this.controller,
    required this.onSuggestion,
    required this.onRegenerate,
  });

  final ScrollController controller;
  final ValueChanged<String> onSuggestion;
  final ValueChanged<String> onRegenerate;

  @override
  State<_MessageList> createState() => _MessageListState();
}

class _MessageListState extends State<_MessageList> {
  bool _showJump = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    final show = widget.controller.hasClients && widget.controller.offset > 240;
    if (show != _showJump) setState(() => _showJump = show);
  }

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<ChatBloc>().state;
    final models = context.watch<ModelsCubit>().state;
    final messages = chat.messages;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Centre the content column while keeping the scrollbar at the edge.
        final side = math.max(
          Insets.sm,
          (constraints.maxWidth - Layout.contentMaxWidth) / 2,
        );

        if (messages.isEmpty) {
          return WelcomeView(
            onSuggestion: widget.onSuggestion,
            horizontalPadding: side,
          );
        }

        final canAct = chat.canRegenerate && models.selectedId != null;
        return Stack(
          children: [
            ListView.builder(
              controller: widget.controller,
              reverse: true,
              padding: EdgeInsets.fromLTRB(side, Insets.sm, side, Insets.lg),
              itemCount: messages.length,
              itemBuilder: (context, i) {
                final message = messages[messages.length - 1 - i];
                return MessageBubble(
                  key: ValueKey(message.id),
                  message: message,
                  model: models.byId(message.modelId),
                  animate: i < 2,
                  showActions: i == 0 && canAct,
                  onRegenerate: () => widget.onRegenerate(models.selectedId!),
                  onTryAnotherModel: () async {
                    final id = await showModelPicker(
                      context,
                      title: 'Ask another model',
                    );
                    if (id != null) widget.onRegenerate(id);
                  },
                );
              },
            ),
            Positioned(
              bottom: Insets.md,
              left: 0,
              right: 0,
              child: Center(
                child: AnimatedScale(
                  scale: _showJump ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: FloatingActionButton.small(
                    heroTag: null,
                    tooltip: 'Scroll to latest',
                    onPressed: () => widget.controller.animateTo(
                      0,
                      duration: const Duration(milliseconds: 350),
                      curve: Curves.easeOutCubic,
                    ),
                    child: const Icon(Icons.arrow_downward_rounded),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
