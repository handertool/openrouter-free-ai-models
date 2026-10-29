import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/models/ai_provider.dart';
import '../logic/api_key/api_key_cubit.dart';

class ProviderToggle extends StatelessWidget {
  const ProviderToggle({super.key, this.enabled = true});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final provider = context.select(
      (ApiKeyCubit cubit) => cubit.state.provider,
    );
    return SegmentedButton<AiProvider>(
      key: const Key('providerToggle'),
      segments: [
        for (final item in AiProvider.values)
          ButtonSegment(value: item, label: Text(item.label)),
      ],
      selected: {provider},
      showSelectedIcon: false,
      onSelectionChanged: enabled
          ? (selection) =>
                context.read<ApiKeyCubit>().selectProvider(selection.first)
          : null,
    );
  }
}
