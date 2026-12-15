# success.md — StockedAttributes BC 28+ uplift

Definition of done for `war-plans/stocked-attributes-bc28.md`. Each criterion is testable. A phase
is complete only when every criterion in it passes. Criteria marked **[runtime]** cannot be proven
by the compiler and need a BC 28 sandbox — if none exists, mark them `UNVERIFIED` explicitly rather
than assuming.

## Phase 0 — Manifest and symbol baseline

- `app.json` reads `"platform": "28.0.0.0"`, `"application": "28.0.0.0"`, `"runtime": "17.0"`,
  `"version": "28.0.0.0"` (or the minor resolved by `(variable: bc28-minimum-minor)`).
- Symbol download reports **5 packages at 28.x**: Application, Base Application, Business
  Foundation, System, System Application.
- `al compile` exits 0 with no errors.
- `"target": "Cloud"` is unchanged and `idRanges` is still `50100..50199`.
- Table 7507, pages 7511/7514 and `Item Attribute Management.InheritAttributesFromItem` are
  confirmed present at the declared minimum application version, and the evidence is recorded.

## Phase 1 — Critical and High defects

- **Move 3 (revised)** — `SetCurrentKey(AttributeValueID)` is **still present and unchanged** in
  both `GetAttributeSetID` (`StkAttributeSetEntry.Table.al:69`) and `GetTemplateSetID`
  (`StkAttributeTemplateEntry.Table.al:83`). Issue 10's recommended key change was **not** applied.
  `grep -rn 'SetCurrentKey(AttributeID' src/` returns nothing.
- **Move 3** — the tree-node re-read after `Insert(true)` is unconditional in **both** table
  procedures, and the `Insert`-branch asymmetry between them is gone.
- **Move 3** — a read-only audit codeunit reports set IDs covering identical attribute/value
  combinations. It has been run and its result recorded.
- **Move 3** — **[runtime]** A set ID resolved before the change equals the one resolved after.
  This is the criterion that proves nothing re-hashed; if it fails, the sort key was altered and
  the change must be reverted.
- **Move 3** — a repair codeunit exists **only if** the audit found duplicates. A clean audit means
  no migration is required, because nothing re-hashes.
- **Move 3** — `PERFORMANCE_IMPROVEMENTS.md` Issue 10 is annotated in place recording that its
  correctness claim does not hold and why (`Item Attribute Value.ID` is `AutoIncrement`, therefore
  globally unique, therefore the traversal order is total and path-independent).
- **Issue 7a** — `StkAttributeDocEntryMgmt.Codeunit.al` line 334 targets `NewLineRecordRef`, not
  `SourceRecordRef`. No `UpdateRecordRef(SourceRecordRef, …)` call remains inside the new-line
  loop.
- **Issue 7b** — an idempotency guard precedes `AddLine`, filtering on document key + item no. +
  variant code.
- **Issue 8** — `ItemVariant.TableExt.al` declares `key(PTEStkAttributeSet; "Item No.",
  PTEStkAttributeSetId)`.
- **Issue 6** — `CreateAllPossibleVariants` commits on a watermark; `LockTable()` scope is per
  batch, not per run.
- **Issue 6 prerequisite** — `RemoveCurrentVariants` no longer performs an unconditional
  destructive delete before the generation loop (either reconciles, or is removed in favour of
  `CreateVariant`'s existing reuse path).
- **Issue 1** — a trie cache survives a whole `CreateAllPossibleVariants` run and is cleared at its
  start. It is held on codeunit 50100, not reconstructed inside the table procedure.
- **Issue 11** — no `trigger OnRun()` exists anywhere in `src/`. `grep -rn "trigger OnRun" src/`
  returns nothing. The string `'London'` does not appear in `src/`.
- `al compile` exits 0.

## Phase 2 — Mechanical refactors

- Every `.al` file in `src/` begins with `namespace DaveSinclair.StockedAttributes.<area>;`, area
  matching the folder (`.Setup`, `.Inventory.Item`, `.Inventory.StockedAttribute`).
- `git diff --stat` for the namespace move shows **insertions only** — zero deletions in any file
  that should have gained only a `namespace` line and a `using` block.
- No behavioural change in Phase 2: the Phase 1 tests (once Move 13 lands) still pass unchanged.
- Codeunits 50104 and 50106 carry the `PTE` prefix; their object **IDs are unchanged**.
- `grep -rin "directdebit" src/` returns nothing.
- `PTEStkAttributeAdmin` and `PTEStkAttributeUser` permission set objects exist.
- `PTEStkAttributeAdmin` grants Insert/Modify/Delete on base table 7507.
- The user-facing permission set does not break variant resolution — either it grants insert on
  tables 50101/50102, or `EntryPageFindVariant` no longer inserts. **[runtime]** Verified by
  configuring a document line as a non-admin user on a combination never generated before.
- `al compile` exits 0.

## Phase 3 — 7507 write-through and tests

- `CreateVariant` writes one `Item Var. Attr. Value Mapping` row per attribute in the set, keyed on
  `Item No.` + `Variant Code`.
- Variant deletion removes the corresponding 7507 rows — no orphans.
- A **Rebuild Attribute Mapping** action exists on the Item Card and regenerates 7507 for one item
  without regenerating variants.
- **[runtime]** Page 7511 `Item Variant Attribute Editor` on a generated variant shows the
  attribute values.
- **[runtime]** Base `FindItemsByAttributes` returns the item when filtered on a generated
  variant's attribute values.
- **[runtime]** 7507 rows **survive** an attribute change on the parent Item. This is the criterion
  that proves `Inherited-From Table ID` / `Inherited-From Key Value` were written correctly; it is
  the single most likely silent failure in the plan.
- A test app is registered in `.AL-Go/settings.json` `testFolders` and its dependencies resolve.
- Four test codeunits pass:
  1. Set-ID determinism — one combination, two read paths, one set ID.
  2. Variant generation — a 3×2 template yields exactly 6 variants with 6 distinct set IDs;
     re-running yields 6, not 12.
  3. Idempotent line insert — 3 combinations produce 3 lines with 3 **distinct** descriptions; a
     re-run adds none.
  4. 7507 write-through — one row per attribute per variant, surviving a parent-item change.
- Every test asserts a non-zero fixture count before asserting anything about it, so an empty
  fixture fails loudly rather than passing vacuously.

## Whole-mission gates

- `grep -rn '(variable:' war-plans/stocked-attributes-bc28.md ledger.md` prints nothing.
- `app.json` still declares `"target": "Cloud"`, no dependencies beyond the base application, and
  all objects remain within `50100..50199`. UCI exposure stays $0.
- No base-application object is modified. Every base-behaviour hook is still an event subscriber or
  an extension object.
- `WIKI.md` is updated to describe the BC 28 target, the 7507 write-through, the new permission
  sets, the renamed codeunits and the test app. The current wiki documents BC 20 behaviour and will
  otherwise be actively misleading.
- `PERFORMANCE_IMPROVEMENTS.md` priority table is annotated with what was fixed and what was
  deliberately deferred (Issues 2 partial, 3, 4, 5, 9).

## Explicitly out of scope — not failures

These were decided against in recon. Their absence does not block sign-off:

- Headless resolver and no-modal-under-agent guard — **but see consequence 1 in the warplan; this
  is the one omission with a live consequence for the feature that was chosen.**
- Copilot natural-language entry page.
- API pages and external business events.
- An own agent implementing `IAgentFactory` / `IAgentTaskExecution`.
- Subscribing to Sales Order Agent events (blocked — the SOA app is not in the global symbol set).
- Converging storage onto 7507 and retiring the trie.
- Issues 3, 4, 5, 9 and the remainder of 2 from `PERFORMANCE_IMPROVEMENTS.md`.
