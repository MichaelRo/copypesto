// SPDX-License-Identifier: MIT
import test from "node:test";
import assert from "node:assert/strict";
import zlib from "node:zlib";

import {
  ARTWORK_SPECS,
  assertValidOpaquePng,
  buildArtworkHtml,
  insetRect,
  parseArgs,
  parsePngInfo,
} from "./render-app-store-artwork.mjs";

function crc32(buf) {
  let crc = 0xffffffff;
  for (const byte of buf) {
    crc ^= byte;
    for (let i = 0; i < 8; i++) {
      crc = (crc >>> 1) ^ (crc & 1 ? 0xedb88320 : 0);
    }
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function pngChunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const typeBuf = Buffer.from(type, "ascii");
  const crcBuf = Buffer.alloc(4);
  crcBuf.writeUInt32BE(crc32(Buffer.concat([typeBuf, data])), 0);
  return Buffer.concat([len, typeBuf, data, crcBuf]);
}

function makeTestPng({ width, height, bitDepth = 8, colorType = 2, includeTrns = false }) {
  const signature = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = bitDepth;
  ihdr[9] = colorType;
  const chunks = [pngChunk("IHDR", ihdr)];
  if (includeTrns) {
    chunks.push(pngChunk("tRNS", Buffer.from([0, 0, 0])));
  }
  const idat = zlib.deflateSync(Buffer.from([0, 250, 247, 238]));
  chunks.push(pngChunk("IDAT", idat));
  chunks.push(pngChunk("IEND", Buffer.alloc(0)));
  return Buffer.concat([signature, ...chunks]);
}

test("ARTWORK_SPECS defines Apple's exact universal, header, and search dimensions and safe areas", () => {
  const byId = new Map(ARTWORK_SPECS.map((spec) => [spec.id, spec]));
  assert.deepEqual([...byId.keys()], ["universal", "header", "search"]);

  assert.deepEqual(
    {
      width: byId.get("universal").width,
      height: byId.get("universal").height,
      safeArea: byId.get("universal").safeArea,
    },
    {
      width: 5244,
      height: 2950,
      safeArea: { x: 1921, y: 660, width: 1402, height: 962 },
    }
  );

  assert.deepEqual(
    {
      width: byId.get("header").width,
      height: byId.get("header").height,
      safeArea: byId.get("header").safeArea,
    },
    {
      width: 3840,
      height: 1646,
      safeArea: { x: 1097, y: 493, width: 1646, height: 661 },
    }
  );

  assert.deepEqual(
    {
      width: byId.get("search").width,
      height: byId.get("search").height,
      safeArea: byId.get("search").safeArea,
    },
    {
      width: 3840,
      height: 2560,
      safeArea: { x: 836, y: 765, width: 2168, height: 1030 },
    }
  );
});

test("every spec's safeArea and 10% inset rectangle sit strictly inside the canvas and contain both cards and pin", () => {
  for (const spec of ARTWORK_SPECS) {
    const { safeArea, cards, pin, width, height } = spec;
    assert.ok(safeArea.x >= 0 && safeArea.y >= 0);
    assert.ok(safeArea.x + safeArea.width <= width);
    assert.ok(safeArea.y + safeArea.height <= height);

    const inner = insetRect(safeArea, 0.1);
    assert.ok(inner.x > safeArea.x && inner.y > safeArea.y);
    assert.ok(inner.width > 0 && inner.height > 0);

    // Check card bounding boxes (including worst-case rotation) fit inside the 10% inset safe rect.
    for (const card of [cards.back, cards.front]) {
      const rad = (Math.abs(card.rotateDeg) * Math.PI) / 180;
      const rotW = cards.width * Math.cos(rad) + cards.height * Math.sin(rad);
      const rotH = cards.width * Math.sin(rad) + cards.height * Math.cos(rad);
      const left = card.cx - rotW / 2;
      const right = card.cx + rotW / 2;
      const top = card.cy - rotH / 2;
      const bottom = card.cy + rotH / 2;
      assert.ok(left >= inner.x, `${spec.id} card left ${left} < ${inner.x}`);
      assert.ok(right <= inner.x + inner.width, `${spec.id} card right ${right} > ${inner.x + inner.width}`);
      assert.ok(top >= inner.y, `${spec.id} card top ${top} < ${inner.y}`);
      assert.ok(bottom <= inner.y + inner.height, `${spec.id} card bottom ${bottom} > ${inner.y + inner.height}`);
    }

    const r = pin.size / 2;
    assert.ok(pin.cx - r >= inner.x && pin.cx + r <= inner.x + inner.width, `${spec.id} pin X out of inner safe`);
    assert.ok(pin.cy - r >= inner.y && pin.cy + r <= inner.y + inner.height, `${spec.id} pin Y out of inner safe`);

    // Verify pin circle does not overlap the front card's .bp-header text box (starting at 7% from left, 4% from top).
    const rad = (cards.front.rotateDeg * Math.PI) / 180;
    const dx = pin.cx - cards.front.cx;
    const dy = pin.cy - cards.front.cy;
    const localX = dx * Math.cos(-rad) - dy * Math.sin(-rad) + cards.width / 2;
    const localY = dx * Math.sin(-rad) + dy * Math.cos(-rad) + cards.height / 2;
    const textLeft = cards.width * 0.07;
    const textTop = cards.width * 0.035;
    assert.ok(
      localX + r <= textLeft || localY + r <= textTop,
      `${spec.id} pin overlaps .bp-header text box (localX+r=${(localX + r).toFixed(1)} vs ${textLeft.toFixed(1)}, localY+r=${(localY + r).toFixed(1)} vs ${textTop.toFixed(1)})`
    );
  }
});

test("parseArgs validates flag values and supports --help", () => {
  assert.throws(() => parseArgs(["--out"]), /Missing value for --out/);
  assert.throws(() => parseArgs(["--only", "--debug-guides"]), /Missing value for --only/);
  assert.throws(() => parseArgs(["--unknown"]), /Unknown argument/);
  assert.equal(parseArgs(["--help"]).help, true);
  assert.deepEqual(parseArgs(["--only", "header,search", "--debug-guides"]).debugGuides, true);
});

test("buildArtworkHtml produces self-contained HTML with Pesto palette and optional debug guides", () => {
  for (const spec of ARTWORK_SPECS) {
    const cleanHtml = buildArtworkHtml(spec, { debugGuides: false });
    assert.match(cleanHtml, new RegExp(`width:\\s*${spec.width}px`));
    assert.match(cleanHtml, new RegExp(`height:\\s*${spec.height}px`));
    assert.ok(!/https?:\/\//i.test(cleanHtml), `${spec.id} HTML must not reference external URLs`);
    assert.ok(!/@font-face/i.test(cleanHtml), `${spec.id} HTML must not embed external @font-face`);
    assert.ok(cleanHtml.includes("#FAF7EE"), "uses warm garlic background");
    assert.ok(cleanHtml.includes("#2F7A49"), "uses basil accent");
    assert.ok(cleanHtml.includes("#C9A227"), "uses olive-gold pin");
    assert.ok(cleanHtml.includes("Gate B7"), "uses Gate B7 text clip");
    assert.ok(cleanHtml.includes("Flight PS 404"), "uses Flight PS 404 boarding pass");
    assert.ok(!cleanHtml.includes('data-debug-guides="true"'), "clean HTML omits debug guides");

    const guideHtml = buildArtworkHtml(spec, { debugGuides: true });
    assert.ok(guideHtml.includes('data-debug-guides="true"'), "guide HTML includes safe-area overlay");
    assert.ok(guideHtml.includes(`${spec.safeArea.width}px`), "guide HTML labels Apple safe width");
  }
});

test("parsePngInfo and assertValidOpaquePng enforce 24-bit opaque RGB PNGs without alpha or tRNS", () => {
  const valid = makeTestPng({ width: 3840, height: 1646, bitDepth: 8, colorType: 2 });
  const info = parsePngInfo(valid);
  assert.deepEqual(info, { width: 3840, height: 1646, bitDepth: 8, colorType: 2, hasTrns: false });
  assert.doesNotThrow(() => assertValidOpaquePng(valid, 3840, 1646));

  const rgba = makeTestPng({ width: 3840, height: 1646, bitDepth: 8, colorType: 6 });
  assert.throws(() => assertValidOpaquePng(rgba, 3840, 1646), /colorType=6/);

  const withTrns = makeTestPng({ width: 3840, height: 1646, bitDepth: 8, colorType: 2, includeTrns: true });
  assert.throws(() => assertValidOpaquePng(withTrns, 3840, 1646), /tRNS/);

  const wrongSize = makeTestPng({ width: 100, height: 100, bitDepth: 8, colorType: 2 });
  assert.throws(() => assertValidOpaquePng(wrongSize, 3840, 1646), /dimensions/);

  assert.throws(() => parsePngInfo(Buffer.from("not a png")), /PNG signature/);
});
