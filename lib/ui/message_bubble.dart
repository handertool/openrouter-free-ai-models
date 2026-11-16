import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models/ai_model.dart';
import '../data/models/chat_message.dart';
import '../data/models/document_citation.dart';
import '../data/models/web_source.dart';
import 'theme.dart';
import 'widgets/markdown_message.dart';
import 'widgets/model_avatar.dart';
import 'widgets/toast.dart';
import 'widgets/typing_indicator.dart';
import 'pdf_document_screen.dart';

/// Width reserved for the assistant avatar column so replies align under the
/// model name.
const _avatarSize = 24.0;
const _avatarGap = 6.0;
const _replyIndent = _avatarSize + _avatarGap;

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    this.projectId,
    this.model,
    this.animate = false,
    this.showActions = false,
    this.onRegenerate,
    this.onTryAnotherModel,
  });

  final ChatMessage message;
  final String? projectId;
  final AiModel? model;
  final bool animate;

  /// Shows regenerate / "ask another model" (used for the latest reply).
  final bool showActions;
  final VoidCallback? onRegenerate;
  final VoidCallback? onTryAnotherModel;

  @override
  Widget build(BuildContext context) {
    final child = message.isUser
        ? _UserMessage(message: message)
        : _AssistantMessage(
            message: message,
            projectId: projectId,
            model: model,
            showActions: showActions,
            onRegenerate: onRegenerate,
            onTryAnotherModel: onTryAnotherModel,
          );
    return animate
        ? _FadeSlideIn(fromRight: message.isUser, child: child)
        : child;
  }
}

Future<void> _copy(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  HapticFeedback.selectionClick();
  if (context.mounted) {
    showToast(
      context,
      'Copied to clipboard',
      duration: const Duration(seconds: 1),
    );
  }
}

class _UserMessage extends StatelessWidget {
  const _UserMessage({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: Insets.xl, bottom: Insets.sm),
      child: Align(
        alignment: Alignment.centerRight,
        child: LayoutBuilder(
          builder: (context, constraints) => ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (constraints.maxWidth * 0.85).clamp(0, 560),
            ),
            child: GestureDetector(
              onLongPress: () => _copy(context, message.content),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: AppTheme.gradient,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(Radii.lg),
                    topRight: Radius.circular(Radii.lg),
                    bottomLeft: Radius.circular(Radii.lg),
                    bottomRight: Radius.circular(Insets.xs),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.signal.withValues(alpha: 0.12),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Insets.lg,
                    vertical: Insets.md,
                  ),
                  child: SelectableText(
                    message.content,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppTheme.onSignal,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AssistantMessage extends StatelessWidget {
  const _AssistantMessage({
    required this.message,
    required this.projectId,
    required this.model,
    required this.showActions,
    required this.onRegenerate,
    required this.onTryAnotherModel,
  });

  final ChatMessage message;
  final String? projectId;
  final AiModel? model;
  final bool showActions;
  final VoidCallback? onRegenerate;
  final VoidCallback? onTryAnotherModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final streaming = message.status == MessageStatus.streaming;
    final waiting = streaming && message.content.isEmpty;
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(message.createdAt));

    return Padding(
      padding: const EdgeInsets.only(top: Insets.lg, bottom: Insets.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ModelAvatar(modelId: message.modelId, size: _avatarSize),
              const SizedBox(width: _avatarGap),
              Flexible(
                child: Text(
                  modelDisplayName(model, message.modelId),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (message.liveData) ...[
                const SizedBox(width: Insets.sm),
                const _LiveBadge(),
              ],
              const SizedBox(width: Insets.sm),
              Text(
                time,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (message.hasTrimmedContext)
                SizedBox.square(
                  dimension: 32,
                  child: IconButton(
                    tooltip: 'Context details',
                    iconSize: 16,
                    padding: EdgeInsets.zero,
                    color: scheme.onSurfaceVariant,
                    icon: const Icon(Icons.history_outlined),
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: const Text('Context details'),
                        content: const Text(
                          'This answer used recent messages to stay within the '
                          'token budget. Earlier messages were not sent. '
                          'Full history remains saved on this device.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: _replyIndent, top: Insets.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (waiting)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Insets.xs),
                    child: TypingIndicator(
                      label: message.informationalNote != null
                          ? 'Trying another model'
                          : message.liveData
                          ? 'Checking live sources'
                          : 'Thinking',
                    ),
                  )
                else if (message.content.isNotEmpty)
                  MarkdownMessage(data: message.content)
                else if (message.status != MessageStatus.error)
                  Text(
                    'No response',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                if (streaming && !waiting)
                  const Padding(
                    padding: EdgeInsets.only(top: Insets.xs),
                    child: StreamingCaret(),
                  ),
                if (message.sources.isNotEmpty)
                  _Sources(sources: message.sources),
                if (message.documentCitations.isNotEmpty)
                  _DocumentCitations(
                    citations: message.documentCitations,
                    projectId: projectId,
                  ),
                _StatusChips(message: message),
                if (!streaming)
                  _ActionRow(
                    onCopy: message.content.isEmpty
                        ? null
                        : () => _copy(context, message.content),
                    onRegenerate: showActions ? onRegenerate : null,
                    onTryAnotherModel: showActions ? onTryAnotherModel : null,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Answered with live data',
      child: DecoratedBox(
        key: const Key('liveBadge'),
        decoration: BoxDecoration(
          color: AppTheme.signal.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.public_rounded,
                size: 12,
                color: AppTheme.signal,
              ),
              const SizedBox(width: 3),
              Text(
                'Live',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppTheme.signal,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocumentCitations extends StatelessWidget {
  const _DocumentCitations({required this.citations, this.projectId});

  final List<DocumentCitation> citations;
  final String? projectId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final seenPages = <String>{};
    final visible = [
      for (final citation in citations)
        if (seenPages.add('${citation.documentId}:${citation.pageNumber}'))
          citation,
    ];
    return Padding(
      padding: const EdgeInsets.only(top: Insets.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'PDF CITATIONS',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: Insets.xs),
          Wrap(
            spacing: Insets.sm,
            runSpacing: Insets.sm,
            children: [
              for (final citation in visible)
                ActionChip(
                  key: Key(
                    'documentCitation-${citation.documentId}-${citation.pageNumber}',
                  ),
                  avatar: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                  label: Text(
                    '${citation.documentName} · p. ${citation.pageNumber}',
                  ),
                  onPressed: () {
                    final project = projectId;
                    if (project == null) {
                      showDialog<void>(
                        context: context,
                        builder: (dialogContext) => AlertDialog(
                          title: const Text('PDF unavailable'),
                          content: Text(
                            '${citation.documentName} · Page '
                            '${citation.pageNumber} is no longer available '
                            'on this device.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(dialogContext),
                              child: const Text('Close'),
                            ),
                          ],
                        ),
                      );
                      return;
                    }
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => PdfDocumentScreen(
                          projectId: project,
                          documentId: citation.documentId,
                          documentName: citation.documentName,
                          pageNumber: citation.pageNumber,
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Tappable list of pages the answer cited.
class _Sources extends StatelessWidget {
  const _Sources({required this.sources});
  final List<WebSource> sources;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: Insets.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'SOURCES',
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: Insets.xs),
          Wrap(
            spacing: Insets.sm,
            runSpacing: Insets.sm,
            children: [
              for (final (i, source) in sources.indexed)
                Tooltip(
                  message: source.title ?? source.url,
                  child: ActionChip(
                    key: Key('source-$i'),
                    avatar: const Icon(Icons.link_rounded, size: 16),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 200),
                      child: Text(
                        '${i + 1}. ${source.host}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    onPressed: () => openExternalLink(context, source.url),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusChips extends StatelessWidget {
  const _StatusChips({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chips = <Widget>[
      if (message.informationalNote != null &&
          message.status != MessageStatus.streaming)
        _InfoChip(
          icon: Icons.alt_route,
          text: message.informationalNote!,
          color: scheme.tertiary,
        ),
      if (message.status == MessageStatus.stopped)
        _InfoChip(
          icon: Icons.stop_circle_outlined,
          text: 'Stopped',
          color: scheme.onSurfaceVariant,
        ),
      if (message.status == MessageStatus.error && message.errorText != null)
        _InfoChip(
          icon: Icons.error_outline,
          text: message.errorText!,
          color: scheme.error,
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Insets.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final chip in chips)
            Padding(
              padding: const EdgeInsets.only(bottom: Insets.xs),
              child: chip,
            ),
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({
    required this.icon,
    required this.text,
    required this.color,
  });
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(Radii.sm),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Insets.md,
          vertical: Insets.sm,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 16, color: color),
            ),
            const SizedBox(width: Insets.sm),
            Flexible(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.onCopy,
    required this.onRegenerate,
    required this.onTryAnotherModel,
  });

  final VoidCallback? onCopy;
  final VoidCallback? onRegenerate;
  final VoidCallback? onTryAnotherModel;

  @override
  Widget build(BuildContext context) {
    if (onCopy == null && onRegenerate == null && onTryAnotherModel == null) {
      return const SizedBox.shrink();
    }
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final iconStyle = IconButton.styleFrom(
      foregroundColor: muted,
      visualDensity: VisualDensity.compact,
      iconSize: 18,
    );
    return Padding(
      padding: const EdgeInsets.only(top: Insets.xs),
      child: Transform.translate(
        // Align icon glyphs (not their tap targets) with the text column.
        offset: const Offset(-Insets.sm, 0),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (onCopy != null)
              IconButton(
                tooltip: 'Copy',
                style: iconStyle,
                onPressed: onCopy,
                icon: const Icon(Icons.copy_rounded),
              ),
            if (onRegenerate != null)
              IconButton(
                key: const Key('regenerateButton'),
                tooltip: 'Regenerate',
                style: iconStyle,
                onPressed: onRegenerate,
                icon: const Icon(Icons.refresh_rounded),
              ),
            if (onTryAnotherModel != null)
              TextButton.icon(
                key: const Key('tryAnotherModelButton'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: onTryAnotherModel,
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: const Text('Ask another model'),
              ),
          ],
        ),
      ),
    );
  }
}

class _FadeSlideIn extends StatefulWidget {
  const _FadeSlideIn({required this.child, required this.fromRight});
  final Widget child;
  final bool fromRight;

  @override
  State<_FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<_FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..forward();

  late final _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _curve,
      child: SlideTransition(
        position: Tween(
          begin: Offset(widget.fromRight ? 0.04 : 0, 0.08),
          end: Offset.zero,
        ).animate(_curve),
        child: widget.child,
      ),
    );
  }
}
