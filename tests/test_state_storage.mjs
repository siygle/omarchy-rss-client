import test from "node:test";
import assert from "node:assert/strict";
import * as Model from "../lib/model.mjs";

test("enrichArticles and mergeFeedArticles preserve fetchedAtMs so dateless items can expire", () => {
  const now = Date.parse("2026-12-02T00:00:00Z");
  const oldFetched = now - 40 * 24 * 60 * 60 * 1000;
  const freshFetched = now - 2 * 24 * 60 * 60 * 1000;
  const subs = [{ url: "https://example.com/rss", title: "Example", category: "Tech", categoryPath: ["Tech"] }];

  const merged = Model.mergeFeedArticles(
    [],
    [
      { identity: "fresh-dateless", link: "https://example.com/1", title: "Fresh", pubDateMs: null, fetchedAtMs: freshFetched },
    ],
    "https://example.com/rss",
    10,
    30,
    subs
  );
  assert.equal(merged.length, 1);
  assert.equal(merged[0].fetchedAtMs, freshFetched);

  const enrichedOld = Model.enrichArticles(
    [{ identity: "old-dateless", link: "https://example.com/old", title: "Old", feedUrl: "https://example.com/rss", pubDateMs: null, fetchedAtMs: oldFetched }],
    subs
  );
  assert.equal(enrichedOld[0].fetchedAtMs, oldFetched);

  const pruned = Model.pruneArticlesByRetention(enrichedOld, 30, now);
  assert.equal(pruned.length, 0);
});

test("pruneReadIdentities keeps active item read flags and caps stale identities", () => {
  const activeItems = [{ identity: "keep-1" }, { identity: "keep-2" }];
  const stale = Array.from({ length: 15 }, (_, i) => `stale-${i}`);
  const readSet = ["keep-1", ...stale, "keep-2", "stale-14"];

  const pruned = Model.pruneReadIdentities(readSet, activeItems, 5);
  assert.equal(pruned.length, 5);
  assert.ok(pruned.includes("keep-1"));
  assert.ok(pruned.includes("keep-2"));
  assert.ok(pruned.includes("stale-14"));
  assert.ok(pruned.includes("stale-13"));
  assert.ok(pruned.includes("stale-12"));
  assert.ok(!pruned.includes("stale-0"));
});

test("putArticleContent enforces LRU eviction cap", () => {
  let cache = { map: {}, order: [] };
  cache = Model.putArticleContent(cache.map, cache.order, "a", "text-a", 2);
  cache = Model.putArticleContent(cache.map, cache.order, "b", "text-b", 2);
  // Touch 'a' so 'b' becomes least-recently used.
  cache = Model.putArticleContent(cache.map, cache.order, "a", "text-a-2", 2);
  cache = Model.putArticleContent(cache.map, cache.order, "c", "text-c", 2);

  assert.deepEqual(cache.order, ["a", "c"]);
  assert.equal(cache.map.a, "text-a-2");
  assert.equal(cache.map.c, "text-c");
  assert.equal(cache.map.b, undefined);
});

test("extractCategories accumulates counts and unread counts accurately in a single pass", () => {
  const subs = [
    { url: "https://a.example/rss", title: "A", category: "Linux", categoryPath: ["Tech", "Linux"] },
    { url: "https://b.example/rss", title: "B", category: "News", categoryPath: ["News"] },
  ];
  const articles = [
    { identity: "1", feedUrl: "https://a.example/rss", title: "One" },
    { identity: "2", feedUrl: "https://a.example/rss", title: "Two" },
    { identity: "3", feedUrl: "https://b.example/rss", title: "Three" },
  ];
  const cats = Model.extractCategories(subs, articles, ["1"]);
  const byId = Object.fromEntries(cats.map((c) => [c.id, c]));

  assert.deepEqual(byId.all, { id: "all", name: "All", count: 3, unreadCount: 2 });
  assert.deepEqual(byId.Tech, { id: "Tech", name: "Tech", count: 2, unreadCount: 1 });
  assert.deepEqual(byId.Linux, { id: "Linux", name: "Linux", count: 2, unreadCount: 1 });
  assert.deepEqual(byId.News, { id: "News", name: "News", count: 1, unreadCount: 1 });
});

test("uniqueItems enforces MAX_TOTAL_ARTICLES ceiling", () => {
  const total = Model.MAX_TOTAL_ARTICLES + 50;
  const items = Array.from({ length: total }, (_, i) => ({
    identity: `id-${i}`,
    link: `https://example.com/${i}`,
    title: `Title ${i}`,
    pubDateMs: 1700000000000 + i,
  }));
  const unique = Model.uniqueItems(items);
  assert.equal(unique.length, Model.MAX_TOTAL_ARTICLES);
  assert.equal(unique[0].identity, `id-${total - 1}`);
});
