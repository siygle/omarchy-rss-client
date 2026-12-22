# Omarchy RSS Client

> **Language:** English | [繁體中文](docs/README.zh-TW.md)

A keyboard-friendly RSS 2.0 and Atom 1.0 reader for the [Omarchy](https://omarchy.org) bar. Read articles in a Zen mode that keeps the original layout, organize feeds into categories with OPML import and export, and get AI digests from a `claude` or `opencode` CLI on your own machine.

![Reader overview](docs/screenshots/reader.png)

## Features

### Reader & Feed Discovery
- **RSS 2.0 & Atom 1.0**: Reads standard feeds including `<content:encoded>`, `<author>` / `<dc:creator>`, and HTML autodiscovery from regular blog URLs.
- **Unread Count on the Bar**: The bar icon's tooltip shows how many articles are unread.
- **Categories, Search & Filters**: Slide-out category drawer with unread counters, instant search (`/`), unread-only toggle, and paginated article list, sorted newest first in a stable order.
- **Background Refresh**: Feeds refresh every 5, 15, 30, or 60 minutes, or on demand with `R`.
- **Mark All Read**: Two-step confirmation (`A` or header button) to clear unread items safely.

<details>
<summary>More reader screenshots (categories, quick add, mark all read)</summary>

![Categories drawer](docs/screenshots/categories.png)
![Quick add feed](docs/screenshots/quick-add-feed.png)
![Mark all read confirmation](docs/screenshots/mark-all-read-confirm.png)

</details>

### Zen Reading Mode & Full Article View
- **Original Article Layout**: Articles keep the structure of the original post: headings, bulleted and numbered lists, block quotes, code blocks, horizontal rules, and image descriptions. This applies both to the content the feed ships and to the full page fetched with `F`. Everything is rendered as plain text, so nothing from the page (images, scripts, trackers) loads.
- **Full Article Fetch (`F`)**: For feeds that only include a summary, fetch the whole article from its page.
- **Zen Mode**: Every article opens in Zen mode: the panel eases out to a full-size centered reading layout with a subtle reading progress bar, a receding toolbar, and next/previous unread navigation (`N` / `P`).
- **Quick Typography Adjustments**: Adjust article font size (`A-` / `A+` or `-` / `+`) and line spacing (`1.0–2.0×`) directly while reading.

<details>
<summary>Zen reading mode screenshot</summary>

![Zen reading mode](docs/screenshots/reading-mode.png)

</details>

### Independent Plugin & Article Font Sizes
- Configure **Plugin font size** (`10–22px`) and **Article font size** (`12–24px`) independently under **Settings → Appearance**.
- Plugin UI rows, badges, search fields, and menus automatically adapt their height to match the chosen plugin font size, while article reading views and AI digests follow the article font size.

### Reading Preferences
Under **Settings → Reading**:
- **Refresh interval**: `5`, `15` (default), `30`, or `60` minutes.
- **Articles per feed**: keep the newest `10` (default), `20`, `30`, or `50` items from each feed.
- **Items per page**: `10`, `20`, or `50` articles per list page.
- **Feed retention time**: drop articles older than `1–3650` days (default `30`).
- **Unread-only default**: open the reader with the unread filter already on.

### AI Summary Digest (Local CLI)
- **Large Zen Panel**: Opens directly on the expanded Zen panel (`S` or header `󰚩` button) for comfortable digest reading.
- **Flexible Article Targeting**:
  - **Unread**: Summarize all unread articles or only unread items in the current category.
  - **Feed / Author**: Summarize articles belonging to a specific subscribed feed or a specific author (across feeds), with an optional `Unread only` filter.
  - **Date Range**: Summarize `Today`, `3d`, `7d`, `30d`, or a custom `YYYY-MM-DD` range, with an optional `Unread only` filter.
- **Local AI CLI Backends**: Uses your locally installed `claude` or `opencode` CLI (configurable under **Settings → AI Summary**, along with summary language `Auto` / `繁體中文` / `English` and optional model override).
- **Tool-free Summaries**: Feed text is untrusted, so the CLI runs with no file, shell, network, or MCP tools: `claude` in restricted mode with no tools, and `opencode` with a deny-all permission config that ignores your global opencode config.
- **Mark Summarized as Read**: Mark all summarized articles as read with one click (`M`) or enable **Auto-mark read** to mark them automatically once a digest finishes.
- **Original Article Links**: Lists every summarized article (`[1]..[N]`) at the end of the digest so you can jump straight to the original post in your browser without closing the summary.

### Subscriptions & OPML
- **Quick Add & Edit**: Add a new feed straight from the reader header, or edit feed URLs, titles, and categories in **Settings → Manage feeds**.
- **OPML Import & Export**: Native file chooser integration for importing and exporting OPML subscription lists with category structure preserved.

<details>
<summary>Settings and OPML screenshots</summary>

![Settings](docs/screenshots/settings.png)
![OPML import and export](docs/screenshots/opml.png)

</details>

## Keyboard Shortcuts

| Context | Key | Action |
| --- | --- | --- |
| **Reader list** | `J` / `K` or `↑` / `↓` | Select next / previous article |
| | `Enter` | Open selected article |
| | `M` | Toggle read / unread |
| | `A` | Mark all read (press twice to confirm) |
| | `R` | Refresh feeds |
| | `/` | Focus search |
| | `C` | Toggle category drawer |
| | `S` | Open AI Summary |
| **Article view** | `F` | Fetch full article |
| | `O` | Open original article in browser |
| | `M` | Toggle read / unread |
| | `+` (or `=`) / `-` | Increase / decrease article font size |
| | `N` / `P` | Next / previous unread article |
| | `J` / `K`, `Space` / `Shift+Space`, `PgUp`/`PgDn`, `Home`/`End` | Scroll article |
| **AI Summary** | `M` | Mark all summarized articles as read |
| | `Z` | Toggle Zen / compact panel width |
| | `J` / `K`, `Space` / `Shift+Space`, `PgUp`/`PgDn`, `Home`/`End` | Scroll digest |
| **General** | `Esc` | Close overlay / go back / close panel |

## Supported Feeds

Public HTTPS feed URLs (`https://...`) only.

- **Public addresses only**: Feeds, discovered feed links, redirects, and full-article fetches must reach a public internet address. Private, loopback, link-local, and internal hosts (`192.168.x.x`, `localhost`, `*.local`, `*.internal`, and similar) are refused, including hostnames that resolve to such an address, and every redirect hop is checked again. Feeds on your home network or intranet cannot be added.
- **No secrets in URLs**: Do not add private feeds that embed secret tokens in the URL path (for example `/feed/<token>.xml`). Userinfo credentials and secret query parameters are rejected automatically, but path tokens cannot be detected.

## Requirements

Runtime dependencies (typically already present on Omarchy / Arch):

- `curl` — feed and article fetching
- `getent` (`glibc`) and `timeout` (`coreutils`) — resolve and check each host before fetching
- `python3` (`python` package) — OPML helper and local AI CLI runner
- `python-gobject` — PyGObject (`gi` / Gio / GLib) for the XDG FileChooser export dialog
- `xdg-desktop-portal` — desktop portal backend used by file dialogs
- `omarchy-file-select` — OPML import file picker (provided by Omarchy)
- Optional for AI Summary: one local AI CLI installed in `PATH` (`claude` or `opencode`)

## Install

```bash
omarchy plugin add https://github.com/siygle/omarchy-rss-client.git --enable
omarchy-restart-shell
```

## Update

```bash
omarchy plugin update io.github.siygle.omarchy-rss-client
omarchy-restart-shell
```

## Remove

```bash
omarchy plugin remove io.github.siygle.omarchy-rss-client
omarchy-restart-shell
```

Optional local data cleanup:

```bash
rm -rf ~/.local/share/omarchy-rss-client
```

## Documentation

- [繁體中文說明](docs/README.zh-TW.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md)
- [Development & Architecture](docs/DEVELOPMENT.md)
- [Architecture Decision Records (ADRs)](docs/adr/)

## Attribution & License

A fork of [`sanjyay/rss-reeder`](https://github.com/sanjyay/rss-reeder) for Omarchy.

**Attribution chain:** [`rafaelvzago/omarchy-rss-plugin`](https://github.com/rafaelvzago/omarchy-rss-plugin) → [`sanjyay/rss-reeder`](https://github.com/sanjyay/rss-reeder) → this repo.

MIT License. See [LICENSE](LICENSE).
