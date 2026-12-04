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
    assertSingleUnglobbedUrl(Model.feedFetchCommand(url), url);
  });
  test(`article fetch disables globbing for ${url}`, () => {
    assertSingleUnglobbedUrl(Model.articleFetchCommand(url), url);
  });
}

test("glob-shaped hrefs are still discovered, but fetched as one literal URL", () => {
  const html = `<link rel="alternate" type="application/rss+xml" href="/feed[1-100000].xml">`;
  const [found] = Model.discoverFeedUrls(html, "https://evil.example/blog");
  assert.equal(found, "https://evil.example/feed[1-100000].xml");
  assertSingleUnglobbedUrl(Model.feedFetchCommand(found), found);
});

test("feed fetch reports content type and redirect target, follows no redirect, and limits", () => {
  const command = Model.feedFetchCommand("https://example.com/feed.xml");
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
  const command = Model.articleFetchCommand("https://example.com/post");
  assert.equal(command[command.indexOf("-w") + 1], "\n__OMARCHY_LOC__:%{redirect_url}");
  assert.equal(command[command.indexOf("--max-redirs") + 1], "0");
});

test("article fetch uses the 1 MiB limit and no content-type marker", () => {
  const command = Model.articleFetchCommand("https://example.com/post");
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
