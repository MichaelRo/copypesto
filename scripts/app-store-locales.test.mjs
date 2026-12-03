// SPDX-License-Identifier: MIT
import assert from "node:assert/strict";
import test from "node:test";
import { allowedLocales, filterLocales, localesToRemove } from "./app-store-locales.mjs";

test("whenNothingIsSet_thenOnlyEnglishIsAllowed", () => {
  assert.deepEqual(allowedLocales(undefined), ["en-US"]);
  assert.deepEqual(allowedLocales(""), ["en-US"]);
  assert.deepEqual(allowedLocales(" , "), ["en-US"]);
});

test("whenListIsSet_thenCodesAreTrimmedAndDeduplicated", () => {
  assert.deepEqual(allowedLocales("en-US, de ,en-US"), ["en-US", "de"]);
});

test("whenFiltering_thenOnlyAllowedSectionsRemain", () => {
  const all = { "en-US": { name: "a" }, es: { name: "b" }, he: { name: "c" } };
  assert.deepEqual(Object.keys(filterLocales(all, ["en-US"])), ["en-US"]);
  assert.deepEqual(Object.keys(filterLocales(all, ["en-US", "he"])), ["en-US", "he"]);
});

test("whenListingRemovals_thenAllowedLocalesAreKept", () => {
  const existing = [
    { locale: "en-US", id: "1" },
    { locale: "es-ES", id: "2" },
    { locale: "he", id: "3" }
  ];
  assert.deepEqual(localesToRemove(existing, ["en-US"]).map(item => item.id), ["2", "3"]);
  assert.deepEqual(localesToRemove(existing, ["en-US", "he", "es-ES"]), []);
});
