import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models/ai_provider.dart';
import '../logic/api_key/api_key_cubit.dart';
import 'provider_settings_screen.dart';
import 'provider_toggle.dart';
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
                  const Center(child: ProviderToggle()),
                  Center(
                    child: TextButton.icon(
                      key: const Key('manageProvidersButton'),
                      onPressed: () => openProviderSettings(context),
                      icon: const Icon(Icons.tune_rounded),
                      label: const Text('Choose providers'),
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
    final isGemini = state.provider == AiProvider.gemini;
    final isGroq = state.provider == AiProvider.groq;
    final isNvidia = state.provider == AiProvider.nvidia;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Connect ${state.provider.label}',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(
          switch (state.provider) {
            AiProvider.openRouter =>
              'Chat with free AI models on OpenRouter using your own key.',
            AiProvider.gemini =>
              'Use Gemini models with a free API key from Google AI Studio.',
            AiProvider.groq =>
              'Chat with Groq-hosted models using your own Groq API key.',
            AiProvider.nvidia =>
              'Chat with NVIDIA-hosted models using your own NVIDIA API key.',
          },
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),
        if (isGemini) ...[
          const _Step(1, 'Create a key in Google AI Studio'),
          const _Step(2, 'Copy your Gemini API key'),
          const _Step(3, 'Paste it below'),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse('https://aistudio.google.com/apikey'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Open Google AI Studio'),
            ),
          ),
        ] else if (isGroq) ...[
          const _Step(1, 'Create a key in the Groq Console'),
          const _Step(2, 'Copy your Groq API key'),
          const _Step(3, 'Paste it below'),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse('https://console.groq.com/keys'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Open Groq Console'),
            ),
          ),
        ] else if (isNvidia) ...[
          const _Step(1, 'Sign in at build.nvidia.com'),
          const _Step(2, 'Open a model and choose Get API Key'),
          const _Step(3, 'Paste your NVIDIA API key below'),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse('https://build.nvidia.com'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Open NVIDIA Build'),
            ),
          ),
        ] else ...[
          const _Step(1, 'Sign in at openrouter.ai'),
          const _Step(2, 'Open Settings → Keys and create a key'),
          const _Step(3, 'Paste it below'),
        ],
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
            hintText: isGemini
                ? 'AIza…'
                : isGroq
                ? 'gsk_…'
                : isNvidia
                ? 'nvapi-…'
                : 'sk-or-v1-…',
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
        if (isGemini) ...[
          const SizedBox(height: 14),
          Text(
            'Free-tier model access and request limits vary by Google project. '
            'Check your current limits in AI Studio. Google may use free-tier '
            'content to improve its products.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => launchUrl(
                Uri.parse('https://aistudio.google.com/rate-limit'),
                mode: LaunchMode.externalApplication,
              ),
              child: const Text('View Gemini limits'),
            ),
          ),
        ],
        if (isGroq) ...[
          const SizedBox(height: 14),
          Text(
            'Groq model access and RPM, RPD, and TPM limits depend on your '
            'organization. The API reports your effective limits in response '
            'headers; check the Console for current per-model limits.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => launchUrl(
                Uri.parse('https://console.groq.com/settings/limits'),
                mode: LaunchMode.externalApplication,
              ),
              child: const Text('View Groq limits'),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (isNvidia) ...[
          Text(
            'Verification sends a one-token test completion, using a small '
            'amount of your quota. Model access, credits, and rate limits '
            'depend on your NVIDIA account; free access is not guaranteed.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
        ],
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
                isGemini
                    ? 'Stored only on this device in encrypted storage. '
                          'Google’s free tier has project-specific limits.'
                    : isGroq
                    ? 'Stored only on this device in encrypted storage. '
                          'Groq limits vary by organization and model.'
                    : isNvidia
                    ? 'Stored only on this device in encrypted storage. '
                          'NVIDIA account limits apply. Prompts are sent to NVIDIA.'
                    : 'Stored only on this device in encrypted storage. Free models '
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
