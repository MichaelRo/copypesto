#!/usr/bin/env node
// SPDX-License-Identifier: MIT
// Sync App Store Connect listing metadata, categories, 4+ age rating, localizations and reviewer notes from
// docs/app-store-ios.md (and docs/app-store-localizations.md, parked: ADR 0001). Only the locales in ASC_LOCALES upload
// (default en-US). `--remove-other-locales` deletes the listing's other localizations from the editable version and app info.
// Requires ASC_KEY_ID, ASC_ISSUER_ID, and ASC_PRIVATE_KEY_PATH (pass --dry-run to validate locally).

import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { allowedLocales, filterLocales, localesToRemove } from "./app-store-locales.mjs";

function readMarketingVersion() {
  try {
    const yml = fs.readFileSync("Pesto.yml", "utf8");
    return yml.match(/MARKETING_VERSION:\s*"?([0-9]+\.[0-9]+(?:\.[0-9]+)?)"?/)?.[1] || "";
  } catch {
    return "";
  }
}

const BUNDLE_ID = process.env.ASC_BUNDLE_ID || "net.copypesto.pesto";
const VERSION_STRING = process.env.ASC_VERSION || readMarketingVersion();
const OVERRIDE_WHATS_NEW = (process.env.ASC_WHATS_NEW || "").trim();
const COPYRIGHT = process.env.ASC_COPYRIGHT || "";
const PRIVACY_URL = "https://copypesto.net/privacy/#ios";
const DRY_RUN = process.argv.includes("--dry-run");
const REMOVE_OTHER_LOCALES = process.argv.includes("--remove-other-locales");
const ALLOWED_LOCALES = allowedLocales(process.env.ASC_LOCALES);

function fail(message) {
  console.error(`error: ${message}`);
  process.exit(1);
}

export function parseEnglishDoc(docPath) {
  const text = fs.readFileSync(docPath, "utf8");
  const name = text.match(/\|\s*Name\s*\|\s*([^|\n]+?)\s*\|/)?.[1]?.trim();
  const subtitle = text.match(/\|\s*Subtitle \(30\)\s*\|\s*([^|\n]+?)\s*\|/)?.[1]?.trim();
  const supportUrl = text.match(/\|\s*Support URL\s*\|\s*`?([^`|\n]+?)`?\s*\|/)?.[1]?.trim();
  const marketingUrl = text.match(/\|\s*Marketing URL\s*\|\s*`?([^`|\n]+?)`?\s*\|/)?.[1]?.trim();
  const promo = text.match(/\*\*Promotional text \(170\):\*\*\s*(.+)/)?.[1]?.trim();
  const keywords = text.match(/\*\*Keywords \(100\):\*\*\s*(.+)/)?.[1]?.trim();
  const descMatch = text.match(/\*\*Description:\*\*\n\n((?:>.*\n)+)/);
  const whatsNewMatch = text.match(/\*\*What's New \(4000\):\*\*\n\n((?:>.*\n?)+)/);
  const notesMatch = text.match(/## Notes for the reviewer\n\n((?:>.*\n?)+)/);

  if (!name || !subtitle || !supportUrl || !marketingUrl || !promo || !keywords || !descMatch || !notesMatch) {
    fail(`Could not parse all required fields from ${docPath}`);
  }
  const stripQuote = block =>
    block.split("\n").map(line => line.replace(/^>\s?/, "")).join("\n").trim();

  return {
    locale: "en-US",
    name,
    subtitle,
    supportUrl,
    marketingUrl,
    promo,
    keywords,
    description: stripQuote(descMatch[1]).replace(/`\.pestobackup`/g, ".pestobackup"),
    whatsNew: whatsNewMatch ? stripQuote(whatsNewMatch[1]) : "",
    reviewNotes: stripQuote(notesMatch[1]).replace(/\*\*([^*]+)\*\*/g, "$1").replace(/`([^`]+)`/g, "$1")
  };
}

function parseLocalizationsDoc(docPath, supportUrl, marketingUrl) {
  const text = fs.readFileSync(docPath, "utf8");
  const sections = text.split(/\n---\n/).slice(1);
  const locales = {};
  for (const section of sections) {
    const header = section.match(/## [^\n]+\(`([^`]+)`\)/);
    if (!header) continue;
    const code = header[1].trim();
    const name = section.match(/- \*\*Name \(30\):\*\*\s*(.+)/)?.[1]?.trim();
    const subtitle = section.match(/- \*\*Subtitle \(30\):\*\*\s*(.+)/)?.[1]?.trim();
    const promo = section.match(/- \*\*Promotional text \(170\):\*\*\s*(.+)/)?.[1]?.trim();
    const keywords = section.match(/- \*\*Keywords \(100\):\*\*\s*(.+)/)?.[1]?.trim();
    const descMatch = section.match(/- \*\*Description:\*\*\n((?:>.*\n?)+)/);
    const whatsNewMatch = section.match(/- \*\*What's New \(4000\):\*\*\n((?:>.*\n?)+)/);
    if (!name || !subtitle || !promo || !keywords || !descMatch) {
      fail(`Incomplete localization section for ${code} in ${docPath}`);
    }
    const stripQuote = block => block.split("\n").map(l => l.replace(/^>\s?/, "")).join("\n").trim();
    locales[code] = {
      locale: code,
      name,
      subtitle,
      promo,
      keywords,
      description: stripQuote(descMatch[1]),
      whatsNew: whatsNewMatch ? stripQuote(whatsNewMatch[1]) : "",
      supportUrl,
      marketingUrl
    };
  }
  return locales;
}

export function validateAll(en, localized, onFail = fail) {
  const all = { "en-US": en, ...localized };
  for (const [code, item] of Object.entries(all)) {
    if (item.name.length > 30) onFail(`${code} name exceeds 30 chars (${item.name.length}): ${item.name}`);
    if (item.subtitle.length > 30) onFail(`${code} subtitle exceeds 30 chars (${item.subtitle.length}): ${item.subtitle}`);
    if (item.promo.length > 170) onFail(`${code} promo exceeds 170 chars (${item.promo.length})`);
    if (item.description.length > 4000) onFail(`${code} description exceeds 4000 chars (${item.description.length})`);
    if (item.keywords.length > 100) onFail(`${code} keywords exceeds 100 chars (${item.keywords.length})`);
    if (item.whatsNew && item.whatsNew.length > 4000) {
      onFail(`${code} whatsNew exceeds 4000 chars (${item.whatsNew.length})`);
    }
  }
  if (en.reviewNotes.length > 4000) onFail(`Review notes exceed 4000 chars (${en.reviewNotes.length})`);
  const emDashFields = ["name", "subtitle", "promo", "description", "keywords", "whatsNew"].filter(
    f => (en[f] || "").includes("—")
  );
  if (emDashFields.length > 0) {
    onFail(`en-US fields contain em-dash (—): ${emDashFields.join(", ")}`);
  }
  if (en.whatsNew) {
    const strippedWhatsNew = en.whatsNew.replace(/`[^`]*`/g, "");
    if (strippedWhatsNew.includes("!")) {
      onFail("en-US whatsNew contains exclamation mark (!); keep Pesto's calm voice");
    }
    const firstLine = en.whatsNew
      .split("\n")
      .map(line => line.trim())
      .find(Boolean);
    const stock = en.whatsNew.replaceAll("’", "'").match(
      /\b(?:seamless|effortless|powerful|blazing|supercharge|magical|revolutionary|best-in-class|military-grade|game-chang|cutting-edge|next-level|robust|elevate|empower|unleash|delve|streamline|leverag|like never before|we're (?:excited|thrilled)|whether you're|say goodbye to|quality-of-life|various (?:fixes|improvements))/gi
    );
    if (stock) onFail(`en-US whatsNew has stock phrases (${stock.join(", ")}); name what changed instead`);
    if (strippedWhatsNew.includes("?")) onFail("en-US whatsNew asks a question; say it plainly");
    const bullets = en.whatsNew.split("\n").filter(line => /^\s*[•*-]\s/.test(line)).length;
    if (en.whatsNew.length > 1000 || bullets > 8) {
      onFail(
        `en-US whatsNew is too long to read (${en.whatsNew.length} characters, ${bullets} bullets); ` +
          "keep it to 1000 characters and 8 bullets (docs/copy-guide.md)"
      );
    }
    if (firstLine && /^[•*-]\s/.test(firstLine)) {
      onFail("en-US whatsNew must open with a short prose sentence before bullets");
    }
  }
  const titleWords = new Set(
    `${en.name} ${en.subtitle}`.toLowerCase().split(/[^a-z0-9]+/).filter(Boolean)
  );
  const keywordTokens = en.keywords.split(",").map(k => k.trim().toLowerCase()).filter(Boolean);
  const dupes = keywordTokens.filter(k => titleWords.has(k));
  if (dupes.length > 0) {
    onFail(`en-US keywords duplicate Name/Subtitle terms: ${dupes.join(", ")}`);
  }
  return all;
}

function base64url(input) {
  return Buffer.from(input).toString("base64").replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function makeJWT(keyId, issuerId, privateKey) {
  const now = Math.floor(Date.now() / 1000);
  const header = base64url(JSON.stringify({ alg: "ES256", kid: keyId, typ: "JWT" }));
  const payload = base64url(JSON.stringify({ iss: issuerId, iat: now, exp: now + 600, aud: "appstoreconnect-v1" }));
  const signature = crypto.sign("sha256", Buffer.from(`${header}.${payload}`), {
    key: privateKey,
    dsaEncoding: "ieee-p1363"
  });
  return `${header}.${payload}.${base64url(signature)}`;
}

async function asc(method, apiPath, token, body) {
  const res = await fetch(`https://api.appstoreconnect.apple.com${apiPath}`, {
    method,
    headers: {
      Authorization: `Bearer ${token}`,
      ...(body ? { "Content-Type": "application/json" } : {})
    },
    body: body ? JSON.stringify(body) : undefined
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`${method} ${apiPath} -> HTTP ${res.status}: ${text}`);
  return text ? JSON.parse(text) : null;
}

export function hasReleasedVersion(versionsData = []) {
  return versionsData.some(v => v.attributes?.appStoreState === "READY_FOR_SALE");
}

export function buildVersionLocalizationAttributes(item, { isUpdate = false, overrideWhatsNew = "" } = {}) {
  const verAttrs = {
    promotionalText: item.promo,
    description: item.description,
    keywords: item.keywords,
    supportUrl: item.supportUrl,
    marketingUrl: item.marketingUrl
  };
  if (isUpdate) {
    const resolved = (overrideWhatsNew || item.whatsNew || "").trim();
    if (resolved) {
      verAttrs.whatsNew = resolved;
    }
  }
  return verAttrs;
}

const EDITABLE_STATES = new Set(["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED"]);

function selectEditableAppInfo(infos) {
  const appInfoState = i => i.attributes?.appStoreState || i.attributes?.state;
  return (
    infos.data?.find(i => EDITABLE_STATES.has(appInfoState(i))) ||
    infos.data?.find(i => appInfoState(i) !== "READY_FOR_SALE") ||
    infos.data?.[0]
  );
}

async function removeOtherLocales(app, editable, token) {
  const infos = await asc("GET", `/v1/apps/${app.id}/appInfos`, token);
  const appInfo = selectEditableAppInfo(infos);
  if (!appInfo) fail("No app info found.");
  const infoLocs = await asc("GET", `/v1/appInfos/${appInfo.id}/appInfoLocalizations?limit=50`, token);
  const infoTargets = localesToRemove(
    infoLocs.data.map(x => ({ locale: x.attributes.locale, id: x.id })),
    ALLOWED_LOCALES
  ).map(x => ({ ...x, path: `/v1/appInfoLocalizations/${x.id}`, kind: "app info" }));
  console.log(`Keeping ${ALLOWED_LOCALES.join(", ")} on version ${editable.attributes.versionString}.`);
  for (const target of infoTargets) {
    console.log(`${DRY_RUN ? "Would delete" : "Deleting"} ${target.kind} localization ${target.locale} (${target.id})`);
    if (!DRY_RUN) await asc("DELETE", target.path, token);
  }
  const verLocs = await asc(
    "GET",
    `/v1/appStoreVersions/${editable.id}/appStoreVersionLocalizations?limit=50`,
    token
  );
  const verTargets = localesToRemove(
    verLocs.data.map(x => ({ locale: x.attributes.locale, id: x.id })),
    ALLOWED_LOCALES
  ).map(x => ({ ...x, path: `/v1/appStoreVersionLocalizations/${x.id}`, kind: "version" }));
  if (infoTargets.length === 0 && verTargets.length === 0) {
    console.log("No other localizations to remove.");
    return;
  }
  for (const target of verTargets) {
    console.log(`${DRY_RUN ? "Would delete" : "Deleting"} ${target.kind} localization ${target.locale} (${target.id})`);
    if (!DRY_RUN) await asc("DELETE", target.path, token);
  }
  if (DRY_RUN) console.log("Dry run complete (nothing deleted).");
}

export async function resolveReviewDetailId(editable, versionsIncluded, fetchReviewDetail) {
  const detailId = editable.relationships?.appStoreReviewDetail?.data?.id;
  if (detailId) {
    const existing = versionsIncluded?.find(x => x.type === "appStoreReviewDetails" && x.id === detailId);
    if (existing) return existing.id;
  }
  const fetched = await fetchReviewDetail(editable.id);
  return fetched?.id ?? null;
}

async function main() {
  const root = process.cwd();
  const en = parseEnglishDoc(path.join(root, "docs/app-store-ios.md"));
  const localized = parseLocalizationsDoc(
    path.join(root, "docs/app-store-localizations.md"),
    en.supportUrl,
    en.marketingUrl
  );
  const allLocales = filterLocales(validateAll(en, localized), ALLOWED_LOCALES);
  if (!allLocales["en-US"] && ALLOWED_LOCALES.includes("en-US")) fail("en-US is missing from the listing.");
  const codes = Object.keys(allLocales);
  if (OVERRIDE_WHATS_NEW && OVERRIDE_WHATS_NEW.length > 4000) {
    fail(`ASC_WHATS_NEW exceeds 4000 chars (${OVERRIDE_WHATS_NEW.length}).`);
  }
  console.log(`Validated ${codes.length} App Store localizations (${codes.join(", ")})`);
  console.log(`Validated reviewer notes (${en.reviewNotes.length}/4000 chars)`);
  if (OVERRIDE_WHATS_NEW || en.whatsNew) {
    const activeWhatsNew = OVERRIDE_WHATS_NEW || en.whatsNew;
    console.log(`Validated What's New (${activeWhatsNew.length}/4000 chars)`);
  }

  if (DRY_RUN && !REMOVE_OTHER_LOCALES) {
    console.log("Dry run complete (no network requests made).");
    return;
  }

  const keyId = process.env.ASC_KEY_ID;
  const issuerId = process.env.ASC_ISSUER_ID;
  const keyPath = process.env.ASC_PRIVATE_KEY_PATH;
  if (!keyId || !issuerId || !keyPath) {
    fail(
      REMOVE_OTHER_LOCALES
        ? "Set ASC_KEY_ID, ASC_ISSUER_ID, and ASC_PRIVATE_KEY_PATH: listing what to remove reads App Store Connect."
        : "Set ASC_KEY_ID, ASC_ISSUER_ID, and ASC_PRIVATE_KEY_PATH (or pass --dry-run)."
    );
  }
  const token = makeJWT(keyId, issuerId, fs.readFileSync(keyPath, "utf8"));

  const apps = await asc("GET", `/v1/apps?filter[bundleId]=${encodeURIComponent(BUNDLE_ID)}`, token);
  const app = apps.data?.[0];
  if (!app) fail(`No App Store Connect app found for ${BUNDLE_ID}`);

  if (!REMOVE_OTHER_LOCALES) {
    await asc("PATCH", `/v1/apps/${app.id}`, token, {
      data: { type: "apps", id: app.id, attributes: { contentRightsDeclaration: "DOES_NOT_USE_THIRD_PARTY_CONTENT" } }
    });
  }

  const versions = await asc(
    "GET",
    `/v1/apps/${app.id}/appStoreVersions?filter[platform]=IOS&include=appStoreReviewDetail&limit=20`,
    token
  );
  const editableStates = EDITABLE_STATES;
  let editable;
  if (VERSION_STRING) {
    const matched = versions.data?.find(v => v.attributes.versionString === VERSION_STRING);
    if (matched) {
      if (!editableStates.has(matched.attributes.appStoreState)) {
        fail(`iOS App Store version ${VERSION_STRING} is in non-editable state ${matched.attributes.appStoreState}.`);
      }
      editable = matched;
    } else {
      const existingEditable = versions.data?.find(v => editableStates.has(v.attributes.appStoreState));
      if (existingEditable) {
        editable = existingEditable;
      } else if (REMOVE_OTHER_LOCALES) {
        fail(`iOS App Store version ${VERSION_STRING} not found.`);
      } else {
        const created = await asc("POST", "/v1/appStoreVersions", token, {
          data: {
            type: "appStoreVersions",
            attributes: {
              platform: "IOS",
              versionString: VERSION_STRING,
              ...(COPYRIGHT ? { copyright: COPYRIGHT } : {})
            },
            relationships: {
              app: { data: { type: "apps", id: app.id } }
            }
          }
        });
        editable = created.data;
        console.log(`Created iOS App Store version ${VERSION_STRING} (${editable.id})`);
      }
    }
  } else {
    editable = versions.data?.find(v => editableStates.has(v.attributes.appStoreState));
    if (!editable) {
      const states = (versions.data || []).map(v => `${v.attributes.versionString}:${v.attributes.appStoreState}`).join(", ");
      fail(`No editable iOS App Store version found (available: ${states || "none"}).`);
    }
  }

  if (REMOVE_OTHER_LOCALES) {
    await removeOtherLocales(app, editable, token);
    return;
  }

  const versionAttrs = {};
  if (VERSION_STRING && VERSION_STRING !== editable.attributes.versionString) {
    versionAttrs.versionString = VERSION_STRING;
  }
  if (COPYRIGHT) versionAttrs.copyright = COPYRIGHT;
  if (Object.keys(versionAttrs).length > 0) {
    await asc("PATCH", `/v1/appStoreVersions/${editable.id}`, token, {
      data: { type: "appStoreVersions", id: editable.id, attributes: versionAttrs }
    });
  }

  const infos = await asc("GET", `/v1/apps/${app.id}/appInfos`, token);
  const appInfo = selectEditableAppInfo(infos);
  await asc("PATCH", `/v1/appInfos/${appInfo.id}`, token, {
    data: {
      type: "appInfos",
      id: appInfo.id,
      relationships: {
        primaryCategory: { data: { type: "appCategories", id: "PRODUCTIVITY" } },
        secondaryCategory: { data: { type: "appCategories", id: "UTILITIES" } }
      }
    }
  });

  const age = await asc("GET", `/v1/appInfos/${appInfo.id}/ageRatingDeclaration`, token);
  const noneKeys = [
    "alcoholTobaccoOrDrugUseOrReferences", "contests", "gamblingSimulated", "gunsOrOtherWeapons",
    "horrorOrFearThemes", "matureOrSuggestiveThemes", "medicalOrTreatmentInformation", "profanityOrCrudeHumor",
    "sexualContentGraphicAndNudity", "sexualContentOrNudity", "violenceCartoonOrFantasy",
    "violenceRealistic", "violenceRealisticProlongedGraphicOrSadistic"
  ];
  const falseKeys = [
    "advertising", "ageAssurance", "gambling", "healthOrWellnessTopics", "lootBox", "messagingAndChat",
    "parentalControls", "unrestrictedWebAccess", "userGeneratedContent", "sharedLocation",
    "datingAndRelationships", "socialMedia", "socialMediaAgeRestricted"
  ];
  const ageAttrs = {};
  for (const key of noneKeys) if (key in age.data.attributes) ageAttrs[key] = "NONE";
  for (const key of falseKeys) if (key in age.data.attributes) ageAttrs[key] = false;
  await asc("PATCH", `/v1/ageRatingDeclarations/${age.data.id}`, token, {
    data: { type: "ageRatingDeclarations", id: age.data.id, attributes: ageAttrs }
  });

  const existingInfoLocs = await asc("GET", `/v1/appInfos/${appInfo.id}/appInfoLocalizations?limit=50`, token);
  const infoByLoc = Object.fromEntries(existingInfoLocs.data.map(x => [x.attributes.locale, x.id]));
  const existingVerLocs = await asc(
    "GET",
    `/v1/appStoreVersions/${editable.id}/appStoreVersionLocalizations?limit=50`,
    token
  );
  const verByLoc = Object.fromEntries(existingVerLocs.data.map(x => [x.attributes.locale, x.id]));

  const isUpdate = hasReleasedVersion(versions.data || []);
  if (isUpdate && ALLOWED_LOCALES.includes("en-US") && !(OVERRIDE_WHATS_NEW || en.whatsNew || "").trim()) {
    fail("Updating an existing App Store app requires What's New text (set **What's New (4000):** or ASC_WHATS_NEW).");
  }

  for (const [locale, item] of Object.entries(allLocales)) {
    const infoAttrs = { name: item.name, subtitle: item.subtitle, privacyPolicyUrl: PRIVACY_URL };
    try {
      if (infoByLoc[locale]) {
        await asc("PATCH", `/v1/appInfoLocalizations/${infoByLoc[locale]}`, token, {
          data: { type: "appInfoLocalizations", id: infoByLoc[locale], attributes: infoAttrs }
        });
      } else {
        await asc("POST", "/v1/appInfoLocalizations", token, {
          data: {
            type: "appInfoLocalizations",
            attributes: { locale, ...infoAttrs },
            relationships: { appInfo: { data: { type: "appInfos", id: appInfo.id } } }
          }
        });
      }
    } catch (err) {
      if (String(err.message).includes("409") && locale !== "en-US") {
        const fallback = { ...infoAttrs, name: en.name };
        if (infoByLoc[locale]) {
          await asc("PATCH", `/v1/appInfoLocalizations/${infoByLoc[locale]}`, token, {
            data: { type: "appInfoLocalizations", id: infoByLoc[locale], attributes: fallback }
          });
        } else {
          await asc("POST", "/v1/appInfoLocalizations", token, {
            data: {
              type: "appInfoLocalizations",
              attributes: { locale, ...fallback },
              relationships: { appInfo: { data: { type: "appInfos", id: appInfo.id } } }
            }
          });
        }
      } else {
        throw err;
      }
    }

    const verAttrs = buildVersionLocalizationAttributes(item, {
      isUpdate,
      overrideWhatsNew: locale === "en-US" ? OVERRIDE_WHATS_NEW : ""
    });
    if (verByLoc[locale]) {
      await asc("PATCH", `/v1/appStoreVersionLocalizations/${verByLoc[locale]}`, token, {
        data: { type: "appStoreVersionLocalizations", id: verByLoc[locale], attributes: verAttrs }
      });
    } else {
      await asc("POST", "/v1/appStoreVersionLocalizations", token, {
        data: {
          type: "appStoreVersionLocalizations",
          attributes: { locale, ...verAttrs },
          relationships: { appStoreVersion: { data: { type: "appStoreVersions", id: editable.id } } }
        }
      });
    }
    console.log(`Synced ${locale}`);
  }

  const existingDetailId = await resolveReviewDetailId(editable, versions.included, async versionId => {
    try {
      const res = await asc("GET", `/v1/appStoreVersions/${versionId}/appStoreReviewDetail`, token);
      return res.data ?? null;
    } catch (err) {
      if (String(err?.message ?? "").includes("HTTP 404")) return null;
      throw err;
    }
  });
  if (existingDetailId) {
    await asc("PATCH", `/v1/appStoreReviewDetails/${existingDetailId}`, token, {
      data: {
        type: "appStoreReviewDetails",
        id: existingDetailId,
        attributes: { demoAccountRequired: false, notes: en.reviewNotes }
      }
    });
  } else {
    await asc("POST", "/v1/appStoreReviewDetails", token, {
      data: {
        type: "appStoreReviewDetails",
        attributes: { demoAccountRequired: false, notes: en.reviewNotes },
        relationships: { appStoreVersion: { data: { type: "appStoreVersions", id: editable.id } } }
      }
    });
  }
  console.log("All App Store Connect metadata synced.");
}

if (import.meta.url === `file://${process.argv[1]}`) {
  main().catch(err => {
    console.error(err);
    process.exit(1);
  });
}
