import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/models/ai_model.dart';
import '../data/models/ai_provider.dart';
import '../logic/api_key/api_key_cubit.dart';
import '../logic/models/models_cubit.dart';
import 'widgets/model_avatar.dart';

/// Opens the picker, selects the chosen model, and returns its id.
Future<String?> showModelPicker(BuildContext context, {String? title}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 720),
    builder: (_) => BlocProvider.value(
      value: context.read<ModelsCubit>(),
      child: ModelPickerSheet(title: title),
    ),
  );
}

enum _Filter {
  all('All', Icons.apps),
  favorites('Favorites', Icons.star_rounded),
  vision('Vision', Icons.image_outlined),
  audio('Audio', Icons.graphic_eq),
  longContext('1M+ context', Icons.menu_book_outlined);

  const _Filter(this.label, this.icon);
  final String label;
  final IconData icon;
}

class ModelPickerSheet extends StatefulWidget {
  const ModelPickerSheet({super.key, this.title});

  final String? title;

  @override
  State<ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends State<ModelPickerSheet> {
  String _query = '';
  _Filter _filter = _Filter.all;

  bool _matches(AiModel m, ModelsState state) {
    final q = _query.toLowerCase();
    if (q.isNotEmpty &&
        !m.name.toLowerCase().contains(q) &&
        !m.id.toLowerCase().contains(q)) {
      return false;
    }
    return switch (_filter) {
      _Filter.all => true,
      _Filter.favorites => state.isFavorite(m.id),
      _Filter.vision => m.inputModalities.contains('image'),
      _Filter.audio => m.inputModalities.contains('audio'),
      _Filter.longContext => (m.contextLength ?? 0) >= 1000000,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.select(
      (ApiKeyCubit cubit) => cubit.state.provider,
    );
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return BlocBuilder<ModelsCubit, ModelsState>(
          builder: (context, state) {
            final visible = state.models
                .where((m) => _matches(m, state))
                .toList();
            final favorites = visible
                .where((m) => state.isFavorite(m.id))
                .toList();
            final others = visible
                .where((m) => !state.isFavorite(m.id))
                .toList();
            final showSections =
                favorites.isNotEmpty && _filter != _Filter.favorites;
            return CustomScrollView(
              controller: scrollController,
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.title ?? 'Choose a model',
                                style: theme.textTheme.titleLarge,
                              ),
                              Text(switch (provider) {
                                AiProvider.openRouter =>
                                  '${state.models.length} free models · '
                                      'live from OpenRouter',
                                AiProvider.gemini =>
                                  '${state.models.length} Gemini free-tier '
                                      'models',
                                AiProvider.groq =>
                                  '${state.models.length} active Groq chat '
                                      'models · live from Groq',
                                AiProvider.nvidia =>
                                  '${state.models.length} NVIDIA chat models · live from NVIDIA',
                              }, style: theme.textTheme.bodySmall),
                            ],
                          ),
                        ),
                        if (state.status == ModelsStatus.loading)
                          const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        else
                          IconButton.filledTonal(
                            tooltip: 'Refresh model list',
                            icon: const Icon(Icons.refresh),
                            onPressed: () => context.read<ModelsCubit>().load(
                              forceRefresh: true,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search by name or provider',
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        for (final f in _Filter.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FilterChip(
                              avatar: Icon(f.icon, size: 18),
                              label: Text(f.label),
                              selected: _filter == f,
                              showCheckmark: false,
                              onSelected: (_) => setState(() => _filter = f),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (state.error != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                      child: Text(
                        state.error!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  ),
                if (visible.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Text(
                        _filter == _Filter.favorites
                            ? 'Tap ☆ on a model to add it here'
                            : 'No models match',
                      ),
                    ),
                  ),
                if (showSections) const _SectionHeader('Favorites'),
                _modelList(favorites, state),
                if (showSections && others.isNotEmpty)
                  const _SectionHeader('All models'),
                _modelList(others, state),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            );
          },
        );
      },
    );
  }

  Widget _modelList(List<AiModel> models, ModelsState state) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      sliver: SliverList.builder(
        itemCount: models.length,
        itemBuilder: (context, i) {
          final model = models[i];
          return _ModelCard(
            model: model,
            selected: model.id == state.selectedId,
            favorite: state.isFavorite(model.id),
            onTap: () {
              context.read<ModelsCubit>().select(model.id);
              Navigator.of(context).pop(model.id);
            },
            onToggleFavorite: () =>
                context.read<ModelsCubit>().toggleFavorite(model.id),
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
        child: Text(
          label.toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            letterSpacing: 1.2,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({
    required this.model,
    required this.selected,
    required this.favorite,
    required this.onTap,
    required this.onToggleFavorite,
  });

  final AiModel model;
  final bool selected;
  final bool favorite;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final extras = model.inputModalities.where((m) => m != 'text').toList();
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
        border: Border.all(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            child: Row(
              children: [
                ModelAvatar(modelId: model.id, size: 40),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        model.isAutoRouter
                            ? 'Auto (any free model)'
                            : modelDisplayName(model, model.id),
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        model.isAutoRouter
                            ? 'OpenRouter picks an available free model'
                            : ModelAvatar.providerOf(model.id),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (model.contextLength != null)
                            _Badge(
                              Icons.menu_book_outlined,
                              formatContext(model.contextLength!),
                            ),
                          if (model.maxCompletionTokens != null)
                            _Badge(
                              Icons.output_rounded,
                              '${formatContext(model.maxCompletionTokens!)} '
                              'output',
                            ),
                          for (final m in extras)
                            _Badge(switch (m) {
                              'image' => Icons.image_outlined,
                              'audio' => Icons.graphic_eq,
                              _ => Icons.movie_outlined,
                            }, m),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: favorite ? 'Remove favorite' : 'Add to favorites',
                  onPressed: onToggleFavorite,
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    transitionBuilder: (child, a) =>
                        ScaleTransition(scale: a, child: child),
                    child: Icon(
                      favorite
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      key: ValueKey(favorite),
                      color: favorite ? Colors.amber : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: scheme.onSecondaryContainer),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(fontSize: 11, color: scheme.onSecondaryContainer),
          ),
        ],
      ),
    );
  }
}

String formatContext(int tokens) {
  if (tokens >= 1000000) {
    final m = tokens / 1000000;
    return '${m == m.roundToDouble() ? m.toInt() : m.toStringAsFixed(1)}M';
  }
  return '${(tokens / 1000).round()}K';
}
