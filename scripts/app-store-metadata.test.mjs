// SPDX-License-Identifier: MIT
import assert from "node:assert/strict";
import path from "node:path";
import test from "node:test";
import {
  buildVersionLocalizationAttributes,
  hasReleasedVersion,
  parseEnglishDoc,
  resolveReviewDetailId,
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
  assert.equal(errors.length, 3);
});

test("whenWhatsNewIsLongOrStockPhrased_thenValidationFails", () => {
  const base = parseEnglishDoc(docPath);
  const problems = whatsNew => {
    const errors = [];
    validateAll({ ...base, whatsNew }, {}, msg => errors.push(msg));
    return errors;
  };
  const bullets = count => `A short line.\n${"• One change\n".repeat(count)}`;
  assert.deepEqual(problems(bullets(8)), []);
  assert.match(problems(bullets(9))[0], /too long to read \(\d+ characters, 9 bullets\)/);
  assert.match(problems(`A short line.\n• ${"a".repeat(1000)}`)[0], /too long to read/);
  assert.match(problems("A short line.\n• Seamless, powerful search")[0], /Seamless, powerful/);
  assert.match(problems("A short line.\n• Want more?")[0], /asks a question/);
});

test("whenWhatsNewHasExclamationOrStartsWithBullet_thenValidationFails", () => {
  const base = parseEnglishDoc(docPath);
  const errors = [];
  validateAll(
    { ...base, whatsNew: "• Exciting update!" },
    {},
    msg => errors.push(msg)
  );
  assert.equal(errors.length, 2);
  assert.ok(errors.some(e => e.includes("exclamation mark")));
  assert.ok(errors.some(e => e.includes("short prose sentence")));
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

test("whenReviewDetailIsMissingFromVersionResponse_thenResolvesViaEndpointOrReturnsNull", async () => {
  const fromIncluded = await resolveReviewDetailId(
    { id: "v1", relationships: { appStoreReviewDetail: { data: { id: "rd-1" } } } },
    [{ type: "appStoreReviewDetails", id: "rd-1" }],
    async () => {
      throw new Error("should not fetch when included");
    }
  );
  assert.equal(fromIncluded, "rd-1");

  const fromEndpoint = await resolveReviewDetailId(
    { id: "v2" },
    [],
    async versionId => ({ id: `rd-for-${versionId}` })
  );
  assert.equal(fromEndpoint, "rd-for-v2");

  const missing = await resolveReviewDetailId({ id: "v3" }, [], async () => null);
  assert.equal(missing, null);
});
