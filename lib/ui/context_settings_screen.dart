import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/chat_context_budget.dart';
import '../data/models/ai_provider.dart';
import '../logic/context/context_cubit.dart';
import '../logic/models/models_cubit.dart';
import 'model_picker_sheet.dart';
import 'theme.dart';

class ContextSettingsScreen extends StatelessWidget {
  const ContextSettingsScreen({super.key, required this.provider});

  final AiProvider provider;

  static String _number(int value) => value.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (match) => '${match[1]},',
  );

  String _budgetLabel(int tokens) {
    if (tokens == 0) return 'Default';
    return '${tokens ~/ 1024}K';
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<ContextCubit>();
    final state = settings.state;
    final models = context.watch<ModelsCubit>();
    final model = models.state.selected;
    BoundedChatContext? effective;
    if (state.loaded) {
      try {
        effective = settings.budget.select(
          const [],
          contextWindow: model?.contextLength,
          modelMaxOutputTokens: model?.maxCompletionTokens,
        );
      } on ContextBudgetExceeded {
        effective = null;
      }
    }

    final capacity = model?.contextLength;
    final capacityLabel = capacity != null && capacity > 0
        ? '${_number(capacity)} tokens'
        : 'Unknown capacity';
    final allowanceLabel = !state.loaded
        ? 'Allowance unavailable'
        : effective == null
        ? 'Cannot fit request with reserves'
        : '${_number(effective.inputBudget)} estimated tokens';

    return Scaffold(
      appBar: AppBar(title: const Text('Context')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(Insets.lg),
              children: [
                Text(
                  '${provider.label} context settings',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: Insets.md),
                InkWell(
                  key: const Key('contextModelSelector'),
                  borderRadius: BorderRadius.circular(Radii.md),
                  onTap: models.state.models.isEmpty
                      ? null
                      : () => showModelPicker(context, title: 'Choose a model'),
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Model'),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                model?.name ?? 'No model selected',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyLarge,
                              ),
                              const SizedBox(height: Insets.xs),
                              Text(
                                capacityLabel,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              Text(
                                allowanceLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: Insets.sm),
                        const SizedBox(
                          width: 24,
                          child: Icon(Icons.keyboard_arrow_down),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Insets.lg),
                Row(
                  children: [
                    Text(
                      'Input budget',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    if (effective != null)
                      Tooltip(
                        message:
                            '${_number(effective.maxOutputTokens)} output + '
                            '${_number(settings.budget.safetyTokens)} '
                            'safety tokens reserved',
                        child: const Icon(Icons.info_outline, size: 18),
                      ),
                  ],
                ),
                const SizedBox(height: Insets.sm),
                Wrap(
                  spacing: Insets.sm,
                  runSpacing: Insets.sm,
                  children: [
                    for (final tokens in ContextCubit.options)
                      ChoiceChip(
                        key: Key('contextBudgetOption_$tokens'),
                        label: Text(_budgetLabel(tokens)),
                        selected: state.inputTokens == tokens,
                        onSelected: state.loaded && !state.busy
                            ? (selected) {
                                if (selected) settings.setInputTokens(tokens);
                              }
                            : null,
                      ),
                  ],
                ),
                if (state.busy) ...[
                  const SizedBox(height: Insets.md),
                  const LinearProgressIndicator(),
                ],
                if (state.error != null) ...[
                  const SizedBox(height: Insets.md),
                  Text(
                    state.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  if (!state.loaded)
                    TextButton(
                      onPressed: state.busy ? null : settings.load,
                      child: const Text('Retry loading'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
