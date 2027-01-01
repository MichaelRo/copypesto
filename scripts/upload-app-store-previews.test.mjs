// SPDX-License-Identifier: MIT
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";

import {
  PREVIEW_SPECS,
  collectPreviews,
  parsePreviewArgs,
  placementGroupFor,
  previewProblems,
  timeCode,
  uploadPreviews,
} from "./upload-app-store-previews.mjs";

const [iphone, ipad] = PREVIEW_SPECS;

const info = (spec, video = {}, format = {}) => ({
  streams: [
    { codec_type: "video", codec_name: "prores", profile: "HQ", width: spec.width, height: spec.height, avg_frame_rate: "30/1", ...video },
    { codec_type: "audio", codec_name: "pcm_s16le", channels: 2 },
  ],
  format: { duration: "24.000", size: "32000000", ...format },
});

const dimensions = (w, h) => ({ minWidth: w, maxWidth: w, minHeight: h, maxHeight: h });
const refData = {
  displayClasses: [
    { displayClassId: "PHONE_LARGE", deviceFamily: "IPHONE", screenDimensions: ["6.9"] },
    { displayClassId: "PHONE_SMALL", deviceFamily: "IPHONE", screenDimensions: ["6.1"] },
    { displayClassId: "PAD_LARGE", deviceFamily: "IPAD", screenDimensions: ["13"] },
  ],
  placementProfileGroups: [
    { placementProfileGroupId: "G_PHONE", displayClassId: "PHONE_LARGE" },
    { placementProfileGroupId: "G_MESSAGES", displayClassId: "PHONE_LARGE" },
    { placementProfileGroupId: "G_SMALL", displayClassId: "PHONE_SMALL" },
    { placementProfileGroupId: "G_PAD", displayClassId: "PAD_LARGE" },
  ],
  videoSpecs: [
    { specId: "tall", dimensions: dimensions(886, 1920) },
    { specId: "wide", dimensions: dimensions(1600, 1200) },
  ],
  placementTypes: [
    { placementTypeId: "APP_SCREENSHOT", specMappings: [{ placementGroupId: "G_MESSAGES", specs: ["tall"] }] },
    {
      placementTypeId: "APP_PREVIEW",
      specMappings: [
        { placementGroupId: "G_PHONE", specs: ["tall"] },
        { placementGroupId: "G_SMALL", specs: ["tall"] },
        { placementGroupId: "G_PAD", specs: ["wide"] },
      ],
    },
  ],
};

const item = (spec) => ({ ...spec, buffer: Buffer.from("film"), fileSize: 4, referenceName: `Pesto ${spec.label} abc` });

/** App Store Connect, as far as a preview needs it. */
function store({ videos = [], placements = [], states = ["PREPARE_FOR_SUBMISSION"] } = {}) {
  const calls = [];
  let next = 1;
  const left = [...states];
  return {
    calls,
    placements,
    ascFetch: async (_token, url, init = {}) => {
      const method = init.method || "GET";
      const body = init.body && JSON.parse(init.body).data;
      if (method !== "GET") calls.push(`${method} ${url}`);
      if (url.includes("/videos?")) return { data: videos };
      if (method === "POST" && url === "/v1/appAssetLibraryVideos") {
        calls.push(`poster ${body.attributes.previewFrameTimeCode}`);
        return { data: { id: `v${next++}`, attributes: { uploadOperations: [{ url: "https://up", offset: 0, length: 4 }] } } };
      }
      if (method === "PATCH") return { data: {} };
      if (method === "POST") {
        placements.push({ id: `p${next++}`, video: body.relationships.video.data.id, group: body.attributes.placementGroup });
        return { data: {} };
      }
      if (method === "DELETE") {
        placements.splice(placements.findIndex((p) => url.endsWith(`/${p.id}`)), 1);
        return null;
      }
      const video = url.match(/appAssetLibraryVideos\/(\w+)\/placements/)?.[1];
      if (video) return { data: placements.filter((p) => p.video === video) };
      if (url.includes("/placements?")) {
        return { data: placements.map((p) => ({ ...p, attributes: { placementGroup: p.group } })) };
      }
      return { data: { attributes: { state: left.length > 1 ? left.shift() : left[0] } } };
    },
  };
}

const run = (items, asc, extra = {}) =>
  uploadPreviews(items, {
    libraryId: "lib",
    localizationId: "loc",
    refData,
    token: "t",
    ascFetch: asc.ascFetch,
    uploadChunked: async () => {},
    wait: async () => {},
    log: () => {},
    ...extra,
  });

test("parsePreviewArgs reads the flags and refuses unknown or empty ones", () => {
  assert.throws(() => parsePreviewArgs(["--dir"], {}), /Missing value for --dir/);
  assert.throws(() => parsePreviewArgs(["--bogus"], {}), /Unknown argument/);
  const parsed = parsePreviewArgs(["--dry-run", "--version", "1.14.0"], { ASC_LOCALE: "de-DE" });
  assert.deepEqual([parsed.dryRun, parsed.version, parsed.locale], [true, "1.14.0", "de-DE"]);
});

test("previewProblems names what App Store Connect would refuse", () => {
  assert.deepEqual(previewProblems(iphone, info(iphone)), []);
  assert.deepEqual(previewProblems(ipad, info(ipad)), []);
  assert.match(previewProblems(iphone, info(ipad)).join(), /1600x1200, not 886x1920/);
  assert.match(previewProblems(iphone, info(iphone, { avg_frame_rate: "60/1" })).join(), /60 frames/);
  assert.match(previewProblems(iphone, info(iphone, { codec_name: "hevc" })).join(), /hevc/);
  assert.match(previewProblems(iphone, info(iphone, {}, { duration: "31" })).join(), /31 s long/);
  assert.match(previewProblems(iphone, info(iphone, {}, { size: "500000001" })).join(), /over 500 MB/);
  const silent = info(iphone);
  silent.streams.pop();
  assert.match(previewProblems(iphone, silent).join(), /no stereo PCM/);
});

test("collectPreviews needs both files and names each after its content", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "pesto-previews-"));
  try {
    const probe = (file) => info(file.includes("ipad") ? ipad : iphone);
    assert.throws(() => collectPreviews(dir, probe), /Missing preview/);
    for (const spec of PREVIEW_SPECS) fs.writeFileSync(path.join(dir, spec.fileName), spec.id);
    const before = collectPreviews(dir, probe).map((i) => i.referenceName);
    fs.writeFileSync(path.join(dir, iphone.fileName), "a new cut");
    const after = collectPreviews(dir, probe).map((i) => i.referenceName);
    assert.notEqual(before[0], after[0]);
    assert.equal(before[1], after[1]);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test("timeCode writes a poster's second as Apple does", () => assert.equal(timeCode(9), "00:00:09:00"));

test("placementGroupFor finds the device's place and never guesses one", () => {
  assert.equal(placementGroupFor(iphone, refData), "G_PHONE");
  assert.equal(placementGroupFor(ipad, refData), "G_PAD");
  assert.throws(() => placementGroupFor(ipad, { ...refData, videoSpecs: [] }), /found none/);
});

test("placementGroupFor reads screens listed in pixels, where two iPads share a size", () => {
  const displayClasses = [
    { displayClassId: "PHONE_LARGE", deviceFamily: "IPHONE", screenDimensions: ["2736x1260", "2796x1290", "2868x1320"] },
    { displayClassId: "PHONE_SMALL", deviceFamily: "IPHONE", screenDimensions: ["2556x1179", "2622x1206"] },
    { displayClassId: "PAD_LARGE", deviceFamily: "IPAD", screenDimensions: ["2732x2048", "2752x2064"] },
    { displayClassId: "PAD_OLD", deviceFamily: "IPAD", screenDimensions: ["2732x2048"] },
  ];
  assert.equal(placementGroupFor(iphone, { ...refData, displayClasses }), "G_PHONE");
  assert.equal(placementGroupFor(ipad, { ...refData, displayClasses }), "G_PAD");
});

test("uploadPreviews takes an earlier preview out of the device's other places, and leaves the other device's", async () => {
  const asc = store({
    placements: [
      { id: "small", video: "v-old", group: "G_SMALL" },
      { id: "pad", video: "v-pad", group: "G_PAD" },
    ],
  });
  await run([item(iphone)], asc);
  assert.deepEqual(asc.placements.map((p) => p.group), ["G_PAD", "G_PHONE"]);
});

test("uploadPreviews sends, commits, and places both videos", async () => {
  const asc = store({ states: ["UPLOAD_COMPLETE", "PREPARE_FOR_SUBMISSION"] });
  await run([item(iphone), item(ipad)], asc);
  assert.deepEqual(asc.placements.map((p) => p.group), ["G_PHONE", "G_PAD"]);
  assert.equal(asc.calls.filter((c) => c === "poster 00:00:09:00").length, 2);
});

test("uploadPreviews replaces the earlier preview only once the new one is processed", async () => {
  const old = { id: "old", video: "v-old", group: "G_PHONE" };
  const done = store({ placements: [{ ...old }] });
  await run([item(iphone)], done);
  assert.deepEqual(done.placements.map((p) => p.video), ["v1"]);

  for (const state of ["FAILED", "UPLOAD_COMPLETE"]) {
    const stuck = store({ placements: [{ ...old }], states: [state] });
    await assert.rejects(run([item(iphone)], stuck, { tries: 2 }), /could not process|still being processed/);
    assert.deepEqual(stuck.placements, [old]);
  }
});

test("uploadPreviews run twice changes nothing the second time", async () => {
  const videos = [{ id: "v9", attributes: { referenceName: item(iphone).referenceName, state: "PREPARE_FOR_SUBMISSION" } }];
  const asc = store({ videos, placements: [{ id: "p9", video: "v9", group: "G_PHONE" }] });
  await run([item(iphone)], asc);
  assert.deepEqual(asc.calls, []);
});

test("uploadPreviews changes nothing when a device has no place", async () => {
  const asc = store();
  await assert.rejects(run([item(iphone), item(ipad)], asc, { refData: { ...refData, displayClasses: refData.displayClasses.slice(0, 2) } }));
  assert.deepEqual(asc.calls, []);
});
