#!/usr/bin/env node
// SPDX-License-Identifier: MIT
import { execFileSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

import {
  ascFetch,
  findApp,
  findEditableLocalization,
  findLibrary,
  listAll,
  tokenFromEnvironment,
  uploadChunked,
} from "./app-store-connect.mjs";

const root = path.resolve(import.meta.dirname, "..");
const defaultDir = path.join(root, ".build", "app-store", "previews");
const MAX_BYTES = 500 * 1000 * 1000;
const READY_STATES = new Set(["UPLOAD_COMPLETE", "PREPARE_FOR_SUBMISSION", "APPROVED", "COMPLETE"]);

export const PREVIEW_SPECS = [
  {
    id: "iphone",
    fileName: "pesto-preview-iphone.mov",
    label: "iPhone preview",
    deviceFamily: "IPHONE",
    screens: ["6.9", "2868x1320"],
    width: 886,
    height: 1920,
    poster: 9,
  },
  {
    id: "ipad",
    fileName: "pesto-preview-ipad.mov",
    label: "iPad preview",
    deviceFamily: "IPAD",
    screens: ["13", "2752x2064"],
    width: 1600,
    height: 1200,
    poster: 9,
  },
];

export function parsePreviewArgs(argv, env = process.env) {
  const args = {
    dir: defaultDir,
    bundleId: env.ASC_BUNDLE_ID || "net.copypesto.pesto",
    locale: env.ASC_LOCALE || "en-US",
    version: env.ASC_VERSION || "",
    dryRun: false,
    help: false,
  };
  const valued = { "--dir": "dir", "--bundle-id": "bundleId", "--locale": "locale", "--version": "version" };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--dry-run") args.dryRun = true;
    else if (arg === "--help" || arg === "-h") args.help = true;
    else if (valued[arg]) {
      const next = argv[++i];
      if (!next || next.startsWith("-")) throw new Error(`Missing value for ${arg}`);
      args[valued[arg]] = arg === "--dir" ? path.resolve(next) : next;
    } else throw new Error(`Unknown argument: ${arg}`);
  }
  return args;
}

export function probe(filePath) {
  return JSON.parse(
    execFileSync("ffprobe", ["-v", "error", "-show_streams", "-show_format", "-of", "json", filePath], {
      encoding: "utf8",
    })
  );
}

/** What App Store Connect refuses in a preview, found before anything is sent. */
export function previewProblems(spec, info) {
  const video = info.streams.find((s) => s.codec_type === "video");
  if (!video) return ["it has no picture"];
  const audio = info.streams.find((s) => s.codec_type === "audio");
  const [frames, seconds] = String(video.avg_frame_rate).split("/").map(Number);
  const rate = frames / (seconds || 1);
  const duration = Number(info.format.duration);
  const problems = [];
  if (video.codec_name !== "prores" || video.profile !== "HQ") {
    problems.push(`it is ${video.codec_name} ${video.profile ?? ""}, not ProRes 422 HQ`);
  }
  if (video.width !== spec.width || video.height !== spec.height) {
    problems.push(`it is ${video.width}x${video.height}, not ${spec.width}x${spec.height}`);
  }
  if (!(rate >= 23 && rate <= 30)) problems.push(`it runs at ${rate} frames a second, not 23 to 30`);
  if (!(duration >= 15 && duration <= 30)) problems.push(`it is ${duration} s long, not 15 to 30`);
  if (!(spec.poster < duration)) problems.push(`its poster at ${spec.poster} s is past its end`);
  if (audio?.codec_name !== "pcm_s16le" || audio.channels !== 2) problems.push("it has no stereo PCM sound");
  if (Number(info.format.size) > MAX_BYTES) problems.push(`it is ${info.format.size} bytes, over 500 MB`);
  return problems;
}

export function collectPreviews(dir, probeFn = probe) {
  return PREVIEW_SPECS.map((spec) => {
    const filePath = path.join(dir, spec.fileName);
    if (!fs.existsSync(filePath)) {
      throw new Error(`Missing preview: ${filePath}. Run video/pictures/make.sh preview in the website repo first.`);
    }
    const problems = previewProblems(spec, probeFn(filePath));
    if (problems.length > 0) throw new Error(`Invalid preview ${filePath}: ${problems.join("; ")}`);
    const buffer = fs.readFileSync(filePath);
    const digest = crypto.createHash("sha256").update(buffer).digest("hex").slice(0, 8);
    return { ...spec, buffer, fileSize: buffer.length, referenceName: `Pesto ${spec.label} ${digest}` };
  });
}

export const timeCode = (seconds) => `00:00:${String(seconds).padStart(2, "0")}:00`;

/**
 * The App Store's name for a device's place, from Apple's list: the names are not fixed. A screen is listed by its
 * inches or, since the end of 2026, by its pixels.
 */
export function placementGroupFor(spec, refData) {
  const { displayClasses = [], placementProfileGroups = [], placementTypes = [], videoSpecs = [] } = refData;
  const displays = new Set(
    displayClasses
      .filter((d) => d.deviceFamily === spec.deviceFamily && d.screenDimensions?.some((s) => spec.screens.includes(s)))
      .map((d) => d.displayClassId)
  );
  const fitting = new Set(
    videoSpecs
      .filter(({ dimensions: d }) => {
        const wide = spec.width >= d.minWidth && spec.width <= d.maxWidth;
        return wide && spec.height >= d.minHeight && spec.height <= d.maxHeight;
      })
      .map((v) => v.specId)
  );
  const taking = new Set(
    (placementTypes.find((t) => t.placementTypeId === "APP_PREVIEW")?.specMappings || [])
      .filter((m) => m.specs.some((id) => fitting.has(id)))
      .map((m) => m.placementGroupId)
  );
  const groups = placementProfileGroups
    .filter((g) => displays.has(g.displayClassId) && taking.has(g.placementProfileGroupId))
    .map((g) => g.placementProfileGroupId);
  if (groups.length !== 1) {
    throw new Error(`Expected one place for the ${spec.label}, found ${groups.length ? groups.join(", ") : "none"}`);
  }
  return groups[0];
}

/** Every place of the device's family, where an earlier preview may still be. */
export function familyGroups(spec, { displayClasses = [], placementProfileGroups = [] }) {
  const displays = new Set(displayClasses.filter((d) => d.deviceFamily === spec.deviceFamily).map((d) => d.displayClassId));
  return new Set(
    placementProfileGroups.filter((g) => displays.has(g.displayClassId)).map((g) => g.placementProfileGroupId)
  );
}

const videoState = (video) => {
  const state = video?.attributes?.state;
  return typeof state === "string" ? state : state?.state;
};

export const isStored = (video, item) =>
  video.attributes?.referenceName === item.referenceName && READY_STATES.has(videoState(video));

export function buildCreateVideoPayload({ libraryId, item }) {
  return {
    data: {
      type: "appAssetLibraryVideos",
      attributes: {
        fileName: item.fileName,
        fileSize: item.fileSize,
        category: item.category ?? "APP_SCREENSHOTS_AND_PREVIEWS",
        previewFrameTimeCode: timeCode(item.poster),
        referenceName: item.referenceName,
      },
      relationships: { assetLibrary: { data: { type: "appAssetLibraries", id: libraryId } } },
    },
  };
}

export function buildPlacementPayload({ videoId, localizationId, group }) {
  return {
    data: {
      type: "appAssetLibraryPlacements",
      attributes: { placementType: "APP_PREVIEW", placementGroup: group },
      relationships: {
        video: { data: { type: "appAssetLibraryVideos", id: videoId } },
        appStoreVersionLocalization: { data: { type: "appStoreVersionLocalizations", id: localizationId } },
      },
    },
  };
}

export async function sendVideo(item, { libraryId, fetchFn, chunkUploader, token }) {
  const created = await fetchFn(token, "/v1/appAssetLibraryVideos", {
    method: "POST",
    body: JSON.stringify(buildCreateVideoPayload({ libraryId, item })),
  });
  const id = created.data.id;
  const operations = created.data.attributes?.uploadOperations || [];
  if (operations.length === 0) throw new Error(`ASC returned no uploadOperations for ${item.fileName}`);
  await chunkUploader(operations, item.buffer);
  await fetchFn(token, `/v1/appAssetLibraryVideos/${id}`, {
    method: "PATCH",
    body: JSON.stringify({ data: { type: "appAssetLibraryVideos", id, attributes: { uploaded: true } } }),
  });
  return id;
}

export async function waitUntilProcessed(item, id, { fetchFn, token, wait, tries }) {
  for (let i = 0; i < tries; i++) {
    const state = videoState((await fetchFn(token, `/v1/appAssetLibraryVideos/${id}`)).data);
    if (state === "FAILED") throw new Error(`App Store Connect could not process ${item.fileName} (video ${id})`);
    if (state !== "UPLOAD_COMPLETE" && READY_STATES.has(state)) return;
    await wait(10_000);
  }
  throw new Error(`${item.fileName} is still being processed (video ${id}). Run this again later to place it.`);
}

/** Each new video is sent and processed before the one it replaces gives up its place. Old videos stay in the library. */
export async function uploadPreviews(
  items,
  {
    libraryId,
    localizationId,
    refData,
    token,
    ascFetch: fetchFn,
    uploadChunked: chunkUploader,
    wait = (ms) => new Promise((done) => setTimeout(done, ms)),
    tries = 60,
    log = console.log,
  }
) {
  const planned = items.map((item) => ({ item, group: placementGroupFor(item, refData), family: familyGroups(item, refData) }));
  const library = await listAll(fetchFn, token, `/v1/appAssetLibraries/${libraryId}/videos?limit=200`);
  for (const { item, group, family } of planned) {
    const stored = library.find((video) => isStored(video, item));
    const videoId = stored?.id ?? (await sendVideo(item, { libraryId, fetchFn, chunkUploader, token }));
    log(`${stored ? "Already in the library" : "Uploaded"}: ${item.fileName} (${item.referenceName})`);
    await waitUntilProcessed(item, videoId, { fetchFn, token, wait, tries });

    const inUse = await listAll(fetchFn, token, `/v1/appAssetLibraryVideos/${videoId}/placements?limit=200`);
    const previews = await listAll(
      fetchFn,
      token,
      `/v1/appStoreVersionLocalizations/${localizationId}/placements?filter[placementType]=APP_PREVIEW&limit=200`
    );
    const placed = previews.filter((p) => family.has(p.attributes.placementGroup));
    const ours = new Set(inUse.map((p) => p.id));
    for (const old of placed.filter((p) => !ours.has(p.id))) {
      await fetchFn(token, `/v1/appAssetLibraryPlacements/${old.id}`, { method: "DELETE" });
      log(`Took the earlier preview out of ${old.attributes.placementGroup}`);
    }
    if (placed.some((p) => ours.has(p.id) && p.attributes.placementGroup === group)) {
      log(`Already placed: ${item.fileName} in ${group}`);
      continue;
    }
    await fetchFn(token, "/v1/appAssetLibraryPlacements", {
      method: "POST",
      body: JSON.stringify(buildPlacementPayload({ videoId, localizationId, group })),
    });
    log(`Placed ${item.fileName} in ${group}`);
  }
}

async function main() {
  const { dir, bundleId, locale, version, dryRun, help } = parsePreviewArgs(process.argv.slice(2));
  if (help) {
    console.log(
      "Usage: node scripts/upload-app-store-previews.mjs [--dir <path>] [--bundle-id <id>] [--locale en-US] [--version <x.y.z>] [--dry-run]"
    );
    return;
  }
  const items = collectPreviews(dir);
  console.log(`Validated ${items.length} preview videos for ${bundleId} (${locale}):`);
  for (const item of items) {
    console.log(`- ${item.fileName} (${item.width}x${item.height}, ${item.fileSize} bytes, poster at ${item.poster} s)`);
  }
  if (dryRun) {
    console.log("Dry run complete (no network requests made).");
    return;
  }
  const token = tokenFromEnvironment();
  if (!token) {
    console.error("Set ASC_KEY_ID, ASC_ISSUER_ID, and ASC_PRIVATE_KEY_PATH (or pass --dry-run).");
    process.exit(2);
  }
  const app = await findApp(ascFetch, token, bundleId);
  const library = await findLibrary(ascFetch, token, app.id);
  const { version: found, localization } = await findEditableLocalization(ascFetch, token, app.id, { locale, version });
  console.log(`Using iOS version ${found.attributes.versionString} (${found.attributes.appStoreState})`);
  const refData = (await ascFetch(token, "/v1/appAssetLibraryRefData?filter[features]=APP_STORE_VERSIONS")).data?.[0]
    ?.attributes;
  if (!refData) throw new Error("App Store Connect sent no list of places");
  await uploadPreviews(items, {
    libraryId: library.id,
    localizationId: localization.id,
    refData,
    token,
    ascFetch,
    uploadChunked,
  });
  console.log("All App Store previews uploaded and placed.");
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  await main();
}
