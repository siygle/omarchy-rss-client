# Fetches reach only public addresses, and the agent summary has no tools

Feed URLs, autodiscovered `<link>` hrefs, and HTTP redirects are all remote
input, so an HTTPS URL alone does not make a destination safe to fetch: it can
still point at a private HTTPS service (`https://192.168.0.1`, `https://[::1]`,
the cloud metadata address `https://169.254.169.254`, or an internal name such
as `router.local`). Each fetched destination must be a public address, and each
redirect hop is a new destination.

## Public-address boundary

`isHttpsUrl` now also requires `isPublicHost` (in `lib/url.mjs`). That rejects
non-public destinations before any fetch: IPv4/IPv6 literals in private,
loopback, link-local (including `169.254.169.254`), unique-local, shared CGNAT,
benchmarking, documentation, multicast, and reserved ranges; `localhost`;
single-label hostnames; and `.local`, `.internal`, `.intranet`, `.lan`,
`.corp`, `.home`, and `home.arpa` suffixes. Public hostnames and public IP
literals pass. Because every entry point (subscriptions, OPML import, share
import, feed discovery, and article activation) already goes through
`isHttpsUrl`, the boundary is enforced in one place.

IPv4 literals are only accepted in strict canonical dotted-decimal form. curl
and `getaddrinfo` use `inet_aton`, which also accepts octal (`012.0.0.1` =
`10.0.0.1`), hex (`0x7f000001`), bare-decimal (`2130706433`), and short
(`127.1`) forms and canonicalizes them differently than a naive parse — so a
"public-looking" literal could canonicalize into a private address. Any host
shaped like a numeric address (`isNumericHost`) that is not strict canonical
dotted-decimal is refused, so no such form reaches curl or the resolver.

IPv6 literals are parsed into their eight 16-bit groups (`parseIpv6`) and
classified by value, never by text prefix, so every spelling of an address
(`::1`, `0:0:0:0:0:0:0:1`, `::ffff:7f00:1`, `::ffff:127.0.0.1`) gets the same
answer. Only global unicast (`2000::/3`) can be public; inside it the IETF
special-purpose block `2001::/23`, documentation (`2001:db8::/32`,
`3fff::/20`) and 6to4 (`2002::/16`) are refused. IPv4-mapped
(`::ffff:0:0/96`) and well-known NAT64 (`64:ff9b::/96`, what DNS64 returns on
IPv6-only networks) addresses are classified by their embedded IPv4 address. A
literal that does not parse, or carries a zone id, is refused. The same check
applies to every address `getent` returns.

## Requests stay on the validated route (no proxy)

curl honors `http_proxy`/`https_proxy`/`ALL_PROXY`. With a proxy set, curl
hands the hostname to the proxy, which does its own DNS — defeating the
`--resolve` pin and the public-address check. Every `curl` invocation therefore
passes `--noproxy "*"`, so all hosts bypass any proxy and curl connects
directly to the pre-validated address. (`-q` already blocks `~/.curlrc`.)

## A name is resolved and pinned, not resolved by curl

Validating the URL's host is not enough: a public-looking name can resolve to a
private address (DNS rebinding, or an internal split-horizon record). curl would
otherwise resolve the name itself at connect time, after the check. So a name
host is now resolved up front through NSS (`getent ahosts`, not curl), every
resolved address is checked with the same `isPublicHost`, and curl is then
pinned with `--resolve host:port:addr,...` to exactly those addresses and does
no DNS of its own. A name that fails to resolve, or resolves to any non-public
address, fails the whole fetch closed (`publicResolvePin` returns `""`, and the
`curl` builder returns no command for a name host without a pin). An IP-literal
host skips resolution; its address was already validated and curl performs no
lookup. Both the feed workers (`FeedWorker` in `FeedFetcher.qml`) and article
fetching run this resolve-then-pinned-fetch sequence.

`getent` runs under an independent `timeout` (`RESOLVE_TIMEOUT_SECONDS`), so a
stalled NSS backend cannot hold a fetch slot open; the kill surfaces as a
non-zero exit that fails the resolve closed. A process that never starts (a
missing `getent`/`curl`) emits no `exited` signal, which would otherwise leak
the slot forever, so each worker (and the article fetch) arms a start-guard
timer before every launch, including the curl launch that follows a
successful resolve, and `onStarted` clears it; if it fires, the slot is
released.

## Redirects are validated per hop

curl cannot re-check the host of each redirect it follows, so it no longer
follows redirects at all: the `curl` builders use `--max-redirs 0` with no
`-L`, and report the target as `%{redirect_url}`. The scheduler (feeds) and
`FeedFetcher` (articles) re-validate that target with `isHttpsUrl` and, if it is
public and the per-URL `MAX_REDIRECT_HOPS` (5) budget remains, re-fetch it as a
new, separately validated hop — which resolves and pins the redirect target's
host the same way. A redirect to a private address, or to a name that resolves
to one, is never reached; it ends the fetch as a failure.

## The agent summary runs tools-disabled

The digest prompt embeds untrusted publisher text (`<untrusted_articles>` in
`lib/summary.mjs`), so the summarization session must not have any tool that
reads local files, runs commands, or reaches the network. Summarization only
runs on CLIs that can be made genuinely tool-free:

- `claude --restricted --strict-mcp-config --tools ""` — no Bash or other
  code-running tools, no WebFetch, no MCP servers, and user/project settings
  ignored.
- `opencode` with a deny-all `opencode.json` (`{"permission": {"*": "deny"}}`)
  written into the sandbox working directory. A tool whose catch-all rule is
  `deny` is removed from the model's tool list, so `read`, `grep`, `glob`,
  `bash`, `edit`, `webfetch` and the rest are gone rather than merely gated;
  `--auto` is never passed. opencode appends global and agent rules after the
  project's, last match wins, so an inherited rule (for example
  `agents.build.permissions` allowing `*` in `~/.config/opencode`, or a config
  injected through `OPENCODE_CONFIG`, `OPENCODE_CONFIG_CONTENT` or
  `OPENCODE_CONFIG_DIR`) would re-enable tools after the deny. The summary
  therefore runs `opencode run --standalone` (a private server, not the shared
  background service started with the user's config) with an empty
  `XDG_CONFIG_HOME` and none of those variables, so the sandbox config is the
  only user-level config loaded. Credentials in the data dir are untouched; a
  custom provider defined only in the global config is not available to
  summaries. The sandbox directory is created under `$XDG_RUNTIME_DIR` when
  present, so the parent directories opencode searches for project configs are
  not the world-writable `/tmp`.

`codex` is **not** supported for summarization. `codex exec` always exposes its
shell tool and has no flag to remove it, so even a read-only, no-network,
no-MCP sandbox still presents a local-reading tool to untrusted feed text —
which is exactly the exposure this boundary exists to prevent. `AI_PROVIDERS`
and the settings UI list only `claude` and `opencode`, and `ai_summarize.py`
rejects any other provider.

`--print-command` reports the exact hardened invocation so the tool-free path
is asserted in `tests/test_summary.mjs` without executing any CLI.
