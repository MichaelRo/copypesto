// SPDX-License-Identifier: MIT
import assert from "node:assert/strict";
import path from "node:path";
import test from "node:test";
import { parseEnglishDoc, validateAll } from "./upload-app-store-metadata.mjs";

const docPath = path.resolve(import.meta.dirname, "../docs/app-store-ios.md");

test("whenEnglishAppStoreDocIsParsed_thenAllLimitsAndRulesPass", () => {
  const en = parseEnglishDoc(docPath);
  const errors = [];
  validateAll(en, {}, msg => errors.push(msg));
  assert.deepEqual(errors, []);
  assert.ok(en.keywords.split(",").includes("copypesto"));
});

test("whenKeywordsDuplicateTitleOrContainEmDash_thenValidationFails", () => {
  const base = parseEnglishDoc(docPath);
  const errors = [];
  validateAll(
    { ...base, promo: "Search—everything", keywords: base.keywords.replace("private", "mac") },
    {},
    msg => errors.push(msg)
  );
  assert.equal(errors.length, 2);
});
