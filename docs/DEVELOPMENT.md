# Development & Architecture

This document covers the internal architecture, security invariants, testing workflow, and local installation steps for contributors working on Omarchy RSS Client.

## Architecture Overview

The plugin runs inside Omarchy's long-lived `omarchy-shell` (Quickshell / Qt 6 QML) process and is structured into four decoupled layers:

### 1. Entry Point & Views (QML)
- `BarWidget.qml` — Lightweight bar widget host (`BarIconButton`, `RssStore`, and lazily loaded `Panel.qml` bound declaratively via `Binding`).
- `Panel.qml` — `KeyboardPanel` container handling view switching (`reader` / `settings` / `subscriptions` / `summary`) and keyboard routing.
- `ReaderView.qml`, `ArticleRow.qml`, `ArticleDetailView.qml`, `CategoryDrawer.qml` — Article list, category drawer, and Zen article reader.
- `SummaryView.qml` — Target selector (unread, feed/author, date range), AI digest output, mark-as-read controls, and clickable original article links.
- `SettingsView.qml`, `SubscriptionsView.qml` — Settings panels and subscription CRUD with category dropdown overlay.
- `IconButton.qml`, `SearchField.qml`, `SafeTextInput.qml` — Reusable UI primitives (`SafeTextInput` avoids Qt's unbounded native Wayland clipboard read by using bounded `wl-paste`).

### 2. State & Side-Effect Services (QML)
- `RssStore.qml` — Single source of truth for normalized settings, `state.json` persistence, read tracking, and retention cleanup.
- `FeedFetcher.qml` — Bounded 4-worker `Process` pool driving the shared `createFetchScheduler` and full-article fetching with an LRU content cache.
- `OpmlService.qml` — OPML import/export orchestration using `omarchy-file-select`, `scripts/read_opml.py`, and `scripts/opml_save_dialog.py`.
- `AiSummaryService.qml` — Writes bounded prompts to a local file via `FileView` and executes `scripts/ai_summarize.py` with cancellation support.

### 3. Pure Business Logic (`lib/*.mjs`)
Standard ES modules natively shared by both Qt 6 QML and Node.js tests (`lib/model.mjs` re-exports the facade):
- `lib/settings.mjs` — Setting normalizers, pagination, `uiFontSize` / `uiFontMetrics`, `readerFontSize` / `readerLineHeight`, relative time, reading-time estimation.
- `lib/url.mjs` — Public-HTTPS URL validation (`isHttpsUrl` rejects non-HTTPS, userinfo, secret query params, and, via `isPublicHost`, private/loopback/link-local/metadata/reserved IP literals (IPv6 parsed and classified by value, so equivalent spellings of a private address are refused) and non-public hostnames such as `localhost`, single-label names, and `.local`/`.internal` suffixes). IPv4 literals must be strict canonical dotted-decimal: octal (`012.0.0.1`), hex (`0x7f…`), bare-decimal (`2130706433`) and short (`127.1`) forms are refused, since curl's `inet_aton` canonicalizes them differently and could reach a private address. Name resolution and public-address pinning (`resolveCommand` runs `getent` under a `timeout`, `publicResolvePin` → curl `--resolve`, so a name that resolves to a private address fails closed and curl does no DNS of its own), log redaction, and guarded `curl` argv builders (`-q --globoff --proto =https --noproxy "*" --max-redirs 0 --max-filesize`). `--noproxy "*"` stops an inherited proxy from resolving outside the pin. Redirects are never auto-followed; the target is reported as `%{redirect_url}` and re-validated (and re-resolved) per hop (`MAX_REDIRECT_HOPS`).
- `lib/scanner.mjs` — Linear-time XML/HTML tag scanning (ReDoS-safe), CDATA stripping, numeric/named entity decoding, and `htmlToReadableBlocks`, which turns article HTML into plain text that keeps its layout (headings, lists, quotes, code, rules, image alt text).
- `lib/feed_parser.mjs` — RSS 2.0 (`<content:encoded>`, `<dc:creator>`, `<author>`), Atom 1.0, HTML feed autodiscovery, readability text extraction, and `articleBlocks`, which splits that text into blocks for the reader. Feed content fields go through the same layout extraction, so Zen mode shows the feed's own content with its structure.
- `lib/opml.mjs` — Bounded OPML parser/generator and subscription/category CRUD.
- `lib/articles.mjs` — Article merging, deduplication, retention pruning, single-pass category stats, `pruneReadIdentities`, LRU article cache, and `state.json` serialization.
- `lib/scheduler.mjs` — Unified bounded-concurrency fetch scheduler with one-hop HTML discovery, per-hop validated redirect following (`MAX_REDIRECT_HOPS`), and refresh coalescing.
- `lib/summary.mjs` — Target selection (`unread`, `feed`, `author`, `dateRange`), feed/author aggregation, and prompt builder with `<untrusted_articles>` boundaries.

### 4. Helper Scripts (`scripts/*.py`)
- `scripts/read_opml.py` — Validates regular files (<= 5 MiB) before streaming OPML bytes to stdout.
- `scripts/opml_save_dialog.py` — Invokes `org.freedesktop.portal.FileChooser.SaveFile` over D-Bus.
- `scripts/ai_summarize.py` — Runs `claude` or `opencode` in an empty temporary directory with prompt delivery via stdin / temp file, timeout enforcement, and bounded output. The digest carries untrusted feed text, so summarization only runs on CLIs that can be made genuinely tool-free: `claude --restricted --strict-mcp-config --tools ""` (no Bash/code/WebFetch tools, no MCP, no user/project settings); and `opencode` with a deny-all `opencode.json` (`{"permission": {"*": "deny"}}`) written into the sandbox cwd, which removes every tool — read, grep, glob, bash, edit, webfetch and the rest — from the model's tool list, never passing `--auto`; it runs `--standalone` with an empty `XDG_CONFIG_HOME` and no `OPENCODE_CONFIG*` variables, so no inherited global or agent rule can re-allow a tool. `codex` is intentionally not supported: `codex exec` always exposes its shell tool with no flag to remove it, so even a read-only sandbox leaves a local-reading tool available to untrusted text. `--print-command` reports the exact invocation for tests without executing a CLI.

## State Storage & Bounds

- **User configuration** (subscriptions, display/reader/AI preferences) is persisted through Omarchy's inline bar entry settings (`shell.json`).
- **Cached articles and read state** are stored exclusively in `~/.local/share/omarchy-rss-client/state.json` (read identities are not written to `shell.json`).
- **Hard safety limits**:
  - `MAX_SUBSCRIPTIONS = 1000`, `MAX_OPML_FEEDS = 1000`, `MAX_ITEMS_PER_FEED = 200`
  - `MAX_TOTAL_ARTICLES = 5000`, `MAX_READ_IDENTITIES = 5000`, `MAX_CACHED_ARTICLES = 20` (LRU)
  - `MAX_SUMMARY_ARTICLES = 40`, `MAX_PROMPT_CHARS = 80000`
  - `MAX_LIST_DEPTH = 8` (list indent), and article text stops being built once it reaches its cap (`MAX_ARTICLE_EXCERPT_LENGTH`, `MAX_READABLE_TEXT_LENGTH`)
  - Every dynamic QML `Text` element explicitly sets `textFormat: Text.PlainText` (verified by `tests/test_plain_text.mjs`).

## Testing & Validation

Run the full Node.js unit and static safety test suite:

```bash
npm test
```

Check Python helper scripts and QML syntax:

```bash
python3 -m py_compile scripts/*.py
/usr/lib/qt6/bin/qmllint *.qml
```

Validate plugin manifest/packaging and render-check the bar widget in Quickshell:

```bash
omarchy plugin validate /path/to/omarchy-rss-client
omarchy agent look plugin /path/to/omarchy-rss-client
```

## Installing Locally for Live Testing

`omarchy plugin validate` forbids symlinks inside plugin directories, so copy the working tree (excluding `.git`) into `~/.config/omarchy/plugins/io.github.siygle.omarchy-rss-client` and reload plugins:

```bash
rsync -a --delete --exclude='.git' --exclude='__pycache__' \
  ./ ~/.config/omarchy/plugins/io.github.siygle.omarchy-rss-client/
omarchy plugin validate ~/.config/omarchy/plugins/io.github.siygle.omarchy-rss-client
omarchy-shell shell reloadPlugins
```

If QML module caching keeps an older view active, run `omarchy-restart-shell`.

## Architecture Decision Records

Historical design decisions are documented in [`docs/adr/`](adr/):

- [0001 — RSS 2.0 baseline](adr/0001-rss-2-only.md)
- [0002 — Item identity (`guid` then `link`)](adr/0002-item-identity.md)
- [0003 — Unread is not peek](adr/0003-unread-is-not-peek.md)
- [0004 — Activate opens link only](adr/0004-activate-opens-link-only.md)
- [0005 — Missing `pubDate` sorts old](adr/0005-missing-pubdate-sorts-old.md)
- [0006 — First fetch is baseline](adr/0006-first-fetch-is-baseline.md)
- [0007 — One widget, namespaced ID](adr/0007-one-widget-namespaced-id.md)
- [0008 — RSS 2.0 and Atom 1.0](adr/0008-rss-and-atom.md)
- [0009 — Discover feeds from HTML](adr/0009-discover-feeds-from-html.md)
