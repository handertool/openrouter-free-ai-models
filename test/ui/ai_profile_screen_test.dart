import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_profile.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/logic/memory/memory_cubit.dart';
import 'package:openrouter_free_ai_models/ui/ai_profile_screen.dart';
import 'package:openrouter_free_ai_models/ui/theme.dart';
import 'package:openrouter_free_ai_models/ui/widgets/assistant_identity.dart';

import '../helpers/fakes.dart';

void main() {
  late MemoryCubit cubit;

  setUp(() async {
    cubit = MemoryCubit(repository: InMemoryChatRepository());
    await cubit.load();
  });
  tearDown(() => cubit.close());

  Future<void> pump(
    WidgetTester tester, {
    Future<Uint8List?> Function()? picker,
  }) async {
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: AiProfileScreen(
            provider: AiProvider.openRouter,
            photoPicker: picker,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    var saving = false;
    final saveComplete = cubit.stream.firstWhere((state) {
      if (state.busy) saving = true;
      return saving && !state.busy;
    });
    await tester.tap(find.byKey(const Key('saveProfile')));
    await tester.pumpAndSettle();
    if (find.text('Allow and save').evaluate().isNotEmpty) {
      await tester.tap(find.text('Allow and save'));
      await tester.pumpAndSettle();
    }
    await tester.runAsync(
      () => saveComplete.timeout(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('completely empty profile saves without asking for filler', (
    tester,
  ) async {
    await pump(tester);
    await save(tester);
    expect(cubit.state.profile.name, isNull);
    expect(cubit.state.profile.requestContext(DateTime.now()), isNull);
    expect(find.text('Allow and save'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('name and tone can be saved then cleared back to null', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byKey(const Key('aiNameField')), 'Ada');
    await tester.ensureVisible(find.byKey(const Key('toneField')));
    await tester.tap(find.byKey(const Key('toneField')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Direct and candid').last);
    await tester.pumpAndSettle();
    await save(tester);
    expect(cubit.state.error, isNull);
    expect(cubit.state.profile.name, 'Ada');
    expect(cubit.state.profile.tone, AiTone.direct);
    await tester.ensureVisible(find.byKey(const Key('aiNameField')));
    await tester.enterText(find.byKey(const Key('aiNameField')), ' ');
    await tester.ensureVisible(find.byKey(const Key('toneField')));
    await tester.tap(find.byKey(const Key('toneField')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not set').last);
    await tester.pumpAndSettle();
    await save(tester);
    expect(cubit.state.profile.name, isNull);
    expect(cubit.state.profile.tone, isNull);
  });

  testWidgets(
    'custom interests and manual memories save without required metadata',
    (tester) async {
      await pump(tester);
      await tester.ensureVisible(find.byKey(const Key('customTopicField')));
      await tester.enterText(
        find.byKey(const Key('customTopicField')),
        'Quantum computing',
      );
      await tester.tap(find.byTooltip('Add topic'));
      await tester.ensureVisible(find.byKey(const Key('addMemory')));
      await tester.tap(find.byKey(const Key('addMemory')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('memoryTextField')),
        'I use Flutter and Bloc',
      );
      await tester.tap(find.byKey(const Key('saveMemory')));
      await tester.pumpAndSettle();
      await save(tester);
      expect(cubit.state.profile.interests, ['Quantum computing']);
      expect(
        cubit.state.profile.memories.single.text,
        'I use Flutter and Bloc',
      );
      expect(cubit.state.profile.memories.single.category, isNull);
      expect(cubit.state.profile.memories.single.expiresAt, isNull);
    },
  );

  testWidgets('invalid photo is rejected and not persisted', (tester) async {
    await pump(tester, picker: () async => Uint8List.fromList([1, 2, 3]));
    await tester.tap(find.byTooltip('Upload AI photo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('PNG or JPEG'), findsOneWidget);
    await save(tester);
    expect(cubit.state.profile.photoBase64, isNull);
  });

  testWidgets('AI photo action is inside avatar', (tester) async {
    var pickerCalled = false;
    await pump(
      tester,
      picker: () async {
        pickerCalled = true;
        return null;
      },
    );
    final avatar = find.byKey(const Key('assistantAvatar'));
    final action = find.byTooltip('Upload AI photo');

    expect(find.descendant(of: avatar, matching: action), findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(pickerCalled, isTrue);
  });

  testWidgets('valid local photo can be uploaded and removed', (tester) async {
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aX1sAAAAASUVORK5CYII=',
    );
    await pump(tester, picker: () async => bytes);
    await tester.tap(find.byTooltip('Upload AI photo'));
    await tester.pumpAndSettle();
    await save(tester);
    expect(cubit.state.profile.photoBase64, isNotNull);
    expect(cubit.state.profile.requestContext(DateTime.now()), isNull);
    await tester.tap(find.byTooltip('Remove AI photo'));
    await save(tester);
    expect(cubit.state.profile.photoBase64, isNull);
  });

  for (final size in [const Size(320, 640), const Size(1280, 800)]) {
    testWidgets('profile is scrollable at $size with large text', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await pump(tester);
      await tester.ensureVisible(find.byKey(const Key('addMemory')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('identity falls back safely for corrupt stored image data', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AssistantIdentity(
            profile: const AiProfile(name: 'Ada', photoBase64: 'not-base64'),
            modelId: 'a/alpha:free',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
