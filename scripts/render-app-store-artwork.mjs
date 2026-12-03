#!/usr/bin/env node
// SPDX-License-Identifier: MIT
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { pathToFileURL } from "node:url";

const root = path.resolve(import.meta.dirname, "..");
const defaultOutDir = path.join(root, ".build", "app-store", "artwork");
const chromePath = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";

export const ARTWORK_SPECS = [
  {
    id: "universal",
    label: "Universal (16:9)",
    width: 5244,
    height: 2950,
    safeArea: { x: 1921, y: 660, width: 1402, height: 962 },
    stackCenterPct: { x: 50, y: 38.7 },
    cards: {
      width: 540,
      height: 562,
      back: { cx: 2390, cy: 1135, rotateDeg: -5.5 },
      front: { cx: 2850, cy: 1150, rotateDeg: 4 },
    },
    pin: { cx: 2565, cy: 852, size: 72 },
    echoes: [
      { x: -180, y: 2040, width: 620, height: 645, rotateDeg: -11, opacity: 0.22 },
      { x: 4780, y: 180, width: 620, height: 645, rotateDeg: 9, opacity: 0.22 },
    ],
  },
  {
    id: "header",
    label: "Dedicated Header (21:9)",
    width: 3840,
    height: 1646,
    safeArea: { x: 1097, y: 493, width: 1646, height: 661 },
    stackCenterPct: { x: 50, y: 50 },
    cards: {
      width: 424,
      height: 440,
      back: { cx: 1710, cy: 820, rotateDeg: -4.5 },
      front: { cx: 2130, cy: 830, rotateDeg: 3.5 },
    },
    pin: { cx: 1912, cy: 598, size: 58 },
    echoes: [
      { x: -140, y: 620, width: 460, height: 478, rotateDeg: -9, opacity: 0.18 },
      { x: 3520, y: 540, width: 460, height: 478, rotateDeg: 8, opacity: 0.18 },
    ],
  },
  {
    id: "search",
    label: "Dedicated Search (3:2)",
    width: 3840,
    height: 2560,
    safeArea: { x: 836, y: 765, width: 2168, height: 1030 },
    stackCenterPct: { x: 50, y: 50 },
    cards: {
      width: 580,
      height: 604,
      back: { cx: 1665, cy: 1270, rotateDeg: -6 },
      front: { cx: 2175, cy: 1295, rotateDeg: 4.5 },
    },
    pin: { cx: 1876, cy: 974, size: 80 },
    echoes: [],
  },
];

export function insetRect(rect, ratio = 0.1) {
  const dx = rect.width * ratio;
  const dy = rect.height * ratio;
  return {
    x: rect.x + dx,
    y: rect.y + dy,
    width: rect.width - dx * 2,
    height: rect.height - dy * 2,
  };
}

function buildBarcodeSvg() {
  const pattern = [
    2, 2, 4, 2, 1.5, 3, 2, 1.5, 4.5, 2, 2, 3, 1.5, 2, 4, 1.5, 3, 2, 1.5, 4.5,
    2, 3, 1.5, 2, 2, 4, 1.5, 3, 2, 1.5, 4, 2, 3, 1.5, 2, 4.5, 2, 2,
  ];
  let x = 0;
  const rects = [];
  for (let i = 0; i < pattern.length; i++) {
    const w = pattern[i];
    if (i % 2 === 0) {
      rects.push(`<rect x="${x.toFixed(1)}" y="0" width="${w.toFixed(1)}" height="22" fill="#1E211E"/>`);
    }
    x += w + 1.8;
  }
  const totalW = Math.ceil(x);
  return `<svg class="barcode" viewBox="0 0 ${totalW} 22" preserveAspectRatio="none" shape-rendering="crispEdges">${rects.join("")}</svg>`;
}

export function buildArtworkHtml(spec, { debugGuides = false } = {}) {
  const { width, height, safeArea, stackCenterPct, cards, pin, echoes } = spec;
  const inner = insetRect(safeArea, 0.1);
  const backLeft = cards.back.cx - cards.width / 2;
  const backTop = cards.back.cy - cards.height / 2;
  const frontLeft = cards.front.cx - cards.width / 2;
  const frontTop = cards.front.cy - cards.height / 2;
  const pinLeft = pin.cx - pin.size / 2;
  const pinTop = pin.cy - pin.size / 2;
  const borderWidth = Math.max(1.5, Number((cards.width * 0.0045).toFixed(2)));
  const cardRadius = Number((cards.width * 0.095).toFixed(1));
  const backPadTop = Number((cards.width * 0.075).toFixed(1));
  const backPadSide = Number((cards.width * 0.075).toFixed(1));
  const backPadBottom = Number((cards.width * 0.065).toFixed(1));
  const pinRim = Math.max(2, Number((pin.size * 0.045).toFixed(2)));

  const echoesHtml = echoes
    .map(
      (e) =>
        `<div class="echo" style="left:${e.x}px;top:${e.y}px;width:${e.width}px;height:${e.height}px;opacity:${e.opacity};transform:rotate(${e.rotateDeg}deg);"></div>`
    )
    .join("\n    ");

  const guidesHtml = debugGuides
    ? `
    <div class="guide-overlay" data-debug-guides="true">
      <div class="guide-safe" style="left:${safeArea.x}px;top:${safeArea.y}px;width:${safeArea.width}px;height:${safeArea.height}px;">
        <span class="guide-label">Apple Safe Area: ${safeArea.width}px &times; ${safeArea.height}px @ (${safeArea.x}, ${safeArea.y})</span>
      </div>
      <div class="guide-inner" style="left:${inner.x.toFixed(1)}px;top:${inner.y.toFixed(1)}px;width:${inner.width.toFixed(1)}px;height:${inner.height.toFixed(1)}px;">
        <span class="guide-label guide-label-inner">10% Inset Safe: ${Math.round(inner.width)}px &times; ${Math.round(inner.height)}px</span>
      </div>
    </div>`
    : "";

  const noiseSvg = encodeURIComponent(
    `<svg viewBox='0 0 180 180'><filter id='n'><feTurbulence type='fractalNoise' baseFrequency='0.75' numOctaves='2' stitchTiles='stitch'/></filter><rect width='100%' height='100%' filter='url(#n)'/></svg>`
  );

  return `<!doctype html>
<html>
<head>
<meta charset="utf-8">
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body {
    width: ${width}px;
    height: ${height}px;
    overflow: hidden;
    background: #FAF7EE;
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", sans-serif;
    -webkit-font-smoothing: antialiased;
  }
  .canvas {
    position: relative;
    width: ${width}px;
    height: ${height}px;
    overflow: hidden;
    background-color: #FAF7EE;
    background-image:
      radial-gradient(42% 46% at ${stackCenterPct.x}% ${stackCenterPct.y}%, rgb(255 253 247 / 0.72) 0%, transparent 72%),
      radial-gradient(58% 68% at 18% 96%, rgb(82 157 110 / 0.24) 0%, transparent 68%),
      radial-gradient(42% 52% at 86% 10%, rgb(201 162 39 / 0.13) 0%, transparent 68%),
      radial-gradient(36% 42% at 10% 18%, rgb(82 157 110 / 0.08) 0%, transparent 70%),
      linear-gradient(180deg, #FAF7EE 0%, #F6EFD9 62%, #EFE4C6 100%);
  }
  .canvas::after {
    content: "";
    position: absolute;
    inset: 0;
    background-image: url("data:image/svg+xml,${noiseSvg}");
    background-size: 180px 180px;
    opacity: 0.022;
    mix-blend-mode: multiply;
    pointer-events: none;
  }
  .echo {
    position: absolute;
    border-radius: 38px;
    background: #FDFCF8;
    border: 2px solid rgb(43 47 42 / 0.06);
    filter: blur(3px);
    pointer-events: none;
  }
  .card {
    position: absolute;
    width: ${cards.width}px;
    height: ${cards.height}px;
    container-type: inline-size;
    border-radius: ${cardRadius}px;
    border: ${borderWidth}px solid rgb(43 47 42 / 0.11);
    overflow: hidden;
    display: flex;
    flex-direction: column;
  }
  .card-back {
    left: ${backLeft}px;
    top: ${backTop}px;
    transform: rotate(${cards.back.rotateDeg}deg);
    z-index: 1;
    background: linear-gradient(180deg, #FDFCF8 54%, #EEF2EE 100%);
    padding: ${backPadTop}px ${backPadSide}px ${backPadBottom}px;
    justify-content: space-between;
    box-shadow:
      0 2px 6px rgb(43 47 42 / 0.06),
      0 18px 40px -8px rgb(43 47 42 / 0.16);
  }
  .clip-title {
    color: #1E211E;
    font-size: 11.2cqw;
    font-weight: 600;
    letter-spacing: -0.02em;
    line-height: 1.15;
  }
  .card-footer {
    display: flex;
    align-items: center;
    justify-content: space-between;
    color: #666C65;
    font-size: 5.8cqw;
    font-weight: 500;
  }
  .footer-icons {
    display: inline-flex;
    align-items: center;
    gap: 3.2cqw;
  }
  .footer-icon {
    height: 5.8cqw;
    width: auto;
    fill: #666C65;
  }
  .card-front {
    left: ${frontLeft}px;
    top: ${frontTop}px;
    transform: rotate(${cards.front.rotateDeg}deg);
    z-index: 2;
    background: linear-gradient(180deg, #FDFCF8 74%, #EEF1EC 100%);
    box-shadow:
      0 4px 10px rgb(43 47 42 / 0.08),
      0 30px 64px -12px rgb(43 47 42 / 0.24);
  }
  .bp-header {
    height: 21.5cqw;
    background: linear-gradient(135deg, #2D5D3B 0%, #2F7A49 100%);
    padding: 0 7cqw;
    display: flex;
    align-items: center;
    justify-content: space-between;
    flex-shrink: 0;
  }
  .bp-eyebrow {
    font-size: 4.6cqw;
    font-weight: 600;
    letter-spacing: 0.06em;
    color: rgb(255 255 255 / 0.8);
    text-transform: uppercase;
    margin-bottom: 0.8cqw;
  }
  .bp-flight {
    font-size: 8.2cqw;
    font-weight: 700;
    letter-spacing: -0.015em;
    color: #FFFFFF;
    line-height: 1.05;
  }
  .bp-plane {
    width: 11cqw;
    height: 11cqw;
    fill: #FFFFFF;
    flex-shrink: 0;
  }
  .bp-route {
    padding: 6.5cqw 7cqw 4.5cqw;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 4cqw;
  }
  .bp-airport {
    display: flex;
    flex-direction: column;
  }
  .bp-airport-right {
    align-items: flex-end;
    text-align: right;
  }
  .bp-code {
    font-size: 10.6cqw;
    font-weight: 700;
    letter-spacing: -0.02em;
    color: #1E211E;
    line-height: 1;
  }
  .bp-city {
    font-size: 4.8cqw;
    font-weight: 500;
    color: #666C65;
    margin-top: 1.4cqw;
  }
  .bp-connector {
    flex: 1;
    display: flex;
    align-items: center;
    justify-content: center;
    min-width: 0;
  }
  .bp-connector svg {
    width: 100%;
    height: 4cqw;
    overflow: visible;
  }
  .bp-divider {
    width: 86cqw;
    margin: 0 auto;
    border-top: 1.5px dashed rgb(43 47 42 / 0.14);
  }
  .bp-meta {
    padding: 4.5cqw 7cqw 4cqw;
    display: flex;
    align-items: flex-end;
    justify-content: space-between;
  }
  .bp-label {
    font-size: 4.2cqw;
    font-weight: 600;
    letter-spacing: 0.05em;
    color: #666C65;
    text-transform: uppercase;
    margin-bottom: 1.6cqw;
  }
  .bp-gate-pill {
    display: inline-block;
    background: #E8EFE9;
    border-radius: 3cqw;
    padding: 1.8cqw 4.2cqw;
    font-size: 7.2cqw;
    font-weight: 700;
    color: #1E211E;
    line-height: 1.05;
  }
  .bp-seat-group {
    text-align: right;
  }
  .bp-seat-row {
    display: flex;
    align-items: baseline;
    justify-content: flex-end;
    gap: 2.2cqw;
  }
  .bp-seat-val {
    font-size: 7.2cqw;
    font-weight: 700;
    color: #1E211E;
    line-height: 1.05;
  }
  .bp-extra {
    font-size: 4.1cqw;
    font-weight: 600;
    color: #2F7A49;
  }
  .bp-barcode-wrap {
    width: 86cqw;
    margin: 2cqw auto 0;
  }
  .barcode {
    display: block;
    width: 100%;
    height: 9.5cqw;
  }
  .bp-pill {
    margin: auto 7cqw 5.5cqw;
    align-self: flex-start;
    display: inline-flex;
    align-items: center;
    gap: 2.2cqw;
    padding: 1.8cqw 4.2cqw;
    border-radius: 999px;
    background: rgb(255 255 255 / 0.88);
    border: 1.5px solid rgb(43 47 42 / 0.14);
    font-size: 5.1cqw;
    font-weight: 500;
    color: #2B2F2A;
    line-height: 1.1;
  }
  .bp-phone-icon {
    height: 5cqw;
    width: auto;
    fill: #2B2F2A;
  }
  .pin-badge {
    position: absolute;
    left: ${pinLeft}px;
    top: ${pinTop}px;
    width: ${pin.size}px;
    height: ${pin.size}px;
    border-radius: 999px;
    z-index: 3;
    display: flex;
    align-items: center;
    justify-content: center;
    background: linear-gradient(145deg, #D8B23A 0%, #C9A227 55%, #B48E1C 100%);
    border: ${pinRim}px solid #FDFCF8;
    box-shadow:
      0 6px 16px rgb(43 47 42 / 0.24),
      inset 0 1px 1px rgb(255 255 255 / 0.45);
  }
  .pin-badge svg {
    width: 52%;
    height: 52%;
    fill: #1E211E;
    transform: rotate(18deg);
  }
  .guide-overlay {
    position: absolute;
    inset: 0;
    z-index: 10;
    pointer-events: none;
  }
  .guide-safe {
    position: absolute;
    border: 3px solid #D94F5C;
    background: rgb(217 79 92 / 0.04);
  }
  .guide-inner {
    position: absolute;
    border: 3px dashed #2F7A49;
  }
  .guide-label {
    position: absolute;
    top: -34px;
    left: 0;
    background: #D94F5C;
    color: #FFFFFF;
    font-size: 22px;
    font-weight: 600;
    padding: 4px 10px;
    border-radius: 4px;
    white-space: nowrap;
  }
  .guide-label-inner {
    top: auto;
    bottom: -34px;
    background: #2F7A49;
  }
</style>
</head>
<body>
  <div class="canvas">
    ${echoesHtml}
    <div class="card card-back">
      <div class="clip-title">Gate B7</div>
      <div class="card-footer">
        <span>Mac &middot; just now</span>
      </div>
    </div>

    <div class="card card-front">
      <div class="bp-header">
        <div>
          <div class="bp-eyebrow">BOARDING PASS</div>
          <div class="bp-flight">Flight PS 404</div>
        </div>
        <svg class="bp-plane" viewBox="0 0 24 24"><path d="M21.4 2.6a1 1 0 0 0-1.05-.22L2.8 9.4a1 1 0 0 0-.04 1.84l7.1 3.04 3.04 7.1a1 1 0 0 0 .92.62h.04a1 1 0 0 0 .9-.68l7.02-17.55a1 1 0 0 0-.38-1.17Z"/></svg>
      </div>
      <div class="bp-route">
        <div class="bp-airport">
          <span class="bp-code">TLV</span>
          <span class="bp-city">Tel Aviv</span>
        </div>
        <div class="bp-connector">
          <svg viewBox="0 0 100 12" preserveAspectRatio="none">
            <line x1="2" y1="6" x2="98" y2="6" stroke="rgb(43 47 42 / 0.24)" stroke-width="2" stroke-dasharray="4 4"/>
            <circle cx="50" cy="6" r="4" fill="#D96B43"/>
          </svg>
        </div>
        <div class="bp-airport bp-airport-right">
          <span class="bp-code">GOA</span>
          <span class="bp-city">Genoa</span>
        </div>
      </div>
      <div class="bp-divider"></div>
      <div class="bp-meta">
        <div>
          <div class="bp-label">GATE</div>
          <span class="bp-gate-pill">Gate B7</span>
        </div>
        <div class="bp-seat-group">
          <div class="bp-label">SEAT</div>
          <div class="bp-seat-row">
            <span class="bp-seat-val">14A</span>
            <span class="bp-extra">Extra basil</span>
          </div>
        </div>
      </div>
      <div class="bp-barcode-wrap">${buildBarcodeSvg()}</div>
      <div class="bp-pill">
        <svg class="bp-phone-icon" viewBox="0 0 12 18"><path d="M2.5.75h7A1.75 1.75 0 0 1 11.25 2.5v13a1.75 1.75 0 0 1-1.75 1.75h-7A1.75 1.75 0 0 1 .75 15.5v-13A1.75 1.75 0 0 1 2.5.75Zm0 1.5a.25.25 0 0 0-.25.25v13c0 .14.11.25.25.25h7a.25.25 0 0 0 .25-.25v-13a.25.25 0 0 0-.25-.25h-7Z"/></svg>
        <span>Pasted &middot; 1m ago</span>
      </div>
    </div>

    <div class="pin-badge">
      <svg viewBox="0 0 16 20"><path d="M4.5 1.5h7a1 1 0 0 1 .7 1.7L11 4.4v4.1l1.9 2.2a1 1 0 0 1-.75 1.65H8.9V18a.9.9 0 0 1-1.8 0v-5.65H3.85a1 1 0 0 1-.75-1.65L5 8.5V4.4L3.8 3.2a1 1 0 0 1 .7-1.7Z"/></svg>
    </div>
    ${guidesHtml}
  </div>
</body>
</html>`;
}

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

function stripAlphaToOpaquePng(pngPath) {
  const swiftCode = `
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
      let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    fputs("Failed to load \\(url.path)\\n", stderr)
    exit(1)
}
let width = img.width
let height = img.height
let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
    space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
) else {
    fputs("Failed to create CGContext\\n", stderr)
    exit(1)
}
ctx.setFillColor(CGColor(red: 250/255, green: 247/255, blue: 238/255, alpha: 1))
ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
ctx.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
guard let opaque = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fputs("Failed to write opaque PNG\\n", stderr)
    exit(1)
}
CGImageDestinationAddImage(dest, opaque, nil)
if !CGImageDestinationFinalize(dest) {
    fputs("Failed to finalize PNG\\n", stderr)
    exit(1)
}
`;
  execFileSync("swift", ["-e", swiftCode, pngPath], { stdio: "inherit" });
}

function renderOne(spec, htmlPath, outPath, tmpPngPath, { debugGuides }) {
  fs.writeFileSync(htmlPath, buildArtworkHtml(spec, { debugGuides }));

  execFileSync(
    chromePath,
    [
      "--headless=new",
      "--disable-gpu",
      "--hide-scrollbars",
      `--window-size=${spec.width},${spec.height}`,
      "--force-device-scale-factor=1",
      `--screenshot=${tmpPngPath}`,
      pathToFileURL(htmlPath).href,
    ],
    { stdio: "pipe" }
  );
  stripAlphaToOpaquePng(tmpPngPath);
  const bytes = fs.readFileSync(tmpPngPath);
  assertValidOpaquePng(bytes, spec.width, spec.height);
  const sipsOut = execFileSync("sips", ["-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", tmpPngPath], {
    encoding: "utf8",
  });
  if (
    !sipsOut.includes(`pixelWidth: ${spec.width}`) ||
    !sipsOut.includes(`pixelHeight: ${spec.height}`) ||
    !sipsOut.includes("hasAlpha: no")
  ) {
    throw new Error(`Invalid sips output for ${tmpPngPath}:\n${sipsOut}`);
  }
  fs.copyFileSync(tmpPngPath, outPath);
}

export function parseArgs(argv) {
  let outDir = defaultOutDir;
  let debugGuides = false;
  let help = false;
  const only = new Set();
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--help" || arg === "-h") {
      help = true;
    } else if (arg === "--debug-guides") {
      debugGuides = true;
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
  return { outDir, debugGuides, only, help };
}

function main() {
  const { outDir, debugGuides, only, help } = parseArgs(process.argv.slice(2));
  if (help) {
    console.log("Usage: node scripts/render-app-store-artwork.mjs [--out <dir>] [--only universal,header,search] [--debug-guides]");
    return;
  }
  if (!fs.existsSync(chromePath)) {
    console.error(`Chrome not found at ${chromePath}`);
    process.exit(1);
  }
  const selected = only.size > 0 ? ARTWORK_SPECS.filter((s) => only.has(s.id)) : ARTWORK_SPECS;
  if (selected.length === 0) {
    throw new Error(`No matching artwork specs for --only=${[...only].join(",")}`);
  }

  fs.mkdirSync(outDir, { recursive: true });
  const guidesDir = path.join(outDir, "guides");
  if (debugGuides) {
    fs.mkdirSync(guidesDir, { recursive: true });
  } else {
    fs.rmSync(guidesDir, { recursive: true, force: true });
  }

  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "pesto-asc-artwork-"));
  try {
    for (const spec of selected) {
      const htmlPath = path.join(tmpDir, `${spec.id}.html`);
      const tmpPngPath = path.join(tmpDir, `${spec.id}.png`);
      const outPath = path.join(outDir, `${spec.id}.png`);
      renderOne(spec, htmlPath, outPath, tmpPngPath, { debugGuides: false });
      console.log(`rendered ${path.relative(root, outPath)} (${spec.width}x${spec.height}, opaque RGB)`);
      if (debugGuides) {
        const guideHtmlPath = path.join(tmpDir, `${spec.id}-guides.html`);
        const guideTmpPngPath = path.join(tmpDir, `${spec.id}-guides.png`);
        const guideOutPath = path.join(guidesDir, `${spec.id}-guides.png`);
        renderOne(spec, guideHtmlPath, guideOutPath, guideTmpPngPath, { debugGuides: true });
        console.log(`rendered ${path.relative(root, guideOutPath)} (safe-area guides)`);
      }
    }
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main();
}
