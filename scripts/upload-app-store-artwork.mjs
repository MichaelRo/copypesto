#!/usr/bin/env node
// SPDX-License-Identifier: MIT
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

import { ARTWORK_SPECS, assertValidOpaquePng } from "./render-app-store-artwork.mjs";

const root = path.resolve(import.meta.dirname, "..");
const defaultArtworkDir = path.join(root, ".build", "app-store", "artwork");

export const ARTWORK_UPLOAD_SPECS = ARTWORK_SPECS.map((spec) => ({
  id: spec.id,
  fileName: `${spec.id}.png`,
  referenceName: `Pesto ${spec.label}`,
  width: spec.width,
  height: spec.height,
}));

export function parseUploadArgs(argv) {
  let artworkDir = defaultArtworkDir;
  let bundleId = process.env.ASC_BUNDLE_ID || "net.copypesto.pesto";
  let dryRun = false;
  let help = false;
  const only = new Set();

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--help" || arg === "-h") {
      help = true;
    } else if (arg === "--dry-run") {
      dryRun = true;
    } else if (arg === "--dir" || arg === "--bundle-id" || arg === "--only") {
      const next = argv[i + 1];
      if (!next || next.startsWith("-")) {
        throw new Error(`Missing value for ${arg}`);
      }
      i++;
      if (arg === "--dir") {
        artworkDir = path.resolve(next);
      } else if (arg === "--bundle-id") {
        bundleId = next;
      } else {
        for (const item of next.split(",")) {
          if (item.trim()) only.add(item.trim());
        }
      }
    } else {
      throw new Error(`Unknown argument: ${arg}`);
    }
  }

  return { artworkDir, bundleId, dryRun, help, only };
}

export function collectValidatedArtwork(artworkDir, only = new Set()) {
  const specs = only.size > 0 ? ARTWORK_UPLOAD_SPECS.filter((s) => only.has(s.id)) : ARTWORK_UPLOAD_SPECS;
  if (specs.length === 0) {
    throw new Error(`No matching artwork specs for --only=${[...only].join(",")}`);
  }

  return specs.map((spec) => {
    const filePath = path.join(artworkDir, spec.fileName);
    if (!fs.existsSync(filePath)) {
      throw new Error(`Missing artwork file: ${filePath}. Run 'make render-app-store-artwork' first.`);
    }
    const buffer = fs.readFileSync(filePath);
    assertValidOpaquePng(buffer, spec.width, spec.height);
    return {
      ...spec,
      filePath,
      fileSize: buffer.length,
      buffer,
    };
  });
}

export function buildCreateImagePayload({ libraryId, fileName, fileSize, referenceName }) {
  return {
    data: {
      type: "appAssetLibraryImages",
      attributes: {
        fileName,
        fileSize,
        referenceName,
        category: "CREATIVE_ASSETS",
      },
      relationships: {
        appAssetLibrary: {
          data: {
            type: "appAssetLibraries",
            id: libraryId,
          },
        },
      },
    },
  };
}

function makeJwt({ keyId, issuerId, privateKeyPem }) {
  const now = Math.floor(Date.now() / 1000);
  const b64url = (obj) => Buffer.from(JSON.stringify(obj)).toString("base64url");
  const header = b64url({ alg: "ES256", kid: keyId, typ: "JWT" });
  const payload = b64url({ iss: issuerId, iat: now, exp: now + 15 * 60, aud: "appstoreconnect-v1" });
  const signingInput = `${header}.${payload}`;
  const sig = crypto.sign("sha256", Buffer.from(signingInput), {
    key: privateKeyPem,
    dsaEncoding: "ieee-p1363",
  });
  return `${signingInput}.${sig.toString("base64url")}`;
}

async function ascFetch(token, urlPath, init = {}) {
  const url = urlPath.startsWith("https://") ? urlPath : `https://api.appstoreconnect.apple.com${urlPath}`;
  const res = await fetch(url, {
    ...init,
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
      ...(init.headers || {}),
    },
  });
  if (res.status === 204) return null;
  const text = await res.text();
  if (!res.ok) {
    throw new Error(`ASC API ${init.method || "GET"} ${urlPath} -> ${res.status}: ${text}`);
  }
  return text ? JSON.parse(text) : null;
}

async function uploadChunked(uploadOperations, fileBuffer) {
  for (const op of uploadOperations) {
    const chunk = fileBuffer.subarray(op.offset, op.offset + op.length);
    const headers = {};
    for (const h of op.requestHeaders || []) {
      headers[h.name] = h.value;
    }
    const res = await fetch(op.url, {
      method: op.method || "PUT",
      headers,
      body: chunk,
    });
    if (!res.ok) {
      throw new Error(`Upload chunk failed (${res.status}): ${await res.text()}`);
    }
  }
}

async function main() {
  const { artworkDir, bundleId, dryRun, help, only } = parseUploadArgs(process.argv.slice(2));
  if (help) {
    console.log(
      "Usage: node scripts/upload-app-store-artwork.mjs [--dir <path>] [--bundle-id <id>] [--only universal,header,search] [--dry-run]"
    );
    return;
  }

  const items = collectValidatedArtwork(artworkDir, only);
  console.log(`Validated ${items.length} creative artwork file(s) for ${bundleId}:`);
  for (const item of items) {
    console.log(`- ${item.fileName} (${item.width}x${item.height}, ${item.fileSize} bytes, opaque RGB)`);
  }

  if (dryRun) {
    console.log("Dry run complete (no network requests made).");
    return;
  }

  const keyId = process.env.ASC_KEY_ID;
  const issuerId = process.env.ASC_ISSUER_ID;
  const keyPath = process.env.ASC_PRIVATE_KEY_PATH;
  if (!keyId || !issuerId || !keyPath) {
    console.error("Set ASC_KEY_ID, ASC_ISSUER_ID, and ASC_PRIVATE_KEY_PATH (or pass --dry-run).");
    process.exit(2);
  }

  const privateKeyPem = fs.readFileSync(keyPath, "utf8");
  const token = makeJwt({ keyId, issuerId, privateKeyPem });

  const apps = await ascFetch(token, `/v1/apps?filter[bundleId]=${encodeURIComponent(bundleId)}`);
  const app = apps.data?.[0];
  if (!app) {
    throw new Error(`App not found for bundleId ${bundleId}`);
  }

  const libRes = await ascFetch(token, `/v1/apps/${app.id}/appAssetLibrary`);
  const library = libRes.data;
  if (!library?.id) {
    throw new Error(`App Asset Library not found for app ${app.id}`);
  }

  for (const item of items) {
    const created = await ascFetch(token, "/v1/appAssetLibraryImages", {
      method: "POST",
      body: JSON.stringify(
        buildCreateImagePayload({
          libraryId: library.id,
          fileName: item.fileName,
          fileSize: item.fileSize,
          referenceName: item.referenceName,
        })
      ),
    });
    const imageId = created.data.id;
    const ops = created.data.attributes?.uploadOperations || [];
    if (ops.length === 0) {
      throw new Error(`ASC returned no uploadOperations for ${item.fileName}`);
    }
    await uploadChunked(ops, item.buffer);
    await ascFetch(token, `/v1/appAssetLibraryImages/${imageId}`, {
      method: "PATCH",
      body: JSON.stringify({
        data: {
          type: "appAssetLibraryImages",
          id: imageId,
          attributes: { uploaded: true },
        },
      }),
    });
    console.log(`Uploaded ${item.fileName} -> appAssetLibraryImages/${imageId}`);
  }

  console.log("Done. Submit and assign placements in App Store Connect Asset Library.");
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  await main();
}
