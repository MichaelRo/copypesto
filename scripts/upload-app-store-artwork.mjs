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

// Exclude "search" by default so iOS App Store Search displays the 3 framed portrait iPhone screenshots
// cleanly rather than a cropped 3:2 card. Pass `--only search` to upload it explicitly if ever needed.
export const DEFAULT_UPLOAD_ARTWORK_IDS = new Set(["universal", "header"]);

export function parseUploadArgs(argv) {
  let artworkDir = defaultArtworkDir;
  let bundleId = process.env.ASC_BUNDLE_ID || "net.copypesto.pesto";
  let dryRun = false;
  let help = false;
  let replace = false;
  let suffix = "";
  const only = new Set();

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--help" || arg === "-h") {
      help = true;
    } else if (arg === "--dry-run") {
      dryRun = true;
    } else if (arg === "--replace") {
      replace = true;
    } else if (arg === "--dir" || arg === "--bundle-id" || arg === "--only" || arg === "--suffix") {
      const next = argv[i + 1];
      if (!next || next.startsWith("-")) {
        throw new Error(`Missing value for ${arg}`);
      }
      i++;
      if (arg === "--dir") {
        artworkDir = path.resolve(next);
      } else if (arg === "--bundle-id") {
        bundleId = next;
      } else if (arg === "--suffix") {
        suffix = next.trim();
      } else {
        for (const item of next.split(",")) {
          if (item.trim()) only.add(item.trim());
        }
      }
    } else {
      throw new Error(`Unknown argument: ${arg}`);
    }
  }

  return { artworkDir, bundleId, dryRun, help, only, replace, suffix };
}

export function collectValidatedArtwork(artworkDir, only = new Set()) {
  const specs =
    only.size > 0
      ? ARTWORK_UPLOAD_SPECS.filter((s) => only.has(s.id))
      : ARTWORK_UPLOAD_SPECS.filter((s) => DEFAULT_UPLOAD_ARTWORK_IDS.has(s.id));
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
        assetLibrary: {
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
    const err = new Error(`ASC API ${init.method || "GET"} ${urlPath} -> ${res.status}: ${text}`);
    err.status = res.status;
    try {
      const parsed = text ? JSON.parse(text) : null;
      err.codes = Array.isArray(parsed?.errors) ? parsed.errors.map((e) => e?.code).filter(Boolean) : [];
    } catch {
      err.codes = [];
    }
    throw err;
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

export async function listLibraryImages(fetchFn, token, libraryId) {
  const images = [];
  let nextUrl = `/v1/appAssetLibraries/${libraryId}/images?limit=200`;
  while (nextUrl) {
    const page = await fetchFn(token, nextUrl);
    if (Array.isArray(page?.data)) {
      images.push(...page.data);
    }
    nextUrl = page?.links?.next || null;
  }
  return images;
}

export async function uploadArtworkItems(
  items,
  { libraryId, ascFetch: fetchFn, uploadChunked: chunkUploader, token, replace = false, suffix = "", log = console.log }
) {
  const existing = await listLibraryImages(fetchFn, token, libraryId);
  const byReferenceName = new Map();
  for (const entry of existing) {
    const refName = entry?.attributes?.referenceName;
    if (refName && entry?.attributes?.category === "CREATIVE_ASSETS") {
      byReferenceName.set(refName, entry);
    }
  }

  for (const item of items) {
    let referenceName = suffix ? `${item.referenceName} ${suffix}` : item.referenceName;
    const current = byReferenceName.get(referenceName);
    const state = current?.attributes?.assetDeliveryState?.state;
    const isZombie = state === "AWAITING_UPLOAD" || state === "FAILED";

    if (current && !replace && !isZombie) {
      log(`Already uploaded (skipping): ${item.fileName} (${referenceName}, appAssetLibraryImages/${current.id})`);
      continue;
    }

    if (current && (replace || isZombie)) {
      try {
        await fetchFn(token, `/v1/appAssetLibraryImages/${current.id}`, { method: "DELETE" });
      } catch (err) {
        const isPreviouslyReviewed =
          err?.status === 409 &&
          Array.isArray(err?.codes) &&
          err.codes.includes("STATE_ERROR.ASSET_PREVIOUSLY_SUBMITTED_FOR_REVIEW");
        if (isPreviouslyReviewed) {
          const contentTag =
            item.filePath && fs.existsSync(item.filePath)
              ? crypto.createHash("sha256").update(fs.readFileSync(item.filePath)).digest("hex").slice(0, 8)
              : "updated";
          referenceName = `${referenceName} ${contentTag}`;
          const existingSuffixed = byReferenceName.get(referenceName);
          const suffixedState = existingSuffixed?.attributes?.assetDeliveryState?.state;
          if (existingSuffixed && suffixedState !== "AWAITING_UPLOAD" && suffixedState !== "FAILED") {
            log(
              `Already uploaded (skipping): ${item.fileName} (${referenceName}, appAssetLibraryImages/${existingSuffixed.id})`
            );
            continue;
          }
          log(
            `Cannot delete reviewed '${current.attributes?.referenceName || referenceName}'; uploading new asset '${referenceName}'.`
          );
        } else if (err?.status === 409) {
          throw new Error(
            `Cannot replace '${referenceName}' (appAssetLibraryImages/${current.id}): it is attached to an active placement. Re-run with --suffix <tag> or unlink the placement in App Store Connect.`,
            { cause: err }
          );
        } else {
          throw err;
        }
      }
    }

    let created;
    try {
      created = await fetchFn(token, "/v1/appAssetLibraryImages", {
        method: "POST",
        body: JSON.stringify(
          buildCreateImagePayload({
            libraryId,
            fileName: item.fileName,
            fileSize: item.fileSize,
            referenceName,
          })
        ),
      });
    } catch (err) {
      const isDuplicate =
        err?.status === 409 &&
        Array.isArray(err?.codes) &&
        err.codes.includes("ENTITY_ERROR.ATTRIBUTE.INVALID.DUPLICATE");
      if (isDuplicate && !replace) {
        log(`Already uploaded (409 duplicate, skipping): ${item.fileName} (${referenceName})`);
        continue;
      }
      throw err;
    }

    const imageId = created.data.id;
    const ops = created.data.attributes?.uploadOperations || [];
    if (ops.length === 0) {
      throw new Error(`ASC returned no uploadOperations for ${item.fileName}`);
    }
    await chunkUploader(ops, item.buffer);
    await fetchFn(token, `/v1/appAssetLibraryImages/${imageId}`, {
      method: "PATCH",
      body: JSON.stringify({
        data: {
          type: "appAssetLibraryImages",
          id: imageId,
          attributes: { uploaded: true },
        },
      }),
    });
    log(`Uploaded ${item.fileName} -> appAssetLibraryImages/${imageId}`);
  }
}

async function main() {
  const { artworkDir, bundleId, dryRun, help, only, replace, suffix } = parseUploadArgs(process.argv.slice(2));
  if (help) {
    console.log(
      "Usage: node scripts/upload-app-store-artwork.mjs [--dir <path>] [--bundle-id <id>] [--only universal,header] [--replace] [--suffix <tag>] [--dry-run]  (default: universal,header; pass --only search to opt in)"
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

  const libRes = await ascFetch(token, `/v1/apps/${app.id}/assetLibrary`);
  const library = libRes.data;
  if (!library?.id) {
    throw new Error(`App Asset Library not found for app ${app.id}`);
  }

  await uploadArtworkItems(items, {
    libraryId: library.id,
    ascFetch,
    uploadChunked,
    token,
    replace,
    suffix,
  });

  console.log("Done. Submit and assign placements in App Store Connect Asset Library.");
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  await main();
}
