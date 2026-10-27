import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../logic/api_key/api_key_cubit.dart';
import 'theme.dart';
import 'widgets/bat_signal.dart';

class ApiKeyScreen extends StatefulWidget {
  const ApiKeyScreen({super.key});

  @override
  State<ApiKeyScreen> createState() => _ApiKeyScreenState();
}

class _ApiKeyScreenState extends State<ApiKeyScreen> {
  final _controller = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => context.read<ApiKeyCubit>().save(_controller.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Insets.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Smaller hero on short screens keeps the form in view.
                  MediaQuery.sizeOf(context).height < 720
                      ? const GothamHero(height: 110, signalSize: 52)
                      : const GothamHero(height: 170, signalSize: 72),
                  const SizedBox(height: Insets.lg),
                  Text(
                    'FREE CHAT',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: AppTheme.signal,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 6,
                    ),
                  ),
                  const SizedBox(height: Insets.lg),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(Radii.xl),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(Insets.xl),
                      child: BlocBuilder<ApiKeyCubit, ApiKeyState>(
                        builder: (context, state) =>
                            _form(context, state, theme, scheme),
                      ),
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

  Widget _form(
    BuildContext context,
    ApiKeyState state,
    ThemeData theme,
    ColorScheme scheme,
  ) {
    final validating = state.status == ApiKeyStatus.validating;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Connect OpenRouter', style: theme.textTheme.titleLarge),
        const SizedBox(height: 6),
        Text(
          'Chat with every free AI model on OpenRouter using your own key.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),
        const _Step(1, 'Sign in at openrouter.ai'),
        const _Step(2, 'Open Settings → Keys and create a key'),
        const _Step(3, 'Paste it below'),
        const SizedBox(height: 16),
        TextField(
          key: const Key('apiKeyField'),
          controller: _controller,
          obscureText: _obscure,
          enabled: !validating,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'API key',
            hintText: 'sk-or-v1-…',
            prefixIcon: const Icon(Icons.key_rounded),
            errorText: state.error,
            errorMaxLines: 3,
            suffixIcon: IconButton(
              tooltip: _obscure ? 'Show key' : 'Hide key',
              icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 52,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: AppTheme.gradient,
              borderRadius: BorderRadius.circular(26),
            ),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: AppTheme.onSignal,
                shadowColor: Colors.transparent,
                textStyle: const TextStyle(fontWeight: FontWeight.w700),
              ),
              onPressed: validating ? null : _submit,
              child: validating
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: AppTheme.onSignal,
                      ),
                    )
                  : const Text('Verify & save'),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lock_outline, size: 16, color: scheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Stored only on this device in encrypted storage. Free models '
                'have per-minute and daily request limits; your real limits '
                'appear once connected. Free providers may log prompts.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.number, this.text);
  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: scheme.primaryContainer,
            child: Text(
              '$number',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
