# ledger.md — StockedAttributes BC 28+ uplift

Assumptions the recon could not resolve. **Fill every one before running `alw edit`.** A flagged
blocker beats a wrong assumption baked into the build — Larry will assume anything left unfilled.

Guard: `grep -rn '(variable:' war-plans/stocked-attributes-bc28.md ledger.md` must print nothing
before the build starts.

---

### `(bc28-minimum-minor: 18.0)`

**What it is.** Whether table 7507 `Item Var. Attr. Value Mapping`, pages 7511 / 7514, and
`Item Attribute Management.InheritAttributesFromItem` / `UpdateItemVariantAttributeFromItem` shipped
in BC **28.0**, or arrived in a 28.x minor.

**Why it is blocked.** The NuGet global source resolves "latest at or above the requested version",
so a probe asking for `application 28.0.0.0` returned **28.4** symbols. The compiler therefore
cannot tell you whether the object existed at 28.0. An app declaring `28.0.0.0` that uses a
28.4-only object compiles clean locally and fails to install on a 28.0 tenant.

**Safe default if forced.** Set `application` and `platform` to `28.4.0.0`. Costs support for
28.0–28.3 tenants; removes the silent failure entirely.

**How to resolve.** Check Microsoft Learn's what's-new for 2026 release wave 1, or query the
BCApps repo history for table 7507's introducing commit. Related: Moves 1, 2, 12.

---

### `(live-tenant-data: Unkown)`

**What it is.** Whether any tenant currently runs StockedAttributes with generated variants —
i.e. `Item Variant` rows carrying a non-zero `PTEStkAttributeSetId`, and populated
`PTEStkAttributeTreeNode` / `PTEStkAttributeSetEntry`.

**Why it is blocked.** Answered "Unknown — plan defensively" in recon. Its weight **dropped** after
Move 3 was revised: since the sort key is no longer changed, nothing re-hashes, so no set-ID
migration is needed regardless of live data. What still turns on this: whether the Move 10 rename is
a breaking change or free, and whether the Move 3 audit's findings need a repair codeunit behind
them.

**Safe default if forced.** Assume live. Run the audit first; build the repair codeunit only if the
audit finds duplicates. Skip Move 10.

**How to resolve.** In each environment where the app is installed, check
`Item Variant` for rows with `PTEStkAttributeSetId <> 0`. If none exist anywhere, the fix is
schema-free. Related: Moves 3, 10.

---

### `(base-trie-insert-handling: default)`

**What it is.** How base BC's `Dimension Set Entry.GetDimensionSetID` handles the case where the
tree-node `Insert` fails because a concurrent session already created that node — the race
identified in the revised Move 3.

**Why it is blocked.** A symbol package carries signatures, not bodies. The recon confirmed base's
method signature is the same shape as yours (`GetDimensionSetID(DimSetEntry: Record)`) and that the
two tree tables are structurally identical, but the implementation cannot be read from symbols.
Your two copies of the algorithm disagree with each other on this exact branch
(`if … Insert(true) then` in `GetAttributeSetID` versus `if not … Insert(true) then` in
`GetTemplateSetID`), so at most one is correct and neither can be assumed right.

**Safe default if forced.** Re-read the node unconditionally after the insert attempt and `Error`
if it is still absent. Correct under both outcomes; costs one extra `Get` on the insert path only.

**How to resolve.** Read `Dimension Set Entry.GetDimensionSetID` in `microsoft/BCApps` on GitHub
and mirror whatever base does — this algorithm has been load-bearing in the product for a decade
and has had the concurrency edges worn off it. Related: Move 3.

---

### `(7507-inheritance-fields: ignore)`

**What it is.** What to write into `Item Var. Attr. Value Mapping`.`Inherited-From Table ID` and
`.Inherited-From Key Value` for a row the extension sets directly on a variant.

**Why it is blocked.** Symbol metadata gives field names and types but not the semantics base BC
attaches to them. Base `InheritAttributesFromItem` and `UpdateItemVariantAttributeFromItem` rewrite
7507 rows based on these fields. Write them wrong and base BC silently deletes the extension's rows
when a parent-item attribute changes — rows appear, then vanish, no error.

**Safe default if forced.** `Inherited-From Table ID` = 0, `Inherited-From Key Value` = `''`,
reading as "set directly on the variant". **Then verify empirically** — this is the
success-criteria item most likely to fail silently.

**How to resolve.** Set an attribute value on a variant by hand through page 7511 on a BC 28
sandbox and read back what base wrote into those two fields. Match it exactly. Related: Move 12.

---

### `(agent-modal-guard: add the guard)`

**What it is.** Whether to add the roughly ten lines that stop `CheckAndRun` launching a modal entry
page in a non-interactive session.

**Why it is blocked.** The operator selected 7507 write-through and declined the headless-resolver /
no-modal guard in recon round 2. This entry records the consequence rather than reopening the
decision. After Move 12 the Sales Order Agent can see the extension's variants for the first time,
will select one, and will then hit `StkAttributeDocEntryMgmt.al:161`'s `Commit()` + `RunModal()`
from a session with no interactive user. Visible-and-unusable is a worse outcome than the current
invisible-and-ignored.

**Safe default if forced.** Add the guard: early exit in `CheckAndRun` when the session is
non-interactive, leaving the line for human review. Small, self-contained, reversible.

**How to resolve.** Operator's call — confirm "leave it out" or "add the guard". Related:
warplan consequence 1.

---

### `(rename-breaking-ok: ok)`

**What it is.** Confirmation that renaming codeunit 50104 `SearchManagement` →
`PTEStkAttributeSearchMgmt` and codeunit 50106 `StkAttributeAssistedSetupSubs` →
`PTEStkAttributeAssistSetupSubs` will not break an install on any environment holding the current
published app. Also confirm the two proposed names.

**Why it is blocked.** Depends on `(variable: live-tenant-data)`. Object IDs are unchanged so data
survives, but a name change on a published object can fail the install, and the recovery for a PTE
is uninstall/reinstall — a data-loss event.

**Safe default if forced.** Skip Move 10. It is cosmetic. **Move 8 — deleting the `SearchManagement`
`OnRun` demo trigger — ships regardless**; that is behaviour, not a name.

**How to resolve.** Publish the renamed app to a sandbox already holding the current version and
confirm the upgrade succeeds. Related: Move 10.

---

### `(test-app-id-range: default)`

**What it is.** The object ID range for the new test app.

**Why it is blocked.** The main app owns `50100..50199` and uses roughly `50100..50111`. A test app
is a separate extension needing its own non-overlapping range, and only the operator knows what
else occupies the tenant's PTE range.

**Safe default if forced.** `50200..50249`, assuming nothing else claims it.

**How to resolve.** Check the tenant's PTE range allocation. Related: Move 13.

---

### `(algo-artifact-pin: remove algo not required)`

**What it is.** Whether AL-Go CI should stay on `artifact: "////latest"` with
`versioningStrategy: 15`, or pin to the BC 28 minor chosen in `(variable: bc28-minimum-minor)`.

**Why it is blocked.** Two independent problems. `////latest` pulls whatever BC 28.x is current at
CI time, which may differ from the 28.4 symbols compiled against locally — so local green does not
imply CI green. And **versioningStrategy 15 means AL-Go rewrites the version in `app.json`**, so
the `28.0.0.0` set in Move 1 may not survive a CI build. Settings live in
`.github/AL-Go-Settings.json` and the three `.github/Test *.settings.json` files.

**Safe default if forced.** Leave CI untouched. This plan's referee is the local `al compile` loop;
CI is a separate gate that can be reconciled after Phase 3.

**How to resolve.** Operator's call on whether CI is in scope at all. Related: consequence 4.

---

### `(bc28-sandbox: create one using bclinux)`

**What it is.** Whether a BC 28 sandbox environment is available for runtime verification.

**Why it is blocked.** Every criterion marked **[runtime]** in `success.md` needs one — the upgrade
codeunit restamping correctly, page 7511 showing the values, 7507 rows surviving a parent-item
change, and the non-admin permission path through `EntryPageFindVariant`. No compiler proves any of
these.

**Safe default if forced.** Build everything, mark the runtime criteria `UNVERIFIED`, and say so
plainly at hand-off. Do not report Phase 3 complete on a compile-only pass.

**How to resolve.** Confirm a BC 28 sandbox, or accept an unverified Phase 3. Related: abort
conditions; Moves 3, 12, 13.

---

### `(namespace-scope-reduced: SinclairSoftScotland.StockedAttributes)`

**What it is.** The fallback if Move 9's all-files namespace pass keeps producing body rewrites.

**Why it is blocked.** Contingent — only needed if Larry regresses twice on the known
whole-file-rewrite failure mode. Recording it now so the fallback is a decision already made rather
than one improvised mid-build.

**Safe default if forced.** Namespace new objects only (the permission sets from Move 11 and the
test app from Move 13); leave the 38 existing files unnamespaced. Mixed style, zero regression risk.

**How to resolve.** Only fill this if Move 9 stalls. Related: Move 9.
