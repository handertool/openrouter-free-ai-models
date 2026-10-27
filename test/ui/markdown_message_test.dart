import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/ui/theme.dart';
import 'package:openrouter_free_ai_models/ui/widgets/markdown_message.dart';

Future<void> _pump(WidgetTester tester, String data, {double width = 360}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(child: MarkdownMessage(data: data)),
          ),
        ),
      ),
    ),
  );
}

String _visibleText(WidgetTester tester) => tester
    .widgetList<RichText>(find.byType(RichText))
    .map((r) => r.text.toPlainText())
    .join('\n');

void main() {
  testWidgets('renders emphasis without literal asterisks', (tester) async {
    await _pump(tester, 'This is **bold**, *italic* and `code`.');

    final text = _visibleText(tester);
    expect(text, contains('This is bold, italic and code.'));
    expect(text, isNot(contains('*')));
    expect(text, isNot(contains('`')));
  });

  testWidgets('renders headings, lists and quotes as structure', (
    tester,
  ) async {
    await _pump(tester, '## Steps\n\n- First\n- Second\n\n> Note this');

    final text = _visibleText(tester);
    expect(text, contains('Steps'));
    expect(text, isNot(contains('##')));
    expect(text, contains('First'));
    expect(text, isNot(contains('- First')));
    expect(text, contains('Note this'));
    expect(text, isNot(contains('>')));
  });

  testWidgets('renders tables as a real grid that can scroll sideways', (
    tester,
  ) async {
    const table = '''
| Model | Context | Notes |
|---|---|---|
| Gemma 4 31B | 262K | Strong general model with vision support and long context |
| Nemotron Ultra | 1M | Very long context |
''';
    await _pump(tester, table);

    expect(find.byType(Table), findsOneWidget);
    final grid = tester.widget<Table>(find.byType(Table));
    expect(grid.children, hasLength(3));
    expect(
      find.ancestor(
        of: find.byType(Table),
        matching: find.byWidgetPredicate(
          (w) =>
              w is SingleChildScrollView &&
              w.scrollDirection == Axis.horizontal,
        ),
      ),
      findsOneWidget,
    );
    expect(_visibleText(tester), isNot(contains('|')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('long table cells wrap instead of stretching the column', (
    tester,
  ) async {
    final long = List.filled(40, 'word').join(' ');
    await _pump(tester, '| A | B |\n|---|---|\n| x | $long |', width: 900);

    final cell = find.textContaining('word word');
    expect(tester.getSize(cell).width, lessThanOrEqualTo(260));
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders fenced code with language label and copy', (
    tester,
  ) async {
    await _pump(tester, '```dart\nvoid main() => print("hi");\n```');

    expect(find.text('dart'), findsOneWidget);
    expect(find.byTooltip('Copy code'), findsOneWidget);
    expect(find.text('void main() => print("hi");'), findsOneWidget);
    expect(_visibleText(tester), isNot(contains('```')));
  });

  testWidgets('tolerates partial markdown while streaming', (tester) async {
    await _pump(tester, '| a | b |\n|---|---|\n| 1 | **unfinished');
    expect(tester.takeException(), isNull);
    await _pump(tester, '```py\nprint(1)');
    expect(tester.takeException(), isNull);
  });
}
