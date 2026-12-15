# Warplan — StockedAttributes BC 28+ uplift

> A warplan is NOT a plan. A plan assumes linearity and blue-sky success; a warplan
> pre-simulates what happens when reality pushes back — **action → reaction → counteraction** —
> so a cheaper executor can run the hard "last 20%" confidently.

## Mission brief

Take StockedAttributes from BC 20 (platform/application `20.0.0.0`, runtime `9.0`) to BC 28
(`28.0.0.0`, runtime `17.0`), fix the Critical and High defects recorded in
`PERFORMANCE_IMPROVEMENTS.md`, modernise the object surface (namespaces, PTE prefix, permission
sets), and add the one new BC 28 feature the operator selected: **write generated variant
attribute values into base table 7507 `Item Var. Attr. Value Mapping`** so Microsoft's Sales Order
Agent and native `FindItemsByAttributes` can see them.

**The finding that reshaped this mission.** BC 28 base app now ships variant-level item
attributes natively. Confirmed against downloaded 28.4 symbols:

| Base object | Shape |
|---|---|
| table 7507 `Item Var. Attr. Value Mapping` | `Item No.`, `Variant Code`, `Item Attribute ID`, `Item Attribute Value ID`, `Inherited-From Table ID`, `Inherited-From Key Value` |
| page 7511 `Item Variant Attribute Editor` | `SourceTable = 5401 Item Variant`, `PageType = StandardDialog` |
| page 7514 `Item Variant Attr. Value List` | `SourceTable = 7504`, ListPart |
| cu 7500 `Item Attribute Management` | `InheritAttributesFromItem(ItemVariant, ItemCode)`, `UpdateItemVariantAttributeFromItem(ItemCode)`, `FindItemsByAttributes(...)` |

The extension's trie storage (`PTEStkAttributeTreeNode` 50101, `PTEStkAttributeSetEntry` 50102,
`Item Variant.PTEStkAttributeSetId`) now duplicates what 7507 stores flat and indexed. Operator
decision: **keep the trie authoritative, write through to 7507** — non-breaking, no data
migration, reversible.

What remains uniquely the extension's: **template-driven cartesian variant generation** and the
**three document-line attribute entry UIs**. Base BC 28 has neither.

**Operator decisions (recon rounds 1–4), all binding:**

| Decision | Value |
|---|---|
| Work site | In place on `/mnt/rojaws/Code/AL/StockedAttributes` |
| Release target | Stays a PTE, range `50100..50199` |
| Fix policy | Critical + High from `PERFORMANCE_IMPROVEMENTS.md` land **before** the new feature |
| New feature | 7507 write-through **only** |
| Storage | Write-through; trie stays authoritative |
| Live data | **Unknown → plan defensively** (upgrade codeunit + duplicate-set audit regardless) |
| 7507 sync | One-way write, extension owns; base edits silently overwritten on regeneration |
| Manifest | `application`/`platform` `28.0.0.0`, `runtime` `17.0`, `version` `28.0.0.0` |
| Namespaces | Yes, all 38 objects, root `DaveSinclair.StockedAttributes.<area>` |
| Prefix | Rename cu 50104 and cu 50106 to PTE prefix |
| Permission sets | Two — Admin + User |
| Tests | New test app, focused scope |
| Sequencing | Four phases, `al compile` green gate per phase |
| Escalation | `N=3` |

## Executor + referee

- **Executor:** Larry (`al-coder-qwen36`) via `alw edit StockedAttributes 3` — edit-in-place, git
  repo required. **Not `alw build`** — that is for scaffolded prototypes; this mission edits an
  existing tree.
- **Referee (ground truth):** `al compile` against BC 28 symbols + manifest check. Symbol
  resolution is **verified working**: a probe project at `application 28.0.0.0` / `runtime 17.0`
  pulled `Microsoft_Application`, `Base Application`, `Business Foundation`, `System`,
  `System Application` — all 28.4 — from NuGet Global Sources with no server or auth. Test
  libraries (`Library Assert`, `Any`, `Test Runner`) resolve from the same source.
- **Tailored for:** Larry regresses on whole-file rewrites. Every move below is scoped to a named
  procedure or a single small file. The namespace phase is the one unavoidable all-files change and
  is isolated in its own phase with its own gate for exactly that reason.

---

## Phase 0 — Manifest and symbol baseline

### Move 1 — Bump the manifest to BC 28

- **Action:** `app.json` only. Set `"platform": "28.0.0.0"`, `"application": "28.0.0.0"`,
  `"runtime": "17.0"`, `"version": "28.0.0.0"`. Change nothing else. Delete `.alpackages/` so
  symbols re-resolve.
- **Expected observation (success):** symbol download reports 5 packages at 28.x. `al compile`
  then either succeeds or fails **only** with errors naming base objects — not with a
  symbol-resolution failure.
- **Expected observation (failure):** `"Symbol download ... failed — no symbols. Aborting build"`,
  or `AL0185`-class "the target runtime is not supported".
- **Most-likely failure + cause:** none at the manifest step — this is verified. The real failure
  lands at the *compile* step: eight majors of base-app drift. The exposure is narrow because the
  extension depends only on `Item`, `Item Variant`, `Item Attribute`, `Item Attribute Value`,
  `Sales/Purchase/Transfer/Assembly Line`, `Item Journal Line`, `Guided Experience` and the `Field`
  virtual table — all long-stable. AL resolves objects by name across namespaces, so base-app
  namespacing alone breaks nothing.
- **Counter-move:** fix errors one object at a time, lowest file first. Do **not** let Larry
  rewrite a whole file to clear one obsoletion warning. If an error names a removed base member,
  check `MovedObjectsManifest.json` inside the Base Application `.app` before assuming it is gone.
- **Fork:** if `al compile` is green at this move → skip straight to Move 3, no remediation needed.
  If ≤ 10 errors → fix inline here. If > 10 errors → stop and record them in `ledger.md` before
  continuing; that volume means an assumption in this warplan is wrong.

### Move 2 — Confirm table 7507 exists at the declared minimum

- **Action:** the symbol feed serves 28.4 even when `application` asks for `28.0.0.0`. Confirm
  table 7507, pages 7511/7514, and `Item Attribute Management.InheritAttributesFromItem` were
  present in **28.0**, not added in a 28.x minor.
- **Expected observation (success):** documented as 28.0 → leave `application` at `28.0.0.0`.
- **Expected observation (failure):** they landed in 28.1+ → an app declaring `28.0.0.0` compiles
  against 28.4 symbols and then fails to install on a 28.0 tenant with a missing-dependency error.
- **Most-likely failure + cause:** this is the highest-probability silent defect in the whole plan.
  NuGet resolves "latest at or above", so the compiler never warns you.
- **Counter-move:** raise `application`/`platform` to the confirmed minor.
- **Fork:** confirmed 28.0 → proceed. Not confirmed, or unverifiable → set both to `28.4.0.0` and
  record `(variable: bc28-minimum-minor)`. Do **not** leave it at `28.0.0.0` on a guess.

---

## Phase 1 — Critical and High defects

Gate: `al compile` green before Phase 2 starts.

### Move 3 — Set-ID resolution: the insert race, NOT the sort key (revised)

> **Revised after symbol verification. Do not apply Issue 10's recommendation as written — it is
> harmful.** `Item Attribute Value.ID` (field 2, table 7501) carries `AutoIncrement`, which in AL
> maps to a table-level SQL IDENTITY, not a counter partitioned by the preceding PK field. So
> despite the PK being `(Attribute ID, ID)`, **`ID` is globally unique across the table**. Base BC
> relies on exactly this: `Dimension Value."Dimension Value ID"` (field 12) is also `AutoIncrement`,
> which is why `Dimension Set Tree Node` can key on `Dimension Value ID` alone. Sorting on a
> globally-unique key yields one total order with no ties; a filter changes *which* rows are read,
> not their order. **The non-determinism Issue 10 describes cannot occur.** Worse, switching to
> `SetCurrentKey(AttributeID, AttributeValueID)` is also deterministic but produces a *different*
> order, so it would re-hash every existing set — inflicting the orphaned-variant regression while
> fixing nothing.

- **Action:** three parts, in order.
  1. **Do not change the sort key** in `GetAttributeSetID`
     (`StkAttributeSetEntry.Table.al:69`) or `GetTemplateSetID`
     (`StkAttributeTemplateEntry.Table.al:83`). `SetCurrentKey(AttributeValueID)` is correct and
     matches base BC's own trie design.
  2. **Fix the insert race** at `StkAttributeSetEntry.Table.al:90`:
     ```al
     if StkAttributeTreeNode.Insert(true) then
         StkAttributeTreeNode.Get(StkAttributeTreeNode.ParentAttributeSetId, StkAttributeTreeNode.AttributeValueId);
     ```
     When `Insert` returns **false** — a concurrent session already created that node — the `Get`
     is skipped, `StkAttributeSetId` stays `0`, and the next iteration walks from parent `0`.
     Wrong trie path, wrong set ID. Make the re-read unconditional: always `Get` the node after
     the insert attempt, and `Error` if it is still absent.
  3. **Resolve the asymmetry.** `GetTemplateSetID` inverts the same condition
     (`if not … Insert(true) then`). At most one of the two can be right. Bring both to the same
     unconditional-re-read shape.
- **Expected observation (success):** compiles. Two concurrent sessions resolving the same
  new combination converge on one set ID. Existing set IDs are **unchanged** — no re-hash, so no
  migration.
- **Expected observation (failure):** the same combination still yields two set IDs under
  concurrency, or existing variants stop resolving (which would mean the sort key was changed after
  all — revert immediately).
- **Most-likely failure + cause:** Larry applies `PERFORMANCE_IMPROVEMENTS.md` Issue 10 verbatim,
  because the report is in the repo, is emphatic, and is rated Critical. That single edit re-hashes
  every set and orphans every existing variant. **This is the highest-consequence wrong move
  available in the entire plan.**
- **Counter-move:** the prompt for this move must state the prohibition explicitly, and the
  acceptance check must assert that a set ID resolved *before* the change equals the one resolved
  *after*. Ship alongside:
  1. **Audit codeunit** — read-only, walks `PTEStkAttributeTreeNode` + `PTEStkAttributeSetEntry`
     and reports set IDs covering an identical attribute/value combination. Run it first: it tells
     you whether the insert race has already corrupted live data.
  2. **Repair codeunit, only if the audit finds duplicates** — re-point affected
     `Item Variant.PTEStkAttributeSetId` at the surviving set ID. Guard with an `UpgradeTag`. Not
     needed if the audit is clean, since nothing re-hashes.
- **Fork:** audit clean → ship the race fix bare, no migration, no upgrade codeunit. Audit finds
  duplicates → they came from the race, so fix the race first, then repair the data. Either way,
  **the sort key is not touched.**
- **Residual risk to note:** global uniqueness of `Item Attribute Value.ID` depends on rows being
  created through `AutoIncrement`. A RapidStart/configuration-package import that writes explicit
  IDs could break it. Out of scope, worth a line in the wiki.

### Move 4 — Issue 7: document-line insertion (Critical)

- **Action:** two changes in `src/inventory/stkattribute/StkAttributeDocEntryMgmt.Codeunit.al`.
  1. **Line 334** — `UpdateRecordRef(SourceRecordRef, DescriptionFieldNo, ...)` inside the
     new-line loop targets the wrong RecordRef. Change to `NewLineRecordRef`. Compare against the
     four lines above it (330–333), which all correctly target `NewLineRecordRef`.
  2. **Idempotency guard** — before `AddLine` at line 327, filter the document lines on the two key
     fields plus item no. plus the buffer's `Variant Code`; skip the insert if a line already
     exists. Needed because the `Commit()` at line 161 is unavoidable (a modal page requires it),
     so the guard cannot be transaction-scoped.
- **Expected observation (success):** a 3-combination selection writes three lines with three
  different descriptions. Re-running the configurator on the same line adds nothing.
- **Expected observation (failure):** all lines still share one description, or a re-run duplicates
  lines.
- **Most-likely failure + cause:** Larry fixes line 334 and stops, treating the one-character
  RecordRef swap as the whole issue. The idempotency guard is the half with financial exposure —
  duplicate sales lines become duplicate shipments and duplicate invoices.
- **Counter-move:** treat these as two separate acceptance checks. Neither alone closes Issue 7.
- **Fork:** if the guard's field-name lookup is awkward through `RecordRef`, reuse the existing
  `FilterOnKey` helper at line 472 rather than writing new filter code.

### Move 5 — Issue 8: index on `Item Variant.PTEStkAttributeSetId` (High)

- **Action:** add a `keys` block to `src/inventory/item/ItemVariant.TableExt.al` (currently 14
  lines, no keys block):

  ```al
  keys
  {
      key(PTEStkAttributeSet; "Item No.", PTEStkAttributeSetId) { }
  }
  ```
- **Expected observation (success):** compiles; index builds on publish.
- **Expected observation (failure):** none plausible — this is the highest value-to-effort item in
  the whole report.
- **Most-likely failure + cause:** on a tenant with a large variant population the index build
  extends publish time. Not an error.
- **Counter-move:** none needed.
- **Fork:** none.

### Move 6 — Issue 6: batch the bulk variant transaction (High)

- **Action:** `StkAttributeMgmt.Codeunit.al`, `CreateAllPossibleVariants` (lines 33–77). The loop
  at line 59 runs every combination with no `Commit()`; the only commit is line 74, and only on the
  `ShowVariants` branch. Add a watermark commit every N combinations (start at 100) and scope
  `LockTable()` per batch instead of for the whole run.
- **Expected observation (success):** a 1,000-combination run commits ten times; another user can
  configure a document line during the run without blocking.
- **Expected observation (failure):** lock timeouts persist, or a mid-run failure leaves the item
  with a partial variant set and no way to resume.
- **Most-likely failure + cause:** the ordering constraint. `RemoveCurrentVariants` (line 47) runs
  destructively **before** the loop. Add batch commits without addressing that and a mid-run
  failure leaves the item with *no* variants and *committed* deletions — strictly worse than the
  all-or-nothing behaviour it replaces.
- **Counter-move:** make `RemoveCurrentVariants` reconcile instead of destroy — compute the target
  set IDs first, delete only variants whose `PTEStkAttributeSetId` is not in the target list. That
  is Issue 2 (rated Low) and it is a **hard prerequisite** for Issue 6, not an optional extra.
  Sequence: reconcile first, then batch commits.
- **Fork:** if reconcile proves too large for one round, ship Move 6 as batch-commit-only **with
  the up-front delete removed entirely** (regenerate over the top; `CreateVariant` at line 229
  already reuses an existing variant with a matching set ID). Do not ship batch commits with the
  destructive delete still in place.

### Move 7 — Issue 1: cache the trie walk (High)

- **Action:** add a `Dictionary of [Text, Integer]` keyed `ParentSetId + '|' + AttributeValueID`,
  held on codeunit 50100 so it survives a whole `CreateAllPossibleVariants` run. Consult before
  each `StkAttributeTreeNode.Get` at `StkAttributeSetEntry.Table.al:80`; populate on miss.
- **Expected observation (success):** a 1,024-combination run drops from roughly 5,000 SQL calls to
  a few hundred; the progress dialog moves visibly faster.
- **Expected observation (failure):** stale cache returns a set ID for a node another session
  deleted.
- **Most-likely failure + cause:** the cache lives on the codeunit but `GetAttributeSetID` lives on
  the *table*. Larry will be tempted to put the dictionary inside the table procedure, where it is
  reconstructed per call and caches nothing.
- **Counter-move:** pass the dictionary in by `var` from codeunit 50100, or move the cache lookup
  into the codeunit wrapper `GetAttributeSetID` at `StkAttributeMgmt.Codeunit.al:393`. Clear it at
  the start of every `CreateAllPossibleVariants` run.
- **Fork:** if threading the dictionary through the table procedure gets ugly, ship
  `SetAutoCalcFields` before the `FindSet` calls instead (Issue 3, Medium, near-zero risk) and
  defer the cache. Partial win beats a broken cache.

### Move 8 — Issue 11: delete the demo `OnRun` (High)

- **Action:** delete `trigger OnRun()` from `src/inventory/stkattribute/SearchManagement.Codeunit.al`
  (line 7). It hardcodes the search term `'London'`, runs five unbounded full-table scans, and
  calls `Page.Run` five times.
- **Expected observation (success):** compiles. `PerformSearch` is a `procedure` and is callable
  without `OnRun`, so nothing loses functionality — and the codeunit becomes unschedulable by
  construction.
- **Expected observation (failure):** a compile error means something actually calls the trigger.
- **Most-likely failure + cause:** none. This is dead scaffolding.
- **Counter-move:** if something does reference it, that reference is also demo code — delete both.
- **Fork:** none.

---

## Phase 2 — Mechanical refactors

Gate: `al compile` green before Phase 3 starts. **This phase changes no behaviour.** If a
behavioural test breaks here, a refactor was wrong — revert, do not "fix forward".

### Move 9 — Namespaces across all 38 objects

- **Action:** add `namespace DaveSinclair.StockedAttributes.<area>;` as the first line of every
  `.al` file, area mirroring the `src/` layout: `.Setup` for `src/applicationsetup/`,
  `.Inventory.Item` for `src/inventory/item/`, `.Inventory.StockedAttribute` for
  `src/inventory/stkattribute/`. Add `using` for referenced base namespaces
  (`Microsoft.Inventory.Item`, `Microsoft.Inventory.Item.Attribute`, `Microsoft.Sales.Document`,
  `Microsoft.Purchases.Document`, `Microsoft.Inventory.Journal`, `System.Environment.Configuration`).
- **Expected observation (success):** every file gains one `namespace` line plus a `using` block.
  Compile green. `git diff --stat` shows insertions only, essentially zero deletions.
- **Expected observation (failure):** `AL0185`-class unresolved-type errors, or a `git diff` that
  shows Larry rewrote file bodies.
- **Most-likely failure + cause:** **this is the known Larry failure mode.** Asked to touch 38
  files, he rewrites bodies — dropping XML doc comments, reordering procedures, silently altering
  logic that Phase 1 just corrected.
- **Counter-move:** hard rule for this move — **the only permitted edit is inserting lines at the
  top of a file.** After every round: `git diff --stat`; any file showing deletions gets
  `git checkout` and a retry with a single-file prompt. Run in batches of five files, compiling
  between batches, not all 38 at once. The pipeline's `using-normalize` step handles `using`
  ordering, so Larry need not get that perfect.
- **Fork:** if two consecutive rounds produce body rewrites → escalate at `N=3` and hand this move
  to Claude. If the operator would rather not risk it, downgrade to namespacing new objects only
  (Move 11's permission sets and Move 13's test app) and record
  `(variable: namespace-scope-reduced)`.

### Move 10 — PTE prefix on the two non-conforming codeunits

- **Action:** rename codeunit 50104 `SearchManagement` → `PTEStkAttributeSearchMgmt`, and codeunit
  50106 `StkAttributeAssistedSetupSubs` → `PTEStkAttributeAssistSetupSubs`. Update every reference.
  Also correct the copy-paste leftovers in codeunit 50105: the XML summary and the internal
  procedure name `AddDirectDebitManualSetup`, both inherited from a Direct Debit extension. Same
  for the `DirectDebitNotify` parameter name at `StkAttributeMgmt.Codeunit.al:10`.
- **Expected observation (success):** compile green, no `SearchManagement` or `DirectDebit` string
  left in `src/` except inside labels.
- **Expected observation (failure):** unresolved-reference errors from a missed call site.
- **Most-likely failure + cause:** **renaming a published object is a breaking change.** Object IDs
  are unchanged so the data survives, but an install onto a tenant holding the old app can fail on
  the name change. Live-data status is unknown — that is why this is a fork, not a given.
- **Counter-move:** IDs stay 50104 and 50106. If the install fails on an existing tenant, the
  recovery is to uninstall/reinstall, which is a data-loss event for a PTE. Verify against a
  sandbox holding the *current* published version before this reaches production.
- **Fork:** operator confirms nothing is published anywhere → rename freely. Anything published →
  hold Move 10, ship the rest, and record `(variable: rename-breaking-ok)`. **Move 8's `OnRun`
  deletion is independent of this and must ship regardless** — that is behaviour, not a name.

### Move 11 — Permission sets

- **Action:** two new permission set objects.
  - `PTEStkAttributeAdmin` — RIMD on tables 50100–50106, **plus Insert/Modify/Delete on base table
    7507 `Item Var. Attr. Value Mapping`**, plus execute on the codeunits.
  - `PTEStkAttributeUser` — read on 50101–50104 and 50106, RIMD on 50105 (the temporary buffer),
    execute on the entry-page codeunits.
- **Expected observation (success):** compiles; both sets visible in Permission Sets.
- **Expected observation (failure):** compile error on the base-table permission entry.
- **Most-likely failure + cause:** the 7507 permission gets forgotten, because nothing writes to
  7507 until Move 12 in the *next* phase. Move 12 then fails at runtime — not compile time — with a
  permission error that looks like it belongs to Move 12.
- **Counter-move:** write the 7507 permission now, before the code that needs it. Cross-reference
  this note from Move 12.
- **Fork:** if the operator has an existing tenant permission set that already grants these, the
  in-app sets are additive and harmless — ship them anyway.

---

## Phase 3 — 7507 write-through and tests

Gate: `al compile` green **and** the test app passing.

### Move 12 — Write variant attributes into base table 7507

- **Action:** in `StkAttributeMgmt.Codeunit.al`, `CreateVariant` (lines 218–237), after
  `ItemVariant.Modify(true)` at line 236, write the attribute values into
  `Item Var. Attr. Value Mapping`: delete existing rows for (`Item No.`, `Variant Code`), then
  insert one row per entry in `tempAttributeSetEntry` — `Item No.`, `Variant Code`,
  `Item Attribute ID` = `AttributeID`, `Item Attribute Value ID` = `AttributeValueID`. Also remove
  the rows when a variant is deleted in `RemoveCurrentVariants` (line 303). Add a **Rebuild
  Attribute Mapping** action on the Item Card page extension that regenerates 7507 from the trie
  for one item without regenerating variants.
- **Expected observation (success):** after Create Variants, opening page 7511
  `Item Variant Attribute Editor` on a generated variant shows the attribute values. Base
  `FindItemsByAttributes` returns the item for those values.
- **Expected observation (failure):** page 7511 shows nothing, or a permission error on 7507, or
  rows appear and then vanish.
- **Most-likely failure + cause:** the two fields this warplan cannot fully model.
  `Inherited-From Table ID` and `Inherited-From Key Value` exist so base BC can distinguish a value
  inherited from the Item or Item Category from one set directly on the variant. Base
  `UpdateItemVariantAttributeFromItem` and `InheritAttributesFromItem` **rewrite rows based on
  those fields**. Write them wrong and base BC deletes the extension's rows on the next item
  attribute change — the rows appear, then vanish, with no error.
- **Counter-move:** write `Inherited-From Table ID` = 0 and `Inherited-From Key Value` = `''` so
  the rows read as set directly on the variant, then **verify empirically**: create a variant,
  change an attribute value on the parent Item, confirm the variant's rows survive. If they do not,
  read base cu 7500's implementation and match whatever `InheritAttributesFromItem` writes for a
  directly-set value. Do not guess a second time — record `(variable: 7507-inheritance-fields)`.
- **Fork:** rows survive the parent-item change → done. Rows are deleted → subscribe to
  `OnAfterInheritAttributesFromItemCategory` (a published base event, confirmed present in cu 7500)
  and re-assert the extension's rows afterwards. If neither works, the one-way write cannot hold
  and the operator's "extension owns" decision must be revisited.

### Move 13 — Test app, focused scope

- **Action:** new test app under a `test/` folder, registered in `.AL-Go/settings.json`
  `testFolders`. Its own `app.json`: `"application": "28.0.0.0"`, `"runtime": "17.0"`, dependencies
  on `Library Assert`, `Any`, `Test Runner` (all verified resolvable), plus a dependency on
  StockedAttributes itself. Four test codeunits:
  1. **Set-ID determinism** — resolve the same attribute/value combination via two different read
     paths; assert one set ID. This is the regression test for Move 3 and the reason the test app
     exists.
  2. **Variant generation count** — a 3×2 template yields exactly 6 variants, each with a distinct
     set ID; re-running yields 6, not 12.
  3. **Idempotent line insert** — a 3-combination selection writes 3 lines with 3 distinct
     descriptions; a re-run adds none. Covers both halves of Move 4.
  4. **7507 write-through** — after generation, `Item Var. Attr. Value Mapping` holds one row per
     attribute per variant, and the rows survive a parent-item attribute change. Covers Move 12.
- **Expected observation (success):** four codeunits, all green.
- **Expected observation (failure):** the test app will not resolve the dependency on
  StockedAttributes, or tests fail because there is no attribute/template fixture.
- **Most-likely failure + cause:** fixture setup. Every test needs Item Attributes flagged
  `PTEStkAttribute`, attribute values, a template, and an item — perhaps 60 lines of setup before
  the first assertion. Larry will under-build the fixture and write tests that pass vacuously
  against empty data.
- **Counter-move:** one shared `PTEStkAttributeTestLibrary` codeunit creating the fixture, called
  from every test's initialisation. Every test must assert a **non-zero** count before asserting
  anything about it, so an empty fixture fails loudly instead of passing silently.
- **Fork:** if the test app cannot resolve StockedAttributes as a dependency locally, check
  `.AL-Go/settings.json` `appFolders` — it is currently `[]` and may need the app folder named
  explicitly once `testFolders` is populated. Record `(variable: test-app-id-range)` before
  writing any object IDs.

---

## Second/third-order consequences

1. **The agent gets a worse failure mode, not a better one.** The operator selected 7507
   write-through but declined the headless-resolver / no-modal-under-agent guard. Today the Sales
   Order Agent cannot see the extension's variants, so it ignores them. After Move 12 it *can* see
   them, will select one, and will then hit `StkAttributeDocEntryMgmt` line 161's `Commit()`
   followed by `RunModal()` on the entry page — from a session with no interactive user. The
   likely outcome is a stalled or failed agent task on every attribute-driven item. **Being visible
   and unusable is worse than being invisible.** The cheap mitigation is roughly ten lines: an early
   exit in `CheckAndRun` when the session is non-interactive, leaving the line for human review.
   Recorded as `(variable: agent-modal-guard)` — out of scope by decision, flagged because the
   consequence lands on the feature that was chosen.

2. **The `Commit()` at line 161 is load-bearing and adversarial to Move 6.** It exists because a
   modal page requires it. It means Move 4's idempotency guard must be data-driven, and it means
   Move 6's batch commits interact with an already-committed transaction boundary. Do not "tidy"
   this commit away.

3. **Move 3 and Move 12 both derive data from set identity.** As revised, Move 3 no longer
   re-hashes anything, so the coupling is weaker than first assessed — but if the audit finds the
   insert race *has* corrupted live data, the repair must complete before Move 12 writes 7507 rows,
   or the 7507 mapping inherits the corruption. Run them in phase order regardless.

3a. **A stale report in the repo is itself a hazard.** `PERFORMANCE_IMPROVEMENTS.md` Issue 10 is
   rated Critical and is wrong (see Move 3). Larry reads the repo. Annotate that entry in the
   report **before** the build starts, or the plan and the report will pull in opposite directions
   on the single highest-consequence edit in the mission.

4. **AL-Go CI is a separate referee that this plan does not gate on.**
   `.github/AL-Go-Settings.json` is a PTE template; `Test Current.settings.json` pins
   `artifact: "////latest"` with `versioningStrategy: 15`, and the runner is `self-hosted`.
   Two consequences: `////latest` will pull whatever BC 28.x is current, which may differ from the
   28.4 symbols compiled against locally; and **versioningStrategy 15 means AL-Go rewrites the
   version in `app.json`**, so the `28.0.0.0` set in Move 1 may not survive CI. Local green does not
   imply CI green. Record `(variable: algo-artifact-pin)`.

5. **Permission drift between the two sets.** `PTEStkAttributeUser` gets read on the custom tables
   but the entry pages resolve variants through `GetAttributeSetID`, which **inserts** into
   `PTEStkAttributeTreeNode` and `PTEStkAttributeSetEntry` on a cache miss. A read-only user will
   hit a permission error mid-configuration on any combination never generated before. Either grant
   the user set insert on 50101/50102, or make `EntryPageFindVariant` resolve without inserting.
   This is a real runtime failure that compiles perfectly.

6. **The `Search` key on `Item` is still wrong and Move 12 does not fix it.** Issue 9 —
   `key(Search; PTEStkAttributeSearchText, PTEStkAttributeSearchText2)` over two `Text[2048]`
   fields exceeds SQL Server's 1,700-byte non-clustered index key limit, and `SearchText2` is never
   written because of a dead `if`/`else` branch in `ModifySearchTerms` testing the same condition
   twice. Rated Medium so it is out of this plan's Critical+High scope, but note that base
   `FindItemsByAttributes` now does this job properly. Once 7507 is populated, the whole
   denormalised search-text mechanism is a candidate for deletion — a **follow-on** effort, not
   this one.

7. **`GetNextVariantCode` uses `FindLast` + `IncStr` from seed `VAR1000000`.** Move 6's reconcile
   change alters which variants exist at the time that runs. Combined with batch commits, two
   concurrent generation runs on the same item could allocate the same code. Not in scope; note it
   before anyone parallelises variant generation.

---

## Assumptions the recon could NOT resolve → ledger

See `ledger.md`. Every `(variable: …)` there must be filled before `alw edit` runs.

---

## Abort conditions

Larry stops and escalates rather than grinding when:

- **Hard blocker — symbols.** Symbol download fails or returns fewer than 5 packages. Nothing
  downstream is verifiable without the referee. (Verified working during recon; a failure means
  the environment changed.)
- **Hard blocker — no BC 28 tenant.** Moves 3, 12 and 13 need runtime verification that no
  compiler can provide: that the upgrade codeunit restamps correctly, and that 7507 rows survive a
  parent-item attribute change. If no BC 28 sandbox exists, Phase 3 cannot be signed off — build
  it, mark it unverified, and say so.
- **Phase 1 defect count grows.** If fixing Issue 10 or 6 surfaces more Critical defects than it
  closes, stop. That means the trie's invariants are less sound than
  `PERFORMANCE_IMPROVEMENTS.md` assumes, and convergence onto 7507 (the option declined in round 2)
  should be reconsidered before more work lands on the trie.
- **Repeated same-error regression.** Same compile error three rounds running → escalate at `N=3`.
- **Namespace phase body rewrites.** Two consecutive rounds where `git diff --stat` shows
  deletions in files that should only gain a `namespace` line → stop Move 9, escalate. Do not let a
  third round compound it.
- **Referee worsening.** Error count higher at the end of a round than the start, twice running →
  `git checkout` back to the last green gate and re-scope the move.
- **Any move requiring a base-app change.** The extension is `target: "Cloud"` with $0 UCI exposure
  and no base modifications. Nothing in this plan is worth losing that.

---

## Success criteria (→ success.md)

See `success.md`.
