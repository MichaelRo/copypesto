#!/usr/bin/env node
// SPDX-License-Identifier: MIT
import { execFileSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";

const root = path.resolve(import.meta.dirname, "..");
const framedDir = path.join(root, ".build", "app-store", "framed");

const args = new Set(process.argv.slice(2));
const dryRun = args.has("--dry-run");
const replaceExisting = !args.has("--keep-existing");

function argValue(flag, fallback) {
  const idx = process.argv.indexOf(flag);
  return idx !== -1 && process.argv[idx + 1] ? process.argv[idx + 1] : fallback;
}

const bundleId = argValue("--bundle-id", process.env.ASC_BUNDLE_ID || "net.copypesto.pesto");
const locale = argValue("--locale", process.env.ASC_LOCALE || "en-US");
const targetVersion = argValue("--version", process.env.ASC_VERSION || "");

const sets = [
  {
    displayType: "APP_IPHONE_67",
    dir: path.join(framedDir, "iphone"),
    width: 1320,
    height: 2868,
  },
  {
    displayType: "APP_IPAD_PRO_3GEN_129",
    dir: path.join(framedDir, "ipad"),
    width: 2752,
    height: 2064,
  },
];

function collectValidatedFiles() {
  const plan = [];
  for (const set of sets) {
    if (!fs.existsSync(set.dir)) {
      throw new Error(`Missing framed screenshot folder: ${set.dir}. Run 'make frame-app-store-screenshots' first.`);
    }
    const files = fs
      .readdirSync(set.dir)
      .filter((f) => f.endsWith(".png"))
      .sort()
      .map((f) => path.join(set.dir, f));
    if (files.length === 0) {
      throw new Error(`No PNG screenshots found in ${set.dir}`);
    }
    for (const file of files) {
      const sips = execFileSync("sips", ["-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", file], {
        encoding: "utf8",
      });
      if (
        !sips.includes(`pixelWidth: ${set.width}`) ||
        !sips.includes(`pixelHeight: ${set.height}`) ||
        !sips.includes("hasAlpha: no")
      ) {
        throw new Error(`Invalid screenshot ${file} (expected ${set.width}x${set.height}, hasAlpha: no):\n${sips}`);
      }
    }
    plan.push({ ...set, files });
  }
  return plan;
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

const plan = collectValidatedFiles();
console.log(`Validated ${plan.reduce((n, s) => n + s.files.length, 0)} screenshots for ${bundleId} (${locale}):`);
for (const s of plan) {
  console.log(`- ${s.displayType}: ${s.files.map((f) => path.basename(f)).join(", ")}`);
}

if (dryRun) {
  console.log("Dry run complete (no network requests made).");
  process.exit(0);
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
if (!app) throw new Error(`App not found for bundleId ${bundleId}`);

const versions = await ascFetch(
  token,
  `/v1/apps/${app.id}/appStoreVersions?filter[platform]=IOS&limit=20`
);
const editableStates = new Set(["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "WAITING_FOR_REVIEW"]);
const version = versions.data?.find((v) =>
  targetVersion ? v.attributes.versionString === targetVersion : editableStates.has(v.attributes.appStoreState)
);
if (!version) {
  throw new Error(`No matching editable iOS App Store version found (target='${targetVersion || "auto"}')`);
}
console.log(`Using iOS version ${version.attributes.versionString} (${version.attributes.appStoreState})`);

const locs = await ascFetch(token, `/v1/appStoreVersions/${version.id}/appStoreVersionLocalizations?limit=50`);
const loc = locs.data?.find((l) => l.attributes.locale === locale);
if (!loc) throw new Error(`Localization '${locale}' not found on version ${version.attributes.versionString}`);

const existingSets = await ascFetch(token, `/v1/appStoreVersionLocalizations/${loc.id}/appScreenshotSets?limit=50`);

for (const setSpec of plan) {
  let setObj = existingSets.data?.find((s) => s.attributes.screenshotDisplayType === setSpec.displayType);
  if (!setObj) {
    const created = await ascFetch(token, "/v1/appScreenshotSets", {
      method: "POST",
      body: JSON.stringify({
        data: {
          type: "appScreenshotSets",
          attributes: { screenshotDisplayType: setSpec.displayType },
          relationships: { appStoreVersionLocalization: { data: { type: "appStoreVersionLocalizations", id: loc.id } } },
        },
      }),
    });
    setObj = created.data;
  } else if (replaceExisting) {
    const oldShots = await ascFetch(token, `/v1/appScreenshotSets/${setObj.id}/appScreenshots?limit=50`);
    for (const shot of oldShots.data || []) {
      await ascFetch(token, `/v1/appScreenshots/${shot.id}`, { method: "DELETE" });
    }
  }

  for (const file of setSpec.files) {
    const bytes = fs.readFileSync(file);
    const md5 = crypto.createHash("md5").update(bytes).digest("hex");
    const fileName = path.basename(file);
    const reserved = await ascFetch(token, "/v1/appScreenshots", {
      method: "POST",
      body: JSON.stringify({
        data: {
          type: "appScreenshots",
          attributes: { fileSize: bytes.length, fileName },
          relationships: { appScreenshotSet: { data: { type: "appScreenshotSets", id: setObj.id } } },
        },
      }),
    });
    const shotId = reserved.data.id;
    for (const op of reserved.data.attributes.uploadOperations || []) {
      const chunk = bytes.subarray(op.offset, op.offset + op.length);
      const headers = {};
      for (const h of op.requestHeaders || []) headers[h.name] = h.value;
      const putRes = await fetch(op.url, { method: op.method || "PUT", headers, body: chunk });
      if (!putRes.ok) {
        throw new Error(`Upload chunk failed for ${fileName}: ${putRes.status}`);
      }
    }
    await ascFetch(token, `/v1/appScreenshots/${shotId}`, {
      method: "PATCH",
      body: JSON.stringify({
        data: {
          type: "appScreenshots",
          id: shotId,
          attributes: { uploaded: true, sourceFileChecksum: md5 },
        },
      }),
    });
    console.log(`Uploaded ${setSpec.displayType}/${fileName}`);
  }
}

console.log("All App Store screenshots uploaded.");
