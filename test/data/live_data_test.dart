import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openrouter_free_ai_models/data/models/ai_model.dart';
import 'package:openrouter_free_ai_models/data/models/web_source.dart';
import 'package:openrouter_free_ai_models/data/openrouter/live_tools.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_client.dart';

void main() {
  group('LiveTools', () {
    test('requests only free tools and never paid web search', () {
      final tools = LiveTools.tools();
      expect(tools.map((t) => t['type']), [
        'openrouter:datetime',
        'openrouter:web_fetch',
      ]);
      final fetch = tools[1]['parameters']! as Map<String, Object>;
      // `auto` may fall back to paid Exa; the free engine must be explicit.
      expect(fetch['engine'], 'openrouter');
      expect(fetch['max_uses'], LiveTools.maxFetches);
      expect(jsonEncode(tools), isNot(contains('web_search')));
    });

    test('system prompt carries the local time with UTC offset', () {
      final prompt = LiveTools.systemPrompt(DateTime(2026, 10, 27, 11, 30));
      final offset = DateTime(2026, 10, 27, 11, 30).timeZoneOffset;
      final sign = offset.isNegative ? '-' : '+';
      expect(prompt, contains('2026-10-27T11:30:00$sign'));
      expect(prompt, contains('Tuesday'));
      expect(prompt, contains('cannot run a web search'));
    });
  });

  group('streamChat with live data', () {
    late Map<String, dynamic> sent;

    OpenRouterClient clientReturning(List<String> lines) {
      final mock = MockClient.streaming((request, body) async {
        sent = jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
        return http.StreamedResponse(
          Stream.value(utf8.encode(lines.join('\n'))),
          200,
        );
      });
      return OpenRouterClient(
        clientFactory: () => mock,
        clock: () => DateTime(2026, 10, 27, 9),
      );
    }

    const user = [
      {'role': 'user', 'content': 'Weather in Chennai now?'},
    ];

    test('adds free tools and a system prompt only when enabled', () async {
      final client = clientReturning(['data: [DONE]']);

      await client
          .streamChat(apiKey: 'k', model: 'a/alpha:free', messages: user)
          .drain<void>();
      expect(sent.containsKey('tools'), isFalse);
      expect((sent['messages'] as List).single['role'], 'user');

      await client
          .streamChat(
            apiKey: 'k',
            model: 'a/alpha:free',
            messages: user,
            liveData: true,
          )
          .drain<void>();
      final messages = sent['messages'] as List;
      expect(messages.first['role'], 'system');
      expect(messages.first['content'], contains('2026-10-27T09:00:00'));
      expect(messages.last['content'], 'Weather in Chennai now?');
      expect(sent['tools'], LiveTools.tools());
      expect(jsonEncode(sent), isNot(contains('web_search')));
    });

    test('parses url_citation annotations into sources', () async {
      final client = clientReturning([
        'data: {"choices":[{"delta":{"content":"It is 31°C."}}]}',
        'data: {"choices":[{"delta":{"annotations":[{"type":"url_citation",'
            '"url_citation":{"url":"https://wttr.in/Chennai?format=j1",'
            '"title":"wttr.in"}},{"type":"other"}]}}]}',
        'data: [DONE]',
      ]);

      final chunks = await client
          .streamChat(
            apiKey: 'k',
            model: 'a/alpha:free',
            messages: user,
            liveData: true,
          )
          .toList();

      expect(chunks.map((c) => c.content).join(), 'It is 31°C.');
      expect(chunks.expand((c) => c.sources), [
        const WebSource(
          url: 'https://wttr.in/Chennai?format=j1',
          title: 'wttr.in',
        ),
      ]);
    });
  });

  group('AiModel.supportsTools', () {
    test('reads supported_parameters and survives the cache round-trip', () {
      final withTools = AiModel.fromJson({
        'id': 'a:free',
        'name': 'A',
        'supported_parameters': ['tools', 'temperature'],
      });
      final without = AiModel.fromJson({
        'id': 'b:free',
        'name': 'B',
        'supported_parameters': ['temperature'],
      });
      final unknown = AiModel.fromJson({'id': 'c:free', 'name': 'C'});

      expect(withTools.supportsTools, isTrue);
      expect(without.supportsTools, isFalse);
      expect(unknown.supportsTools, isTrue);
      expect(AiModel.fromJson(without.toJson()).supportsTools, isFalse);
    });
  });
}
