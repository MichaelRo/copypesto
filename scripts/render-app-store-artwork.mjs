#!/usr/bin/env node
// SPDX-License-Identifier: MIT
// Writes App Store Connect's header and search artwork as the PNGs Apple asks for. The photographs in design/app-store
// come from `video/pictures/make.sh artwork` in the website repo, which keeps the bowl inside each safe area.
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

const root = path.resolve(import.meta.dirname, "..");
const defaultOutDir = path.join(root, ".build", "app-store", "artwork");
export const photographs = path.join(root, "design", "app-store");

export const ARTWORK_SPECS = [
  { id: "universal", label: "Universal (16:9)", width: 5244, height: 2950 },
  { id: "header", label: "Dedicated Header (21:9)", width: 3840, height: 1646 },
  { id: "search", label: "Dedicated Search (3:2)", width: 3840, height: 2560 },
];

export function parsePngInfo(buffer) {
  const sig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  if (buffer.length < 33 || !buffer.subarray(0, 8).equals(sig)) {
    throw new Error("Invalid PNG signature");
  }
  let offset = 8;
  let width = 0;
  let height = 0;
  let bitDepth = 0;
  let colorType = 0;
  let hasTrns = false;
  let sawIhdr = false;

  while (offset + 8 <= buffer.length) {
    const length = buffer.readUInt32BE(offset);
    const type = buffer.subarray(offset + 4, offset + 8).toString("ascii");
    const dataStart = offset + 8;
    const dataEnd = dataStart + length;
    if (dataEnd + 4 > buffer.length) {
      throw new Error(`Truncated PNG chunk: ${type}`);
    }
    if (type === "IHDR") {
      width = buffer.readUInt32BE(dataStart);
      height = buffer.readUInt32BE(dataStart + 4);
      bitDepth = buffer[dataStart + 8];
      colorType = buffer[dataStart + 9];
      sawIhdr = true;
    } else if (type === "tRNS") {
      hasTrns = true;
    } else if (type === "IEND") {
      break;
    }
    offset = dataEnd + 4;
  }

  if (!sawIhdr) {
    throw new Error("Missing PNG IHDR chunk");
  }
  return { width, height, bitDepth, colorType, hasTrns };
}

export function assertValidOpaquePng(buffer, expectedWidth, expectedHeight) {
  const info = parsePngInfo(buffer);
  if (info.width !== expectedWidth || info.height !== expectedHeight) {
    throw new Error(`Expected PNG dimensions ${expectedWidth}x${expectedHeight}, got ${info.width}x${info.height}`);
  }
  if (info.bitDepth !== 8 || info.colorType !== 2) {
    throw new Error(`Expected 8-bit opaque RGB (colorType=2, bitDepth=8), got colorType=${info.colorType}, bitDepth=${info.bitDepth}`);
  }
  if (info.hasTrns) {
    throw new Error("PNG must not contain a tRNS transparency chunk");
  }
  return info;
}

export function parseArgs(argv) {
  let outDir = defaultOutDir;
  let help = false;
  const only = new Set();
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--help" || arg === "-h") {
      help = true;
    } else if (arg === "--out" || arg === "--only") {
      const next = argv[i + 1];
      if (!next || next.startsWith("-")) {
        throw new Error(`Missing value for ${arg}`);
      }
      i++;
      if (arg === "--out") {
        outDir = path.resolve(next);
      } else {
        for (const item of next.split(",")) {
          if (item.trim()) only.add(item.trim());
        }
      }
    } else {
      throw new Error(`Unknown argument: ${arg}`);
    }
  }
  return { outDir, only, help };
}

function main() {
  const { outDir, only, help } = parseArgs(process.argv.slice(2));
  if (help) {
    console.log("Usage: node scripts/render-app-store-artwork.mjs [--out <dir>] [--only universal,header,search]");
    return;
  }
  const selected = only.size > 0 ? ARTWORK_SPECS.filter((s) => only.has(s.id)) : ARTWORK_SPECS;
  if (selected.length === 0) {
    throw new Error(`No matching artwork specs for --only=${[...only].join(",")}`);
  }
  fs.mkdirSync(outDir, { recursive: true });
  for (const { id, width, height } of selected) {
    const picture = path.join(outDir, `${id}.png`);
    execFileSync("sips", ["-s", "format", "png", path.join(photographs, `${id}.jpg`), "--out", picture], { stdio: "pipe" });
    assertValidOpaquePng(fs.readFileSync(picture), width, height);
    console.log(`rendered ${path.relative(root, picture)} (${width}x${height}, opaque RGB)`);
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main();
}
