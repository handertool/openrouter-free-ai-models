import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/models/ai_provider.dart';
import '../logic/api_key/api_key_cubit.dart';
import '../logic/chat/chat_bloc.dart';
import '../logic/providers/provider_visibility_cubit.dart';
import 'theme.dart';
import 'widgets/toast.dart';

class ProviderToggle extends StatelessWidget {
  const ProviderToggle({super.key, this.enabled = true});

  final bool enabled;

  IconData _icon(AiProvider provider) => switch (provider) {
    AiProvider.openRouter => Icons.hub_outlined,
    AiProvider.gemini => Icons.auto_awesome_rounded,
    AiProvider.groq => Icons.bolt_rounded,
    AiProvider.nvidia => Icons.memory_rounded,
  };

  void _select(BuildContext context, AiProvider provider) {
    if (context.read<ChatBloc?>()?.isBusy ?? false) {
      showToast(
        context,
        'Wait for the current message to finish before switching providers.',
      );
      return;
    }
    context.read<ApiKeyCubit>().selectProvider(provider);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.select(
      (ApiKeyCubit cubit) => cubit.state.provider,
    );
    final visibility = context.watch<ProviderVisibilityCubit>().state;
    final providers = visibility.loaded
        ? [
            for (final item in AiProvider.values)
              if (item == provider || visibility.providers.contains(item)) item,
          ]
        : [provider];
    final selectable = enabled && visibility.loaded && !visibility.busy;
    return BlocListener<ProviderVisibilityCubit, ProviderVisibilityState>(
      listenWhen: (previous, current) =>
          previous.error != current.error &&
          current.error != null &&
          !current.loaded,
      listener: (context, state) => showToast(context, state.error!),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxWidth < 460 ||
              MediaQuery.textScalerOf(context).scale(1) > 1.5;
          if (compact) {
            final maxWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 240.0;
            return _compactPicker(
              context,
              provider,
              providers,
              maxWidth,
              selectable,
            );
          }

          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          final showIcons = constraints.maxWidth >= 500;
          return Container(
            key: const Key('providerToggle'),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(Radii.lg),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in providers)
                  Expanded(
                    child: _ProviderOption(
                      provider: item,
                      selected: item == provider,
                      enabled: selectable,
                      icon: _icon(item),
                      showIcon: showIcons,
                      onTap: () => _select(context, item),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _compactPicker(
    BuildContext context,
    AiProvider provider,
    List<AiProvider> providers,
    double maxWidth,
    bool selectable,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<AiProvider>(
      key: const Key('providerToggle'),
      enabled: selectable,
      tooltip: 'Choose AI provider',
      onSelected: (selection) => _select(context, selection),
      color: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      itemBuilder: (context) => [
        for (final item in providers)
          PopupMenuItem(
            value: item,
            child: Row(
              children: [
                Icon(
                  _icon(item),
                  size: 18,
                  color: item == provider ? AppTheme.signal : null,
                ),
                const SizedBox(width: Insets.md),
                Expanded(child: Text(item.label)),
                if (item == provider) ...[
                  const SizedBox(width: Insets.md),
                  const Icon(Icons.check_rounded, size: 18),
                ],
              ],
            ),
          ),
      ],
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: Insets.md,
            vertical: Insets.sm,
          ),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(Radii.pill),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_icon(provider), size: 18, color: AppTheme.signal),
              const SizedBox(width: Insets.sm),
              Flexible(
                child: Text(
                  provider.label,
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

class _ProviderOption extends StatelessWidget {
  const _ProviderOption({
    required this.provider,
    required this.selected,
    required this.enabled,
    required this.icon,
    required this.showIcon,
    required this.onTap,
  });

  final AiProvider provider;
  final bool selected;
  final bool enabled;
  final IconData icon;
  final bool showIcon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = selected
        ? scheme.onPrimaryContainer
        : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: provider.label,
      child: Tooltip(
        message: provider.label,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(Radii.md),
            border: Border.all(
              color: selected
                  ? AppTheme.signal.withValues(alpha: 0.35)
                  : Colors.transparent,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(Radii.md),
              onTap: enabled ? onTap : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Insets.sm,
                  vertical: Insets.sm + 2,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (showIcon) ...[
                      Icon(icon, size: 17, color: foreground),
                      const SizedBox(width: Insets.xs),
                    ],
                    Flexible(
                      child: Text(
                        provider.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: foreground,
                          fontWeight: selected ? FontWeight.w700 : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
