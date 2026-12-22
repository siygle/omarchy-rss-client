import test from "node:test";
import assert from "node:assert/strict";
import { dirname, join } from "node:path";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import * as Model from "../lib/model.mjs";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const fixture = readFileSync(join(root, "tests/fixtures/sample.rss.xml"), "utf8");

test("RSS 2.0 fixture yields listable items with guid-or-link identity", () => {
  const parsed = Model.parseRss20(fixture);
  assert.equal(parsed.ok, true);
  assert.equal(parsed.feedName, "Example Blog");
  const ids = parsed.items.map((item) => item.identity);
  assert.deepEqual(ids, [
    "https://example.com/newest",
    "older-1",
    "https://example.com/html-only",
    "no-date-1",
  ]);
});

test("item with neither guid nor link is omitted", () => {
  const parsed = Model.parseRss20(fixture);
  assert.equal(parsed.items.some((item) => item.title === "Unlistable"), false);
});

test("missing pubDate sorts below dated items; newest first; N caps the list", () => {
  const parsed = Model.parseRss20(fixture);
  const list = Model.recentList(parsed.items, 3);
  assert.deepEqual(
    list.map((item) => item.identity),
    ["https://example.com/newest", "older-1", "https://example.com/html-only"]
  );
  const all = Model.recentList(parsed.items, 20);
  assert.equal(all[all.length - 1].identity, "no-date-1");
});

test("parseFeed with a cap keeps the same items mergeFeedArticles would", () => {
  const capped = Model.parseFeed(fixture, 2);
  assert.deepEqual(
    capped.items.map((item) => item.identity),
    ["https://example.com/newest", "older-1"]
  );
  const full = Model.parseFeed(fixture);
  assert.deepEqual(
    Model.mergeFeedArticles([], capped.items, "https://example.com/feed", 2, 36500, []),
    Model.mergeFeedArticles([], full.items, "https://example.com/feed", 2, 36500, [])
  );
});

test("RFC 822 dates match Date.parse without calling it", () => {
  const dates = [
    "Tue, 06 Oct 2026 00:00:00 GMT",
    "Sun, 26 Jul 2026 11:40:00 UT",
    "Mon, 5 Jan 2026 3:04:05 +0530",
    "Thu, 01 Oct 2026 19:41:49 -0700",
    "Tue, 06 Oct 2026 00:00:00 PDT",
    "06 Oct 26 00:00 EST",
    "Tue, 31 Feb 2026 00:00:00 GMT",
  ];
  for (const text of dates) {
    assert.equal(Model.parseRfc822Date(text), Date.parse(text), text);
    assert.equal(Model.parsePubDate(text), Date.parse(text), text);
  }
});

test("dates outside the RFC 822 fast path fall back to Date.parse", () => {
  for (const text of ["2026-04-20T00:00:00+09:00", "Tue, 06 Oct 2026 00:00:00", "Tue, 06 Oct 2026 00:00:00 XYZ"]) {
    assert.equal(Model.parseRfc822Date(text), null, text);
  }
  assert.equal(Model.parsePubDate("2026-04-20T00:00:00+09:00"), Date.parse("2026-04-20T00:00:00+09:00"));
  assert.equal(Model.parsePubDate("Tue, 06 Oct 2026 00:00:00"), Date.parse("Tue, 06 Oct 2026 00:00:00"));
  assert.equal(Model.parsePubDate("not a date"), null);
});

test("row text strips HTML and does not keep tags", () => {
  const parsed = Model.parseRss20(fixture);
  const htmlOnly = parsed.items.find((item) => item.identity === "https://example.com/html-only");
  assert.equal(htmlOnly.title, "");
  assert.equal(htmlOnly.excerpt, "Only HTML body here");
  assert.equal(Model.rowText(htmlOnly), "Only HTML body here");
  assert.equal(Model.rowText(parsed.items[0]), "Newest post");
});

test("RSS without version 2.0 is not parsed as items", () => {
  const rss091 = `<?xml version="1.0"?><rss version="0.91"><channel><title>Old</title><item><title>X</title><link>https://x.example/</link></item></channel></rss>`;
  const parsed = Model.parseRss20(rss091);
  assert.equal(parsed.ok, false);
  assert.deepEqual(parsed.items, []);
});

test("Atom is not parsed as RSS 2.0 items", () => {
  const atom = `<?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom"><title>A</title><entry><title>E</title><id>1</id></entry></feed>`;
  const parsed = Model.parseRss20(atom);
  assert.equal(parsed.ok, false);
  assert.deepEqual(parsed.items, []);
});

test("Hey-style Atom fixture lists entries by id then alternate link", () => {
  const atom = readFileSync(join(root, "tests/fixtures/dhh.atom.xml"), "utf8");
  const parsed = Model.parseFeed(atom);
  assert.equal(parsed.ok, true);
  assert.equal(parsed.feedName, "David Heinemeier Hansson");
  assert.deepEqual(
    parsed.items.map((item) => item.identity),
    [
      "tag:world.hey.com,2005:World::Post/48740",
      "tag:world.hey.com,2005:World::Post/48635",
    ]
  );
  assert.equal(parsed.items[0].link, "https://world.hey.com/dhh/endless-execution-4157e065");
  assert.equal(parsed.items[0].excerpt, "The age of agents.");
  const list = Model.recentList(parsed.items, 20);
  assert.equal(list[0].title, "Endless execution");
});

test("RSS 2.0 prefers content:encoded over description and decodes numeric/typography entities", () => {
  const xml = `<?xml version="1.0"?><rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/"><channel><title>Tech &amp; Notes &#8212; Blog</title>
    <item>
      <guid>ce-1</guid>
      <link>https://example.com/ce-1</link>
      <title>It&#8217;s a &#x201C;quoted&#x201D; &mdash; test&hellip;</title>
      <description>Short summary</description>
      <content:encoded><![CDATA[<p>Full body&nbsp;with &rsquo;content:encoded&lsquo;.</p>]]></content:encoded>
    </item>
  </channel></rss>`;
  const parsed = Model.parseRss20(xml);
  assert.equal(parsed.ok, true);
  assert.equal(parsed.feedName, "Tech & Notes \u2014 Blog");
  assert.equal(parsed.items[0].title, "It\u2019s a \u201Cquoted\u201D \u2014 test\u2026");
  assert.equal(parsed.items[0].excerpt, "Full body with \u2019content:encoded\u2018.");
});

test("extractReadableText preserves paragraph breaks between block elements", () => {
  const html = `<html><body><article><h1>Heading</h1><p>First paragraph has plenty of words so the readability candidate passes the minimum length threshold easily.</p><p>Second paragraph continues the thought clearly.</p></article></body></html>`;
  const text = Model.extractReadableText(html);
  assert.match(text, /Heading\n\nFirst paragraph/);
  assert.match(text, /threshold easily\.\n\nSecond paragraph/);
});

// Zen mode lays a fetched article out like the original page, so the
// extracted text keeps its block structure and the reader rebuilds it.
test("extractReadableText keeps the article layout and articleBlocks rebuilds it", () => {
  const html = `<html><body><nav>menu</nav><article>
    <h2>Setup &amp; use</h2>
    <p>Intro with <a href="https://tracker.example/x">a link</a> and <b>bold</b> text, long enough to be picked as the article body.</p>
    <ul><li>One</li><li><p>Two</p><p>more of two</p><ul><li>Nested</li></ul></li></ul>
    <ol start="3"><li>Third</li><li>Fourth</li></ol>
    <blockquote><p>Quoted</p></blockquote>
    <pre><code>a &lt; b

  indented</code></pre>
    <p>- not a list<br># not a heading</p>
    <img src="https://tracker.example/p.png" alt="A chart"><img src="https://tracker.example/pixel.gif">
    <hr><table><tr><th>K</th><th>V</th></tr></table>
  </article></body></html>`;
  const text = Model.extractReadableText(html);
  assert.doesNotMatch(text, /tracker\.example|menu/);
  assert.deepEqual(Model.articleBlocks(text), [
    { type: "heading", level: 2, text: "Setup & use" },
    { type: "paragraph", text: "Intro with a link and bold text, long enough to be picked as the article body." },
    { type: "list", depth: 1, marker: "•", text: "One" },
    { type: "list", depth: 1, marker: "•", text: "Two" },
    { type: "list", depth: 1, marker: "", text: "more of two" },
    { type: "list", depth: 2, marker: "•", text: "Nested" },
    { type: "list", depth: 1, marker: "3.", text: "Third" },
    { type: "list", depth: 1, marker: "4.", text: "Fourth" },
    { type: "quote", text: "Quoted" },
    { type: "code", text: "a < b\n\n  indented" },
    { type: "paragraph", text: "- not a list\n# not a heading" },
    { type: "image", text: "A chart" },
    { type: "rule", text: "" },
    { type: "paragraph", text: "K | V" },
  ]);
  // Text without layout syntax, such as a feed excerpt, stays paragraphs.
  assert.deepEqual(Model.articleBlocks("First.\n\nSecond."), [
    { type: "paragraph", text: "First." },
    { type: "paragraph", text: "Second." },
  ]);
});

// Two feeds that publish only a date put their posts at the same midnight.
// The refreshed feed's items go first in the merge, so without a tie-break
// the pair swapped on every refresh, depending on which feed finished last.
test("articles with the same publish time keep one order whichever feed refreshes last", () => {
  const day = Date.UTC(2026, 11, 5);
  const a = { identity: "https://pinchlime.com/builder", title: "builder", pubDateMs: day };
  const b = { identity: "https://cassidoo.co/rerere", title: "Rerere", pubDateMs: day };
  const older = { identity: "https://x.example/old", title: "old", pubDateMs: day - 1000 };
  const order = (list) => list.map((i) => i.title);
  let state = Model.mergeFeedArticles([], [a], "https://pinchlime.com/atom.xml", 50, 0, []);
  state = Model.mergeFeedArticles(state, [b, older], "https://cassidoo.co/rss.xml", 50, 0, []);
  const first = order(state);
  state = Model.mergeFeedArticles(state, [a], "https://pinchlime.com/atom.xml", 50, 0, []);
  assert.deepEqual(order(state), first);
  state = Model.mergeFeedArticles(state, [b, older], "https://cassidoo.co/rss.xml", 50, 0, []);
  assert.deepEqual(order(state), first);
  assert.equal(first[2], "old");
});

// Zen mode shows the feed's own content until the full page is fetched, so
// that content keeps its layout too, however the feed encodes the HTML.
test("feed content keeps its layout whether it is CDATA, escaped, or Atom xhtml", () => {
  const rss = `<rss version="2.0"><channel><title>t</title>
    <item><guid>1</guid><title>cdata</title><content:encoded><![CDATA[<h2>Steps</h2><p>Do this &amp; that.</p><ol><li>One</li></ol>]]></content:encoded></item>
    <item><guid>2</guid><title>escaped</title><description>&lt;p&gt;a &amp;lt; b&lt;/p&gt;&lt;pre&gt;x = 1&lt;/pre&gt;</description></item>
  </channel></rss>`;
  const byTitle = Object.fromEntries(Model.parseFeed(rss).items.map((i) => [i.title, Model.articleBlocks(i.excerpt)]));
  assert.deepEqual(byTitle.cdata, [
    { type: "heading", level: 2, text: "Steps" },
    { type: "paragraph", text: "Do this & that." },
    { type: "list", depth: 1, marker: "1.", text: "One" },
  ]);
  assert.deepEqual(byTitle.escaped, [
    { type: "paragraph", text: "a < b" },
    { type: "code", text: "x = 1" },
  ]);
  const atom = `<feed xmlns="http://www.w3.org/2005/Atom"><title>t</title>
    <entry><id>3</id><title>xhtml</title><content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml"><p>Intro</p><ul><li>Item</li></ul></div></content></entry>
  </feed>`;
  assert.deepEqual(Model.articleBlocks(Model.parseFeed(atom).items[0].excerpt), [
    { type: "paragraph", text: "Intro" },
    { type: "list", depth: 1, marker: "•", text: "Item" },
  ]);
});
