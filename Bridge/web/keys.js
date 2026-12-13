"use strict";
// Pure helpers for the viewer. They touch no page state, so tests/viewer.test.js can run them in Node.
(function (exports) {
  const graphemes = typeof Intl === "object" && Intl.Segmenter
    ? text => Array.from(new Intl.Segmenter(undefined, {granularity: "grapheme"}).segment(text), s => s.segment)
    : text => Array.from(text);

  // What the Mac must do so its text matches the iPhone field: press Delete `remove` times,
  // then type `insert`. The Mac's caret sits at the end of what was typed, so an edit in the
  // middle of the field is replayed from the first changed character. Counts are in
  // characters as people see them, since one Delete on the Mac removes a whole emoji.
  exports.textEdit = function textEdit(before, after) {
    const a = graphemes(before), b = graphemes(after);
    let same = 0;
    while (same < a.length && same < b.length && a[same] === b[same]) same++;
    return {remove: a.length - same, insert: b.slice(same).join("")};
  };

  // Splits text into pieces the bridge accepts (it caps one input at 1024 bytes).
  // Pieces end on character boundaries.
  exports.pieces = function pieces(text, maxBytes = 900) {
    const encoder = new TextEncoder(), out = [];
    let current = "", size = 0;
    for (const g of graphemes(text)) {
      const n = encoder.encode(g).length;
      if (size + n > maxBytes && current) { out.push(current); current = ""; size = 0; }
      current += g; size += n;
    }
    if (current) out.push(current);
    return out;
  };

  const fold = text => text.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

  // Apps whose name contains every word of the query, names that start with the query first.
  exports.matchApps = function matchApps(apps, query) {
    const words = fold(query).split(/\s+/).filter(Boolean);
    if (!words.length) return apps.slice();
    const q = words.join(" ");
    return apps
      .map(app => ({app, name: fold(app.name)}))
      .filter(x => words.every(w => x.name.includes(w)))
      .sort((x, y) => (y.name.startsWith(q) - x.name.startsWith(q)) || x.name.localeCompare(y.name))
      .map(x => x.app);
  };
})(typeof module === "object" && module.exports ? module.exports : (globalThis.DeskKeys = {}));
