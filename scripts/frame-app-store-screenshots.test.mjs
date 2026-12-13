// SPDX-License-Identifier: MIT
import assert from "node:assert/strict";
import test from "node:test";
import {
  buildHtml,
  ipadSpecs,
  iphoneSpecs,
  parseDevToolsWsUrl
} from "./frame-app-store-screenshots.mjs";

test("whenSpecsAreInspected_thenCountsAndIdsMatchAppStoreExpectations", () => {
  assert.equal(iphoneSpecs.length, 8);
  assert.equal(ipadSpecs.length, 5);
  assert.equal(iphoneSpecs[0].id, "01-library");
  assert.equal(ipadSpecs[0].id, "01-library");
});

test("whenHtmlIsBuilt_thenDimensionsAndEscapedCopyAreIncluded", () => {
  const html = buildHtml({
    dataUri: "data:image/png;base64,AA==",
    headline: "Clips & <Tags>",
    subtitle: "Encrypted on device.",
    isPad: false
  });
  assert.ok(html.includes("width: 1320px;"));
  assert.ok(html.includes("height: 2868px;"));
  assert.ok(html.includes("Clips &amp; &lt;Tags&gt;"));
  assert.ok(html.includes("dynamic-island"));
});

test("whenDevToolsStderrIsParsed_thenLoopbackWsUrlIsExtracted", () => {
  const sample = "[1213/120000.123:INFO] DevTools listening on ws://127.0.0.1:54321/devtools/browser/abc-123\n";
  assert.equal(parseDevToolsWsUrl(sample), "ws://127.0.0.1:54321/devtools/browser/abc-123");
  assert.equal(parseDevToolsWsUrl("unrelated stderr"), null);
});
