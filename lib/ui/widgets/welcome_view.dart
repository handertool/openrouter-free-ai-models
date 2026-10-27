import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../logic/models/models_cubit.dart';
import '../model_picker_sheet.dart';
import '../theme.dart';
import 'bat_signal.dart';
import 'model_avatar.dart';

class Suggestion {
  const Suggestion(this.icon, this.title, this.prompt);
  final IconData icon;
  final String title;
  final String prompt;
}

const suggestions = [
  Suggestion(
    Icons.lightbulb_outline,
    'Explain simply',
    'Explain how large language models work, as if I were 12.',
  ),
  Suggestion(
    Icons.code_rounded,
    'Write code',
    'Write a Dart function that checks whether a string is a palindrome, '
        'with tests.',
  ),
  Suggestion(
    Icons.flight_takeoff_rounded,
    'Plan a trip',
    'Plan a relaxed 3-day itinerary for Kyoto with food recommendations.',
  ),
  Suggestion(
    Icons.edit_note_rounded,
    'Polish writing',
    'Rewrite this to sound friendly but professional: "Need the report ASAP."',
  ),
];

/// Empty-chat screen: Gotham hero, greeting, quick model switcher, and
/// tappable prompt suggestions.
class WelcomeView extends StatelessWidget {
  const WelcomeView({
    super.key,
    required this.onSuggestion,
    this.horizontalPadding = Insets.lg,
  });

  final ValueChanged<String> onSuggestion;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final models = context.watch<ModelsCubit>().state;
    final hour = DateTime.now().hour;
    final greeting = hour < 5 || hour >= 18
        ? 'Good evening'
        : (hour < 12 ? 'Good morning' : 'Good afternoon');

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        Insets.lg,
        horizontalPadding,
        Insets.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const GothamHero(height: 150, signalSize: 64),
          const SizedBox(height: Insets.xl),
          Text(
            greeting,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium?.copyWith(
              color: AppTheme.signal,
            ),
          ),
          const SizedBox(height: Insets.xs),
          Text(
            'The signal is lit. What\'s the mission?',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (models.models.isNotEmpty) ...[
            const SizedBox(height: Insets.xl),
            const _SectionTitle('Quick switch'),
            const SizedBox(height: Insets.sm),
            _QuickSwitcher(state: models),
          ],
          const SizedBox(height: Insets.xl),
          const _SectionTitle('Try asking'),
          const SizedBox(height: Insets.sm),
          _SuggestionGrid(onSuggestion: onSuggestion),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text.toUpperCase(),
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        letterSpacing: 1.4,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _QuickSwitcher extends StatelessWidget {
  const _QuickSwitcher({required this.state});
  final ModelsState state;

  @override
  Widget build(BuildContext context) {
    final favorites = state.models.where((m) => state.isFavorite(m.id));
    final rest = state.models.where((m) => !state.isFavorite(m.id));
    final quick = [...favorites, ...rest].take(8).toList();
    // Intrinsic-height row: tiles grow with text size instead of overflowing.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final m in quick)
            _QuickModel(
              modelId: m.id,
              label: m.isAutoRouter ? 'Auto' : modelDisplayName(m, m.id),
              selected: m.id == state.selectedId,
              favorite: state.isFavorite(m.id),
            ),
          _QuickMore(count: state.models.length),
        ],
      ),
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.leading,
    required this.label,
    required this.onTap,
    this.bold = false,
    this.tooltip,
  });

  final Widget leading;
  final String label;
  final VoidCallback onTap;
  final bool bold;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final tile = InkWell(
      borderRadius: BorderRadius.circular(Radii.md),
      onTap: onTap,
      child: SizedBox(
        width: 80,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Insets.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              leading,
              const SizedBox(height: Insets.sm),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                  color: bold ? AppTheme.signal : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return tooltip == null ? tile : Tooltip(message: tooltip!, child: tile);
  }
}

class _QuickModel extends StatelessWidget {
  const _QuickModel({
    required this.modelId,
    required this.label,
    required this.selected,
    required this.favorite,
  });

  final String modelId;
  final String label;
  final bool selected;
  final bool favorite;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _QuickTile(
      tooltip: modelId,
      label: label,
      bold: selected,
      onTap: () => context.read<ModelsCubit>().select(modelId),
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? AppTheme.signal : scheme.outlineVariant,
                width: selected ? 2 : 1,
              ),
            ),
            child: ModelAvatar(modelId: modelId, size: 44),
          ),
          if (favorite)
            const Positioned(
              right: -2,
              top: -2,
              child: Icon(Icons.star_rounded, size: 16, color: Colors.amber),
            ),
        ],
      ),
    );
  }
}

class _QuickMore extends StatelessWidget {
  const _QuickMore({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _QuickTile(
      label: 'All $count',
      onTap: () => showModelPicker(context),
      leading: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: scheme.surfaceContainerHigh,
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: const Icon(Icons.grid_view_rounded, size: 22),
      ),
    );
  }
}

class _SuggestionGrid extends StatelessWidget {
  const _SuggestionGrid({required this.onSuggestion});
  final ValueChanged<String> onSuggestion;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 680
            ? 4
            : (constraints.maxWidth >= 340 ? 2 : 1);
        final rows = <Widget>[];
        for (var i = 0; i < suggestions.length; i += columns) {
          final row = suggestions.skip(i).take(columns).toList();
          rows.add(
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : Insets.md),
              // Equal-height cards within each row.
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var j = 0; j < columns; j++) ...[
                      if (j > 0) const SizedBox(width: Insets.md),
                      Expanded(
                        child: j < row.length
                            ? _SuggestionCard(
                                suggestion: row[j],
                                onTap: () => onSuggestion(row[j].prompt),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }
        return Column(children: rows);
      },
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({required this.suggestion, required this.onTap});
  final Suggestion suggestion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Insets.md + 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(Radii.sm),
                ),
                child: Icon(suggestion.icon, size: 18, color: AppTheme.signal),
              ),
              const SizedBox(height: Insets.md),
              Text(suggestion.title, style: theme.textTheme.titleSmall),
              const SizedBox(height: Insets.xs),
              Text(
                suggestion.prompt,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
