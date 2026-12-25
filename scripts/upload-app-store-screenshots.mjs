#!/usr/bin/env node
// SPDX-License-Identifier: MIT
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

const PNG_SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

function readPngInfo(filePath) {
  const buf = fs.readFileSync(filePath);
  if (buf.length < 33 || !buf.subarray(0, 8).equals(PNG_SIGNATURE)) {
    throw new Error(`Invalid PNG signature: ${filePath}`);
  }
  const ihdrLength = buf.readUInt32BE(8);
  const ihdrType = buf.subarray(12, 16).toString("ascii");
  if (ihdrType !== "IHDR" || ihdrLength < 13) {
    throw new Error(`Missing IHDR chunk in PNG: ${filePath}`);
  }
  const width = buf.readUInt32BE(16);
  const height = buf.readUInt32BE(20);
  const colorType = buf[25];
  let hasTrns = false;
  let offset = 8;
  while (offset + 12 <= buf.length) {
    const length = buf.readUInt32BE(offset);
    const type = buf.subarray(offset + 4, offset + 8).toString("ascii");
    if (offset + 12 + length > buf.length) {
      throw new Error(`Truncated PNG chunk '${type}' in ${filePath}`);
    }
    if (type === "tRNS") {
      hasTrns = true;
      break;
    }
    if (type === "IEND") break;
    offset += 12 + length;
  }
  return { width, height, hasAlpha: colorType === 4 || colorType === 6 || hasTrns };
}

function collectValidatedFiles() {
  const plan = [];
  for (const set of sets) {
    if (!fs.existsSync(set.dir)) {
      throw new Error(`Missing framed screenshot folder: ${set.dir}. Run video/pictures/make.sh store in the website repo first.`);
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
      const info = readPngInfo(file);
      if (info.width !== set.width || info.height !== set.height || info.hasAlpha) {
        throw new Error(
          `Invalid screenshot ${file} (expected ${set.width}x${set.height}, hasAlpha: false; got ${info.width}x${info.height}, hasAlpha: ${info.hasAlpha})`
        );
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
const editableStates = new Set(["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED"]);
let version;
if (targetVersion) {
  const matched = versions.data?.find((v) => v.attributes.versionString === targetVersion);
  if (!matched) {
    throw new Error(`iOS App Store version '${targetVersion}' not found`);
  }
  if (!editableStates.has(matched.attributes.appStoreState)) {
    throw new Error(`iOS App Store version ${targetVersion} is in non-editable state ${matched.attributes.appStoreState}`);
  }
  version = matched;
} else {
  version = versions.data?.find((v) => editableStates.has(v.attributes.appStoreState));
  if (!version) {
    const states = (versions.data || []).map((v) => `${v.attributes.versionString}:${v.attributes.appStoreState}`).join(", ");
    throw new Error(`No editable iOS App Store version found (available: ${states || "none"})`);
  }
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
