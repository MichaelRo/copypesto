// SPDX-License-Identifier: MIT
// Which App Store localizations a run may touch (ADR 0096: English only until a reviewed language is ready).

export const DEFAULT_LOCALES = ["en-US"];

export function allowedLocales(value) {
  const codes = (value ?? "").split(",").map(code => code.trim()).filter(Boolean);
  return codes.length > 0 ? [...new Set(codes)] : [...DEFAULT_LOCALES];
}

export function filterLocales(all, allowed) {
  return Object.fromEntries(Object.entries(all).filter(([code]) => allowed.includes(code)));
}

export function localesToRemove(existing, allowed) {
  return existing.filter(item => !allowed.includes(item.locale));
}
