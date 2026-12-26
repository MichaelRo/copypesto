// SPDX-License-Identifier: MIT
import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import zlib from "node:zlib";

import {
  ARTWORK_UPLOAD_SPECS,
  DEFAULT_UPLOAD_ARTWORK_IDS,
  buildCreateImagePayload,
  collectValidatedArtwork,
  parseUploadArgs,
  uploadArtworkItems,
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
  const parsed = parseUploadArgs(["--dry-run", "--only", "header,search", "--bundle-id", "net.copypesto.pesto", "--replace", "--suffix", "v1.12.0"]);
  assert.equal(parsed.dryRun, true);
  assert.equal(parsed.replace, true);
  assert.equal(parsed.suffix, "v1.12.0");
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
        assetLibrary: {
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
    assert.deepEqual(
      items.map((x) => x.id),
      ["universal", "header"]
    );
    assert.equal(DEFAULT_UPLOAD_ARTWORK_IDS.has("search"), false);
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

test("uploadArtworkItems is idempotent on COMPLETE, cleans up zombies, supports --replace and --suffix, and handles 409", async () => {
  const sampleItem = {
    id: "header",
    fileName: "header.png",
    referenceName: "Pesto Dedicated Header (21:9)",
    fileSize: 4,
    buffer: Buffer.from([1, 2, 3, 4]),
  };

  // 1. Skips COMPLETE existing asset
  const logsSkip = [];
  await uploadArtworkItems([sampleItem], {
    libraryId: "lib-1",
    token: "tok",
    log: (m) => logsSkip.push(m),
    ascFetch: async (_tok, urlPath) => {
      if (urlPath.startsWith("/v1/appAssetLibraries/")) {
        return {
          data: [
            {
              id: "img-existing",
              attributes: {
                referenceName: "Pesto Dedicated Header (21:9)",
                category: "CREATIVE_ASSETS",
                assetDeliveryState: { state: "COMPLETE" },
              },
            },
          ],
        };
      }
      throw new Error(`Unexpected call: ${urlPath}`);
    },
    uploadChunked: async () => {
      throw new Error("should not upload");
    },
  });
  assert.ok(logsSkip[0].includes("Already uploaded (skipping)"));

  // 2. Deletes zombie AWAITING_UPLOAD reservation and re-uploads
  const callsZombie = [];
  await uploadArtworkItems([sampleItem], {
    libraryId: "lib-1",
    token: "tok",
    log: () => {},
    ascFetch: async (_tok, urlPath, init = {}) => {
      callsZombie.push(`${init.method || "GET"} ${urlPath}`);
      if (urlPath.startsWith("/v1/appAssetLibraries/")) {
        return {
          data: [
            {
              id: "img-zombie",
              attributes: {
                referenceName: "Pesto Dedicated Header (21:9)",
                category: "CREATIVE_ASSETS",
                assetDeliveryState: { state: "AWAITING_UPLOAD" },
              },
            },
          ],
        };
      }
      if (init.method === "DELETE") return null;
      if (init.method === "POST") {
        return { data: { id: "img-new", attributes: { uploadOperations: [{ url: "https://u", offset: 0, length: 4 }] } } };
      }
      if (init.method === "PATCH") return { data: { id: "img-new" } };
      throw new Error(`Unexpected: ${urlPath}`);
    },
    uploadChunked: async () => {},
  });
  assert.deepEqual(callsZombie, [
    "GET /v1/appAssetLibraries/lib-1/images?limit=200",
    "DELETE /v1/appAssetLibraryImages/img-zombie",
    "POST /v1/appAssetLibraryImages",
    "PATCH /v1/appAssetLibraryImages/img-new",
  ]);

  // 3. --replace surfaces actionable message on 409 DELETE (in use by placement)
  await assert.rejects(
    () =>
      uploadArtworkItems([sampleItem], {
        libraryId: "lib-1",
        token: "tok",
        replace: true,
        log: () => {},
        ascFetch: async (_tok, urlPath, init = {}) => {
          if (urlPath.startsWith("/v1/appAssetLibraries/")) {
            return {
              data: [
                {
                  id: "img-live",
                  attributes: {
                    referenceName: "Pesto Dedicated Header (21:9)",
                    category: "CREATIVE_ASSETS",
                    assetDeliveryState: { state: "COMPLETE" },
                  },
                },
              ],
            };
          }
          if (init.method === "DELETE") {
            const err = new Error("409");
            err.status = 409;
            throw err;
          }
          throw new Error(`Unexpected: ${urlPath}`);
        },
        uploadChunked: async () => {},
      }),
    /--suffix/
  );

  // 4. --suffix appends tag and defensive 409 DUPLICATE on POST skips cleanly
  const logs409 = [];
  await uploadArtworkItems([sampleItem], {
    libraryId: "lib-1",
    token: "tok",
    suffix: "v1.12.0",
    log: (m) => logs409.push(m),
    ascFetch: async (_tok, urlPath, init = {}) => {
      if (urlPath.startsWith("/v1/appAssetLibraries/")) return { data: [] };
      if (init.method === "POST") {
        const body = JSON.parse(init.body);
        assert.equal(body.data.attributes.referenceName, "Pesto Dedicated Header (21:9) v1.12.0");
        const err = new Error("409 duplicate");
        err.status = 409;
        err.codes = ["ENTITY_ERROR.ATTRIBUTE.INVALID.DUPLICATE"];
        throw err;
      }
      throw new Error(`Unexpected: ${urlPath}`);
    },
    uploadChunked: async () => {},
  });
  assert.ok(logs409[0].includes("409 duplicate, skipping"));

  // 5. --replace falls back to a suffixed asset when DELETE hits ASSET_PREVIOUSLY_SUBMITTED_FOR_REVIEW
  const callsReviewed = [];
  await uploadArtworkItems([sampleItem], {
    libraryId: "lib-1",
    token: "tok",
    replace: true,
    log: () => {},
    ascFetch: async (_tok, urlPath, init = {}) => {
      callsReviewed.push(`${init.method || "GET"} ${urlPath}`);
      if (urlPath.startsWith("/v1/appAssetLibraries/")) {
        return {
          data: [
            {
              id: "img-reviewed",
              attributes: {
                referenceName: "Pesto Dedicated Header (21:9)",
                category: "CREATIVE_ASSETS",
                assetDeliveryState: { state: "COMPLETE" },
              },
            },
          ],
        };
      }
      if (init.method === "DELETE") {
        const err = new Error("409 previously reviewed");
        err.status = 409;
        err.codes = ["STATE_ERROR.ASSET_PREVIOUSLY_SUBMITTED_FOR_REVIEW"];
        throw err;
      }
      if (init.method === "POST") {
        const body = JSON.parse(init.body);
        assert.equal(body.data.attributes.referenceName, "Pesto Dedicated Header (21:9) updated");
        return {
          data: {
            id: "img-new-reviewed",
            attributes: { uploadOperations: [{ method: "PUT", url: "https://upload.example/1" }] },
          },
        };
      }
      if (init.method === "PATCH") return { data: { id: "img-new-reviewed" } };
      throw new Error(`Unexpected: ${urlPath}`);
    },
    uploadChunked: async () => {},
  });
  assert.deepEqual(callsReviewed, [
    "GET /v1/appAssetLibraries/lib-1/images?limit=200",
    "DELETE /v1/appAssetLibraryImages/img-reviewed",
    "POST /v1/appAssetLibraryImages",
    "PATCH /v1/appAssetLibraryImages/img-new-reviewed",
  ]);
});

test("uploadArtworkItems sends a picture that changed under the same name", async () => {
  const stored = {
    id: "img-old",
    attributes: { referenceName: "Pesto Header", category: "CREATIVE_ASSETS", fileSize: 3, assetDeliveryState: { state: "COMPLETE" } },
  };
  const calls = [];
  const upload = (fileSize) =>
    uploadArtworkItems([{ id: "header", fileName: "header.png", referenceName: "Pesto Header", fileSize, buffer: Buffer.alloc(fileSize) }], {
      libraryId: "lib-1",
      token: "tok",
      log: () => {},
      uploadChunked: async () => {},
      ascFetch: async (_tok, url, init = {}) => {
        if (!init.method) return { data: [stored] };
        calls.push(init.method);
        return { data: { id: "img-new", attributes: { uploadOperations: [{ url: "https://u", offset: 0, length: fileSize }] } } };
      },
    });
  await upload(3);
  assert.deepEqual(calls, []);
  await upload(4);
  assert.deepEqual(calls, ["DELETE", "POST", "PATCH"]);
});
