# Project Spaces and PDF RAG

## Goal

Organize conversations by project or subject, then answer questions using a
project's PDFs without repeatedly sending entire documents to a chat provider.

## Project Spaces: First Release

- Projects are local and provider-specific, matching existing chat isolation.
- Create, rename, select, and delete projects in the sidebar/mobile drawer.
- A General chats option contains conversations without a project.
- New conversations belong to the selected project; existing chats stay general.
- Switching projects preserves saved history and opens that project's last chat.
- Deleting a project moves its chats to General chats rather than deleting them.
- Users can move conversations between projects within the same provider.
- Existing provider API keys, model preferences, and AI profiles remain unchanged.
- Project-specific memories can be manually managed from AI Profile when a
  project is selected. They are stored locally for that provider and are
  included only in chats for the selected project when chat memory is on and
  they are enabled and unexpired.
- Automatic memory extraction, project-specific profile overrides, and cloud
  sync are not part of this release. PDF knowledge is available as described
  below.

The provider-local approach preserves current isolation with the fewest changes.
Shared projects across providers are an alternative, but require explicit rules
for document and memory sharing and are deferred.

## Project PDF knowledge

PDF knowledge is available from **Project files** while a project is selected.
Add a text-based PDF to copy it into app-managed local storage, extract its text
with page numbers, and index it for that project. Duplicate PDF content within a
project is detected. Removing a PDF removes its local file and derived passages
and embeddings.

The app downloads the pinned
`sentence-transformers/all-MiniLM-L6-v2` ONNX model and tokenizer from Hugging
Face when local embedding is first needed. The model revision, tokenizer,
384-dimensional embeddings, and passage format are versioned together. The
download is cached by the local embedding runtime; PDF text and embeddings are
computed on-device and stored locally (native app storage on mobile/desktop,
IndexedDB in the browser). Neither the PDF nor its extracted text is uploaded to
Hugging Face.

When MiniLM is available, retrieval combines semantic similarity with keyword
matching and searches only ready documents in the active project. If model
download, initialization, or inference is unavailable, the app exposes
lexical-only retrieval instead of silently pretending semantic search is active.
The same bounded chat-context budget is shared with conversation history and
approved personalization; oversized evidence is reduced rather than truncating
the latest question.

Before the first answer that uses a project's PDFs, the app asks for consent.
After approval, only the selected passages and the question are sent to the
currently selected chat provider. This feature is not fully offline: answer
generation remains online. Retrieved passages are treated as untrusted evidence.
Assistant messages retain their source names and page citations; selecting a
citation opens the local PDF at that page when it is still available.

Only PDFs with extractable text are supported. Scanned/image-only pages are
reported as unsupported because OCR is not included. Retrieval quality depends
on the PDF's text extraction; complex page layouts, equations, and tables may
not be represented reliably. Local model downloads and inference use storage,
bandwidth, CPU, memory, and battery, but do not use hosted embedding APIs or
consume the chat provider's token quota.

PDF storage uses platform-specific local implementations for the app's Android,
iOS, macOS, Linux, Windows, and Web targets. MiniLM runtime availability can
vary by platform; lexical-only mode remains the fallback when the embedding
backend is unavailable.

## Sources

- https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2
- https://pub.dev/packages/pdfrx