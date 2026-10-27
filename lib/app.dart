import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'data/openrouter/openrouter_client.dart';
import 'data/storage/api_key_storage.dart';
import 'data/storage/chat_repository.dart';
import 'logic/api_key/api_key_cubit.dart';
import 'logic/chat/chat_bloc.dart';
import 'logic/conversations/conversations_cubit.dart';
import 'logic/models/models_cubit.dart';
import 'logic/usage/usage_cubit.dart';
import 'ui/api_key_screen.dart';
import 'ui/chat_screen.dart';
import 'ui/theme.dart';

class FreeChatApp extends StatelessWidget {
  const FreeChatApp({
    super.key,
    required this.client,
    required this.keyStorage,
    required this.repository,
  });

  final OpenRouterClient client;
  final ApiKeyStorage keyStorage;
  final ChatRepository repository;

  @override
  Widget build(BuildContext context) {
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: client),
        RepositoryProvider.value(value: repository),
      ],
      child: BlocProvider(
        create: (_) => ApiKeyCubit(storage: keyStorage, client: client)..load(),
        child: MaterialApp(
          title: 'Free Models Chat',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          themeMode: ThemeMode.dark,
          home: const _Root(),
        ),
      ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ApiKeyCubit, ApiKeyState>(
      // A replaced key keeps the home scope (and the open chat) alive; blocs
      // read the current key per request.
      buildWhen: (prev, curr) => prev.status != curr.status,
      builder: (context, state) => switch (state.status) {
        ApiKeyStatus.checking => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
        ApiKeyStatus.ready => const _HomeScope(),
        _ => const ApiKeyScreen(),
      },
    );
  }
}

/// Provides blocs that need a verified API key.
class _HomeScope extends StatelessWidget {
  const _HomeScope();

  @override
  Widget build(BuildContext context) {
    final keyCubit = context.read<ApiKeyCubit>();
    String apiKey() => keyCubit.state.apiKey ?? '';
    final client = context.read<OpenRouterClient>();
    final repository = context.read<ChatRepository>();
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (_) =>
              ModelsCubit(client: client, repository: repository)..load(),
        ),
        BlocProvider(
          create: (_) =>
              UsageCubit(client: client, apiKey: apiKey, settings: repository)
                ..refresh(),
        ),
        BlocProvider(
          create: (_) => ConversationsCubit(repository: repository)..load(),
        ),
        BlocProvider(
          create: (_) =>
              ChatBloc(client: client, repository: repository, apiKey: apiKey),
        ),
      ],
      child: const _UsageLifecycle(child: ChatScreen()),
    );
  }
}

/// Pauses quota polling while the app is hidden and refreshes on return.
class _UsageLifecycle extends StatefulWidget {
  const _UsageLifecycle({required this.child});

  final Widget child;

  @override
  State<_UsageLifecycle> createState() => _UsageLifecycleState();
}

class _UsageLifecycleState extends State<_UsageLifecycle> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    final usage = context.read<UsageCubit>();
    _listener = AppLifecycleListener(
      onShow: () => usage.setForeground(true),
      onResume: () => usage.setForeground(true),
      onHide: () => usage.setForeground(false),
    );
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
