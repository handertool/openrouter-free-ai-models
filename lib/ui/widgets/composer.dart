import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../logic/chat/chat_bloc.dart';
import '../../logic/models/models_cubit.dart';
import '../model_picker_sheet.dart';
import '../theme.dart';
import 'model_avatar.dart';
import 'toast.dart';

/// Message box: multi-line input with the send/stop button on the same row,
/// and the active model underneath. Enter sends; Shift+Enter adds a newline.
class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSend,
    this.showShortcutHint = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSend;

  /// Shows "Enter to send" (useful with a hardware keyboard).
  final bool showShortcutHint;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  static const _margin = EdgeInsets.fromLTRB(
    Insets.md,
    Insets.xs,
    Insets.md,
    Insets.md,
  );

  @override
  void dispose() {
    composerInset.value = 0;
    super.dispose();
  }

  void _reportHeight() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      composerInset.value = (context.size?.height ?? 0);
    });
  }

  @override
  Widget build(BuildContext context) {
    _reportHeight();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final generating = context.select(
      (ChatBloc bloc) => bloc.state.isGenerating,
    );
    final models = context.watch<ModelsCubit>().state;
    final selected = models.selected;

    return Padding(
      padding: _margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(Radii.lg),
          border: Border.all(color: scheme.outlineVariant),
          boxShadow: const [
            BoxShadow(
              color: Colors.black54,
              blurRadius: 24,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Insets.xs,
            Insets.xs,
            Insets.sm,
            Insets.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Focus(
                      onKeyEvent: (node, event) {
                        final isEnter =
                            event.logicalKey == LogicalKeyboardKey.enter ||
                            event.logicalKey == LogicalKeyboardKey.numpadEnter;
                        if (event is KeyDownEvent &&
                            isEnter &&
                            !HardwareKeyboard.instance.isShiftPressed) {
                          if (!generating) widget.onSend();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextField(
                        key: const Key('composerField'),
                        controller: widget.controller,
                        focusNode: widget.focusNode,
                        minLines: 1,
                        maxLines: 6,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          hintText: 'Message…',
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.fromLTRB(
                            Insets.md,
                            Insets.md,
                            Insets.sm,
                            Insets.md,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: Insets.xs),
                    child: _SendButton(
                      generating: generating,
                      enabled: selected != null,
                      onSend: widget.onSend,
                      onStop: () => context.read<ChatBloc>().add(
                        const ChatGenerationStopped(),
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Flexible(
                    flex: 3,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: _ModelPill(
                        label: selected == null
                            ? 'Choose model'
                            : modelDisplayName(selected, selected.id),
                        modelId: selected?.id,
                        onTap: models.models.isEmpty
                            ? null
                            : () => showModelPicker(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: Insets.sm),
                  _LiveToggle(
                    enabled: models.liveData,
                    supported: selected?.supportsTools ?? true,
                    onChanged: (v) =>
                        context.read<ModelsCubit>().setLiveData(v),
                  ),
                  if (widget.showShortcutHint) ...[
                    const SizedBox(width: Insets.sm),
                    Expanded(
                      flex: 2,
                      child: Padding(
                        padding: const EdgeInsets.only(right: Insets.xs),
                        child: Text(
                          'Enter to send · Shift+Enter for a new line',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ] else
                    const Spacer(),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Turns free live data (current date/time, reading web pages) on or off.
class _LiveToggle extends StatelessWidget {
  const _LiveToggle({
    required this.enabled,
    required this.supported,
    required this.onChanged,
  });

  final bool enabled;
  final bool supported;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = enabled && supported;
    final color = active ? AppTheme.signal : scheme.onSurfaceVariant;
    final message = !supported
        ? 'This model cannot use live data'
        : enabled
        ? 'Live data on: current date and reading web pages (free)'
        : 'Turn on live data: current date and reading web pages (free)';
    return Tooltip(
      message: message,
      child: Semantics(
        toggled: active,
        button: true,
        label: 'Live data',
        child: Material(
          key: const Key('liveToggle'),
          color: active ? scheme.primaryContainer : scheme.surfaceContainer,
          shape: StadiumBorder(
            side: BorderSide(
              color: active ? AppTheme.signal : scheme.outlineVariant,
            ),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => onChanged(!enabled),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Insets.sm + 2,
                vertical: Insets.xs + 1,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    supported ? Icons.public_rounded : Icons.public_off_rounded,
                    size: 16,
                    color: color,
                  ),
                  const SizedBox(width: Insets.xs),
                  Text(
                    'Live',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: color,
                      fontWeight: active ? FontWeight.w700 : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModelPill extends StatelessWidget {
  const _ModelPill({
    required this.label,
    required this.modelId,
    required this.onTap,
  });

  final String label;
  final String? modelId;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const Key('composerModelChip'),
      color: scheme.surfaceContainer,
      shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Insets.xs,
            Insets.xs,
            Insets.sm,
            Insets.xs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ModelAvatar(modelId: modelId, size: 22),
              const SizedBox(width: Insets.sm),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              const SizedBox(width: Insets.xs),
              Icon(
                Icons.expand_more_rounded,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.generating,
    required this.enabled,
    required this.onSend,
    required this.onStop,
  });

  final bool generating;
  final bool enabled;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      transitionBuilder: (child, animation) =>
          ScaleTransition(scale: animation, child: child),
      child: generating
          ? IconButton.filledTonal(
              key: const Key('stopButton'),
              tooltip: 'Stop',
              onPressed: onStop,
              icon: const Icon(Icons.stop_rounded),
            )
          : DecoratedBox(
              key: const Key('sendButtonWrapper'),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: enabled ? AppTheme.gradient : null,
                color: enabled ? null : scheme.surfaceContainerHighest,
              ),
              child: IconButton(
                key: const Key('sendButton'),
                tooltip: 'Send',
                color: AppTheme.onSignal,
                onPressed: enabled ? onSend : null,
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
            ),
    );
  }
}
