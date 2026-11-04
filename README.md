# OpenRouter Free AI Models Chat

A Flutter chat app (Android + Chrome/web) that talks to free models from
[OpenRouter](https://openrouter.ai), Google's Gemini Developer API, or
[Groq](https://groq.com) using the user's own API key. Bloc for state
management, Gotham-style dark theme.

---

## 1. Requirements

### Functional requirements (as requested)
| # | Requirement | Status |
|---|---|---|
| R1 | Android app using an OpenRouter API key | Done |
| R2 | List **all free models** and let the user switch between them | Done (live list, picker, favourites, quick-switch) |
| R3 | Bloc state management | Done (`flutter_bloc`) |
| R4 | Streaming replies, persistent chat history, auto-fallback, usage display | Done |
| R5 | Runs in Chrome too | Done (SQLite-on-web) |
| R6 | Interactive, user-friendly UI; Batman-like dark theme | Done |
| R7 | Change the API key; never show it again after verification | Done (masked `sk-or-v1-••••••••abcd`) |
| R8 | Show **real** limits/remaining requests; update automatically | Done |
| R9 | Render model output properly (tables, bold, code — no raw `**`) | Done (Markdown) |
| R10 | Chat history kept when switching chats | Done (bug fixed, see §6) |
| R11 | Live data — **free only** (no paid web search), **off by default** | Done (date/time + read web pages) |
| R12 | Switch between OpenRouter, Gemini, and Groq providers | Done (shared chat and model-picker UI) |

### Tooling requirements
- Flutter **3.47.x** (stable), Dart **3.13.x**. Managed with asdf; this project
  has no `.tool-versions`, so run with e.g. `export ASDF_FLUTTER_VERSION=3.47.8`.
- Android minSdk 24 (required by `flutter_secure_storage`).
- An OpenRouter API key (https://openrouter.ai/keys).
- Optional Gemini and Groq API keys for their providers.

### OpenRouter facts the design relies on
- Free models: id ends with `:free` (plus the `openrouter/free` auto router).
- Free limits: **20 requests/min**; **50/day** (1000/day after buying ≥ $10 credits).
- `GET /api/v1/key` returns `free_model_daily_requests {used, limit, remaining}`.
- `X-RateLimit-*` headers appear **only on 429 errors**, never on success.
- Web **search** costs money even with free models → not used.
  `openrouter:datetime` and `openrouter:web_fetch` (engine `openrouter`) are **free**.

### Gemini free tier
- The app offers **Gemini 3.8 Flash**, **Gemini 3.6 Flash**,
  **Gemini 3.5 Flash-Lite**, and **Gemini 3.1 Flash-Lite**, whose current
  standard-tier input and output prices are listed as free by Google's
  [pricing page](https://ai.google.dev/gemini-api/docs/pricing).
- **Gemma 4 31B** (`gemma-4-31b-it`) is also offered. Google's
  [Gemma on Gemini API guide](https://ai.google.dev/gemma/docs/core/gemma_on_gemini_api)
  documents the model as supported by the Gemini API; AI Studio shows a
  Free-tier rate-limit allocation for it in the configured project. The pricing
  page has no separate Gemma price row, so verify the project's current tier
  before relying on zero-cost access. Gemma requests use minimal thinking for
  lower latency, and API parts marked as thoughts are not shown in chat.
- The app fetches Gemini's model catalog using the user's key and filters it
  through a verified-free model allowlist. The Models API does not expose
  pricing/free-tier eligibility, so newly free models must be verified before
  being added to that allowlist.
- **Model-list maintenance:** Recheck Google's [Gemini API pricing page](https://ai.google.dev/gemini-api/docs/pricing)
  when models or pricing change. Update the verified-free IDs in
  `lib/data/gemini/gemini_client.dart` and the catalog tests together. Only
  include models with free-tier input/output pricing that support this app's
  text-chat flow.
- Google limits are project- and model-specific RPM, TPM, and RPD; the current
  values are shown in [AI Studio](https://aistudio.google.com/rate-limit) and
  can change. They are not represented as a fixed quota in the app.
- Google says content sent through the free tier may be used to improve its
  products. See the [Gemini API terms](https://ai.google.dev/gemini-api/terms).
- OpenRouter and Gemini API keys are stored separately in encrypted device
  storage. Gemini requests use Google's `x-goog-api-key` header.
- Each provider has its own conversation list, message history, and model
  preferences. Existing OpenRouter conversations remain in the OpenRouter tab.

### Groq free tier
- The app fetches Groq's active hosted models from
  `GET https://api.groq.com/openai/v1/models` and filters non-chat endpoints.
  Model context-window and maximum-completion-token limits come directly from
  each catalog entry and appear in the model picker.
- Groq's model catalog does not contain RPM/RPD/TPM plan limits. The app reads
  the daily-request and per-minute-token limits/remaining counts from Groq's
  `x-ratelimit-*` response headers and shows the latest values in the top bar.
  Exact organization and per-model limits (including RPM) are available in the
  [Groq Console](https://console.groq.com/settings/limits); they vary by
  organization and may change.
- See Groq's official [models](https://console.groq.com/docs/models),
  [rate-limits](https://console.groq.com/docs/rate-limits), and
  [API reference](https://console.groq.com/docs/api-reference) documentation.
- Groq API keys are stored separately in encrypted device storage and sent
  using the `Authorization: Bearer` header.

---

## 2. Run / build / test

```sh
export ASDF_FLUTTER_VERSION=3.47.8
flutter pub get
flutter run                               # Android device/emulator
flutter run -d chrome --web-port 8080     # Chrome (fixed port keeps history!)
flutter test                              # 105 tests
flutter analyze
flutter build apk --debug
flutter build web
```
Web needs `web/sqlite3.wasm` and `web/sqflite_sw.js` (already generated by
`dart run sqflite_common_ffi_web:setup`; re-run with `--force` after upgrading
that package).

### Android Play internal testing

The Android application ID is `com.handertool.openrouterfreeaimodels`. Keep it
unchanged after creating the app in Play Console.

The custom launcher artwork is in `assets/brand/app_icon.svg`. The 512 px
Play listing icon is `assets/brand/play_store_icon_512.png`; adaptive, themed,
and legacy launcher resources are generated under
`android/app/src/main/res/`.

Release builds require a private upload key; they never fall back to the debug
key. Generate one locally, copy `android/key.properties.example` to
`android/key.properties`, and set the passwords and alias:

```sh
keytool -genkeypair -v -keystore android/app/upload-keystore.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
cp android/key.properties.example android/key.properties
```

Both `key.properties` and keystore files are gitignored. Keep backups of the
upload key in a secure password manager or encrypted storage. Then build the
bundle for Play Console's Internal testing track, with Play App Signing
enabled:

```sh
flutter build appbundle --release
```

The output is `build/app/outputs/bundle/release/app-release.aab`.

---

## 3. Architecture

```
UI (widgets)  ──reads/dispatches──▶  Logic (Blocs/Cubits)  ──calls──▶  Data (client, storage)
```

- **Data layer** – plain Dart: HTTP client, models, SQLite repository, secure key storage.
- **Logic layer** – Blocs/Cubits; no Flutter widgets; fully unit-tested.
- **UI layer** – widgets reading state with `BlocBuilder`/`context.watch`.

Provider tree (`lib/app.dart`):
```
MultiRepositoryProvider(OpenRouterClient, GeminiClient, ChatRepository)
└─ ApiKeyCubit                      (above MaterialApp)
   └─ MaterialApp (dark theme)
      └─ _Root: key missing → ApiKeyScreen ; key ready → _HomeScope
         └─ provider-scoped ChatRepository
            └─ _HomeScope: ModelsCubit, UsageCubit, ConversationsCubit, ChatBloc
            └─ _UsageLifecycle (pause/resume polling) → ChatScreen
```
Blocs read the API key through a getter (`() => apiKeyCubit.state.apiKey`), so
replacing the key does not rebuild the screen or lose the open chat.

---

## 4. Project structure

```
lib/
├─ main.dart                 Opens SQLite (web uses WASM factory), runs FreeChatApp
├─ app.dart                  Provider tree, theme, key gate, lifecycle hook
├─ data/
│  ├─ models/
│  │  ├─ ai_model.dart       Model metadata; isFreeChatModel() filter; supportsTools
│  │  ├─ chat_message.dart   Message (role, status, note, error, liveData, sources)
│  │  ├─ conversation.dart   Chat metadata (title, timestamps)
│  │  ├─ key_info.dart       Daily free quota from GET /key
│  │  └─ web_source.dart     Cited page (url, title)
│  ├─ openrouter/
│  │  ├─ openrouter_client.dart     ranked free-model list, getKeyInfo, streamChat (SSE)
│  │  ├─ openrouter_exception.dart  Typed errors, fallback rules, friendly text
│  │  ├─ rate_limit.dart            Per-minute tracker (learns limit from 429 headers)
│  │  └─ live_tools.dart            Free tools + system prompt for live data
│  └─ storage/
│     ├─ api_key_storage.dart       flutter_secure_storage wrapper
│     └─ chat_repository.dart       SQLite: conversations, messages, settings (schema v2)
├─ logic/
│  ├─ api_key/api_key_cubit.dart          load / save(verify) / replace / remove; masking
│  ├─ chat/chat_bloc.dart                 send, stream, stop, regenerate, fallback, persist
│  ├─ conversations/conversations_cubit.dart  list / delete chats
│  ├─ models/models_cubit.dart             free models, selection, favourites, prefs, cache
│  └─ usage/usage_cubit.dart              daily + per-minute quota, auto-sync
└─ ui/
   ├─ theme.dart             AppTheme (Gotham dark), Insets, Radii, Layout tokens
   ├─ api_key_screen.dart    First-run key entry
   ├─ api_key_sheet.dart     Manage key (masked; replace / remove)
   ├─ chat_screen.dart       Adaptive layout (drawer < 840px, side panel ≥ 840px)
   ├─ conversations_panel.dart  Chat list: search, date groups, settings
   ├─ message_bubble.dart    User bubble / full-width assistant reply, actions, sources
   ├─ model_picker_sheet.dart   Search, filters, favourites
   └─ widgets/
      ├─ bat_signal.dart     Bat silhouette, bat-signal, skyline, GothamHero
      ├─ composer.dart       Input, send/stop, model pill, Live toggle
      ├─ markdown_message.dart  Markdown renderer (tables, code, links)
      ├─ model_avatar.dart   Provider avatar + display name helper
      ├─ quota_ring.dart     Quota ring + details sheet + LiveCountdown
      ├─ toast.dart          Snackbars that float above the composer
      ├─ typing_indicator.dart  Dots, caret, reduced-motion helper
      └─ welcome_view.dart   Empty-chat hero, quick switch, suggestions
test/
├─ helpers/fakes.dart        InMemoryChatRepository, FakeOpenRouterClient
├─ data/…                    client, repository (incl. migration), rate limits, live data
├─ logic/…                   blocs/cubits, end-to-end history with real SQLite
├─ ui/layout_audit_test.dart 5 screen sizes × 3 text scales: fails on any overflow
├─ ui/markdown_message_test.dart
└─ widget_test.dart          App flows (key, chat, picker, quota, live, key sheet)
```

---

## 5. Implementation details by feature

### 5.1 Free model list (`ai_model.dart`, `openrouter_client.dart`, `models_cubit.dart`)
- `GET /api/v1/models?sort=top-weekly` → keep models where
  `AiModel.isFreeChatModel`: id ends `:free` (or is `openrouter/free`),
  prompt+completion price `0`, input has text, output is **only** text, id not
  matching `safety|guard`.
- Ranked by OpenRouter-wide tokens processed in the last week, with the auto
  router pinned first. This is not a Free Models Router-only ranking. Cached in
  settings for 1 h; cache is used offline. Selected model, favourites,
  auto-fallback, live-data flag are persisted in the `settings` table.

### 5.2 Chat streaming (`openrouter_client.dart` → `streamChat`)
- `POST /chat/completions` with `stream: true`; parses SSE `data:` lines,
  ignores `:` keep-alives, stops at `[DONE]`.
- Yields `ChatChunk(content, reasoning, model, sources)`. `model` = the model
  that actually answered (useful with the auto router).
- Errors: non-200 → `OpenRouterException.fromResponse`; mid-stream
  `{"error":…}` → `fromErrorJson`. Cancelling the subscription closes the HTTP
  connection (Stop button).

### 5.3 Chat bloc (`chat_bloc.dart`)
- Events: `ChatConversationOpened(id?)`, `ChatMessageSent`, `ChatRetryRequested`
  (regenerate / ask another model), `ChatGenerationStopped`, plus private
  stream events tagged with an `attempt` number so late events from cancelled
  streams are ignored.
- Sends complete, non-empty messages as history.
- **Auto-fallback**: if a model fails *before any text arrives* with a retryable
  error (404/408/429-provider/5xx/empty reply), tries the next model (max 3).
  Never falls back on 401, network errors, or OpenRouter **platform** limits
  (per-minute / per-day caps apply to all free models).
- Persists user message on send and assistant message on finish/stop/error.

### 5.4 Persistence (`chat_repository.dart`)
- Tables: `conversations`, `messages` (FK `ON DELETE CASCADE`), `settings`.
- Schema **v2** adds `messages.live_data` and `messages.sources` (migration in
  `onUpgrade`).
- **Important:** upserts are done as UPDATE-then-INSERT. Never use
  `INSERT OR REPLACE` on `conversations`: REPLACE deletes the row first, and the
  cascade wipes all its messages (this was the "history disappears" bug).
- Web: `databaseFactoryFfiWeb` (SQLite WASM persisted in IndexedDB).

### 5.5 API key (`api_key_cubit.dart`, `api_key_storage.dart`, `api_key_sheet.dart`)
- Saved only after `GET /key` succeeds. Stored with `flutter_secure_storage`
  (Android Keystore; on web it's encrypted in browser storage — weaker).
- After verification the UI only shows `maskApiKey()` output; `ApiKeyState.toString`
  is masked so the key never reaches logs.
- Replace: verifies the new key first; old key stays if verification fails.
- A 401 during chat shows a snackbar with **Update key**.

### 5.6 Limits & usage (`usage_cubit.dart`, `rate_limit.dart`, `quota_ring.dart`)
- **Daily** (real): from `GET /key`. Because OpenRouter counts with a delay,
  each sent request is counted locally at once (`pendingRequests`), then the
  cubit re-syncs at 2 s, 5 s, 12 s, 30 s until the server catches up. Also
  refreshes every minute in the foreground and on app resume.
- **Per-minute**: `RateLimitTracker` counts this device's requests in a 60 s
  sliding window (labelled *estimated*). On a platform 429 it reads
  `X-RateLimit-Limit/Remaining/Reset`, stores the real limit (persisted), and the
  ring shows a live countdown until reset.

### 5.7 Markdown (`markdown_message.dart`)
- `flutter_markdown_plus` with GitHub-flavoured syntax, `softLineBreak: true`.
- Tables: subclass of `IntrinsicColumnWidth` capped at 260 px → columns fit
  content, long cells wrap, wide tables scroll horizontally.
- Code blocks: custom `pre` builder with language label + copy button.
- Links open externally via `url_launcher`.

### 5.8 Live data — free only (`live_tools.dart`, composer **Live** toggle)
- Off by default; toggle persisted. Only applied if the model supports tools
  (`supported_parameters` contains `tools`); fallbacks are filtered likewise.
- When on, the request gets:
  - a **system message** with the device's local time + UTC offset, and a list
    of fetchable free sources (Wikipedia search, Google News RSS search,
    wttr.in weather, user-given URLs), asking the model to cite links;
  - `tools: [{openrouter:datetime}, {openrouter:web_fetch, engine: "openrouter",
    max_uses: 3, max_content_tokens: 6000}]`.
- The engine is set explicitly because `auto` may fall back to paid Exa.
  `openrouter:web_search` is **never** sent (tests assert this).
- `url_citation` annotations become **Sources** chips; replies show a **Live** badge.
- Limitation: no real search engine — the model can only read pages it can
  address by URL.

### 5.9 UI & layout (`ui/`)
- Dark Gotham theme (`AppTheme.dark()`), tokens in `Insets`, `Radii`, `Layout`.
- < 840 px: AppBar + drawer. ≥ 840 px: full-height side panel + own top bar.
- Conversation column max 760 px; assistant replies full width (document style),
  user messages in yellow bubbles; actions: copy, regenerate, ask another model.
- Animations respect the OS "reduce motion" setting (`syncMotion`).
- `layout_audit_test.dart` guards against overflow at 320–1920 px widths and
  1.0/1.3/2.0 text scales.

---

## 6. Known issues / notes
- Chats lost before the cascade fix cannot be recovered.
- On Chrome, storage is per origin: use a fixed `--web-port`.
- Dart package name: `openrouter_free_ai_models`.
- Server tools (datetime, web_fetch) are **beta** on OpenRouter.
- Free providers may log prompts.

## 7. Where to change things
| Want to change… | Edit |
|---|---|
| Which models count as free | `AiModel.isFreeChatModel` |
| Fallback count / rules | `ChatBloc.maxFallbacks`, `OpenRouterException.allowsModelFallback` |
| Usage polling | `UsageCubit` (`autoRefreshInterval`, `syncDelays`) |
| Live-data tools / prompt | `LiveTools` |
| Colours, spacing | `ui/theme.dart` |
| Suggestion prompts | `suggestions` in `widgets/welcome_view.dart` |
| DB schema | `SqfliteChatRepository.open` (bump `version`, add `onUpgrade`) |
