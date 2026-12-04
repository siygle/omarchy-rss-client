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

## Redirects are validated per hop

curl cannot re-check the host of each redirect it follows, so it no longer
follows redirects at all: the `curl` builders use `--max-redirs 0` with no
`-L`, and report the target as `%{redirect_url}`. The scheduler (feeds) and
`FeedFetcher` (articles) re-validate that target with `isHttpsUrl` and, if it is
public and the per-URL `MAX_REDIRECT_HOPS` (5) budget remains, re-fetch it as a
new, separately validated hop. A redirect to a private address is never
reached; it ends the fetch as a failure.

## The agent summary runs tools-disabled

The digest prompt embeds untrusted publisher text (`<untrusted_articles>` in
`lib/summary.mjs`), so the summarization session must not have tools that read
local files, run commands, or reach the network. `scripts/ai_summarize.py` runs
each provider on its strongest tools-disabled path:

- `claude --restricted --strict-mcp-config --tools ""` — no Bash or other
  code-running tools, no WebFetch, no MCP servers, and user/project settings
  ignored.
- `codex exec --sandbox read-only` — model-run commands cannot write or reach
  the network, so feed text cannot drive a write or an exfiltration.
- `opencode` — a deny-all `opencode.json` (`edit`, `bash`, `webfetch` denied)
  is written into the sandbox working directory, and `--auto` is never passed,
  so no gated tool is auto-approved in this non-interactive run.

`--print-command` reports the exact hardened invocation so the tools-disabled
path is asserted in `tests/test_summary.mjs` without executing any CLI.
