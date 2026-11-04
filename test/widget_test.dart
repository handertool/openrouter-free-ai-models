import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/app.dart';
import 'package:openrouter_free_ai_models/data/models/key_info.dart';
import 'package:openrouter_free_ai_models/data/models/web_source.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_client.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_exception.dart';
import 'package:openrouter_free_ai_models/data/openrouter/rate_limit.dart';
import 'package:openrouter_free_ai_models/data/storage/api_key_storage.dart';
import 'package:openrouter_free_ai_models/ui/conversations_panel.dart';
import 'package:openrouter_free_ai_models/ui/model_picker_sheet.dart';
import 'package:openrouter_free_ai_models/ui/widgets/welcome_view.dart';

import 'helpers/fakes.dart';

void main() {
  late FakeOpenRouterClient client;
  late InMemoryChatRepository repo;

  setUp(() {
    client = FakeOpenRouterClient(models: testModels);
    repo = InMemoryChatRepository();
  });

  Future<void> pumpApp(WidgetTester tester, {bool withKey = true}) async {
    // Looping animations honour reduced motion, which keeps pumpAndSettle
    // deterministic.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    FlutterSecureStorage.setMockInitialValues(
      withKey ? {'openrouter_api_key': 'sk-1'} : {},
    );
    await tester.pumpWidget(
      FreeChatApp(
        client: client,
        keyStorage: ApiKeyStorage(),
        repository: repo,
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inPicker(String text) => find.descendant(
    of: find.byType(ModelPickerSheet),
    matching: find.text(text),
  );

  testWidgets('asks for an API key, then opens the chat', (tester) async {
    await pumpApp(tester, withKey: false);

    expect(find.text('Connect OpenRouter'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('apiKeyField')), 'sk-or-v1-x');
    await tester.ensureVisible(find.text('Verify & save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verify & save'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('composerField')), findsOneWidget);
    expect(find.byType(WelcomeView), findsOneWidget);
    expect(find.text('47/50'), findsOneWidget);
  });

  testWidgets('shows an error for an invalid key', (tester) async {
    client.keyError = const OpenRouterException('nope', statusCode: 401);
    await pumpApp(tester, withKey: false);

    await tester.enterText(find.byKey(const Key('apiKeyField')), 'bad');
    await tester.ensureVisible(find.text('Verify & save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verify & save'));
    await tester.pumpAndSettle();

    expect(find.text('Invalid or revoked API key.'), findsOneWidget);
  });

  testWidgets('switches model from the picker and chats with it', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const Key('modelButton')));
    await tester.pumpAndSettle();
    expect(find.text('3 free models · live from OpenRouter'), findsOneWidget);
    expect(find.byKey(const Key('composerModelChip')), findsNothing);
    await tester.tap(inPicker('Beta'));
    await tester.pumpAndSettle();
    expect(find.byType(ModelPickerSheet), findsNothing);

    await tester.enterText(find.byKey(const Key('composerField')), 'Hi');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(client.requestedModels, ['b/beta:free']);
    expect(find.text('Reply from b/beta:free'), findsOneWidget);
    expect(repo.conversationsById, hasLength(1));
  });

  testWidgets('Enter sends and Shift+Enter does not', (tester) async {
    await pumpApp(tester);
    final field = find.byKey(const Key('composerField'));

    await tester.enterText(field, 'Line one');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(client.requestedModels, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(client.requestedModels, ['openrouter/free']);
    expect(find.text('Reply from openrouter/free'), findsOneWidget);
  });

  testWidgets('tapping a suggestion sends its prompt', (tester) async {
    await pumpApp(tester);

    final card = find.text(suggestions.first.title);
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();

    expect(
      client.requestedMessages.single.single['content'],
      suggestions.first.prompt,
    );
  });

  testWidgets('favorites are pinned in the picker and persisted', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const Key('modelButton')));
    await tester.pumpAndSettle();
    final betaCard = find.ancestor(
      of: inPicker('Beta'),
      matching: find.byType(InkWell),
    );
    await tester.tap(
      find.descendant(
        of: betaCard.first,
        matching: find.byTooltip('Add to favorites'),
      ),
    );
    await tester.pumpAndSettle();

    expect(inPicker('FAVORITES'), findsOneWidget);
    expect(repo.settings['favorite_models'], '["b/beta:free"]');
  });

  testWidgets('"Ask another model" regenerates the reply with the choice', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.enterText(find.byKey(const Key('composerField')), 'Hi');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(find.text('Reply from openrouter/free'), findsOneWidget);

    await tester.tap(find.byKey(const Key('tryAnotherModelButton')));
    await tester.pumpAndSettle();
    await tester.tap(inPicker('Alpha'));
    await tester.pumpAndSettle();

    expect(client.requestedModels, ['openrouter/free', 'a/alpha:free']);
    expect(find.text('Reply from openrouter/free'), findsNothing);
    expect(find.text('Reply from a/alpha:free'), findsOneWidget);
  });

  testWidgets('wide screens show a permanent chat-history panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpApp(tester);

    expect(find.byType(ConversationsPanel), findsOneWidget);
    expect(find.byType(Drawer), findsNothing);

    await tester.enterText(find.byKey(const Key('composerField')), 'Hello');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(ConversationsPanel),
        matching: find.text('Hello'),
      ),
      findsOneWidget,
    );
    expect(find.text('TODAY'), findsOneWidget);
  });

  Future<void> openKeySheet(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('apiKeyTile')));
    await tester.pumpAndSettle();
  }

  testWidgets('API key sheet shows only the masked key and replaces it', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await pumpApp(tester, withKey: false);
    await tester.enterText(
      find.byKey(const Key('apiKeyField')),
      'sk-or-v1-secretsecret1234',
    );
    await tester.ensureVisible(find.text('Verify & save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verify & save'));
    await tester.pumpAndSettle();

    await openKeySheet(tester);
    expect(
      find.byKey(const Key('maskedApiKey')).evaluate().single.widget,
      isA<Text>().having((t) => t.data, 'text', 'sk-or-v1-••••••••1234'),
    );
    expect(find.textContaining('secretsecret'), findsNothing);

    await tester.tap(find.byKey(const Key('replaceKeyButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('newApiKeyField')),
      'sk-or-v1-anotherkey99999',
    );
    await tester.tap(find.byKey(const Key('verifyReplaceButton')));
    await tester.pumpAndSettle();

    expect(find.text('API key verified and updated'), findsOneWidget);
    expect(await ApiKeyStorage().read(), 'sk-or-v1-anotherkey99999');
    expect(find.byKey(const Key('composerField')), findsOneWidget);
  });

  testWidgets('a rejected replacement keeps the current key', (tester) async {
    await pumpApp(tester);
    await openKeySheet(tester);
    client.keyError = const OpenRouterException('nope', statusCode: 401);

    await tester.tap(find.byKey(const Key('replaceKeyButton')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('newApiKeyField')), 'bad');
    await tester.tap(find.byKey(const Key('verifyReplaceButton')));
    await tester.pumpAndSettle();

    expect(find.text(OpenRouterException.unauthorizedMessage), findsOneWidget);
    expect(await ApiKeyStorage().read(), 'sk-1');
  });

  testWidgets('removing the key returns to the key screen', (tester) async {
    await pumpApp(tester);
    await openKeySheet(tester);

    await tester.tap(find.byKey(const Key('removeKeyButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(find.text('Connect OpenRouter'), findsOneWidget);
    expect(await ApiKeyStorage().read(), isNull);
  });

  testWidgets('a 401 during chat offers to update the key', (tester) async {
    client.handlers['openrouter/free'] = (_, _) =>
        Stream.error(const OpenRouterException('No auth', statusCode: 401));
    await pumpApp(tester);

    await tester.enterText(find.byKey(const Key('composerField')), 'Hi');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(find.text('Your API key was rejected.'), findsOneWidget);
    await tester.tap(find.text('Update key'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('maskedApiKey')), findsOneWidget);
  });

  testWidgets('quota ring updates on send without tapping', (tester) async {
    await pumpApp(tester);
    expect(find.text('47/50'), findsOneWidget);

    client.rateLimits.recordRequest();
    await tester.pump();
    await tester.pump();
    expect(find.text('46/50'), findsOneWidget);

    client.keyInfo = const KeyInfo(
      isFreeTier: true,
      freeRequestsLimit: 50,
      freeRequestsUsed: 4,
      freeRequestsRemaining: 46,
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('46/50'), findsOneWidget);
    expect(find.text('Syncing with OpenRouter…'), findsNothing);
  });

  testWidgets('quota ring counts down while the minute limit is hit', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.text('47/50'), findsOneWidget);

    client.rateLimits.recordLimitHit(
      RateLimitHeaders(
        limit: 20,
        remaining: 0,
        resetAt: DateTime.now().add(const Duration(seconds: 40)),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('minuteCountdown')), findsOneWidget);
    expect(find.text('47/50'), findsNothing);
    expect(find.textContaining(RegExp(r'^\d+s$')), findsOneWidget);
  });

  testWidgets('quota sheet labels reported and estimated values', (
    tester,
  ) async {
    await pumpApp(tester);
    client.rateLimits.recordRequest();
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const Key('quotaRing')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // The just-sent request is counted before OpenRouter reports it.
    expect(find.text('Syncing with OpenRouter…'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('dailyRemaining')),
        matching: find.text('46'),
      ),
      findsOneWidget,
    );
    expect(find.text('Estimated on this device'), findsOneWidget);
    expect(
      tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('minuteRemaining')),
          matching: find.text('19'),
        ),
      ),
      isNotNull,
    );
    expect(find.text('20 (documented)'), findsOneWidget);
  });

  testWidgets('Live toggle sends free live data and shows sources', (
    tester,
  ) async {
    client.handlers['openrouter/free'] = (_, _) => Stream.fromIterable(const [
      ChatChunk(
        content: 'Live answer',
        sources: [WebSource(url: 'https://wttr.in/Chennai', title: 'wttr')],
      ),
    ]);
    await pumpApp(tester);

    await tester.tap(find.byKey(const Key('liveToggle')));
    await tester.pumpAndSettle();
    expect(repo.settings['live_data'], 'true');

    await tester.enterText(find.byKey(const Key('composerField')), 'Weather?');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(client.requestedLiveData, [true]);
    expect(find.byKey(const Key('liveBadge')), findsOneWidget);
    expect(find.text('1. wttr.in'), findsOneWidget);
  });

  testWidgets('Live is off by default', (tester) async {
    await pumpApp(tester);
    await tester.enterText(find.byKey(const Key('composerField')), 'Hi');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(client.requestedLiveData, [false]);
    expect(find.byKey(const Key('liveBadge')), findsNothing);
  });
}
