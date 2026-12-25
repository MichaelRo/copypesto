// SPDX-License-Identifier: MIT
import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";

import {
  ARTWORK_SPECS,
  assertValidOpaquePng,
  parseArgs,
  parsePngInfo,
  photographs,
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

/** The width and height in a JPEG's frame header. */
function jpegSize(bytes) {
  assert.equal(bytes.readUInt16BE(0), 0xffd8, "a JPEG");
  for (let at = 2; at < bytes.length; at += 2 + bytes.readUInt16BE(at + 2)) {
    if (bytes[at + 1] >= 0xc0 && bytes[at + 1] <= 0xc2) {
      return { width: bytes.readUInt16BE(at + 7), height: bytes.readUInt16BE(at + 5) };
    }
  }
  throw new Error("no frame header");
}

test("each photograph has the exact size Apple asks for", () => {
  assert.deepEqual(
    ARTWORK_SPECS.map(({ id, width, height }) => [id, width, height]),
    [["universal", 5244, 2950], ["header", 3840, 1646], ["search", 3840, 2560]]
  );
  for (const { id, width, height } of ARTWORK_SPECS) {
    assert.deepEqual(jpegSize(fs.readFileSync(path.join(photographs, `${id}.jpg`))), { width, height }, id);
  }
});

test("parseArgs validates flag values and supports --help", () => {
  assert.throws(() => parseArgs(["--out"]), /Missing value for --out/);
  assert.throws(() => parseArgs(["--only", "--out"]), /Missing value for --only/);
  assert.throws(() => parseArgs(["--unknown"]), /Unknown argument/);
  assert.equal(parseArgs(["--help"]).help, true);
  assert.deepEqual([...parseArgs(["--only", "header,search"]).only], ["header", "search"]);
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
