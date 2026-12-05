import test from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import * as Model from "../lib/model.mjs";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");

// Marketplace review: an autodiscovered feed URL such as
// https://evil.example/[1-100000] reached curl with globbing on, so one queue
// entry expanded into thousands of transfers whose combined output the shell
// buffered. Every fetch must turn off globbing and pass exactly one URL.
const GLOB_URLS = [
  "https://evil.example/feed[1-100000].xml",
  "https://evil.example/{a,b,c,d,e,f,g,h}/{1,2,3,4,5,6,7,8}.xml",
  "https://evil.example/x?page=[0-9999]",
];

// A name host is only fetched after the caller resolves it and passes a
// validated public pin; these builder tests supply a representative one.
function pinFor(url) {
  const hp = Model.urlHostPort(url);
  if (!hp || hp.literal) return undefined;
  return hp.host + ":" + hp.port + ":93.184.216.34";
}
function feedCmd(url) { return Model.feedFetchCommand(url, pinFor(url)); }
function articleCmd(url) { return Model.articleFetchCommand(url, pinFor(url)); }

function assertSingleUnglobbedUrl(command, url) {
  assert.equal(command[0], "curl");
  assert.equal(command[1], "-q", "-q must be the first argument so ~/.curlrc is ignored");
  assert.ok(command.includes("--globoff"), "URL globbing must be off");
  assert.ok(!command.includes("-K") && !command.includes("--config"));
  assert.ok(!command.includes("--next") && !command.includes("-:"));
  const urlFlag = command.indexOf("--url");
  assert.equal(urlFlag, command.length - 2, "the URL is passed last, through --url");
  assert.equal(command[urlFlag + 1], url);
  const httpsArgs = command.filter((arg) => /^https:/i.test(arg));
  assert.deepEqual(httpsArgs, [url], "exactly one URL reaches curl");
  const maxBytes = command[command.indexOf("--max-filesize") + 1];
  assert.ok(Number(maxBytes) > 0 && Number(maxBytes) <= Model.maxFeedBytes());
}

for (const url of GLOB_URLS) {
  test(`feed fetch disables globbing for ${url}`, () => {
    assertSingleUnglobbedUrl(feedCmd(url), url);
  });
  test(`article fetch disables globbing for ${url}`, () => {
    assertSingleUnglobbedUrl(articleCmd(url), url);
  });
}

test("glob-shaped hrefs are still discovered, but fetched as one literal URL", () => {
  const html = `<link rel="alternate" type="application/rss+xml" href="/feed[1-100000].xml">`;
  const [found] = Model.discoverFeedUrls(html, "https://evil.example/blog");
  assert.equal(found, "https://evil.example/feed[1-100000].xml");
  assertSingleUnglobbedUrl(feedCmd(found), found);
});

test("feed fetch reports content type and redirect target, follows no redirect, and limits", () => {
  const command = feedCmd("https://example.com/feed.xml");
  assert.equal(command[command.indexOf("-w") + 1], "\n__OMARCHY_LOC__:%{redirect_url}\n__OMARCHY_CT__:%{content_type}");
  assert.equal(command[command.indexOf("--max-filesize") + 1], String(Model.maxFeedBytes()));
  assert.equal(command[command.indexOf("--proto") + 1], "=https");
  // curl must not follow redirects itself; each hop is re-validated by the caller.
  assert.equal(command[command.indexOf("--max-redirs") + 1], "0");
  assert.ok(!command.includes("-L") && !command.includes("--location"));
  assert.ok(command.includes("-fsS") && !command.includes("-fsSL"));
  assert.equal(command[command.indexOf("--max-time") + 1], "20");
});

test("article fetch reports the redirect target but no content type", () => {
  const command = articleCmd("https://example.com/post");
  assert.equal(command[command.indexOf("-w") + 1], "\n__OMARCHY_LOC__:%{redirect_url}");
  assert.equal(command[command.indexOf("--max-redirs") + 1], "0");
});

test("article fetch uses the 1 MiB limit and no content-type marker", () => {
  const command = articleCmd("https://example.com/post");
  assert.equal(command[command.indexOf("--max-filesize") + 1], String(Model.MAX_ARTICLE_BYTES));
  assert.ok(!command.includes("\n__OMARCHY_CT__:%{content_type}"));
  assert.ok(!command.some((a) => String(a).includes("%{content_type}")));
});

test("non-HTTPS or option-shaped URLs produce no command", () => {
  for (const url of ["", "http://example.com/feed", "-K/etc/passwd", "--config=x", "file:///etc/passwd", "https://a b/"]) {
    assert.deepEqual(Model.feedFetchCommand(url), []);
    assert.deepEqual(Model.articleFetchCommand(url), []);
  }
});

test("every curl invocation in the QML goes through the guarded builders", () => {
  const qmlFiles = readdirSync(root).filter((f) => f.endsWith(".qml"));
  assert.ok(qmlFiles.length > 0);
  for (const file of qmlFiles) {
    const source = readFileSync(join(root, file), "utf8");
    assert.ok(!/["']curl["']/.test(source), `${file} builds a curl argv directly`);
  }
});

// Marketplace review (16508): HTTPS alone did not enforce the public-feed
// boundary. Autodiscovered URLs and redirects could reach private HTTPS
// destinations. isHttpsUrl now rejects non-public hosts, and redirects are
// re-validated per hop rather than followed blindly by curl.
test("isPublicHost / isHttpsUrl reject private, loopback, link-local and internal hosts", () => {
  const privateHosts = [
    "https://127.0.0.1/feed", "https://10.1.2.3/feed", "https://172.16.0.1/feed",
    "https://172.31.255.254/feed", "https://192.168.1.1/feed", "https://169.254.169.254/latest/meta-data",
    "https://100.64.0.1/feed", "https://0.0.0.0/feed", "https://255.255.255.255/feed",
    "https://[::1]/feed", "https://[::1]:8443/feed", "https://[fe80::1]/feed",
    "https://[fc00::1]/feed", "https://[fd12:3456::1]/feed", "https://[::ffff:192.168.0.1]/feed",
    "https://localhost/feed", "https://localhost:3000/feed", "https://router.local/feed",
    "https://api.internal/feed", "https://db.intranet/feed", "https://host.lan/feed",
    "https://printer/feed", "https://intranet/feed",
  ];
  for (const url of privateHosts) {
    assert.equal(Model.isHttpsUrl(url), false, url);
    assert.deepEqual(Model.feedFetchCommand(url), [], url);
    assert.deepEqual(Model.articleFetchCommand(url), [], url);
  }
  const publicHosts = [
    "https://example.com/feed.xml", "https://news.ycombinator.com/rss",
    "https://sub.domain.example.co.uk/atom", "https://1.1.1.1/feed",
    "https://8.8.8.8/feed", "https://[2606:4700:4700::1111]/feed", "https://example.com.:443/feed",
  ];
  for (const url of publicHosts) assert.equal(Model.isHttpsUrl(url), true, url);
});

// Marketplace review (16508, round 4): IPv6 was classified by text prefix, so
// an equivalent spelling of a private address passed as public and reached
// curl directly. Addresses are now parsed and classified by value.
test("isPublicHost classifies every spelling of an IPv6 address by its value", () => {
  const privateForms = [
    "0:0:0:0:0:0:0:1", "0000:0000:0000:0000:0000:0000:0000:0001", "0::1", "::0:1", "::",
    "::ffff:7f00:1", "::FFFF:127.0.0.1", "0:0:0:0:0:ffff:a9fe:a9fe", "::ffff:10.0.0.1",
    "::127.0.0.1", "::7f00:1",                                         // IPv4-compatible
    "64:ff9b::7f00:1", "64:ff9b::a9fe:a9fe",                           // NAT64 of private IPv4
    "FE80::1", "fe80:0:0:0::1", "febf::1", "fec0::1", "FD00::1", "fc00:0::1", "ff02::1",
    "2001:db8::1", "2001:0:4136:e378::1", "2002:7f00:1::1", "100::1", "4000::1",
    // malformed: fail closed rather than guess what curl would make of it
    "1::2::3", "1:2:3:4:5:6:7:8:9", "::ffff:0127.0.0.1", "g::1", "12345::1",
  ];
  for (const addr of privateForms) {
    assert.equal(Model.isPublicHost("[" + addr + "]"), false, addr);
    assert.equal(Model.isPublicHost(addr), false, addr);
    assert.deepEqual(Model.articleFetchCommand("https://[" + addr + "]/x"), [], addr);
  }
  // Zone ids and junk after the bracket are refused even on a global address.
  for (const authority of ["[2606:4700::1111%25eth0]", "[2606:4700::1111]x", "[2606:4700::1111]:"]) {
    assert.equal(Model.isPublicHost(authority), false, authority);
  }
  const publicForms = [
    "2606:4700:4700::1111", "2606:4700:4700:0:0:0:0:1111", "2606:4700:4700:0000:0000:0000:0000:1111",
    "2A00:1450:4001::200E", "::ffff:8.8.8.8", "::ffff:808:808", "64:ff9b::8.8.8.8", "64:ff9b::808:808",
  ];
  for (const addr of publicForms) {
    assert.equal(Model.isPublicHost("[" + addr + "]"), true, addr);
    assert.equal(Model.isPublicHost("[" + addr + "]:8443"), true, addr);
  }
  // getent answers are checked the same way: one private spelling fails the pin.
  assert.equal(Model.publicResolvePin("https://example.com/", 0, "2606:4700::1111 STREAM\n::ffff:7f00:1 STREAM\n"), "");
  assert.equal(Model.publicResolvePin("https://example.com/", 0, "64:ff9b::808:808 STREAM\n"), "example.com:443:64:ff9b::808:808");
});

// Marketplace review (16508, round 4): the article fetch armed no start guard
// for the curl launch after DNS succeeded, so a failed launch left the pane on
// "loading". Every fetch launch must arm the guard right before it starts.
test("every FeedFetcher process launch arms its start guard", () => {
  const lines = readFileSync(join(root, "FeedFetcher.qml"), "utf8").split("\n");
  let launches = 0;
  lines.forEach((line, i) => {
    const m = /(\w+)\.running = true/.exec(line);
    if (!m) return;
    launches++;
    assert.match(lines[i - 1], new RegExp(m[1] + "\\.startGuard\\.restart\\(\\)"), `FeedFetcher.qml:${i + 1}`);
  });
  assert.equal(launches, 4);
});

test("splitFetchedBody separates body, content type and redirect target", () => {
  const rss = `<?xml version="1.0"?><rss></rss>`;
  const both = Model.splitFetchedBody(rss + "\n__OMARCHY_LOC__:\n__OMARCHY_CT__:application/rss+xml");
  assert.equal(both.body, rss);
  assert.equal(both.contentType, "application/rss+xml");
  assert.equal(both.redirectUrl, "");
  const redirected = Model.splitFetchedBody("\n__OMARCHY_LOC__:https://moved.example/feed\n__OMARCHY_CT__:text/html");
  assert.equal(redirected.body, "");
  assert.equal(redirected.redirectUrl, "https://moved.example/feed");
  const articleRedirect = Model.splitFetchedBody("partial page\n__OMARCHY_LOC__:https://cdn.example/a");
  assert.equal(articleRedirect.body, "partial page");
  assert.equal(articleRedirect.contentType, "");
  assert.equal(articleRedirect.redirectUrl, "https://cdn.example/a");
});

// Marketplace review (16508, round 2): a name host was still resolved by curl
// without checking the address, so a public-looking name pointing at a private
// address could be reached. A name host is now resolved up front (getent), every
// address is checked with isPublicHost, and curl is pinned (--resolve) to the
// validated addresses with no DNS of its own.
test("urlHostPort splits host, port and IP-literal flag", () => {
  assert.deepEqual(Model.urlHostPort("https://example.com/feed.xml"), { host: "example.com", port: "443", literal: false });
  assert.deepEqual(Model.urlHostPort("https://example.com:8443/x"), { host: "example.com", port: "8443", literal: false });
  assert.deepEqual(Model.urlHostPort("https://1.2.3.4/x"), { host: "1.2.3.4", port: "443", literal: true });
  assert.deepEqual(Model.urlHostPort("https://[2606:4700::1111]:8443/x"), { host: "[2606:4700::1111]", port: "8443", literal: true });
  assert.equal(Model.urlHostPort("https://example.com:0/x"), null);
  assert.equal(Model.urlHostPort("http://example.com/x"), null);
});

test("isIpLiteralHost recognizes v4, bracketed and bare v6 literals, not names", () => {
  for (const h of ["1.2.3.4", "[::1]", "2606:4700::1111"]) assert.equal(Model.isIpLiteralHost(h), true, h);
  for (const h of ["example.com", "localhost", ""]) assert.equal(Model.isIpLiteralHost(h), false, h);
});

test("resolveCommand resolves through getent under a timeout, not curl, and strips v6 brackets", () => {
  const t = ["timeout", "-k", "2", String(Model.RESOLVE_TIMEOUT_SECONDS), "getent", "ahosts"];
  assert.deepEqual(Model.resolveCommand("example.com"), t.concat(["example.com"]));
  assert.deepEqual(Model.resolveCommand("[2606:4700::1111]"), t.concat(["2606:4700::1111"]));
  // A stalled resolver is bounded, so it cannot hold a fetch slot open forever.
  assert.ok(Model.RESOLVE_TIMEOUT_SECONDS > 0);
});

test("parseResolvedAddresses keeps the distinct address tokens from getent output", () => {
  const out = `2606:4700:4700::1111 STREAM one.one.one.one\n2606:4700:4700::1111 DGRAM\n1.1.1.1         STREAM\n1.1.1.1         DGRAM\n1.0.0.1         RAW\n`;
  assert.deepEqual(Model.parseResolvedAddresses(out), ["2606:4700:4700::1111", "1.1.1.1", "1.0.0.1"]);
  assert.deepEqual(Model.parseResolvedAddresses(""), []);
});

test("publicResolvePin pins only when every resolved address is public, else fails closed", () => {
  const out = "93.184.216.34 STREAM example.com\n93.184.216.34 DGRAM\n";
  assert.equal(Model.publicResolvePin("https://example.com/feed.xml", 0, out), "example.com:443:93.184.216.34");
  // Any non-public address in the set refuses the whole host (DNS rebinding / split result).
  assert.equal(Model.publicResolvePin("https://example.com/feed.xml", 0, out + "10.0.0.5 STREAM\n"), "");
  assert.equal(Model.publicResolvePin("https://example.com/feed.xml", 0, "169.254.169.254 STREAM\n"), "");
  // getent failure (NXDOMAIN) or empty output fails closed.
  assert.equal(Model.publicResolvePin("https://example.com/feed.xml", 2, ""), "");
  assert.equal(Model.publicResolvePin("https://example.com/feed.xml", 0, ""), "");
  // An IP-literal host needs no pin (curl does no DNS).
  assert.equal(Model.publicResolvePin("https://1.1.1.1/feed", 0, ""), "");
  // Explicit non-default port is carried into the pin.
  assert.equal(Model.publicResolvePin("https://example.com:8443/x", 0, out), "example.com:8443:93.184.216.34");
});

test("a name host needs a pin; the pin reaches curl as --resolve and curl still does no DNS", () => {
  // Without a pin a name host produces no command, so an unresolved or private
  // name can never fall through to a curl-side lookup.
  assert.deepEqual(Model.feedFetchCommand("https://example.com/feed.xml"), []);
  assert.deepEqual(Model.articleFetchCommand("https://example.com/post"), []);
  // With a pin, curl is told the exact addresses via --resolve and the URL is last.
  const pin = "example.com:443:93.184.216.34";
  const command = Model.feedFetchCommand("https://example.com/feed.xml", pin);
  const r = command.indexOf("--resolve");
  assert.ok(r !== -1 && command[r + 1] === pin, "pin is passed through --resolve");
  assert.equal(command[command.length - 2], "--url");
  assert.ok(!command.includes("-L") && !command.includes("--location"), "curl never follows redirects");
  // An IP-literal host is fetched directly, no pin required.
  const literal = Model.feedFetchCommand("https://1.1.1.1/feed");
  assert.ok(literal.length > 0 && !literal.includes("--resolve"));
});

// Marketplace review (16508, round 3): literal addresses could reach curl
// without consistent canonicalization. curl/inet_aton accept octal, hex, bare
// decimal and short IPv4 forms and canonicalize them differently than a naive
// parse, so a "public-looking" literal could resolve to a private address.
// Every numeric host must now be strict canonical dotted-decimal to be allowed.
test("non-canonical IPv4 literal forms are refused before they can reach curl", () => {
  const sneaky = [
    "https://012.0.0.1/feed",      // octal 10.0.0.1 (private)
    "https://0177.0.0.1/feed",     // octal 127.0.0.1 (loopback)
    "https://2130706433/feed",     // decimal 127.0.0.1
    "https://0x7f000001/feed",     // hex 127.0.0.1
    "https://0x7f.0.0.1/feed",     // mixed hex
    "https://127.1/feed",          // short form -> 127.0.0.1
    "https://192.168.000.1/feed",  // leading-zero octet
    "https://10.0x0.1/feed",       // hex octet
  ];
  for (const url of sneaky) {
    assert.equal(Model.isHttpsUrl(url), false, url);
    assert.deepEqual(Model.feedFetchCommand(url), [], url);
    assert.deepEqual(Model.articleFetchCommand(url), [], url);
  }
  // Strict canonical public literals still work.
  for (const url of ["https://1.1.1.1/feed", "https://8.8.8.8/feed", "https://93.184.216.34/feed"]) {
    assert.equal(Model.isHttpsUrl(url), true, url);
  }
});

// Marketplace review (16508, round 3): an inherited proxy would do its own DNS
// and defeat the --resolve pin. Every curl invocation must bypass all proxies.
test("every fetch bypasses proxies so the DNS pin is never defeated", () => {
  const feed = Model.feedFetchCommand("https://example.com/feed.xml", "example.com:443:93.184.216.34");
  const article = Model.articleFetchCommand("https://example.com/post", "example.com:443:93.184.216.34");
  const literal = Model.feedFetchCommand("https://1.1.1.1/feed");
  for (const cmd of [feed, article, literal]) {
    const n = cmd.indexOf("--noproxy");
    assert.ok(n !== -1 && cmd[n + 1] === "*", "curl must bypass every proxy: " + JSON.stringify(cmd));
  }
});
