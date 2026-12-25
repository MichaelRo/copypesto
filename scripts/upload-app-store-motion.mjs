#!/usr/bin/env node
// SPDX-License-Identifier: MIT
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

import { ascFetch, findApp, findLibrary, listAll, tokenFromEnvironment, uploadChunked } from "./app-store-connect.mjs";
import { isStored, probe, sendVideo, waitUntilProcessed } from "./upload-app-store-previews.mjs";

const root = path.resolve(import.meta.dirname, "..");
const defaultFile = path.join(root, ".build", "app-store", "motion", "header.mp4");

export const MOTION_SPEC = { fileName: "header.mp4", width: 3840, height: 1646, poster: 0, category: "CREATIVE_ASSETS" };

/** Apple's limits for a video in the product page header. It plays muted, so sound in it would be a mistake. */
export function motionProblems(info) {
  const video = info.streams.find((s) => s.codec_type === "video");
  if (!video) return ["it has no picture"];
  const [frames, seconds] = String(video.avg_frame_rate).split("/").map(Number);
  const rate = frames / (seconds || 1);
  const duration = Number(info.format.duration);
  const problems = [];
  if (video.codec_name !== "h264") problems.push(`it is ${video.codec_name}, not h264`);
  if (video.width !== MOTION_SPEC.width || video.height !== MOTION_SPEC.height) {
    problems.push(`it is ${video.width}x${video.height}, not ${MOTION_SPEC.width}x${MOTION_SPEC.height}`);
  }
  if (rate !== 30 && rate !== 60) problems.push(`it runs at ${rate} frames a second, not 30 or 60`);
  if (!(duration >= 5 && duration <= 30)) problems.push(`it is ${duration} s long, not 5 to 30`);
  if (info.streams.some((s) => s.codec_type === "audio")) problems.push("it has sound");
  return problems;
}

export function readMotion(filePath) {
  if (!fs.existsSync(filePath)) {
    throw new Error(`Missing moving header: ${filePath}. Run video/pictures/make.sh motion in the website repo first.`);
  }
  const problems = motionProblems(probe(filePath));
  if (problems.length > 0) throw new Error(`Invalid moving header ${filePath}: ${problems.join("; ")}`);
  const buffer = fs.readFileSync(filePath);
  const digest = crypto.createHash("sha256").update(buffer).digest("hex").slice(0, 8);
  return { ...MOTION_SPEC, buffer, fileSize: buffer.length, referenceName: `Pesto Moving Header ${digest}` };
}

export async function uploadMotion(
  item,
  {
    libraryId,
    token,
    ascFetch: fetchFn,
    uploadChunked: chunkUploader,
    wait = (ms) => new Promise((done) => setTimeout(done, ms)),
    tries = 60,
    log = console.log,
  }
) {
  const library = await listAll(fetchFn, token, `/v1/appAssetLibraries/${libraryId}/videos?limit=200`);
  const stored = library.find((video) => isStored(video, item));
  const id = stored?.id ?? (await sendVideo(item, { libraryId, fetchFn, chunkUploader, token }));
  await waitUntilProcessed(item, id, { fetchFn, token, wait, tries });
  log(`${stored ? "Already in the library" : "Uploaded"}: ${item.fileName} (${item.referenceName})`);
}

async function main() {
  const item = readMotion(defaultFile);
  console.log(`Validated ${item.fileName} (${item.width}x${item.height}, ${item.fileSize} bytes)`);
  if (process.argv.includes("--dry-run")) {
    console.log("Dry run complete (no network requests made).");
    return;
  }
  const token = tokenFromEnvironment();
  if (!token) {
    console.error("Set ASC_KEY_ID, ASC_ISSUER_ID, and ASC_PRIVATE_KEY_PATH (or pass --dry-run).");
    process.exit(2);
  }
  const app = await findApp(ascFetch, token, process.env.ASC_BUNDLE_ID || "net.copypesto.pesto");
  const library = await findLibrary(ascFetch, token, app.id);
  await uploadMotion(item, { libraryId: library.id, token, ascFetch, uploadChunked });
  console.log("Done. Choose it for the product page header in App Store Connect.");
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  await main();
}
