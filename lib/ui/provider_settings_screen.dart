import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/models/ai_provider.dart';
import '../logic/api_key/api_key_cubit.dart';
import '../logic/providers/provider_visibility_cubit.dart';
import 'theme.dart';

void openProviderSettings(BuildContext context) {
  Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => const ProviderSettingsScreen()),
  );
}

class ProviderSettingsScreen extends StatelessWidget {
  const ProviderSettingsScreen({super.key});

  Future<void> _setVisible(
    BuildContext context,
    AiProvider provider,
    bool visible,
  ) async {
    try {
      await context.read<ProviderVisibilityCubit>().setVisible(
        provider,
        visible,
        currentProvider: context.read<ApiKeyCubit>().state.provider,
      );
    } on StateError catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibility = context.watch<ProviderVisibilityCubit>();
    final state = visibility.state;
    final current = context.select((ApiKeyCubit cubit) => cubit.state.provider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Providers')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(Insets.lg),
              children: [
                Text(
                  'Choose which providers appear in the top selector.',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: Insets.sm),
                const Text(
                  'Hiding a provider does not delete its API key or chats. '
                  'Switch providers before hiding the current one.',
                ),
                const SizedBox(height: Insets.md),
                if (state.loaded)
                  for (final provider in AiProvider.values)
                    CheckboxListTile(
                      key: Key('providerVisibility_${provider.name}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(provider.label),
                      subtitle: provider == current
                          ? const Text('Current provider')
                          : null,
                      value:
                          provider == current ||
                          state.providers.contains(provider),
                      onChanged: state.busy || provider == current
                          ? null
                          : (value) {
                              if (value != null) {
                                _setVisible(context, provider, value);
                              }
                            },
                    ),
                if (state.busy) const LinearProgressIndicator(),
                if (state.error != null) ...[
                  const SizedBox(height: Insets.md),
                  Text(
                    state.error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  if (!state.loaded) ...[
                    TextButton(
                      key: const Key('retryProvidersButton'),
                      onPressed: state.busy ? null : visibility.load,
                      child: const Text('Retry loading'),
                    ),
                    TextButton(
                      key: const Key('resetProvidersButton'),
                      onPressed: state.busy ? null : visibility.reset,
                      child: const Text('Reset provider selection'),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
