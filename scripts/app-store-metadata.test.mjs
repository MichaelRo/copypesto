// SPDX-License-Identifier: MIT
import assert from "node:assert/strict";
import path from "node:path";
import test from "node:test";
import {
  buildVersionLocalizationAttributes,
  hasReleasedVersion,
  parseEnglishDoc,
  validateAll
} from "./upload-app-store-metadata.mjs";

const docPath = path.resolve(import.meta.dirname, "../docs/app-store-ios.md");

test("whenEnglishAppStoreDocIsParsed_thenAllLimitsAndRulesPass", () => {
  const en = parseEnglishDoc(docPath);
  const errors = [];
  validateAll(en, {}, msg => errors.push(msg));
  assert.deepEqual(errors, []);
  assert.ok(en.keywords.split(",").includes("copypesto"));
  assert.ok(en.whatsNew && en.whatsNew.length > 0, "expected What's New text in docs/app-store-ios.md");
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

test("whenWhatsNewExceedsLimitOrHasEmDash_thenValidationFails", () => {
  const base = parseEnglishDoc(docPath);
  const errors = [];
  validateAll(
    { ...base, whatsNew: `${"a".repeat(4001)}—bad` },
    {},
    msg => errors.push(msg)
  );
  assert.equal(errors.length, 2);
});

test("whenFirstVersionVsUpdateVersion_thenWhatsNewGatedProperly", () => {
  const base = parseEnglishDoc(docPath);
  const initialAttrs = buildVersionLocalizationAttributes(base, { isUpdate: false, overrideWhatsNew: "Custom notes" });
  assert.equal("whatsNew" in initialAttrs, false);

  const updateAttrs = buildVersionLocalizationAttributes(base, { isUpdate: true, overrideWhatsNew: "Custom notes" });
  assert.equal(updateAttrs.whatsNew, "Custom notes");

  assert.equal(hasReleasedVersion([{ attributes: { appStoreState: "PREPARE_FOR_SUBMISSION" } }]), false);
  assert.equal(hasReleasedVersion([{ attributes: { appStoreState: "READY_FOR_SALE" } }]), true);
});
