import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/app.dart';
import 'package:openrouter_free_ai_models/data/models/chat_message.dart';
import 'package:openrouter_free_ai_models/data/models/conversation.dart';
import 'package:openrouter_free_ai_models/data/models/ai_model.dart';
import 'package:openrouter_free_ai_models/data/storage/api_key_storage.dart';

import '../helpers/fakes.dart';

/// Renders every screen and sheet across phone, tablet and desktop sizes and
/// large text scales, failing on any overflow (widgets drawn over each other
/// or clipped).
const _sizes = <String, Size>{
  'small phone': Size(320, 640),
  'phone': Size(390, 844),
  'tablet': Size(820, 1180),
  'laptop': Size(1280, 800),
  'desktop': Size(1920, 1080),
};
const _textScales = [1.0, 1.3, 2.0];

const _richReply = '''## Comparison of **free** models

| Model | Context | Best for | Notes |
|---|---|---|---|
| Gemma 4 31B | 262K | General chat | Strong all-rounder with vision and a very long context window that wraps |
| Nemotron 3 Ultra | 1M | Long docs | — |

1. Use **Auto** when unsure.
   - Nested bullet with `inline code` and a link: https://openrouter.ai/docs/api_reference/limits/a-very-long-path-segment-that-does-not-break

> Free providers may log prompts.

```dart
void main() { print('a very long line of code that must scroll horizontally instead of overflowing'); }
```
''';

Future<InMemoryChatRepository> _seedChat() async {
  final repo = InMemoryChatRepository();
  final t = DateTime(2026, 10, 27, 9);
  const id = 'c1';
  await repo.saveConversation(
    Conversation(
      id: id,
      title: 'A very long conversation title that should be truncated nicely',
      createdAt: t,
      updatedAt: t,
    ),
  );
  var n = 0;
  ChatMessage m(
    ChatRole role,
    String content, {
    MessageStatus status = MessageStatus.complete,
    String? note,
    String? error,
    String? model,
  }) => ChatMessage(
    id: 'm${n++}',
    conversationId: id,
    role: role,
    content: content,
    createdAt: t.add(Duration(seconds: n)),
    status: status,
    note: note,
    errorText: error,
    modelId: model,
  );
  for (final msg in [
    m(ChatRole.user, 'Compare the free models in a table please, with notes.'),
    m(ChatRole.assistant, _richReply, model: 'a/alpha:free'),
    m(
      ChatRole.user,
      'Supercalifragilisticexpialidocious-unbroken-token-without-spaces-xyz',
    ),
    m(
      ChatRole.assistant,
      '',
      status: MessageStatus.error,
      model: 'b/beta:free',
      note:
          'Switched from a/alpha:free: Provider returned error: upstream '
          'temporarily rate-limited',
      error: 'Per-minute free-model limit reached (20/min). Try again in 37s.',
    ),
  ]) {
    await repo.saveMessage(msg);
  }
  return repo;
}

void main() {
  final overflows = <String>[];

  Future<void> pumpApp(
    WidgetTester tester, {
    required Size size,
    required double textScale,
    required InMemoryChatRepository repo,
    bool withKey = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    FlutterSecureStorage.setMockInitialValues(
      withKey ? {'openrouter_api_key': 'sk-or-v1-0123456789abcdef'} : {},
    );
    // Unmount the previous scenario so blocs are rebuilt with this repo.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      FreeChatApp(
        client: FakeOpenRouterClient(models: auditModels),
        keyStorage: ApiKeyStorage(),
        repository: repo,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> check(
    WidgetTester tester,
    String label,
    Future<void> Function() open,
  ) async {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      final text = details.exceptionAsString();
      if (text.contains('overflowed')) {
        final where = RegExp(r'lib/[\w/]+\.dart:\d+')
            .firstMatch(details.toString())
            ?.group(0);
        overflows.add('$label: ${text.split('\n').first} @ $where');
      } else {
        previous?.call(details);
      }
    };
    try {
      await open();
      await tester.pumpAndSettle();
    } finally {
      FlutterError.onError = previous;
    }
  }

  for (final size in _sizes.entries) {
    for (final scale in _textScales) {
      final tag = '${size.key} @${scale}x';

      testWidgets('layout: $tag', (tester) async {
        // Key screen.
        await check(tester, '$tag key screen', () async {
          await pumpApp(
            tester,
            size: size.value,
            textScale: scale,
            repo: InMemoryChatRepository(),
            withKey: false,
          );
        });

        // Welcome.
        await check(tester, '$tag welcome', () async {
          await pumpApp(
            tester,
            size: size.value,
            textScale: scale,
            repo: InMemoryChatRepository(),
          );
        });

        // Rich conversation.
        final repo = await _seedChat();
        await check(tester, '$tag chat', () async {
          await pumpApp(tester, size: size.value, textScale: scale, repo: repo);
          final menu = find.byTooltip('Open navigation menu');
          if (menu.evaluate().isNotEmpty) {
            await tester.tap(menu);
            await tester.pumpAndSettle();
          }
          final conversation = find.textContaining('A very long conversation');
          await tester.dragUntilVisible(
            conversation,
            find.byType(Scrollable).hitTestable().first,
            const Offset(0, -320),
            maxIteration: 10,
          );
          await tester.tap(conversation);
          await tester.pumpAndSettle();
        });

        await check(tester, '$tag drawer', () async {
          final menu = find.byTooltip('Open navigation menu');
          if (menu.evaluate().isNotEmpty) {
            await tester.tap(menu);
            await tester.pumpAndSettle();
          }
          final tile = find.byKey(const Key('apiKeyTile'));
          await tester.ensureVisible(tile);
          await tester.pumpAndSettle();
          await tester.tap(tile);
        });
        await check(tester, '$tag key sheet replace', () async {
          final replace = find.byKey(const Key('replaceKeyButton'));
          await tester.ensureVisible(replace);
          await tester.pumpAndSettle();
          await tester.tap(replace);
        });
        Navigator.of(tester.element(find.byKey(const Key('newApiKeyField'))))
            .pop();
        await tester.pumpAndSettle();

        await check(tester, '$tag model picker', () async {
          await tester.tap(find.byKey(const Key('modelButton')));
        });
        Navigator.of(tester.element(find.text('Choose a model'))).pop();
        await tester.pumpAndSettle();

        await check(tester, '$tag quota sheet', () async {
          await tester.tap(find.byKey(const Key('quotaRing')));
        });
      });
    }
  }

  tearDownAll(() {
    if (overflows.isNotEmpty) {
      fail('Layout overflows:\n${overflows.toSet().join('\n')}');
    }
  });
}

final auditModels = [
  ...testModels,
  const AiModel(
    id: 'verylongprovidername/an-extremely-long-model-identifier-v2.5:free',
    name:
        'VeryLongProviderName: An Extremely Long Model Name For Layout '
        'Testing Purposes (free)',
    contextLength: 1048576,
    inputModalities: ['text', 'image', 'audio', 'video'],
  ),
];
