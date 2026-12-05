import test from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import path from "node:path";
import * as Model from "../lib/model.mjs";

const rootDir = path.join(path.dirname(new URL(import.meta.url).pathname), "..");
const summarizeScript = path.join(rootDir, "scripts", "ai_summarize.py");

test("RSS 2.0 and Atom parsers extract author and enrichArticles preserves it", () => {
  const rss = `<?xml version="1.0"?><rss version="2.0" xmlns:dc="http://purl.org/dc/elements/1.1/"><channel><title>Dev Blog</title>
    <item><guid>r1</guid><link>https://dev.example/1</link><title>One</title><dc:creator>Alice Chen</dc:creator></item>
    <item><guid>r2</guid><link>https://dev.example/2</link><title>Two</title><author>Bob Lee</author></item>
  </channel></rss>`;
  const parsedRss = Model.parseRss20(rss);
  assert.equal(parsedRss.items[0].author, "Alice Chen");
  assert.equal(parsedRss.items[1].author, "Bob Lee");

  const atom = `<?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom"><title>Atom Feed</title><author><name>Feed Author</name></author>
    <entry><id>a1</id><title>Post A</title><link href="https://atom.example/a"/><author><name>Entry Author</name></author></entry>
    <entry><id>a2</id><title>Post B</title><link href="https://atom.example/b"/></entry>
  </feed>`;
  const parsedAtom = Model.parseAtom(atom);
  assert.equal(parsedAtom.items[0].author, "Entry Author");
  assert.equal(parsedAtom.items[1].author, "Feed Author");

  const enriched = Model.enrichArticles(parsedRss.items, []);
  assert.equal(enriched[0].author, "Alice Chen");
  assert.equal(enriched[1].author, "Bob Lee");
});

test("AI summary settings helpers normalize provider, language, and reject flag-shaped model names", () => {
  assert.equal(Model.aiProvider("OPENCODE"), "opencode");
  assert.equal(Model.aiProvider("claude"), "claude");
  // codex is no longer an allowed summary provider (it cannot run tool-free),
  // so it falls back to the tool-free default rather than being accepted.
  assert.equal(Model.aiProvider("codex"), "claude");
  assert.equal(Model.aiProvider("unknown"), "claude");

  assert.equal(Model.aiLanguage("zh-TW"), "zh-TW");
  assert.equal(Model.aiLanguage("en"), "en");
  assert.equal(Model.aiLanguage("anything"), "auto");

  assert.equal(Model.aiModel("claude-sonnet-4-5"), "claude-sonnet-4-5");
  assert.equal(Model.aiModel("--dangerously-skip-permissions"), "");
  assert.equal(Model.aiModel("  "), "");
});

test("selectSummaryArticles supports unread, feed, author, and dateRange (preset & custom)", () => {
  const day = 24 * 60 * 60 * 1000;
  const now = new Date(2026, 11, 2, 12, 0, 0, 0).getTime(); // 2026-12-02 12:00 local
  const articles = [
    { identity: "1", title: "Today Alice", feedUrl: "https://a.example/rss", feedName: "Feed A", author: "Alice", category: "Tech", pubDateMs: now - 1000 },
    { identity: "2", title: "Yesterday Alice (read)", feedUrl: "https://a.example/rss", feedName: "Feed A", author: "Alice", category: "Tech", pubDateMs: now - 1 * day },
    { identity: "3", title: "5d ago Bob", feedUrl: "https://b.example/rss", feedName: "Feed B", author: "Bob", category: "News", pubDateMs: now - 5 * day },
    { identity: "4", title: "20d ago Alice", feedUrl: "https://b.example/rss", feedName: "Feed B", author: "Alice", category: "News", pubDateMs: now - 20 * day },
  ];
  const readSet = ["2"];

  // 1. Unread mode
  const unreadAll = Model.selectSummaryArticles(articles, { mode: "unread", readSet });
  assert.deepEqual(unreadAll.items.map((a) => a.identity), ["1", "3", "4"]);

  const unreadTech = Model.selectSummaryArticles(articles, { mode: "unread", category: "Tech", readSet });
  assert.deepEqual(unreadTech.items.map((a) => a.identity), ["1"]);

  // 2. Same feed mode (all vs unreadOnly)
  const feedA = Model.selectSummaryArticles(articles, { mode: "feed", feedUrl: "https://a.example/rss", readSet });
  assert.deepEqual(feedA.items.map((a) => a.identity), ["1", "2"]);

  const feedAUnread = Model.selectSummaryArticles(articles, { mode: "feed", feedUrl: "https://a.example/rss", unreadOnly: true, readSet });
  assert.deepEqual(feedAUnread.items.map((a) => a.identity), ["1"]);

  // 3. Same author mode (cross-feed!)
  const byAlice = Model.selectSummaryArticles(articles, { mode: "author", author: "alice", readSet });
  assert.deepEqual(byAlice.items.map((a) => a.identity), ["1", "2", "4"]);

  // 4. Date range presets & custom
  const today = Model.selectSummaryArticles(articles, { mode: "dateRange", preset: "1d", nowMs: now, readSet });
  assert.deepEqual(today.items.map((a) => a.identity), ["1"]);

  const last7d = Model.selectSummaryArticles(articles, { mode: "dateRange", preset: "7d", nowMs: now, readSet });
  assert.deepEqual(last7d.items.map((a) => a.identity), ["1", "2", "3"]);

  const customRange = Model.selectSummaryArticles(articles, {
    mode: "dateRange",
    preset: "custom",
    startDate: "2026-11-25",
    endDate: "2026-12-01",
    readSet
  });
  assert.deepEqual(customRange.items.map((a) => a.identity), ["2", "3"]);

  const badRange = Model.selectSummaryArticles(articles, {
    mode: "dateRange",
    preset: "custom",
    startDate: "2026-12-05",
    endDate: "2026-12-01",
    readSet
  });
  assert.ok(badRange.error);
  assert.equal(badRange.items.length, 0);

  const badDate = Model.selectSummaryArticles(articles, {
    mode: "dateRange",
    preset: "custom",
    startDate: "2026-02-31",
    endDate: "2026-12-01",
    readSet
  });
  assert.ok(badDate.error);
});

test("summaryFeedOptions and summaryAuthorOptions aggregate counts properly", () => {
  const subs = [
    { url: "https://a.example/rss", title: "Feed A" },
    { url: "https://empty.example/rss", title: "Empty Feed" }
  ];
  const articles = [
    { identity: "1", feedUrl: "https://a.example/rss", feedName: "Feed A", author: "Alice" },
    { identity: "2", feedUrl: "https://a.example/rss", feedName: "Feed A", author: "Alice" },
    { identity: "3", feedUrl: "https://b.example/rss", feedName: "Feed B", author: "Bob" },
  ];
  const feeds = Model.summaryFeedOptions(subs, articles, ["1"]);
  assert.equal(feeds.length, 2);
  assert.equal(feeds[0].url, "https://a.example/rss");
  assert.equal(feeds[0].count, 2);
  assert.equal(feeds[0].unreadCount, 1);

  const authors = Model.summaryAuthorOptions(articles, ["1"]);
  assert.deepEqual(authors, [
    { name: "Alice", count: 2, unreadCount: 1 },
    { name: "Bob", count: 1, unreadCount: 1 },
  ]);
});

test("buildSummaryPrompt enforces language instruction, untrusted boundary, and size cap", () => {
  const articles = Array.from({ length: 60 }, (_, i) => ({
    identity: `id-${i}`,
    title: `Article ${i}`,
    feedName: "Example",
    author: "Writer",
    excerpt: "x".repeat(3000),
    pubDateMs: Date.now() - i * 1000
  }));

  const prompt = Model.buildSummaryPrompt(articles, {
    language: "zh-TW",
    scopeLabel: "All unread articles"
  });
  assert.match(prompt, /繁體中文/);
  assert.match(prompt, /<untrusted_articles>/);
  assert.match(prompt, /<\/untrusted_articles>/);
  assert.ok(prompt.length <= Model.MAX_PROMPT_CHARS);
});

test("ai_summarize.py --check-providers works and rejects invalid providers", () => {
  const out = execFileSync("python3", [summarizeScript, "--check-providers"], { encoding: "utf-8" });
  const parsed = JSON.parse(out);
  assert.ok(Array.isArray(parsed.available));

  assert.throws(() => {
    execFileSync("python3", [summarizeScript, "--provider", "bash", "--prompt-file", "/etc/hosts"], { stdio: "pipe" });
  });
});

// Marketplace review (16508): the digest feeds untrusted publisher text into an
// agent session, so each provider must run on a tools-disabled path with no
// file, shell, MCP, or network tools and no auto-approval.
test("ai_summarize.py builds a tools-disabled command for every provider", () => {
  const printCommand = (provider, model) => {
    const args = [summarizeScript, "--provider", provider, "--print-command"];
    if (model) args.push("--model", model);
    return JSON.parse(execFileSync("python3", args, { encoding: "utf-8" }));
  };

  const claude = printCommand("claude");
  assert.ok(claude.argv.includes("--restricted"), "claude runs in restricted mode");
  assert.ok(claude.argv.includes("--strict-mcp-config"), "claude skips MCP servers");
  const tools = claude.argv.indexOf("--tools");
  assert.ok(tools !== -1 && claude.argv[tools + 1] === "", "claude names no tools");
  assert.equal(claude.autoApprove, false);

  const opencode = printCommand("opencode");
  assert.equal(opencode.autoApprove, false, "opencode never auto-approves");
  // A catch-all deny removes every tool from the model's tool list, so no
  // file-reading, shell, or network tool is available to the untrusted digest.
  assert.deepEqual(opencode.sandbox.permission, { "*": "deny" });

  // codex cannot be made tool-free, so it is not an allowed summary provider.
  assert.throws(() => {
    execFileSync("python3", [summarizeScript, "--provider", "codex", "--print-command"], { stdio: "pipe" });
  }, "codex is rejected as a summary provider");

  // A flag-shaped model name is rejected outright, so it cannot smuggle extra
  // arguments into the agent invocation.
  assert.throws(() => {
    execFileSync("python3", [summarizeScript, "--provider", "claude", "--print-command", "--model=--dangerously-skip-permissions"], { stdio: "pipe" });
  });
  const okModel = printCommand("claude", "claude-sonnet-4-5");
  const mi = okModel.argv.indexOf("--model");
  assert.ok(mi !== -1 && okModel.argv[mi + 1] === "claude-sonnet-4-5");
});

test("ai_summarize.py writes a deny-all opencode config into the sandbox cwd", () => {
  // The config the script writes is exactly what --print-command reports: a
  // single catch-all deny, so every tool is removed from the model's tool list.
  const reported = JSON.parse(
    execFileSync("python3", [summarizeScript, "--provider", "opencode", "--print-command"], { encoding: "utf-8" })
  );
  assert.deepEqual(reported.sandbox.permission, { "*": "deny" });
});

// Marketplace review (16508, round 4): opencode appends global and agent
// rules after the project's deny, so an inherited config could re-enable
// tools. The summary runs on a private server with no inherited config.
test("ai_summarize.py runs opencode without any inherited config", () => {
  const env = {
    ...process.env,
    XDG_CONFIG_HOME: "/home/someone/.config",
    OPENCODE_CONFIG: "/tmp/allow-all.json",
    OPENCODE_CONFIG_CONTENT: '{"agents":{"build":{"permissions":[{"action":"*","resource":"*","effect":"allow"}]}}}',
    OPENCODE_CONFIG_DIR: "/tmp/allow-all",
    OPENCODE_PERMISSION: '{"*":"allow"}',
  };
  const reported = JSON.parse(
    execFileSync("python3", [summarizeScript, "--provider", "opencode", "--print-command"], { encoding: "utf-8", env })
  );
  assert.ok(reported.argv.includes("--standalone"), "a private server, not the shared background service");
  assert.deepEqual(reported.env, { XDG_CONFIG_HOME: "<workdir>/xdg-config" });
});
