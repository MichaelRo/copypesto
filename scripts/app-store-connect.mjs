// SPDX-License-Identifier: MIT
import crypto from "node:crypto";
import fs from "node:fs";

const EDITABLE_STATES = new Set(["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED"]);

export function makeJwt({ keyId, issuerId, privateKeyPem }) {
  const now = Math.floor(Date.now() / 1000);
  const b64url = (obj) => Buffer.from(JSON.stringify(obj)).toString("base64url");
  const header = b64url({ alg: "ES256", kid: keyId, typ: "JWT" });
  const payload = b64url({ iss: issuerId, iat: now, exp: now + 15 * 60, aud: "appstoreconnect-v1" });
  const signingInput = `${header}.${payload}`;
  const sig = crypto.sign("sha256", Buffer.from(signingInput), { key: privateKeyPem, dsaEncoding: "ieee-p1363" });
  return `${signingInput}.${sig.toString("base64url")}`;
}

/** The token from the environment, or undefined when a variable is missing. */
export function tokenFromEnvironment(env = process.env) {
  const { ASC_KEY_ID: keyId, ASC_ISSUER_ID: issuerId, ASC_PRIVATE_KEY_PATH: keyPath } = env;
  if (!keyId || !issuerId || !keyPath) return undefined;
  return makeJwt({ keyId, issuerId, privateKeyPem: fs.readFileSync(keyPath, "utf8") });
}

export async function ascFetch(token, urlPath, init = {}) {
  const url = urlPath.startsWith("https://") ? urlPath : `https://api.appstoreconnect.apple.com${urlPath}`;
  const res = await fetch(url, {
    ...init,
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json", ...(init.headers || {}) },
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

export async function uploadChunked(uploadOperations, fileBuffer) {
  for (const op of uploadOperations) {
    const headers = Object.fromEntries((op.requestHeaders || []).map((h) => [h.name, h.value]));
    const res = await fetch(op.url, {
      method: op.method || "PUT",
      headers,
      body: fileBuffer.subarray(op.offset, op.offset + op.length),
    });
    if (!res.ok) throw new Error(`Upload chunk failed (${res.status}): ${await res.text()}`);
  }
}

export async function listAll(fetchFn, token, firstUrl) {
  const all = [];
  for (let url = firstUrl; url; ) {
    const page = await fetchFn(token, url);
    if (Array.isArray(page?.data)) all.push(...page.data);
    url = page?.links?.next || null;
  }
  return all;
}

export async function findApp(fetchFn, token, bundleId) {
  const app = (await fetchFn(token, `/v1/apps?filter[bundleId]=${encodeURIComponent(bundleId)}`)).data?.[0];
  if (!app) throw new Error(`App not found for bundleId ${bundleId}`);
  return app;
}

export async function findLibrary(fetchFn, token, appId) {
  const library = (await fetchFn(token, `/v1/apps/${appId}/assetLibrary`)).data;
  if (!library?.id) throw new Error(`App Asset Library not found for app ${appId}`);
  return library;
}

/** The localization of the iOS version that can still be changed. */
export async function findEditableLocalization(fetchFn, token, appId, { locale, version: wanted = "" }) {
  const versions =
    (await fetchFn(token, `/v1/apps/${appId}/appStoreVersions?filter[platform]=IOS&limit=20`)).data || [];
  const states = versions.map((v) => `${v.attributes.versionString}:${v.attributes.appStoreState}`).join(", ");
  const version = versions.find(
    (v) => EDITABLE_STATES.has(v.attributes.appStoreState) && (!wanted || v.attributes.versionString === wanted)
  );
  if (!version) {
    throw new Error(`No editable iOS App Store version${wanted ? ` ${wanted}` : ""} (available: ${states || "none"})`);
  }
  const localizations =
    (await fetchFn(token, `/v1/appStoreVersions/${version.id}/appStoreVersionLocalizations?limit=50`)).data || [];
  const localization = localizations.find((l) => l.attributes.locale === locale);
  if (!localization) {
    throw new Error(`Localization '${locale}' not found on version ${version.attributes.versionString}`);
  }
  return { version, localization };
}
