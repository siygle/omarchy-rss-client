import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const qmlSources = fs.readdirSync(root)
  .filter((f) => f.endsWith(".qml"))
  .map((name) => [name, fs.readFileSync(path.join(root, name), "utf8")]);

function consoleLogCalls(source) {
  const calls = [];
  const re = /console\.log\s*\(([\s\S]*?)\)\s*(?:\n|;)/g;
  let m;
  while ((m = re.exec(source))) {
    calls.push(m[1]);
  }
  return calls;
}

test("no D696463 debug tags remain in QML sources", () => {
  for (const [name, source] of qmlSources) {
    assert.equal(source.includes("D696463"), false, `${name} still contains D696463`);
  }
});

test("console.log arguments must not reference sensitive URL holders", () => {
  const forbidden = ["draftUrl", "editingUrl", "currentUrl", ".command", "nextUrl"];
  for (const [name, source] of qmlSources) {
    for (const args of consoleLogCalls(source)) {
      for (const token of forbidden) {
        assert.equal(
          args.includes(token),
          false,
          `${name} console.log must not reference ${token}: ${args.slice(0, 120)}`
        );
      }
    }
  }
});
