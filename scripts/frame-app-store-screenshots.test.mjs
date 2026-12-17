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
  assert.ok(html.includes("image-rendering: high-quality"));
});

test("whenDevToolsStderrIsParsed_thenLoopbackWsUrlIsExtracted", () => {
  const sample = "[1213/120000.123:INFO] DevTools listening on ws://127.0.0.1:54321/devtools/browser/abc-123\n";
  assert.equal(parseDevToolsWsUrl(sample), "ws://127.0.0.1:54321/devtools/browser/abc-123");
  assert.equal(parseDevToolsWsUrl("unrelated stderr"), null);
});

test("whenHeroAngledLayoutIsBuilt_thenPerspectiveBezelIsRendered", () => {
  const html = buildHtml({
    dataUri: "data:image/png;base64,AA==",
    headline: "Every clip, ready to paste",
    subtitle: "Encrypted on your device.",
    isPad: false,
    layout: "hero-angled",
  });
  assert.ok(html.includes("bezel-hero"));
  assert.ok(html.includes("perspective("));
});

test("whenSyncPairLayoutHasMacScreenshot_thenMultiDeviceShowcaseIsRendered", () => {
  const html = buildHtml({
    dataUri: "data:image/png;base64,IPHONE==",
    macDataUri: "data:image/png;base64,MAC==",
    headline: "Encrypted sync. No server.",
    subtitle: "Mac, iPhone and iPad.",
    isPad: false,
    layout: "sync-pair",
  });
  assert.ok(html.includes("sync-pair"));
  assert.ok(html.includes("mac-frame"));
  assert.ok(html.includes("data:image/png;base64,MAC=="));
  assert.ok(html.includes("data:image/png;base64,IPHONE=="));
});

test("whenSyncPairLayoutLacksMacScreenshot_thenFallsBackToSingleDevice", () => {
  const html = buildHtml({
    dataUri: "data:image/png;base64,IPHONE==",
    headline: "Encrypted sync. No server.",
    subtitle: "Mac, iPhone and iPad.",
    isPad: false,
    layout: "sync-pair",
  });
  assert.ok(!html.includes('class="mac-frame"'));
  assert.ok(html.includes("data:image/png;base64,IPHONE=="));
});

test("whenHeroRightAndTiltLayoutsAreBuilt_thenExpectedBezelClassesAndTransformsAppear", () => {
  const rightHtml = buildHtml({
    dataUri: "data:image/png;base64,AA==",
    headline: "Search text inside pictures",
    subtitle: "Find words printed on boarding passes and receipts.",
    isPad: false,
    layout: "hero-angled-right",
  });
  assert.ok(rightHtml.includes('class="bezel bezel-hero-right"'));
  assert.ok(rightHtml.includes("rotateY(4.8deg)"));

  const leftTiltHtml = buildHtml({
    dataUri: "data:image/png;base64,AA==",
    headline: "Clips on your Home Screen",
    subtitle: "Copy recent and pinned clips with one tap.",
    isPad: false,
    layout: "tilt-left",
  });
  assert.ok(leftTiltHtml.includes('class="bezel bezel-tilt-left"'));

  const rightTiltHtml = buildHtml({
    dataUri: "data:image/png;base64,AA==",
    headline: "Inspect and edit any clip",
    subtitle: "Edit text, add titles, notes, and collections beside the grid.",
    isPad: true,
    layout: "tilt-right",
  });
  assert.ok(rightTiltHtml.includes('class="bezel bezel-tilt-right"'));
});
