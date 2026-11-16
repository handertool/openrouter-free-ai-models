import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'data/gemini/gemini_client.dart';
import 'data/groq/groq_client.dart';
import 'data/nvidia/nvidia_client.dart';
import 'data/models/ai_provider.dart';
import 'data/openrouter/openrouter_client.dart';
import 'data/pdf/pdfrx_text_extractor.dart';
import 'data/pdf/project_pdf_store.dart';
import 'data/rag/minilm_text_embedder.dart';
import 'data/rag/project_knowledge_service.dart';
import 'data/storage/api_key_storage.dart';
import 'data/storage/chat_repository.dart';
import 'data/storage/provider_chat_repository.dart';
import 'logic/api_key/api_key_cubit.dart';
import 'logic/chat/chat_bloc.dart';
import 'logic/context/context_cubit.dart';
import 'logic/conversations/conversations_cubit.dart';
import 'logic/models/models_cubit.dart';
import 'logic/memory/memory_cubit.dart';
import 'logic/projects/projects_cubit.dart';
import 'logic/providers/provider_visibility_cubit.dart';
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
    this.nvidiaClient,
    this.projectKnowledge,
  });

  final OpenRouterClient client;
  final ApiKeyStorage keyStorage;
  final ChatRepository repository;
  final GeminiClient? geminiClient;
  final GroqClient? groqClient;
  final NvidiaClient? nvidiaClient;
  final ProjectKnowledgeService? projectKnowledge;

  @override
  Widget build(BuildContext context) {
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: client),
        RepositoryProvider.value(value: geminiClient ?? GeminiClient()),
        RepositoryProvider.value(value: groqClient ?? GroqClient()),
        RepositoryProvider.value(value: nvidiaClient ?? NvidiaClient()),
        RepositoryProvider.value(value: repository),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider(
            create: (_) =>
                ProviderVisibilityCubit(repository: repository)..load(),
          ),
          BlocProvider(
            create: (context) => ApiKeyCubit(
              storage: keyStorage,
              client: client,
              geminiClient: context.read<GeminiClient>(),
              groqClient: context.read<GroqClient>(),
              nvidiaClient: context.read<NvidiaClient>(),
              settings: repository,
            )..load(),
          ),
        ],
        child: MaterialApp(
          title: 'Free Models Chat',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          themeMode: ThemeMode.dark,
          home: _Root(projectKnowledge: projectKnowledge),
        ),
      ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root({this.projectKnowledge});

  final ProjectKnowledgeService? projectKnowledge;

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
        ApiKeyStatus.ready => _HomeScope(
          key: ValueKey(state.provider),
          projectKnowledge: projectKnowledge,
        ),
        _ => const ApiKeyScreen(),
      },
    );
  }
}

/// Provides blocs that need a verified API key.
class _HomeScope extends StatelessWidget {
  const _HomeScope({super.key, this.projectKnowledge});

  final ProjectKnowledgeService? projectKnowledge;

  @override
  Widget build(BuildContext context) {
    final keyCubit = context.read<ApiKeyCubit>();
    String apiKey() => keyCubit.state.apiKey ?? '';
    final provider = keyCubit.state.provider;
    final openRouter = context.read<OpenRouterClient>();
    final gemini = context.read<GeminiClient>();
    final groq = context.read<GroqClient>();
    final nvidia = context.read<NvidiaClient>();
    final client = switch (provider) {
      AiProvider.openRouter => openRouter,
      AiProvider.gemini => gemini,
      AiProvider.groq => groq,
      AiProvider.nvidia => nvidia,
    };
    final repository = ProviderChatRepository(
      repository: context.read<ChatRepository>(),
      provider: provider,
    );
    return RepositoryProvider<ChatRepository>.value(
      value: repository,
      child: RepositoryProvider<ProjectKnowledgeService>(
        create: (_) =>
            projectKnowledge ??
            ProjectKnowledgeService(
              repository: repository,
              pdfStore: createProjectPdfStore(),
              extractor: PdfrxTextExtractor(),
              embedder: MiniLmTextEmbedder(),
            ),
        dispose: (knowledge) {
          if (projectKnowledge == null) knowledge.dispose();
        },
        child: MultiBlocProvider(
          providers: [
            BlocProvider(
              create: (_) => MemoryCubit(repository: repository)..load(),
            ),
            BlocProvider(
              create: (_) =>
                  ContextCubit(repository: repository, provider: provider)
                    ..load(),
            ),
            BlocProvider(
              create: (context) => ProjectsCubit(
                repository: repository,
                provider: provider,
                removeProjectFiles: (projectId) => context
                    .read<ProjectKnowledgeService>()
                    .removeProjectDocuments(projectId),
              )..load(),
            ),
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
              create: (context) => ChatBloc(
                client: client,
                repository: repository,
                apiKey: apiKey,
                projectKnowledge: context.read<ProjectKnowledgeService>(),
                memoryContext: (projectId) => context
                    .read<MemoryCubit>()
                    .requestContext(DateTime.now(), projectId: projectId),
                activeProjectId: () async {
                  final projects = context.read<ProjectsCubit>();
                  await projects.load();
                  if (!projects.state.loaded) {
                    throw StateError('Project spaces are unavailable.');
                  }
                  return projects.state.activeProjectId;
                },
                contextBudgetProvider: () =>
                    context.read<ContextCubit>().requestBudget(),
                modelMetadata: (id) =>
                    context.read<ModelsCubit>().state.byId(id),
                idPrefix: switch (provider) {
                  AiProvider.openRouter => '',
                  AiProvider.gemini => 'gemini:',
                  AiProvider.groq => 'groq:',
                  AiProvider.nvidia => 'nvidia:',
                },
              ),
            ),
          ],
          child: _UsageLifecycle(
            openRouter: provider == AiProvider.openRouter,
            child: const ChatScreen(),
          ),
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
