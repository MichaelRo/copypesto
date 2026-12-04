# 0097. One card menu order on the Mac and the iPhone, and a menu that acts on the selection

Status: Accepted (owner, 2026-12-03)

Amends ADR 0075 (Make Snippet leaves the iPhone's card menu for the clip's details), ADR 0089 (Mark is one submenu, and
works on a selection) and ADR 0003 (Mark as Sensitive, Treat as Secret and Hide Again sit in a Privacy submenu). The rest
of each stands.

## Context
- The Mac's card menu grew to about 30 rows with Delete in the middle, and the iPhone's menu had a different order of
  the same actions. Several selected cards had a bar that acted on the whole selection for only some actions.
- New Collection was reachable only from the chip bar, so filing a clip in a new collection took two steps.

## Decision
- **One Core type, `CardMenuModel`**, takes the facts of a clip and returns ordered groups of items. Both platforms draw
  what it says. Mac groups: Use, Open, Organize, Privacy (one submenu), then Delete alone and last, with its in-shelf
  confirmation. iPhone: a top row of Copy, Share (Show on a hidden clip), Pin and Delete, then Open, Organize and Privacy
  groups; there is no Delete at the bottom and no More.
- **A key equivalent appears only on the item it triggers.** Show and Hide Again are one reveal state and share ⌘E.
- **New Collection… is the last entry of Move to Collection (Mac) and Add to Collection (iPhone).** It asks for a name
  with the existing creator and makes the collection and files the clips in it as one Undo step (`CollectionStore.create(_:moving:)`).
  A clip dropped on the + button does the same.
- **A smart collection is never a target** (`CollectionTargets`): not in the menus, not as a drop.
- **A selection of several cards:** Mark, Mark as (Not) Sensitive, Pin and Move to Collection apply to every selected
  clip in the selection bar and in a card's menu, each as one Undo step (`ShelfBulk`). The iPhone's bar gains Mark and
  Mark as Sensitive. A hidden secret is never changed by a bulk action, because its Show and Not a Secret ask for Touch
  ID one clip at a time (ADR 0003, 0090); the person is told how many were left out.
- **Privacy on a selection** (December 3, note 3): the bar's privacy button is a Privacy menu on both platforms, with
  Mark as Sensitive and Treat as Secret. Treat as Secret hides every unmasked text in the selection, and every other
  clip holding the same text, in one save and one Undo step that forgets everything it taught
  (`StorageService.treatAsSecret(ids:)`, `ShelfBulk.treatAsSecretTargets`); the Undo banner counts what it hid. Not a
  Secret and Always Cover Clips from an app are not offered for several clips.
- **Make Snippet… on the iPhone** is offered in the clip's details, not in the long-press menu, to keep the menu to an
  icon row and nine rows.
- Marks stay at the six colors.

## Consequences
- The UI tests that chose a Mac menu item by its old place (Mark as Sensitive, Hide) choose it under Privacy.
- A snapshot of the shelf's menus and the selection bars changes; `make pictures` retakes them.

## Docs affected
- `decisions/README.md`
- `README.md`; `docs/feature-reference.md`; `docs/guide/using-pesto.md`; `docs/design/ios-library.md`
