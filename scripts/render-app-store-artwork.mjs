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
    cards: [
      { kind: "code", cx: 2406, cy: 922, width: 384, height: 300, rotateDeg: -2.5, zIndex: 1 },
      { kind: "secret", cx: 2838, cy: 926, width: 384, height: 300, rotateDeg: 2.0, zIndex: 2 },
      { kind: "swatch", cx: 2406, cy: 1242, width: 384, height: 300, rotateDeg: 1.8, zIndex: 3 },
      { kind: "jar", cx: 2838, cy: 1242, width: 384, height: 300, rotateDeg: -2.2, zIndex: 4 },
    ],
    pill: { cx: 2622, cy: 1454, width: 650, height: 76, zIndex: 5 },
    pin: { cx: 3012, cy: 1102, size: 58, zIndex: 6 },
  },
  {
    id: "header",
    label: "Dedicated Header (21:9)",
    width: 3840,
    height: 1646,
    safeArea: { x: 1097, y: 493, width: 1646, height: 661 },
    cards: [
      { kind: "swatch", cx: 1464, cy: 778, width: 284, height: 356, rotateDeg: -2.5, zIndex: 1 },
      { kind: "secret", cx: 1768, cy: 766, width: 284, height: 356, rotateDeg: 1.5, zIndex: 2 },
      { kind: "code", cx: 2072, cy: 778, width: 284, height: 356, rotateDeg: -1.5, zIndex: 3 },
      { kind: "jar", cx: 2376, cy: 768, width: 284, height: 356, rotateDeg: 2.5, zIndex: 4 },
    ],
    pill: { cx: 1920, cy: 1026, width: 560, height: 68, zIndex: 5 },
    pin: { cx: 2504, cy: 616, size: 50, zIndex: 6 },
  },
  {
    id: "search",
    label: "Dedicated Search (3:2)",
    width: 3840,
    height: 2560,
    safeArea: { x: 836, y: 765, width: 2168, height: 1030 },
    tray: { x: 1068, y: 880, width: 1704, height: 800, radius: 46 },
    cards: [
      { kind: "swatch", cx: 1320, cy: 1218, width: 410, height: 500, rotateDeg: -4.0, zIndex: 1 },
      { kind: "code", cx: 1695, cy: 1192, width: 430, height: 520, rotateDeg: -1.2, zIndex: 2 },
      { kind: "secret", cx: 2105, cy: 1184, width: 454, height: 544, rotateDeg: 1.4, zIndex: 4, featured: true },
      { kind: "jar", cx: 2515, cy: 1218, width: 410, height: 500, rotateDeg: 4.0, zIndex: 3 },
    ],
    pill: { cx: 1920, cy: 1588, width: 920, height: 108, zIndex: 5, showShortcut: true },
    pin: { cx: 2700, cy: 985, size: 72, zIndex: 6 },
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

function buildCardHtml(card) {
  const left = (card.cx - card.width / 2).toFixed(1);
  const top = (card.cy - card.height / 2).toFixed(1);
  const radius = (card.width * 0.095).toFixed(1);
  const border = Math.max(1.5, Number((card.width * 0.0045).toFixed(2)));
  const padTop = (card.width * 0.075).toFixed(1);
  const padSide = (card.width * 0.075).toFixed(1);
  const padBot = (card.width * 0.065).toFixed(1);
  const baseStyle = `left:${left}px;top:${top}px;width:${card.width}px;height:${card.height}px;border-radius:${radius}px;border:${border}px solid rgb(43 47 42 / 0.22);transform:rotate(${card.rotateDeg}deg);z-index:${card.zIndex};`;
  const featuredClass = card.featured ? " card-featured" : "";

  if (card.kind === "swatch") {
    return `<div class="card card-swatch${featuredClass}" style="${baseStyle}padding:${padTop}px ${padSide}px ${padBot}px;border-color:rgb(25 56 33 / 0.24);">
      <div class="swatch-bottom">
        <div class="swatch-hex">#3F7D4E</div>
        <div class="card-footer swatch-footer">
          <span>Figma &middot; 3m ago</span>
          <svg class="footer-icon swatch-icon" viewBox="0 0 20 16" aria-hidden="true">
            <path d="M2 2.5A1.5 1.5 0 0 1 3.5 1h4.17a1.5 1.5 0 0 1 1.06.44L10 2.7h6.5A1.5 1.5 0 0 1 18 4.2v8.3A1.5 1.5 0 0 1 16.5 14h-13A1.5 1.5 0 0 1 2 12.5v-10Z"/>
          </svg>
        </div>
      </div>
    </div>`;
  }

  if (card.kind === "secret") {
    return `<div class="card card-cream card-secret${featuredClass}" style="${baseStyle}padding:${padTop}px ${padSide}px ${padBot}px;">
      <div class="secret-top">
        <div class="secret-body">
          <svg class="secret-lock" viewBox="0 0 14 18" aria-hidden="true">
            <path d="M3.5 7V5a3.5 3.5 0 1 1 7 0v2h.75A1.75 1.75 0 0 1 13 8.75v6.5A1.75 1.75 0 0 1 11.25 17h-8.5A1.75 1.75 0 0 1 1 15.25v-6.5A1.75 1.75 0 0 1 2.75 7h.75Zm1.5 0h4V5a2 2 0 1 0-4 0v2Z"/>
          </svg>
          <div class="secret-mono">ghp_&#8226;&#8226;&#8226;&#8226;&#8226;&#8226;&#8226;&#8226;<br>GitHub PAT</div>
        </div>
        <svg class="secret-eye" viewBox="0 0 24 16" fill="none" aria-hidden="true">
          <path d="M1.5 8C3.8 4 7.6 2 12 2s8.2 2 10.5 6c-2.3 4-6.1 6-10.5 6S3.8 12 1.5 8Z" stroke="#8A8F88" stroke-width="2"/>
          <circle cx="12" cy="8" r="2.75" fill="#8A8F88"/>
        </svg>
      </div>
      <div class="card-footer">
        <span>7m ago</span>
        <span class="footer-icons">
          <span>Token</span>
          <svg class="footer-icon" viewBox="0 0 20 16" aria-hidden="true">
            <path d="M2 2.5A1.5 1.5 0 0 1 3.5 1h4.17a1.5 1.5 0 0 1 1.06.44L10 2.7h6.5A1.5 1.5 0 0 1 18 4.2v8.3A1.5 1.5 0 0 1 16.5 14h-13A1.5 1.5 0 0 1 2 12.5v-10Z"/>
          </svg>
        </span>
      </div>
    </div>`;
  }

  if (card.kind === "code") {
    return `<div class="card card-cream card-code${featuredClass}" style="${baseStyle}padding:${padTop}px ${padSide}px ${padBot}px;">
      <pre class="code-body">func crush(_ basil: [Leaf]) -&gt; Pesto {
  // Toast the pine nuts first.</pre>
      <div class="card-footer">
        <span>Xcode &middot; 58m ago</span>
        <svg class="footer-icon" viewBox="0 0 20 16" aria-hidden="true">
          <path d="M2 2.5A1.5 1.5 0 0 1 3.5 1h4.17a1.5 1.5 0 0 1 1.06.44L10 2.7h6.5A1.5 1.5 0 0 1 18 4.2v8.3A1.5 1.5 0 0 1 16.5 14h-13A1.5 1.5 0 0 1 2 12.5v-10Z"/>
        </svg>
      </div>
    </div>`;
  }

  return `<div class="card card-jar${featuredClass}" style="${baseStyle}">
    <svg class="jar-scene" viewBox="0 0 360 360" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      <rect width="360" height="360" fill="#EFE7D8"/>
      <rect x="0" y="264" width="360" height="96" fill="#C67F5E"/>
      <rect x="0" y="264" width="360" height="4" fill="#D69577"/>
      <g transform="translate(232 146) rotate(22)">
        <path d="M0 32C6 10 28 -4 52 2C44 26 24 40 0 32Z" fill="#346B43"/>
        <path d="M4 30Q26 17 48 4" stroke="#234C2E" stroke-width="2" fill="none" stroke-linecap="round"/>
      </g>
      <g transform="translate(234 188) rotate(48)">
        <path d="M0 28C8 8 30 -2 54 6C42 28 22 38 0 28Z" fill="#428052"/>
        <path d="M4 26Q26 16 49 8" stroke="#2C5E39" stroke-width="2" fill="none" stroke-linecap="round"/>
      </g>
      <rect x="108" y="96" width="144" height="202" rx="30" fill="#3B7549"/>
      <rect x="108" y="96" width="144" height="202" rx="30" fill="none" stroke="#2D5D39" stroke-width="3"/>
      <rect x="118" y="114" width="10" height="164" rx="5" fill="#FFFFFF" fill-opacity="0.16"/>
      <circle cx="136" cy="118" r="3" fill="#254E2F"/>
      <circle cx="164" cy="114" r="2.5" fill="#599667"/>
      <circle cx="206" cy="118" r="3.5" fill="#254E2F"/>
      <circle cx="232" cy="132" r="2.5" fill="#6AA878"/>
      <circle cx="128" cy="150" r="2.8" fill="#599667"/>
      <circle cx="228" cy="162" r="3" fill="#254E2F"/>
      <circle cx="134" cy="238" r="3.2" fill="#254E2F"/>
      <circle cx="160" cy="258" r="2.8" fill="#6AA878"/>
      <circle cx="198" cy="248" r="3.5" fill="#254E2F"/>
      <circle cx="224" cy="266" r="2.6" fill="#599667"/>
      <circle cx="144" cy="276" r="2.5" fill="#599667"/>
      <circle cx="184" cy="280" r="3" fill="#254E2F"/>
      <rect x="130" y="84" width="100" height="16" rx="4" fill="#32663F"/>
      <rect x="122" y="60" width="116" height="28" rx="8" fill="#C9A875"/>
      <rect x="122" y="60" width="116" height="7" rx="4" fill="#D8BA8B"/>
      <rect x="122" y="82" width="116" height="6" rx="3" fill="#AD8C5B"/>
      <rect x="124" y="148" width="112" height="76" rx="10" fill="#F4F0E6" stroke="#D8D1C2" stroke-width="2"/>
      <text x="180" y="176" text-anchor="middle" font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Display', sans-serif" font-size="11.5" font-weight="600" letter-spacing="1.4" fill="#666C65">GENOA</text>
      <text x="180" y="203" text-anchor="middle" font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Display', sans-serif" font-size="19" font-weight="700" letter-spacing="0.4" fill="#1E211E">BASILICO</text>
    </svg>
    <div class="jar-pills">
      <div class="jar-pill">
        <svg class="jar-phone-icon" viewBox="0 0 12 18" aria-hidden="true">
          <path d="M2.5.75h7A1.75 1.75 0 0 1 11.25 2.5v13a1.75 1.75 0 0 1-1.75 1.75h-7A1.75 1.75 0 0 1 .75 15.5v-13A1.75 1.75 0 0 1 2.5.75Zm0 1.5a.25.25 0 0 0-.25.25v13c0 .14.11.25.25.25h7a.25.25 0 0 0 .25-.25v-13a.25.25 0 0 0-.25-.25h-7Z"/>
        </svg>
        <span>Shared &middot; 28m ago</span>
      </div>
      <div class="jar-pill jar-pill-folder">
        <svg class="jar-folder-icon" viewBox="0 0 20 16" aria-hidden="true">
          <path d="M2 2.5A1.5 1.5 0 0 1 3.5 1h4.17a1.5 1.5 0 0 1 1.06.44L10 2.7h6.5A1.5 1.5 0 0 1 18 4.2v8.3A1.5 1.5 0 0 1 16.5 14h-13A1.5 1.5 0 0 1 2 12.5v-10Z"/>
        </svg>
      </div>
    </div>
  </div>`;
}

// The release-art ground (docs/design/release-art.md): garlic cream, a basil round low on the left and a gold round high
// on the right, both partly off the edge, and two pale basil leaves in each lower corner. Sizes follow the social card
// (1200 wide) scaled to the canvas width, so every picture Pesto ships outside the app sits on the same ground.
function leaf(x, y, angle, length, width, alpha, vein) {
  const c = length / 2;
  return `<g transform="translate(${x} ${y}) rotate(${angle})"><path d="M0 0C ${c * 0.5} ${-width} ${c * 1.6} ${-width} ${length} 0C ${c * 1.6} ${width} ${c * 0.5} ${width} 0 0Z" fill="#2F7A49" fill-opacity="${alpha}"/><path d="M${length * 0.08} 0L${length * 0.86} 0" stroke="#FAF7EE" stroke-opacity="0.7" stroke-width="${vein}" stroke-linecap="round"/></g>`;
}

export function releaseArtGround(width, height) {
  const u = width / 1200;
  const n = (v) => Number(v.toFixed(1));
  const leaves = [
    leaf(n(-14 * u), n(height - 12 * u), -38, n(150 * u), n(34 * u), 0.28, n(2 * u)),
    leaf(n(18 * u), n(height + 10 * u), -64, n(118 * u), n(27 * u), 0.2, n(2 * u)),
    leaf(n(width + 14 * u), n(height - 8 * u), -142, n(150 * u), n(34 * u), 0.28, n(2 * u)),
    leaf(n(width - 18 * u), n(height + 12 * u), -116, n(118 * u), n(27 * u), 0.2, n(2 * u)),
  ].join("");
  return `<svg class="ground" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}" aria-hidden="true">
<defs><linearGradient id="cream" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FAF7EE"/><stop offset="1" stop-color="#F6EFD9"/></linearGradient></defs>
<rect width="${width}" height="${height}" fill="url(#cream)"/>
<circle cx="${n(70 * u)}" cy="${n(height - 30 * u)}" r="${n(300 * u)}" fill="#2F7A49" fill-opacity="0.055"/>
<circle cx="${n(width - 50 * u)}" cy="${n(40 * u)}" r="${n(250 * u)}" fill="#C9A227" fill-opacity="0.1"/>
${leaves}
</svg>`;
}

export function buildArtworkHtml(spec, { debugGuides = false } = {}) {
  const { width, height, safeArea, tray, cards, pill, pin } = spec;
  const inner = insetRect(safeArea, 0.1);
  const pinLeft = pin.cx - pin.size / 2;
  const pinTop = pin.cy - pin.size / 2;
  const pinRim = Math.max(2, Number((pin.size * 0.045).toFixed(2)));
  const trayHtml = tray
    ? `<div class="shelf-tray" style="left:${tray.x}px;top:${tray.y}px;width:${tray.width}px;height:${tray.height}px;border-radius:${tray.radius}px;"></div>`
    : "";
  const shortcutHtml = pill.showShortcut
    ? `<span class="search-kbd" aria-hidden="true">&#x21E7;&#x2318;V</span>`
    : "";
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
    background: #FAF7EE;
  }
  .ground { position: absolute; inset: 0; }
  .shelf-tray {
    position: absolute;
    z-index: 0;
    background: rgb(255 253 249 / 0.72);
    border: 2.5px solid rgb(43 47 42 / 0.16);
    box-shadow:
      0 24px 64px -12px rgb(47 122 73 / 0.16),
      0 6px 18px rgb(43 47 42 / 0.08),
      inset 0 2px 0 rgb(255 255 255 / 0.85);
  }
  .card {
    position: absolute;
    container-type: inline-size;
    overflow: hidden;
    display: flex;
    flex-direction: column;
    box-shadow:
      0 4px 10px rgb(43 47 42 / 0.08),
      0 26px 56px -12px rgb(43 47 42 / 0.22);
  }
  .card-featured {
    border: 4px solid #2F7A49 !important;
    box-shadow:
      0 12px 24px rgb(47 122 73 / 0.18),
      0 36px 72px -12px rgb(31 54 38 / 0.34);
  }
  .card-cream {
    background: linear-gradient(180deg, #FDFCF8 66%, #EEF2EE 100%);
    justify-content: space-between;
  }
  .card-footer {
    display: flex;
    align-items: center;
    justify-content: space-between;
    color: #666C65;
    font-size: 5.5cqw;
    font-weight: 500;
  }
  .footer-icons {
    display: inline-flex;
    align-items: center;
    gap: 2.2cqw;
  }
  .footer-icon {
    height: 5.4cqw;
    width: auto;
    fill: #666C65;
  }
  .card-swatch {
    background: #3F7D4E;
    justify-content: flex-end;
  }
  .swatch-bottom { display: flex; flex-direction: column; gap: 3.5cqw; }
  .swatch-hex {
    color: #FFFFFF;
    font-size: 12.2cqw;
    font-weight: 700;
    letter-spacing: -0.02em;
    line-height: 1.05;
  }
  .swatch-footer { color: rgb(255 255 255 / 0.84); }
  .swatch-icon { height: 5.4cqw; width: auto; fill: rgb(255 255 255 / 0.90); }
  .secret-top {
    display: flex;
    align-items: flex-start;
    justify-content: space-between;
    gap: 3cqw;
  }
  .secret-body {
    display: flex;
    align-items: flex-start;
    gap: 2.8cqw;
    min-width: 0;
  }
  .secret-lock {
    width: 5.6cqw;
    height: auto;
    fill: #5D635C;
    margin-top: 1cqw;
    flex-shrink: 0;
  }
  .secret-mono {
    font-family: "SF Mono", ui-monospace, Menlo, monospace;
    font-size: 9cqw;
    font-weight: 500;
    line-height: 1.35;
    color: #1E211E;
    letter-spacing: -0.02em;
  }
  .secret-eye {
    width: 10.2cqw;
    height: auto;
    flex-shrink: 0;
    margin-top: 0.4cqw;
  }
  .code-body {
    font-family: "SF Mono", ui-monospace, Menlo, monospace;
    font-size: 8.4cqw;
    font-weight: 500;
    line-height: 1.36;
    color: #1E211E;
    white-space: pre-wrap;
    word-break: break-word;
    letter-spacing: -0.02em;
  }
  .card-jar { position: absolute; padding: 0; background: #EFE7D8; }
  .jar-scene { position: absolute; inset: 0; width: 100%; height: 100%; display: block; }
  .jar-pills {
    position: relative;
    z-index: 1;
    margin-top: auto;
    padding: 0 5.5cqw 5.5cqw;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 2.5cqw;
  }
  .jar-pill {
    display: inline-flex;
    align-items: center;
    gap: 2cqw;
    padding: 1.8cqw 3.8cqw;
    border-radius: 999px;
    background: rgb(255 255 255 / 0.88);
    border: 1.5px solid rgb(43 47 42 / 0.14);
    font-size: 4.9cqw;
    font-weight: 500;
    color: #2B2F2A;
    line-height: 1.1;
    white-space: nowrap;
  }
  .jar-pill-folder { padding: 1.8cqw 3.2cqw; }
  .jar-phone-icon { height: 4.8cqw; width: auto; fill: #2B2F2A; }
  .jar-folder-icon { height: 4.6cqw; width: auto; fill: #2B2F2A; }
  .search-pill {
    position: absolute;
    border-radius: 999px;
    display: flex;
    align-items: center;
    justify-content: center;
    gap: ${Math.round(pill.height * 0.26)}px;
    padding: 0 ${Math.round(pill.height * 0.45)}px;
    background: rgb(255 253 249 / 0.94);
    backdrop-filter: blur(20px);
    border: 2.5px solid rgb(47 122 73 / 0.35);
    box-shadow:
      0 14px 36px rgb(31 54 38 / 0.16),
      inset 0 1.5px 0 rgb(255 255 255 / 0.85);
  }
  .search-icon {
    height: 44%;
    width: auto;
    flex-shrink: 0;
  }
  .search-text {
    font-size: ${Math.round(pill.height * 0.44)}px;
    font-weight: 600;
    letter-spacing: -0.015em;
    color: #1E211E;
    line-height: 1;
    white-space: nowrap;
  }
  .search-kbd {
    margin-left: auto;
    padding: ${Math.round(pill.height * 0.12)}px ${Math.round(pill.height * 0.22)}px;
    border-radius: ${Math.round(pill.height * 0.22)}px;
    background: rgb(47 122 73 / 0.1);
    border: 1.5px solid rgb(47 122 73 / 0.24);
    font-size: ${Math.round(pill.height * 0.3)}px;
    font-weight: 600;
    color: #2F7A49;
    line-height: 1;
    white-space: nowrap;
  }
  .pin-badge {
    position: absolute;
    left: ${pinLeft}px;
    top: ${pinTop}px;
    width: ${pin.size}px;
    height: ${pin.size}px;
    border-radius: 999px;
    z-index: ${pin.zIndex};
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
    ${releaseArtGround(width, height)}
    ${trayHtml}
    ${cards.map(buildCardHtml).join("\n    ")}
    <div class="search-pill" style="left:${pill.cx - pill.width / 2}px;top:${pill.cy - pill.height / 2}px;width:${pill.width}px;height:${pill.height}px;z-index:${pill.zIndex};">
      <svg class="search-icon" viewBox="0 0 24 24" fill="none" aria-hidden="true">
        <circle cx="10.5" cy="10.5" r="7" stroke="#1E211E" stroke-width="2.6"/>
        <path d="M15.8 15.8L21 21" stroke="#1E211E" stroke-width="2.6" stroke-linecap="round"/>
      </svg>
      <span class="search-text">Search or ask</span>
      ${shortcutHtml}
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

  try {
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
  } catch (err) {
    if (!fs.existsSync(tmpPngPath) || fs.statSync(tmpPngPath).size === 0) {
      throw err;
    }
    console.warn(`chrome exited with ${err.status ?? "error"} after writing ${path.basename(tmpPngPath)}; continuing validation`);
  }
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
