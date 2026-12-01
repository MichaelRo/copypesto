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

const iphoneSpecs = [
  { id: "01-library", source: path.join(rawDir, "ios-store-iphone-01-library.png"), headline: "Every clip, ready to paste" },
  { id: "02-keyboard", source: path.join(manualDir, "iphone-keyboard.png"), headline: "Paste clips from any app", optional: true },
  { id: "03-search-in-pictures", source: path.join(rawDir, "ios-store-iphone-02-search-in-pictures.png"), headline: "Search text inside pictures" },
  { id: "04-widget", source: path.join(manualDir, "iphone-widget.png"), headline: "Home and Lock Screen widgets", optional: true },
  { id: "05-snippet-fill", source: path.join(rawDir, "ios-store-iphone-07-snippet-fill.png"), headline: "Snippets with quick fill-ins" },
  { id: "06-autofill", source: path.join(manualDir, "iphone-autofill.png"), headline: "AutoFill text, never passwords", optional: true },
  { id: "07-copy-as", source: path.join(rawDir, "ios-store-iphone-06-copy-as.png"), headline: "Transform text with Copy As" },
  { id: "08-sync", source: path.join(rawDir, "ios-store-iphone-04-welcome-sync.png"), headline: "Encrypted Mac sync. No server." },
];

const ipadSpecs = [
  { id: "01-library", source: path.join(rawDir, "ios-store-ipad-01-library.png"), headline: "Clips and collections at once" },
  { id: "02-keyboard", source: path.join(manualDir, "ipad-keyboard.png"), headline: "Paste clips in Split View", optional: true },
  { id: "03-inspector", source: path.join(rawDir, "ios-store-ipad-03-inspector.png"), headline: "Inspect and edit any clip" },
  { id: "04-smart-rules", source: path.join(rawDir, "ios-store-ipad-04-smart-collection-rules.png"), headline: "Sort clips with smart rules" },
  { id: "05-collections", source: path.join(rawDir, "ios-store-ipad-02-collection.png"), headline: "Collections synced to your Mac" },
];

function escapeHtml(value) {
  return value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function buildHtml({ dataUri, headline, isPad }) {
  const width = isPad ? 2752 : 1320;
  const height = isPad ? 2064 : 2868;
  const padTop = isPad ? 88 : 136;
  const padSide = isPad ? 160 : 96;
  const fontSize = isPad ? 82 : 90;
  const bezelRadius = isPad ? 46 : 74;
  const bezelWidth = isPad ? 16 : 18;
  const stagePadBottom = isPad ? 88 : 110;
  const gap = isPad ? 64 : 88;
  const maxShotHeight = isPad ? 1600 : 2280;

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
    background:
      radial-gradient(ellipse 95% 45% at 50% 0%, rgba(63, 125, 78, 0.14), transparent 72%),
      radial-gradient(ellipse 80% 35% at 50% 100%, rgba(63, 125, 78, 0.08), transparent 70%),
      #FAF7EE;
  }
  h1 {
    color: #1F2320;
    font-size: ${fontSize}px;
    font-weight: 700;
    line-height: 1.08;
    letter-spacing: -0.028em;
    text-align: center;
    max-width: ${isPad ? 2100 : 1080}px;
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
    display: inline-flex;
    padding: ${bezelWidth}px;
    border-radius: ${bezelRadius + bezelWidth}px;
    background: #1F2320;
    box-shadow:
      0 42px 96px rgba(31, 35, 32, 0.18),
      0 12px 28px rgba(31, 35, 32, 0.10),
      inset 0 0 0 2px rgba(255, 255, 255, 0.12);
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
</style>
</head>
<body>
  <div class="canvas">
    <h1>${escapeHtml(headline)}</h1>
    <div class="stage">
      <div class="bezel">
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
        if (spec.optional) {
          console.log(`skipping optional ${spec.id} (missing ${path.relative(root, spec.source)})`);
          continue;
        }
        throw new Error(`Missing required screenshot: ${spec.source}`);
      }
      const b64 = fs.readFileSync(spec.source).toString("base64");
      const ext = path.extname(spec.source).toLowerCase() === ".jpg" ? "jpeg" : "png";
      const htmlPath = path.join(tmpDir, `${spec.id}.html`);
      const outPath = path.join(targetDir, `${spec.id}.png`);
      fs.writeFileSync(htmlPath, buildHtml({ dataUri: `data:image/${ext};base64,${b64}`, headline: spec.headline, isPad }));
      execFileSync(chromePath, [
        "--headless=new",
        "--disable-gpu",
        "--hide-scrollbars",
        `--window-size=${width},${height}`,
        "--force-device-scale-factor=1",
        `--screenshot=${outPath}`,
        `file://${htmlPath}`,
      ], { stdio: "pipe" });
      stripAlphaToOpaquePng(outPath);
      const sipsOut = execFileSync("sips", ["-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", outPath], { encoding: "utf8" });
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
