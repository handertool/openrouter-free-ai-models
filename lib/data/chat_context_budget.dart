import 'dart:convert';
import 'dart:math' as math;

class ContextBudgetExceeded implements Exception {
  const ContextBudgetExceeded({this.modelCapacity = false});

  final bool modelCapacity;

  @override
  String toString() => 'Your latest question and AI profile exceed the request '
      'budget. Shorten the question or disable memory and try again.';
}

class BoundedChatContext {
  const BoundedChatContext({
    required this.messages,
    required this.omittedMessages,
    required this.maxOutputTokens,
    required this.inputBudget,
    this.systemContext,
    this.includedContextItems = 0,
  });

  final List<Map<String, String>> messages;
  final int omittedMessages;
  final int maxOutputTokens;
  final int inputBudget;
  final String? systemContext;
  final int includedContextItems;
}

class ChatContextBudget {
  const ChatContextBudget({
    this.maxInputTokens = 12000,
    this.maxOutputTokens = 1200,
    this.safetyTokens = 800,
  }) : assert(maxInputTokens > 0),
       assert(maxOutputTokens > 0),
       assert(safetyTokens >= 0);

  final int maxInputTokens;
  final int maxOutputTokens;
  final int safetyTokens;

  static int estimateTokens(String text) => utf8.encode(text).length;

  BoundedChatContext select(
    List<Map<String, String>> history, {
    String? systemContext,
    int? contextWindow,
    int? modelMaxOutputTokens,
    int additionalInputTokens = 0,
  }) {
    var output = maxOutputTokens;
    if (modelMaxOutputTokens != null && modelMaxOutputTokens > 0) {
      output = math.min(output, modelMaxOutputTokens);
    }
    if (contextWindow != null && contextWindow > 0) {
      output = math.min(output, math.max(1, (contextWindow - safetyTokens) ~/ 4));
    }
    final budget = contextWindow != null && contextWindow > 0
        ? math.min(maxInputTokens, contextWindow - output - safetyTokens)
        : maxInputTokens;
    var used = 16 + math.max(0, additionalInputTokens);
    if (systemContext?.trim().isNotEmpty == true) {
      used += estimateTokens(systemContext!) + 12;
    }
    if (used > budget) {
      throw ContextBudgetExceeded(modelCapacity: used <= maxInputTokens);
    }

    var start = history.length;
    while (start > 0) {
      var groupStart = start - 1;
      while (groupStart > 0 && history[groupStart]['role'] != 'user') {
        groupStart--;
      }
      var cost = 0;
      for (var index = groupStart; index < start; index++) {
        cost += estimateTokens(history[index]['content'] ?? '') + 12;
      }
      if (used + cost > budget) {
        if (start == history.length) {
          throw ContextBudgetExceeded(
            modelCapacity: used + cost <= maxInputTokens,
          );
        }
        break;
      }
      used += cost;
      start = groupStart;
    }
    return BoundedChatContext(
      messages: List.unmodifiable(history.sublist(start)),
      omittedMessages: start,
      maxOutputTokens: output,
      inputBudget: budget,
    );
  }

  BoundedChatContext selectWithContextReduction(
    List<Map<String, String>> history, {
    required int reducibleContextItemCount,
    required String? Function(int includedItems) systemContextFor,
    int? contextWindow,
    int? modelMaxOutputTokens,
    int additionalInputTokens = 0,
  }) {
    if (reducibleContextItemCount < 0) {
      throw ArgumentError.value(
        reducibleContextItemCount,
        'reducibleContextItemCount',
        'Must not be negative.',
      );
    }
    for (var includedItems = reducibleContextItemCount;
        includedItems >= 0;
        includedItems--) {
      final systemContext = systemContextFor(includedItems);
      try {
        final bounded = select(
          history,
          systemContext: systemContext,
          contextWindow: contextWindow,
          modelMaxOutputTokens: modelMaxOutputTokens,
          additionalInputTokens: additionalInputTokens,
        );
        return BoundedChatContext(
          messages: bounded.messages,
          omittedMessages: bounded.omittedMessages,
          maxOutputTokens: bounded.maxOutputTokens,
          inputBudget: bounded.inputBudget,
          systemContext: systemContext,
          includedContextItems: includedItems,
        );
      } on ContextBudgetExceeded {
        if (includedItems == 0) rethrow;
      }
    }
    throw StateError('Context reduction did not produce a bounded request.');
  }
}