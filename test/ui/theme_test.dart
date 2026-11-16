import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/ui/theme.dart';

void main() {
  testWidgets('outlined theme styles labeled and unlabeled fields', (
    tester,
  ) async {
    late ThemeData resolvedTheme;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Builder(
          builder: (context) {
            resolvedTheme = Theme.of(context);
            return Scaffold(
              body: ListView(
                children: [
                  const TextField(),
                  const TextField(
                    decoration: InputDecoration(labelText: 'Name'),
                  ),
                  InputDecorator(
                    decoration: const InputDecoration(labelText: 'Budget'),
                    child: const Text('Default'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    final decorations = resolvedTheme.inputDecorationTheme;
    expect(decorations.enabledBorder, isA<OutlineInputBorder>());
    final enabled = decorations.enabledBorder as OutlineInputBorder;
    final focused = decorations.focusedBorder as OutlineInputBorder;
    expect(tester.takeException(), isNull);
    expect(enabled.borderSide.style, BorderStyle.solid);
    expect(enabled.borderSide.width, greaterThan(0));
    expect(enabled.gapPadding, greaterThan(0));
    expect(focused.borderSide.color, AppTheme.signal);
    expect(focused.borderSide.width, greaterThan(enabled.borderSide.width));
  });
}
