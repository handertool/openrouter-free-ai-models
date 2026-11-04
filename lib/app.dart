import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'data/gemini/gemini_client.dart';
import 'data/groq/groq_client.dart';
import 'data/models/ai_provider.dart';
import 'data/openrouter/openrouter_client.dart';
import 'data/storage/api_key_storage.dart';
import 'data/storage/chat_repository.dart';
import 'data/storage/provider_chat_repository.dart';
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
    this.geminiClient,
    this.groqClient,
  });

  final OpenRouterClient client;
  final ApiKeyStorage keyStorage;
  final ChatRepository repository;
  final GeminiClient? geminiClient;
  final GroqClient? groqClient;

  @override
  Widget build(BuildContext context) {
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: client),
        RepositoryProvider.value(value: geminiClient ?? GeminiClient()),
        RepositoryProvider.value(value: groqClient ?? GroqClient()),
        RepositoryProvider.value(value: repository),
      ],
      child: BlocProvider(
        create: (context) => ApiKeyCubit(
          storage: keyStorage,
          client: client,
          geminiClient: context.read<GeminiClient>(),
          groqClient: context.read<GroqClient>(),
          settings: repository,
        )..load(),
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
      // Changing providers reloads the provider-specific chat and model scope.
      buildWhen: (prev, curr) =>
          prev.status != curr.status || prev.provider != curr.provider,
      builder: (context, state) => switch (state.status) {
        ApiKeyStatus.checking => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
        ApiKeyStatus.ready => _HomeScope(key: ValueKey(state.provider)),
        _ => const ApiKeyScreen(),
      },
    );
  }
}

/// Provides blocs that need a verified API key.
class _HomeScope extends StatelessWidget {
  const _HomeScope({super.key});

  @override
  Widget build(BuildContext context) {
    final keyCubit = context.read<ApiKeyCubit>();
    String apiKey() => keyCubit.state.apiKey ?? '';
    final provider = keyCubit.state.provider;
    final openRouter = context.read<OpenRouterClient>();
    final gemini = context.read<GeminiClient>();
    final groq = context.read<GroqClient>();
    final client = switch (provider) {
      AiProvider.openRouter => openRouter,
      AiProvider.gemini => gemini,
      AiProvider.groq => groq,
    };
    final repository = ProviderChatRepository(
      repository: context.read<ChatRepository>(),
      provider: provider,
    );
    return RepositoryProvider<ChatRepository>.value(
      value: repository,
      child: MultiBlocProvider(
        providers: [
          BlocProvider(
            create: (_) => ModelsCubit(
              client: client,
              repository: repository,
              apiKey: provider == AiProvider.openRouter ? null : apiKey,
              modelCacheVersion: provider == AiProvider.gemini ? 2 : 1,
            )..load(),
          ),
          BlocProvider(
            create: (_) => UsageCubit(
              client: openRouter,
              apiKey: provider == AiProvider.openRouter ? apiKey : () => '',
              settings: repository,
              autoRefreshInterval: provider == AiProvider.openRouter
                  ? const Duration(minutes: 1)
                  : null,
            )..refreshIfOpenRouter(provider),
          ),
          BlocProvider(
            create: (_) => ConversationsCubit(repository: repository)..load(),
          ),
          BlocProvider(
            create: (_) => ChatBloc(
              client: client,
              repository: repository,
              apiKey: apiKey,
              idPrefix: switch (provider) {
                AiProvider.openRouter => '',
                AiProvider.gemini => 'gemini:',
                AiProvider.groq => 'groq:',
              },
            )..restoreLastConversation(),
          ),
        ],
        child: _UsageLifecycle(
          openRouter: provider == AiProvider.openRouter,
          child: const ChatScreen(),
        ),
      ),
    );
  }
}

extension on UsageCubit {
  void refreshIfOpenRouter(AiProvider provider) {
    if (provider == AiProvider.openRouter) refresh();
  }
}

/// Pauses quota polling while the app is hidden and refreshes on return.
class _UsageLifecycle extends StatefulWidget {
  const _UsageLifecycle({required this.child, required this.openRouter});

  final Widget child;
  final bool openRouter;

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
      onShow: () {
        if (widget.openRouter) usage.setForeground(true);
      },
      onResume: () {
        if (widget.openRouter) usage.setForeground(true);
      },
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
