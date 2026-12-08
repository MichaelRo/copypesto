#!/usr/bin/env node
// SPDX-License-Identifier: MIT
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const root = path.resolve(import.meta.dirname, "..");
const rawDir = path.join(root, ".build", "app-store", "raw");
const manualDir = path.join(root, ".build", "app-store", "manual");
const outBase = path.join(root, ".build", "app-store", "framed");
const chromePath = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";

if (!fs.existsSync(chromePath)) {
  console.error(`Chrome not found at ${chromePath}`);
  process.exit(1);
}

function resolveShot(manualName, rawName) {
  const manualPath = path.join(manualDir, manualName);
  return fs.existsSync(manualPath) ? manualPath : path.join(rawDir, rawName);
}

const iphoneSpecs = [
  {
    id: "01-library",
    source: path.join(rawDir, "ios-store-iphone-01-library.png"),
    headline: "Every clip, ready to paste",
    subtitle: "Encrypted on your device. No account, no server.",
  },
  {
    id: "02-keyboard",
    source: resolveShot("iphone-keyboard.png", "ios-store-iphone-02-keyboard.png"),
    headline: "Paste clips in any app",
    subtitle: "Pinned clips, snippets, and collections in the keyboard.",
  },
  {
    id: "03-search-in-pictures",
    source: path.join(rawDir, "ios-store-iphone-02-search-in-pictures.png"),
    headline: "Search text inside pictures",
    subtitle: "Find words printed on boarding passes and receipts.",
  },
  {
    id: "04-widget",
    source: resolveShot("iphone-widget.png", "ios-store-iphone-04-widget.png"),
    headline: "Clips on your Home Screen",
    subtitle: "Copy recent and pinned clips with one tap.",
  },
  {
    id: "05-snippet-fill",
    source: path.join(rawDir, "ios-store-iphone-07-snippet-fill.png"),
    headline: "Snippets with quick fill-ins",
    subtitle: "Fill in blanks on the spot before you paste.",
  },
  {
    id: "06-autofill",
    source: resolveShot("iphone-autofill.png", "ios-store-iphone-06-autofill.png"),
    headline: "AutoFill text, never passwords",
    subtitle: "Paste saved clips without enabling a third-party keyboard.",
  },
  {
    id: "07-copy-as",
    source: path.join(rawDir, "ios-store-iphone-06-copy-as.png"),
    headline: "Format text with Copy As",
    subtitle: "Uppercase, Title Case, plain text, and more.",
  },
  {
    id: "08-sync",
    source: path.join(rawDir, "ios-store-iphone-04-welcome-sync.png"),
    headline: "Encrypted sync. No server.",
    subtitle: "Mac, iPhone and iPad, through iCloud Drive or another shared folder.",
  },
];

const ipadSpecs = [
  {
    id: "01-library",
    source: path.join(rawDir, "ios-store-ipad-01-library.png"),
    headline: "Clips and collections side by side",
    subtitle: "Search, pin, and file clips across iPad and Mac.",
  },
  {
    id: "02-keyboard",
    source: resolveShot("ipad-keyboard.png", "ios-store-ipad-02-keyboard.png"),
    headline: "Paste clips in Split View",
    subtitle: "Keep pinned clips and snippets open below any app.",
  },
  {
    id: "03-inspector",
    source: path.join(rawDir, "ios-store-ipad-03-inspector.png"),
    headline: "Inspect and edit any clip",
    subtitle: "Edit text, add titles, notes, and collections beside the grid.",
  },
  {
    id: "04-smart-rules",
    source: path.join(rawDir, "ios-store-ipad-04-smart-collection-rules.png"),
    headline: "Sort clips with smart rules",
    subtitle: "Filter automatically by kind, app, or content.",
  },
  {
    id: "05-collections",
    source: path.join(rawDir, "ios-store-ipad-02-collection.png"),
    headline: "Collections synced with your Mac",
    subtitle: "Everything organized and sealed under your own keys.",
  },
];

function escapeHtml(value) {
  return value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

/** A basil leaf from its stem at the origin to its tip at (length, 0), with its vein (scripts/make-dmg-background.swift). */
function leaf(x, y, angleRadians, length, width, alpha) {
  const d = `M0 0C${length * 0.25} ${-width * 1.25} ${length * 0.8} ${-width * 0.8} ${length} 0C${length * 0.8} ${width * 0.8} ${length * 0.25} ${width * 1.25} 0 0Z`;
  const turn = (angleRadians * 180) / Math.PI;
  return `<g transform="translate(${x} ${y}) rotate(${turn})"><path d="${d}" fill="#2F7A49" fill-opacity="${alpha}"/>` +
    `<path d="M${length * 0.08} 0H${length * 0.86}" stroke="#FAF7EE" stroke-opacity="${0.55 * alpha}" stroke-width="${length / 38}" stroke-linecap="round"/></g>`;
}

/**
 * The ground every piece of release art shares with the installer window and the QR code (docs/design/release-art.md):
 * garlic cream from top to bottom, a soft basil round low on the left, a gold one high on the right, and two sprigs of
 * pale basil in the lower corners. Sizes follow the canvas width, so the iPhone and iPad frames read as one family.
 */
function brandGround(width, height) {
  const u = width / 660;
  const leafScale = Math.min(u, 2.6);
  const sprig = (x, mirrored) => {
    const flip = mirrored ? Math.PI : 0;
    const side = mirrored ? -1 : 1;
    return leaf(x, height - 28 * leafScale, flip - side * 0.9, 62 * leafScale, 17 * leafScale, 0.28) +
      leaf(x + side * 24 * leafScale, height - 20 * leafScale, flip - side * 0.35, 48 * leafScale, 13 * leafScale, 0.2);
  };
  return `<svg class="ground" viewBox="0 0 ${width} ${height}" width="${width}" height="${height}" aria-hidden="true">
    <defs><linearGradient id="garlic" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FAF7EE"/><stop offset="1" stop-color="#F6EFD9"/></linearGradient></defs>
    <rect width="${width}" height="${height}" fill="url(#garlic)"/>
    <circle cx="${40 * u}" cy="${height - 20 * u}" r="${170 * u}" fill="#2F7A49" fill-opacity="0.055"/>
    <circle cx="${width + 20 * u}" cy="${-20 * u}" r="${140 * u}" fill="#C9A227" fill-opacity="0.09"/>
    ${sprig(28 * leafScale, false)}${sprig(width - 28 * leafScale, true)}
  </svg>`;
}

function buildHtml({ dataUri, headline, subtitle, isPad }) {
  const width = isPad ? 2752 : 1320;
  const height = isPad ? 2064 : 2868;
  const padTop = isPad ? 72 : 104;
  const padSide = isPad ? 150 : 88;
  const fontSize = isPad ? 78 : 88;
  const subSize = isPad ? 36 : 38;
  const bezelRadius = isPad ? 46 : 74;
  const bezelWidth = isPad ? 16 : 18;
  const stagePadBottom = isPad ? 72 : 90;
  const gap = isPad ? 44 : 48;
  const maxShotHeight = isPad ? 1560 : 2340;
  const islandHtml = isPad ? "" : `<div class="dynamic-island"></div>`;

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
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "Helvetica Neue", sans-serif;
    -webkit-font-smoothing: antialiased;
  }
  .canvas {
    width: ${width}px;
    height: ${height}px;
    display: flex;
    flex-direction: column;
    align-items: center;
    padding: ${padTop}px ${padSide}px ${stagePadBottom}px;
    gap: ${gap}px;
    position: relative;
  }
  .ground { position: absolute; inset: 0; }
  .canvas > :not(.ground) { position: relative; }
  .header {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 16px;
    /* Room for two lines of each, so the device sits at the same height in every frame. */
    min-height: ${Math.ceil(fontSize * 1.06 * 2 + 16 + subSize * 1.24 * 2)}px;
  }
  h1 {
    color: #2B2F2A;
    font-size: ${fontSize}px;
    font-weight: 700;
    line-height: 1.06;
    letter-spacing: -0.012em;
    text-align: center;
    text-wrap: balance;
    max-width: ${isPad ? 2200 : 1120}px;
  }
  p.sub {
    color: rgba(43, 47, 42, 0.68);
    font-size: ${subSize}px;
    font-weight: 500;
    line-height: 1.24;
    letter-spacing: -0.01em;
    text-align: center;
    text-wrap: balance;
    max-width: ${isPad ? 2000 : 1040}px;
  }
  .stage {
    flex: 1;
    display: flex;
    align-items: center;
    justify-content: center;
    width: 100%;
    min-height: 0;
  }
  .bezel {
    position: relative;
    display: inline-flex;
    padding: ${bezelWidth}px;
    border-radius: ${bezelRadius + bezelWidth}px;
    background: linear-gradient(155deg, #3C423E 0%, #1C201D 42%, #2B302C 100%);
    box-shadow:
      0 48px 110px rgba(32, 54, 38, 0.22),
      0 14px 32px rgba(31, 35, 32, 0.12),
      0 0 0 2px rgba(31, 35, 32, 0.22),
      inset 0 0 0 2px rgba(255, 255, 255, 0.14);
    max-height: ${maxShotHeight}px;
  }
  .bezel img {
    display: block;
    border-radius: ${bezelRadius}px;
    max-height: ${maxShotHeight - bezelWidth * 2}px;
    width: auto;
    height: auto;
    object-fit: contain;
  }
  .dynamic-island {
    position: absolute;
    top: ${bezelWidth + 24}px;
    left: 50%;
    transform: translateX(-50%);
    width: 268px;
    height: 74px;
    border-radius: 37px;
    background: #141715;
    box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.06);
    pointer-events: none;
  }
</style>
</head>
<body>
  <div class="canvas">
    ${brandGround(width, height)}
    <div class="header">
      <h1>${escapeHtml(headline)}</h1>
      <p class="sub">${escapeHtml(subtitle)}</p>
    </div>
    <div class="stage">
      <div class="bezel">
        ${islandHtml}
        <img src="${dataUri}" alt="">
      </div>
    </div>
  </div>
</body>
</html>`;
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
if !CGImageDestinationFinalize(dest) { exit(1) }
`;
  execFileSync("swift", ["-e", swiftCode, pngPath], { stdio: "inherit" });
}

function renderBatch(specs, targetDir, { width, height, isPad }) {
  fs.mkdirSync(targetDir, { recursive: true });
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "pesto-frame-"));
  let count = 0;
  try {
    for (const spec of specs) {
      if (!fs.existsSync(spec.source)) {
        throw new Error(`Missing required screenshot: ${spec.source}`);
      }
      const b64 = fs.readFileSync(spec.source).toString("base64");
      const ext = path.extname(spec.source).toLowerCase() === ".jpg" ? "jpeg" : "png";
      const htmlPath = path.join(tmpDir, `${spec.id}.html`);
      const outPath = path.join(targetDir, `${spec.id}.png`);
      fs.writeFileSync(
        htmlPath,
        buildHtml({ dataUri: `data:image/${ext};base64,${b64}`, headline: spec.headline, subtitle: spec.subtitle, isPad })
      );
      try {
        execFileSync(chromePath, [
          "--headless=new",
          "--disable-gpu",
          "--hide-scrollbars",
          `--window-size=${width},${height}`,
          "--force-device-scale-factor=1",
          `--screenshot=${outPath}`,
          `file://${htmlPath}`,
        ], { stdio: "pipe" });
      } catch (err) {
        if (!fs.existsSync(outPath) || fs.statSync(outPath).size === 0) {
          throw err;
        }
        console.warn(`chrome exited with ${err.status ?? "error"} after writing ${path.relative(root, outPath)}; continuing validation`);
      }
      stripAlphaToOpaquePng(outPath);
      const sipsOut = execFileSync("sips", ["-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", outPath], {
        encoding: "utf8",
      });
      if (!sipsOut.includes(`pixelWidth: ${width}`) || !sipsOut.includes(`pixelHeight: ${height}`) || !sipsOut.includes("hasAlpha: no")) {
        throw new Error(`Invalid output for ${outPath}:\n${sipsOut}`);
      }
      console.log(`framed ${path.relative(root, outPath)} (${width}x${height}, opaque RGB)`);
      count++;
    }
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
  return count;
}

fs.rmSync(outBase, { recursive: true, force: true });
const iphoneCount = renderBatch(iphoneSpecs, path.join(outBase, "iphone"), { width: 1320, height: 2868, isPad: false });
const ipadCount = renderBatch(ipadSpecs, path.join(outBase, "ipad"), { width: 2752, height: 2064, isPad: true });
console.log(`Done: ${iphoneCount} iPhone + ${ipadCount} iPad framed screenshots in ${path.relative(root, outBase)}`);
