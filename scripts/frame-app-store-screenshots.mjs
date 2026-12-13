#!/usr/bin/env node
// SPDX-License-Identifier: MIT
import { execFileSync, spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const root = path.resolve(import.meta.dirname, "..");
const rawDir = path.join(root, ".build", "app-store", "raw");
const manualDir = path.join(root, ".build", "app-store", "manual");
const outBase = path.join(root, ".build", "app-store", "framed");
const chromePath = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";

function resolveShot(manualName, rawName) {
  const manualPath = path.join(manualDir, manualName);
  return fs.existsSync(manualPath) ? manualPath : path.join(rawDir, rawName);
}

export const iphoneSpecs = [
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

export const ipadSpecs = [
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

export function buildHtml({ dataUri, headline, subtitle, isPad }) {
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

export function parseDevToolsWsUrl(stderrText) {
  const match = String(stderrText).match(/DevTools listening on (ws:\/\/127\.0\.0\.1:\d+\/[^\s]+)/);
  return match ? match[1] : null;
}

function stripAlphaToOpaquePngBatch(pngPaths) {
  if (pngPaths.length === 0) return;
  const swiftCode = `
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

for arg in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: arg)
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
}
`;
  execFileSync("swift", ["-e", swiftCode, ...pngPaths], { stdio: "inherit" });
}

class CdpClient {
  #ws;
  #nextId = 1;
  #pending = new Map();
  #waiters = new Map();

  constructor(ws) {
    this.#ws = ws;
    const failAll = err => {
      for (const { reject } of this.#pending.values()) reject(err);
      this.#pending.clear();
      for (const list of this.#waiters.values()) {
        for (const reject of list.map(w => w.reject)) reject(err);
      }
      this.#waiters.clear();
    };
    ws.addEventListener("error", event => failAll(event.error || new Error("Chrome DevTools WebSocket error")));
    ws.addEventListener("close", () => failAll(new Error("Chrome DevTools WebSocket closed unexpectedly")));
    ws.addEventListener("message", event => {
      const msg = JSON.parse(typeof event.data === "string" ? event.data : Buffer.from(event.data).toString("utf8"));
      if (msg.id && this.#pending.has(msg.id)) {
        const { resolve, reject } = this.#pending.get(msg.id);
        this.#pending.delete(msg.id);
        if (msg.error) reject(new Error(`${msg.error.code}: ${msg.error.message}`));
        else resolve(msg.result);
      } else if (msg.method && this.#waiters.has(msg.method)) {
        const list = this.#waiters.get(msg.method);
        this.#waiters.delete(msg.method);
        for (const w of list) w.resolve(msg.params);
      }
    });
  }

  send(method, params = {}) {
    const id = this.#nextId++;
    return new Promise((resolve, reject) => {
      this.#pending.set(id, { resolve, reject });
      this.#ws.send(JSON.stringify({ id, method, params }));
    });
  }

  waitFor(method, timeoutMs = 15000) {
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error(`Timed out waiting for CDP event ${method}`)), timeoutMs);
      const list = this.#waiters.get(method) || [];
      list.push({
        resolve: params => {
          clearTimeout(timer);
          resolve(params);
        },
        reject: err => {
          clearTimeout(timer);
          reject(err);
        }
      });
      this.#waiters.set(method, list);
    });
  }

  close() {
    this.#ws.close();
  }
}

async function launchPersistentChrome(userDataDir) {
  const proc = spawn(
    chromePath,
    [
      "--headless=new",
      "--disable-gpu",
      "--hide-scrollbars",
      "--no-first-run",
      "--no-default-browser-check",
      "--remote-debugging-port=0",
      "--remote-debugging-address=127.0.0.1",
      `--user-data-dir=${userDataDir}`,
      "about:blank"
    ],
    { stdio: ["ignore", "ignore", "pipe"] }
  );

  const browserWsUrl = await new Promise((resolve, reject) => {
    let stderr = "";
    const timer = setTimeout(() => reject(new Error(`Chrome DevTools failed to start:\n${stderr}`)), 15000);
    proc.stderr.on("data", chunk => {
      stderr += chunk.toString("utf8");
      const url = parseDevToolsWsUrl(stderr);
      if (url) {
        clearTimeout(timer);
        resolve(url);
      }
    });
    proc.once("exit", code => {
      clearTimeout(timer);
      reject(new Error(`Chrome exited early (${code}):\n${stderr}`));
    });
  });

  try {
    const { origin } = new URL(browserWsUrl.replace(/^ws:/, "http:"));
    const targets = await fetch(`${origin}/json/list`).then(r => r.json());
    const pageTarget = targets.find(t => t.type === "page" && t.webSocketDebuggerUrl) || targets[0];
    if (!pageTarget?.webSocketDebuggerUrl) {
      throw new Error("No page target exposed by headless Chrome");
    }

    const ws = new WebSocket(pageTarget.webSocketDebuggerUrl);
    await new Promise((resolve, reject) => {
      ws.addEventListener("open", resolve, { once: true });
      ws.addEventListener("error", err => reject(err.error || new Error("WebSocket connection failed")), { once: true });
    });
    const cdp = new CdpClient(ws);
    await cdp.send("Page.enable");
    return { proc, cdp };
  } catch (err) {
    if (!proc.killed) proc.kill("SIGKILL");
    throw err;
  }
}

async function renderBatch(cdp, specs, targetDir, { width, height, isPad }) {
  fs.mkdirSync(targetDir, { recursive: true });
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "pesto-frame-"));
  const outPaths = [];
  try {
    await cdp.send("Emulation.setDeviceMetricsOverride", {
      width,
      height,
      deviceScaleFactor: 1,
      mobile: false
    });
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
      const loaded = cdp.waitFor("Page.loadEventFired");
      await cdp.send("Page.navigate", { url: `file://${htmlPath}` });
      await loaded;
      const shot = await cdp.send("Page.captureScreenshot", { format: "png", fromSurface: true });
      fs.writeFileSync(outPath, Buffer.from(shot.data, "base64"));
      outPaths.push(outPath);
    }
    stripAlphaToOpaquePngBatch(outPaths);
    for (const outPath of outPaths) {
      const sipsOut = execFileSync("sips", ["-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", outPath], {
        encoding: "utf8",
      });
      if (!sipsOut.includes(`pixelWidth: ${width}`) || !sipsOut.includes(`pixelHeight: ${height}`) || !sipsOut.includes("hasAlpha: no")) {
        throw new Error(`Invalid output for ${outPath}:\n${sipsOut}`);
      }
      console.log(`framed ${path.relative(root, outPath)} (${width}x${height}, opaque RGB)`);
    }
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
  return outPaths.length;
}

async function main() {
  if (!fs.existsSync(chromePath)) {
    console.error(`Chrome not found at ${chromePath}`);
    process.exit(1);
  }
  fs.rmSync(outBase, { recursive: true, force: true });
  const profileDir = fs.mkdtempSync(path.join(os.tmpdir(), "pesto-chrome-profile-"));
  let proc = null;
  let cdp = null;
  try {
    ({ proc, cdp } = await launchPersistentChrome(profileDir));
    const iphoneCount = await renderBatch(cdp, iphoneSpecs, path.join(outBase, "iphone"), {
      width: 1320,
      height: 2868,
      isPad: false
    });
    const ipadCount = await renderBatch(cdp, ipadSpecs, path.join(outBase, "ipad"), {
      width: 2752,
      height: 2064,
      isPad: true
    });
    console.log(`Done: ${iphoneCount} iPhone + ${ipadCount} iPad framed screenshots in ${path.relative(root, outBase)}`);
  } finally {
    try {
      cdp?.close();
    } catch {}
    if (proc && !proc.killed) {
      proc.kill("SIGTERM");
      setTimeout(() => {
        if (!proc.killed) proc.kill("SIGKILL");
      }, 1500).unref();
    }
    fs.rmSync(profileDir, { recursive: true, force: true });
  }
}

if (import.meta.url === `file://${process.argv[1]}`) {
  main().catch(err => {
    console.error(err);
    process.exit(1);
  });
}
