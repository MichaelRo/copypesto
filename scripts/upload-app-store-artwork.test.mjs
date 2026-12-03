// SPDX-License-Identifier: MIT
import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import zlib from "node:zlib";

import {
  ARTWORK_UPLOAD_SPECS,
  buildCreateImagePayload,
  collectValidatedArtwork,
  parseUploadArgs,
} from "./upload-app-store-artwork.mjs";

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

function makeOpaquePng(width, height) {
  const sig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;
  ihdr[9] = 2;
  const idat = zlib.deflateSync(Buffer.from([0, 250, 247, 238]));
  return Buffer.concat([sig, pngChunk("IHDR", ihdr), pngChunk("IDAT", idat), pngChunk("IEND", Buffer.alloc(0))]);
}

test("ARTWORK_UPLOAD_SPECS matches universal, header, and search dimensions", () => {
  assert.deepEqual(
    ARTWORK_UPLOAD_SPECS.map((s) => [s.id, s.fileName, s.width, s.height]),
    [
      ["universal", "universal.png", 5244, 2950],
      ["header", "header.png", 3840, 1646],
      ["search", "search.png", 3840, 2560],
    ]
  );
});

test("parseUploadArgs handles flags and validates missing values", () => {
  assert.throws(() => parseUploadArgs(["--dir"]), /Missing value for --dir/);
  assert.throws(() => parseUploadArgs(["--bundle-id", "--dry-run"]), /Missing value for --bundle-id/);
  assert.throws(() => parseUploadArgs(["--bogus"]), /Unknown argument/);
  const parsed = parseUploadArgs(["--dry-run", "--only", "header,search", "--bundle-id", "net.copypesto.pesto"]);
  assert.equal(parsed.dryRun, true);
  assert.equal(parsed.bundleId, "net.copypesto.pesto");
  assert.deepEqual([...parsed.only], ["header", "search"]);
  assert.equal(parseUploadArgs(["--help"]).help, true);
});

test("buildCreateImagePayload builds ASC v4.5 appAssetLibraryImages payload", () => {
  const payload = buildCreateImagePayload({
    libraryId: "lib-123",
    fileName: "header.png",
    fileSize: 456789,
    referenceName: "Pesto Dedicated Header (21:9)",
  });
  assert.deepEqual(payload, {
    data: {
      type: "appAssetLibraryImages",
      attributes: {
        fileName: "header.png",
        fileSize: 456789,
        referenceName: "Pesto Dedicated Header (21:9)",
        category: "CREATIVE_ASSETS",
      },
      relationships: {
        appAssetLibrary: {
          data: {
            type: "appAssetLibraries",
            id: "lib-123",
          },
        },
      },
    },
  });
});

test("collectValidatedArtwork validates dimensions and rejects missing or malformed PNGs", () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "pesto-upload-artwork-test-"));
  try {
    assert.throws(() => collectValidatedArtwork(tmpDir), /Missing artwork file/);

    fs.writeFileSync(path.join(tmpDir, "universal.png"), makeOpaquePng(5244, 2950));
    fs.writeFileSync(path.join(tmpDir, "header.png"), makeOpaquePng(3840, 1646));
    fs.writeFileSync(path.join(tmpDir, "search.png"), makeOpaquePng(3840, 2560));

    const items = collectValidatedArtwork(tmpDir);
    assert.equal(items.length, 3);
    assert.equal(items[1].fileName, "header.png");
    assert.ok(items[1].fileSize > 0);

    const subset = collectValidatedArtwork(tmpDir, new Set(["search"]));
    assert.deepEqual(
      subset.map((x) => x.id),
      ["search"]
    );

    fs.writeFileSync(path.join(tmpDir, "header.png"), makeOpaquePng(100, 100));
    assert.throws(() => collectValidatedArtwork(tmpDir, new Set(["header"])), /Expected PNG dimensions/);
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});
