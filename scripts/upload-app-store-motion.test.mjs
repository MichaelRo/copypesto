// SPDX-License-Identifier: MIT
import test from "node:test";
import assert from "node:assert/strict";

import { MOTION_SPEC, motionProblems, uploadMotion } from "./upload-app-store-motion.mjs";

const info = (video = {}, format = {}, more = []) => ({
  streams: [{ codec_type: "video", codec_name: "h264", width: 3840, height: 1646, avg_frame_rate: "30/1", ...video }, ...more],
  format: { duration: "8.0", size: "20000000", ...format },
});

test("a moving header that Apple takes has no problems, and each limit is checked", () => {
  assert.deepEqual(motionProblems(info()), []);
  assert.deepEqual(motionProblems(info({ avg_frame_rate: "60/1" })), []);
  assert.match(motionProblems(info({ width: 1920 }))[0], /1920x1646/);
  assert.match(motionProblems(info({ codec_name: "av1" }))[0], /av1/);
  assert.match(motionProblems(info({ avg_frame_rate: "24/1" }))[0], /24 frames/);
  assert.match(motionProblems(info({}, { duration: "4.9" }))[0], /4.9 s/);
  assert.match(motionProblems(info({}, { duration: "30.5" }))[0], /30.5 s/);
  assert.match(motionProblems(info({}, {}, [{ codec_type: "audio" }]))[0], /sound/);
  assert.match(motionProblems({ streams: [], format: {} })[0], /no picture/);
});

const item = { ...MOTION_SPEC, buffer: Buffer.alloc(4), fileSize: 4, referenceName: "Pesto Moving Header 1234abcd" };
const run = async (stored) => {
  const calls = [];
  await uploadMotion(item, {
    libraryId: "lib-1",
    token: "tok",
    log: () => {},
    wait: async () => {},
    uploadChunked: async () => calls.push("bytes"),
    ascFetch: async (_token, url, init = {}) => {
      calls.push(`${init.method || "GET"} ${url}`);
      if (init.method === "POST") {
        const { attributes } = JSON.parse(init.body).data;
        assert.equal(attributes.category, "CREATIVE_ASSETS");
        assert.equal(attributes.previewFrameTimeCode, "00:00:00:00");
        return { data: { id: "vid-1", attributes: { uploadOperations: [{}] } } };
      }
      if (url.includes("/videos?")) return { data: stored };
      return { data: { id: "vid-1", attributes: { state: "PREPARE_FOR_SUBMISSION" } } };
    },
  });
  return calls;
};

test("a new moving header is sent as a creative asset and waited for", async () => {
  assert.deepEqual(await run([]), [
    "GET /v1/appAssetLibraries/lib-1/videos?limit=200",
    "POST /v1/appAssetLibraryVideos",
    "bytes",
    "PATCH /v1/appAssetLibraryVideos/vid-1",
    "GET /v1/appAssetLibraryVideos/vid-1",
  ]);
});

test("the same moving header is not sent twice", async () => {
  const stored = [{ id: "vid-1", attributes: { referenceName: item.referenceName, state: "APPROVED" } }];
  assert.ok(!(await run(stored)).includes("POST /v1/appAssetLibraryVideos"));
});
