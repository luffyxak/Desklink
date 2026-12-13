// Run with: node --test tests/viewer.test.js
"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const {textEdit, pieces, matchApps} = require("../Bridge/web/keys.js");

test("typing at the end sends only the new characters", () => {
  assert.deepEqual(textEdit("", "s"), {remove: 0, insert: "s"});
  assert.deepEqual(textEdit("saf", "safa"), {remove: 0, insert: "a"});
});

test("deleting sends Delete presses", () => {
  assert.deepEqual(textEdit("safari", "safa"), {remove: 2, insert: ""});
  assert.deepEqual(textEdit("hello", ""), {remove: 5, insert: ""});
});

test("an edit in the middle is replayed from the first change", () => {
  // The Mac caret is at the end, so "helo" -> "hello" deletes "o" and types "lo".
  assert.deepEqual(textEdit("helo", "hello"), {remove: 1, insert: "lo"});
  assert.deepEqual(textEdit("cat", "bat"), {remove: 3, insert: "bat"});
});

test("an emoji counts as one character", () => {
  assert.deepEqual(textEdit("hi 👍🏽", "hi "), {remove: 1, insert: ""});
  assert.deepEqual(textEdit("a", "a👨‍👩‍👧"), {remove: 0, insert: "👨‍👩‍👧"});
});

test("long text is split into pieces the bridge accepts", () => {
  const long = "é".repeat(1000);
  const out = pieces(long);
  assert.equal(out.join(""), long);
  for (const p of out) assert.ok(new TextEncoder().encode(p).length <= 900);
  assert.deepEqual(pieces(""), []);
  assert.deepEqual(pieces("line one\nline two"), ["line one\nline two"]);
});

test("app search matches words in any order, ignoring case and accents", () => {
  const apps = [{id: 0, name: "Safari"}, {id: 1, name: "System Settings"}, {id: 2, name: "Microsoft Excel"}, {id: 3, name: "Café Notes"}, {id: 4, name: "Notes"}];
  const ids = q => matchApps(apps, q).map(a => a.id);
  assert.deepEqual(ids(""), [0, 1, 2, 3, 4]);
  assert.deepEqual(ids("SAF"), [0]);
  assert.deepEqual(ids("settings sys"), [1]);
  assert.deepEqual(ids("cafe"), [3]);
  // Names that start with the query come first.
  assert.deepEqual(ids("notes"), [4, 3]);
  assert.deepEqual(ids("zzz"), []);
});
