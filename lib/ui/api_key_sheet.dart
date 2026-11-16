import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../logic/api_key/api_key_cubit.dart';
import '../logic/usage/usage_cubit.dart';
import '../data/models/ai_provider.dart';
import 'theme.dart';
import 'widgets/toast.dart';

/// Shows the saved key (masked only) and lets the user replace or remove it.
/// Pass [usage] when [context] is above the home-scope providers.
Future<void> showApiKeySheet(BuildContext context, {UsageCubit? usage}) {
  final usageCubit = usage ?? context.read<UsageCubit>();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) =>
        BlocProvider.value(value: usageCubit, child: const ApiKeySheet()),
  );
}

class ApiKeySheet extends StatefulWidget {
  const ApiKeySheet({super.key});

  @override
  State<ApiKeySheet> createState() => _ApiKeySheetState();
}

class _ApiKeySheetState extends State<ApiKeySheet> {
  final _controller = TextEditingController();
  bool _replacing = false;
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _replace() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await context.read<ApiKeyCubit>().replace(_controller.text);
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    _controller.clear();
    if (context.read<ApiKeyCubit>().state.provider == AiProvider.openRouter) {
      context.read<UsageCubit>().refresh();
    }
    final navigator = Navigator.of(context);
    navigator.pop();
    showToast(navigator.context, 'API key verified and updated');
  }

  Future<void> _remove() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.key_off_outlined),
        title: const Text('Remove API key?'),
        content: const Text(
          'You will need to enter a key again to chat. Your chats are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    final cubit = context.read<ApiKeyCubit>();
    Navigator.of(context).pop();
    await cubit.remove();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final masked = context.select((ApiKeyCubit cubit) => cubit.state.maskedKey);
    final provider = context.select(
      (ApiKeyCubit cubit) => cubit.state.provider,
    );
    final label = context.select((UsageCubit cubit) => cubit.state.info?.label);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${provider.label} API key', style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  color: AppTheme.signal,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        masked ?? '—',
                        key: const Key('maskedApiKey'),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFamily: 'monospace',
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          'Verified',
                          if (label != null && label.isNotEmpty) '"$label"',
                          'stored encrypted on this device',
                        ].join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'For security, a saved key can never be shown again. '
            'Replace it with a new one instead.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (provider == AiProvider.nvidia) ...[
            const SizedBox(height: 8),
            Text(
              'Key verification sends a one-token test completion and uses '
              'a small amount of your NVIDIA quota.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 16),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: _replacing
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const Key('newApiKeyField'),
                        controller: _controller,
                        autofocus: true,
                        obscureText: _obscure,
                        enabled: !_busy,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: 'New API key',
                          hintText: switch (provider) {
                            AiProvider.openRouter => 'sk-or-v1-…',
                            AiProvider.gemini => 'AIza…',
                            AiProvider.groq => 'gsk_…',
                            AiProvider.nvidia => 'nvapi-…',
                          },
                          prefixIcon: const Icon(Icons.key_rounded),
                          errorText: _error,
                          errorMaxLines: 3,
                          suffixIcon: IconButton(
                            tooltip: _obscure ? 'Show while typing' : 'Hide',
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility
                                  : Icons.visibility_off,
                            ),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          ),
                        ),
                        onSubmitted: (_) => _busy ? null : _replace(),
                      ),
                      const SizedBox(height: 12),
                      OverflowBar(
                        alignment: MainAxisAlignment.spaceBetween,
                        overflowAlignment: OverflowBarAlignment.end,
                        overflowSpacing: 8,
                        children: [
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                    _replacing = false;
                                    _error = null;
                                    _controller.clear();
                                  }),
                            child: const Text('Cancel'),
                          ),
                          FilledButton.icon(
                            key: const Key('verifyReplaceButton'),
                            onPressed: _busy ? null : _replace,
                            icon: _busy
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppTheme.onSignal,
                                    ),
                                  )
                                : const Icon(Icons.check_rounded),
                            label: const Text('Verify & replace'),
                          ),
                        ],
                      ),
                    ],
                  )
                : OverflowBar(
                    alignment: MainAxisAlignment.end,
                    spacing: 12,
                    overflowSpacing: 8,
                    overflowAlignment: OverflowBarAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('removeKeyButton'),
                        onPressed: _remove,
                        icon: const Icon(Icons.key_off_outlined),
                        label: const Text('Remove'),
                      ),
                      FilledButton.icon(
                        key: const Key('replaceKeyButton'),
                        onPressed: () => setState(() => _replacing = true),
                        icon: const Icon(Icons.swap_horiz_rounded),
                        label: const Text('Replace key'),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
