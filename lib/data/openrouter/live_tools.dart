/// Free live-data support via OpenRouter server tools.
///
/// Only free tools are ever requested:
/// * `openrouter:datetime` – no cost beyond tokens.
/// * `openrouter:web_fetch` pinned to the `openrouter` engine (free). The
///   default `auto` engine may fall back to Exa, which is billed, so the
///   engine is always set explicitly.
///
/// Paid `openrouter:web_search` is intentionally never sent.
abstract final class LiveTools {
  /// Upper bound on pages fetched per message (keeps replies fast).
  static const maxFetches = 3;

  /// Truncate each fetched page to keep the context small.
  static const maxContentTokens = 6000;

  static List<Map<String, Object>> tools() => [
    {'type': 'openrouter:datetime'},
    {
      'type': 'openrouter:web_fetch',
      'parameters': {
        'engine': 'openrouter',
        'max_uses': maxFetches,
        'max_content_tokens': maxContentTokens,
      },
    },
  ];

  /// System instructions sent when live data is on. Includes the device's
  /// local time so "today"/"now" questions work without a tool call, and
  /// lists public pages that can be fetched in place of a (paid) search.
  static String systemPrompt(DateTime now) {
    final offset = now.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final hours = offset.inHours.abs().toString().padLeft(2, '0');
    final minutes = (offset.inMinutes.abs() % 60).toString().padLeft(2, '0');
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final local =
        '${now.toIso8601String().split('.').first}$sign$hours:$minutes';
    return '''
You have live-data tools. The user's current local time is $local (${weekdays[now.weekday - 1]}).

When a question needs current or specific information, use the web fetch tool to read web pages. You cannot run a web search, but these public pages work as substitutes (replace QUERY/CITY, URL-encoded):
- Wikipedia search: https://en.wikipedia.org/w/index.php?search=QUERY
- Latest news: https://news.google.com/rss/search?q=QUERY
- Weather: https://wttr.in/CITY?format=j1
- Any URL the user provides, or the official website of the topic.

Cite the pages you used as markdown links. If you could not retrieve live information, say so plainly instead of guessing.''';
  }
}
