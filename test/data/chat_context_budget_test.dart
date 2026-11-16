import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/chat_context_budget.dart';

void main() {
  Map<String, String> message(String role, String content) =>
      {'role': role, 'content': content};

  test('retains recent whole exchanges without changing original history', () {
    final history = [
      message('user', 'old question'),
      message('assistant', 'x' * 200),
      message('user', 'recent question'),
      message('assistant', 'recent answer'),
      message('user', 'latest question'),
    ];
    final result = const ChatContextBudget(
      maxInputTokens: 140, maxOutputTokens: 20, safetyTokens: 10,
    ).select(history);
    expect(result.messages, history.sublist(2));
    expect(result.omittedMessages, 2);
    expect(history.length, 5);
    expect(result.maxOutputTokens, 20);
  });

  test('empty history and unset personalization are valid', () {
    final result = const ChatContextBudget().select([]);
    expect(result.messages, isEmpty);
    expect(result.omittedMessages, 0);
  });

  test('rejects oversized latest input instead of silently truncating it', () {
    expect(
      () => const ChatContextBudget(maxInputTokens: 60).select([
        message('user', 'x' * 100),
      ]),
      throwsA(isA<ContextBudgetExceeded>()),
    );
  });

  test('personalization consumes input budget', () {
    expect(
      () => const ChatContextBudget(maxInputTokens: 80).select([
        message('user', 'hello'),
      ], systemContext: 'x' * 70),
      throwsA(isA<ContextBudgetExceeded>()),
    );
  });

  test('model capacity reserves output and safety space', () {
    final result = const ChatContextBudget(
      maxInputTokens: 500, maxOutputTokens: 100, safetyTokens: 20,
    ).select([message('user', 'hello')], contextWindow: 180,
      modelMaxOutputTokens: 30);
    expect(result.maxOutputTokens, 30);
    expect(result.inputBudget, 130);
  });

  test('unicode and code are conservatively estimated', () {
    expect(ChatContextBudget.estimateTokens('hello'), 5);
    expect(ChatContextBudget.estimateTokens('\u4f60'), 3);
  });

  test('provider instructions and tool definitions consume input budget', () {
    expect(
      () => const ChatContextBudget(maxInputTokens: 80).select([
        message('user', 'hello'),
      ], additionalInputTokens: 70),
      throwsA(isA<ContextBudgetExceeded>()),
    );
  });
}