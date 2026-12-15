# PERFORMANCE_IMPROVEMENTS.md

**Extension**: StockedAttributes
**Publisher**: Dave Sinclair
**Version**: 18.3.25246.0
**Target**: Cloud (Runtime 9.0)
**Object Range**: 50100..50199
**Source**: `/mnt/rojaws/Code/AL/StockedAttributes`

This report covers eight performance and compliance checks against the AL source. Findings are ordered by check. A priority summary table closes the document.

---

## Check 1 — N+1 Database Calls in Loops

`FindSet` appears 17 times. Four loop bodies contain a per-record `Get`, `FindFirst`, `CalcFields` or `Delete(true)` call. No HTTP/CRM/Dataverse calls exist in this extension (grep returned 0), so no per-record web traffic — the N+1 cost here is purely SQL round-trips.

### Issue 1 — Per-record tree-node lookups in attribute set resolution
**Location**: Table 50102 `PTEStkAttributeSetEntry`, `GetAttributeSetID()` (lines 69–105); mirrored in Table 50104 `PTEStkAttributeTemplateEntry`, `GetTemplateSetID()` (lines 83–120)
**Root Cause**: Both procedures walk the attribute set entries with `FindSet()` and, inside the `repeat…until`, issue a `PTEStkAttributeTreeNode.Get(...)` / `PTEStkAttributeTemplateTree.Get(...)` per iteration. When the node is missing, the loop additionally issues `Insert(true)` plus a follow-up `Get(...)` on the same iteration. Each attribute in the set therefore costs 1–3 separate database round-trips, and the trie walk is inherently sequential — the parent set ID of iteration N is the key for iteration N+1, so the lookups cannot be batched into a single query as written.
**Impact**: `GetAttributeSetID` is on the hot path for every variant created by `CreateAllPossibleVariants` and for every line the user configures on a sales, purchase, transfer, assembly or item journal document. An item with 5 attributes × 4 values each generates 1,024 combinations; at ~5 round-trips per combination that is ~5,000 SQL calls for a single "create all variants" run, before variant inserts. Users see the progress dialog stall; on a busy tenant this is minutes, not seconds.
**Recommendations**:
- **Short term (config, no code)**: Restrict `CreateAllPossibleVariants` to off-peak running and warn users that templates with many attribute/value combinations grow multiplicatively. Cap practical template size by convention (documented limit, e.g. ≤ 4 attributes × ≤ 6 values) until the code change lands.
- **Medium term (code change)**: Cache the trie level in memory across the loop so repeat traversals of the same prefix do not re-hit SQL. A `Dictionary of [Text, Integer]` keyed on `ParentSetId + '|' + AttributeValueID`, populated on first miss and consulted before each `Get`, removes the majority of round-trips during a bulk variant build where thousands of combinations share prefixes. Hold the dictionary on the codeunit rather than inside the table procedure so it survives the whole `CreateAllPossibleVariants` run.

### Issue 2 — Per-record `Delete(true)` in variant teardown
**Location**: Codeunit 50100 `PTEStkAttributeMgmt`, `RemoveCurrentVariants()` (line 311)
**Root Cause**: The loop reads every `Item Variant` for the item and calls `ItemVariant2.Delete(true)` per record. `Delete(true)` fires the full delete-trigger chain per variant (referential checks against ledger entries, reservations, item ledger). The procedure runs unconditionally at the start of `CreateAllPossibleVariants`, so every regeneration deletes and re-creates the entire variant set rather than reconciling the difference.
**Impact**: Regenerating variants on an item that already has 1,000 variants costs 1,000 trigger-firing deletes followed by 1,000 inserts, inside one transaction with no intermediate commit. Failed deletes are swallowed into an `AllRemoved := false` flag and surfaced only as a message, so partial teardown leaves orphaned variants that then coexist with the newly created set.
**Recommendations**:
- **Short term (config, no code)**: Advise customers to run variant regeneration only when the template genuinely changed, not as routine maintenance. Where variants already carry ledger history, treat regeneration as a controlled data operation.
- **Medium term (code change)**: Reconcile instead of delete-and-recreate — compute the target attribute set IDs first, delete only variants whose `PTEStkAttributeSetId` is no longer in the target list, and leave matching variants untouched. Where a full teardown is genuinely required, mark the failed deletes into a temporary buffer and present them to the user as a list rather than a single "not all removed" message.

### Issue 3 — Per-record FlowField `CalcFields` inside loops
**Location**: Codeunit 50100 `PTEStkAttributeMgmt`, `CheckUpdateItemSearchTerms()` (line 257 loop) and `GetVariantFullDescription()` (line 465 loop); Codeunit 50103 `PTEStkAttributeEntryPageMgmt`, `SetupPageParts()` via the `SetupPage()` loop (line 21)
**Root Cause**: Each loop iteration calls `CalcFields(AttributeCode)` / `CalcFields(AttributeValue)` on `PTEStkAttributeTemplateEntry` or `PTEStkAttributeSetEntry`. Both FlowFields are `lookup` formulas against `"Item Attribute"` and `"Item Attribute Value"`, so every `CalcFields` is a separate SQL lookup that is not covered by the initial `FindSet` read.
**Impact**: `GetVariantFullDescription` is called once per document line written by `AddSelectionsToDocument`, and each call performs one lookup per attribute in the set. A 6-attribute variant costs 12 extra lookups (code + value) per document line. On a sales order where a user configures 20 lines, that is ~240 avoidable round-trips before the order is even saved — felt as UI lag immediately after the configurator closes.
**Recommendations**:
- **Short term (config, no code)**: None available — this is entirely in AL. Set expectations that configurator-heavy lines are slower on wide templates.
- **Medium term (code change)**: Replace the FlowField `CalcFields` with a pre-loaded lookup. Read `"Item Attribute"` and `"Item Attribute Value"` once for the attribute IDs in play, load them into `Dictionary of [Integer, Text]` structures, then resolve names and values from memory inside the loop. Alternatively use the existing `Query 50100 PTEStkAttributeItemAttributes` — the extension already demonstrates the joined-query pattern in `TransferAttributesToTemplate`, so extending that query to serve description building is consistent with the existing design.

### Issue 4 — Metadata lookups against the `Field` virtual table on every configurator launch
**Location**: Codeunit 50101 `PTEStkAttributeDocEntryMgmt`, `GetFieldNumber()` (line 495), called from `PrepareConfigurator()`, `AddSelectionsToDocument()`, `AddLine()` and `InsertNewLine()`
**Root Cause**: `GetFieldNumber` filters the `Field` virtual table by table number and field name and calls `FindFirst()`. `PrepareConfigurator` calls it 6 times per launch; `AddSelectionsToDocument` calls it 5 more; `AddLine`/`InsertNewLine` call it a further 4–5 times per additional document line inserted. The results are constant for a given table but are re-resolved every call — nothing is cached.
**Impact**: Roughly 11 metadata queries per configurator launch plus ~5 per extra line added. The `Field` virtual table is not a cheap read; on a tenant with many extensions installed it carries a large row count. The cost lands directly in the user's click-to-page-open latency for every item line validated on every sales, purchase, transfer, assembly and journal document — the single most frequently executed path in the extension.
**Recommendations**:
- **Short term (config, no code)**: None — no configuration surface exists.
- **Medium term (code change)**: Cache resolved field numbers in a codeunit-level `Dictionary of [Text, Integer]` keyed on `TableNo + '|' + FieldName`, checked before hitting the `Field` table. Better still, replace name-based resolution with `FieldNo()` constants for the known table set (`Sales Line`, `Purchase Line`, `Transfer Line`, `Assembly Line`, `Item Journal Line`) resolved via a `case` on `RecordRef.Number()`, which removes the metadata query entirely for the supported tables and keeps the `Field`-table path only as a fallback for unknown tables.

### Issue 5 — Unbounded full-table search in `SearchManagement`
**Location**: Codeunit 50104 `SearchManagement`, `MarkRecords()` (line 94) and `GetFieldIdsFilter()` (line 134), driven from `PerformSearch()`
**Root Cause**: `PerformSearch` builds an OR filter (`FilterGroup(-1)`) across *every* Text and Code field on the target table using a leading-wildcard pattern (`@*value*`), then `MarkRecords` reads the entire filtered result set with `FindSet()` and calls `Mark(true)` on each row. A leading wildcard defeats any index, forcing a full table scan; the marking loop then materialises every matching row into the session's mark list. `GetFieldIdsFilter` additionally reads the `Field` virtual table on each call to enumerate the field IDs.
**Impact**: Run against `Customer`, `Vendor` or `Item` on a production-sized database this is a full scan across dozens of text columns with no index support, plus an in-memory mark set proportional to the match count. On a 200,000-row item table a broad search term can scan the whole table and mark tens of thousands of records, holding server memory and elapsed time for the duration. Because `Mark` is per-record, cost grows linearly with hits and is unbounded — there is no row cap.
**Recommendations**:
- **Short term (config, no code)**: Do not expose this codeunit to end users or schedule it as a job queue entry in its current form (see Check 7 — `OnRun` currently contains hardcoded demo code). Restrict access by permission set until bounded.
- **Medium term (code change)**: Bound the result set before marking — apply a hard `SetRange`-style cap (e.g. abort with a "refine your search" error above N matches) and prefer trailing-wildcard filters (`value*`) where the business case allows, since those can use an index. Cache the per-table field ID list in a `Dictionary of [Integer, List of [Integer]]` so `GetFieldIdsFilter` reads the `Field` table once per table per session rather than per search.

---

## Check 2 — Missing Commits in Loops

Only two `Commit()` calls exist in the whole extension: `StkAttributeDocEntryMgmt.al:161` (before running the modal entry page — a required commit, correct as written) and `StkAttributeMgmt.al:74` (before `ShowVariants`, and only when `ShowVariants` is true). Neither sits inside a loop.

### Issue 6 — Bulk variant creation runs as one unbounded transaction
**Location**: Codeunit 50100 `PTEStkAttributeMgmt`, `CreateAllPossibleVariants()` (lines 44–79)
**Root Cause**: The procedure deletes all existing variants, then loops over every combination in `CombinedAttributeList` calling `CreateVariantSet` and `CreateVariant`. `CreateVariant` performs `Insert(true)` and `Modify(true)` on `Item Variant`, and `GetAttributeSetID` inserts into `PTEStkAttributeTreeNode` and `PTEStkAttributeSetEntry` — with `LockTable()` taken inside `GetAttributeSetID` and `InsertAttributeSetEntries`. No `Commit()` occurs anywhere inside the loop. The only commit is after the loop finishes, and only on the `ShowVariants` branch.
**Impact**: Three compounding consequences. (1) **Lock duration** — `PTEStkAttributeTreeNode` and `PTEStkAttributeSetEntry` are locked from the first combination until the run ends. These are shared, global tables: any other user configuring a document line calls `GetAttributeSetID` and will block or deadlock for the whole run. (2) **All-or-nothing** — a failure on combination 900 of 1,000 rolls back all 899 successful variants plus the variant deletion, so the user restarts from zero with no partial progress. (3) **Transaction size** — thousands of inserts in one transaction inflates the SQL log and raises the risk of hitting the platform transaction limits on a large template.
**Recommendations**:
- **Short term (config, no code)**: Schedule bulk variant creation outside business hours and treat it as an exclusive operation — no other users configuring documents concurrently. Keep templates small until batching is implemented.
- **Medium term (code change)**: Commit on a watermark every N combinations (100 is a reasonable starting batch), recording the last successfully processed combination index so a re-run resumes rather than restarts. Move the `LockTable()` scope so the lock is taken and released per batch instead of held for the entire run. Note the ordering constraint: `RemoveCurrentVariants` must not commit its deletion until the caller has decided to proceed, otherwise a mid-run failure leaves the item with no variants at all — resolve this by switching to the reconcile approach in Issue 2, which removes the destructive up-front delete.

### Issue 7 — Multi-line document insertion is not idempotent on retry
**Location**: Codeunit 50101 `PTEStkAttributeDocEntryMgmt`, `AddSelectionsToDocument()` (line 306 loop) and `AddLine()`
**Root Cause**: `RunAttributeVariantEntry` issues `Commit()` at line 161 before opening the modal entry page. After the page closes, `AddSelectionsToDocument` modifies the source line and inserts one new document line per additional buffer entry, computing the next line number with `FindLast()` + 10000 per insert. There is no idempotency guard keyed on the selection — nothing records that this configurator run already wrote lines. If the insert loop errors partway (for example on a `Validate` failure on line 4 of 6), the uncommitted inserts roll back, but the user is free to re-open the configurator and re-select, and there is no marker distinguishing a retry from a fresh configuration.
**Impact**: This is the order-split retry pattern. A user who hits an error mid-insert, or who re-opens the configurator on a line that was already configured, can produce duplicate document lines for the same item/variant combination. On a sales order this becomes duplicate shipment and duplicate invoice quantities — a financial exposure, not just a performance one. Note also that `AddSelectionsToDocument` updates the *description* field on `SourceRecordRef` inside the new-line loop (the `DescriptionFieldNo` update at line ~340 targets `SourceRecordRef`, not `NewLineRecordRef`), so every additional line overwrites the first line's description instead of setting its own.
**Recommendations**:
- **Short term (config, no code)**: Instruct users not to re-run the configurator on a line that already carries a Variant Code — the `TestLine` guard already skips lines with a variant set, so the exposure is limited to lines where the first pass failed before the variant was written. Review affected orders for duplicate lines after any reported configurator error.
- **Medium term (code change)**: Add an idempotency guard before inserting — filter the document lines for an existing line with the same document key, item number and variant code, and skip insertion if one exists. Correct the description assignment inside the loop to target `NewLineRecordRef`. Because `Commit()` at line 161 is unavoidable (a modal page requires it), the guard must be data-driven rather than transaction-scoped.

---

## Check 3 — SetAutoCalcFields Inside FindSet Loop

**No findings.** `SetAutoCalcFields` does not appear anywhere in the extension (grep returned 0 hits).

This is worth qualifying rather than passing silently: the extension does not use `SetAutoCalcFields` because it uses per-record `CalcFields` instead, which is the *worse* of the two patterns. The FlowFields concerned — `PTEStkAttributeSetEntry.AttributeCode` / `.AttributeValue` and `PTEStkAttributeTemplateEntry.AttributeCode` / `.AttributeValue`, all `lookup` formulas — are calculated one row at a time inside `repeat…until` blocks. That is recorded as **Issue 3** under Check 1. Introducing `SetAutoCalcFields` before those `FindSet` calls would let the platform join the lookups into the main read and is the lowest-effort improvement available here.

None of the FlowFields are backed by a CRM or Integration table — no Dataverse coupling exists in this extension — so the coupling-lookup red flag does not apply.

---

## Check 4 — Missing Indexes

Custom key coverage is unusually good for a PTE. `PTEStkAttributeSetEntry` and `PTEStkAttributeTemplateEntry` each declare three keys, and `Item` gains a `Search` key over the two custom search-text fields. Two gaps remain.

> **CORRECTION (2026-08-17, verified by the AL compiler).** The code block recommended below
> **does not compile**:
> `error AL0423: The property 'PTEStkAttributeSet' can only be set if the specified fields are from
> the same table.`
> A `tableextension` key cannot mix a base-table field (`"Item No."`) with an extension field
> (`PTEStkAttributeSetId`): since the v23 companion-table model, extension fields live in a separate
> physical table, so no single index can span both. The composite seek described below is therefore
> not achievable from an extension.
> Shipped instead: `key(PTEStkAttributeSet; PTEStkAttributeSetId) { }` — an index on the extension
> field alone. It still removes the full variant scan behind every set-id lookup, which is the bulk
> of the benefit.

### Issue 8 — No index on `Item Variant.PTEStkAttributeSetId`
**Location**: TableExtension 50101 `PTEItemVariant` (field 50100 `PTEStkAttributeSetId`); filtered in Codeunit 50100 `CreateVariant()` (line 229), Codeunit 50103 `EntryPageFindVariant()` (line 226), and the variant-lookup loops in Page 50108 `PTEStkAttributeSearchEntry` (line 271) and PageExt 50103 `PTEItemVariants` (line 297)
**Root Cause**: Every variant resolution filters `Item Variant` on `"Item No."` **and** `PTEStkAttributeSetId`, then calls `FindFirst()`. The TableExtension adds the field but declares no `keys` block, so no index covers `PTEStkAttributeSetId`. The standard `Item Variant` primary key is `("Item No.", Code)` — SQL can seek on `"Item No."` but must then scan every variant of that item to evaluate the set-ID predicate.
**Impact**: The scan length equals the variant count for the item — precisely the population this extension is designed to inflate into the hundreds or thousands. `EntryPageFindVariant` runs on every attribute selection the user makes in the configurator, so the scan is in the interactive path. Worse, `CreateVariant` performs the same filtered `FindFirst` once per combination during bulk creation, giving O(combinations × variants-per-item) — quadratic growth in the size of the template.
**Recommendations**:
- **Short term (config, no code)**: None — index definition is a code change in AL. On SaaS the tenant admin cannot add an index outside the extension.
- **Medium term (code change)**: Add a key to TableExtension 50101 covering the item and set ID together, so both predicates are served by one seek:

```al
tableextension 50101 PTEItemVariant extends "Item Variant"
{
    fields
    {
        field(50100; PTEStkAttributeSetId; Integer)
        {
            Caption = 'Attribute Set Id';
            DataClassification = CustomerContent;
        }
    }

    keys
    {
        key(PTEStkAttributeSet; "Item No.", PTEStkAttributeSetId) { }
    }
}
```

  This is a single-line addition with an index build on publish, and it is the highest value-to-effort item in this report.

### Issue 9 — `Item` search key cannot serve the wildcard searches it was built for
**Location**: TableExtension 50100 `PTEItem`, `key(Search; PTEStkAttributeSearchText, PTEStkAttributeSearchText2)`
**Root Cause**: The key indexes two `Text[2048]` fields. Two problems compound. First, the search path that consumes these fields (`SearchManagement.PerformSearch`, and the item search pages) builds leading-wildcard filters of the form `@*term*` — a leading wildcard cannot seek on a B-tree index, so the key is not used and the query scans. Second, SQL Server's index key length limit is 900 bytes for a clustered index and 1,700 bytes for a non-clustered one; two `Text[2048]` columns exceed that comfortably, so the index is either rejected or truncated at publish depending on platform handling. The key therefore carries maintenance cost on every `Item` insert and modify while delivering no seek benefit.
**Impact**: Write amplification on the `Item` table — every item insert and every `CheckUpdateItemSearchTerms` call (which does two `Modify()` operations on `Item`) maintains an index nothing reads. On a large item master this slows all item writes, including standard BC processes that have nothing to do with this extension. The intended benefit — fast attribute-text search — is not delivered.
**Recommendations**:
- **Short term (config, no code)**: None.
- **Medium term (code change)**: Remove the `Search` key and back the search feature properly. The correct BC mechanism for substring search over long text is not a B-tree index — either restructure into a normalised search-term table with one term per row (`Code[50]`-sized, indexable, seekable with a trailing wildcard), or drive the search from `PTEStkAttributeSetEntry` using the existing `key(Key3; AttributeID, AttributeValueID, AttributeSetID)`, which already covers attribute-value-driven lookup and is what the search is semantically asking for. Also note the dead branch in `ModifySearchTerms`: the `if`/`else` at the tail tests the identical condition twice, so the `Error('We need another PTEStkAttributeSearchText field!')` fires whenever text one is full, and `PTEStkAttributeSearchText2` is never written despite being indexed and maintained.

---

## Check 5 — SetCurrentKey Mismatch

Two `SetCurrentKey` calls exist. Both are mismatches against the filters that follow them.

> **CORRECTION (2026-08-17, verified against BC 28.4 symbols and the AL compiler).**
> The correctness half of Issue 10 below **does not hold, and its recommended fix is harmful.**
> `Item Attribute Value."ID"` (table 7501, field 2) carries `AutoIncrement`, which in AL maps to a
> table-level SQL IDENTITY rather than a counter partitioned by the preceding primary-key field. So
> despite the primary key being `(Attribute ID, ID)`, **value IDs are globally unique**. Base BC
> relies on exactly this: `Dimension Value."Dimension Value ID"` is also `AutoIncrement`, which is
> why `Dimension Set Tree Node` can key on the value ID alone. Sorting on a globally unique key
> yields one total order with no ties, and a filter changes *which* rows are read, not their order —
> so the non-determinism described below cannot occur.
> Worse, switching to `SetCurrentKey(AttributeID, AttributeValueID)` is also deterministic but
> produces a *different* order, which re-hashes every existing attribute set and orphans every Item
> Variant already stamped with a set id.
> **What was actually wrong** is the insert branch in `GetAttributeSetID`: it re-read the tree node
> only when `Insert` *succeeded*. After a successful insert AL has already populated the
> AutoIncrement field, so the re-read is needed on the *failure* path — a concurrent session having
> created the node first — otherwise the walk continues from parent `0`. `GetTemplateSetID` already
> had this the right way round. Fixed by making the two consistent; the sort key was left untouched.
> Only the performance observation below survives, and it is minor.

### Issue 10 — `SetCurrentKey(AttributeValueID)` does not match the applied filters
**Location**: Table 50102 `PTEStkAttributeSetEntry`, `GetAttributeSetID()` (line 69); Table 50104 `PTEStkAttributeTemplateEntry`, `GetTemplateSetID()` (line 83)
**Root Cause**: In both procedures the sequence is:

```
SetRange(AttributeSetID / TemplateID, <value>)   // conditional, only when > 0
SetCurrentKey(AttributeValueID)
SetFilter(AttributeID, '<>%1', 0)
SetFilter(AttributeValueID, '<>%1', 0)
FindSet()
```

`SetCurrentKey(AttributeValueID)` selects `key(key2; AttributeValueID)`. The equality filter, when present, is on `AttributeSetID` / `TemplateID` — which is not in that key at all. The two `SetFilter` calls are both inequality predicates (`<>0`), which cannot drive an index seek in any case. So the chosen index serves none of the filters; it only imposes a sort order.

That sort order is itself the more serious defect. The trie walk in the loop builds a set identity by traversing attribute values in read order — the parent set ID of each iteration feeds the next `Get`. Ordering by `AttributeValueID` alone means the same logical set of attributes read via a different path (or with the `AttributeSetID` filter applied versus not) may traverse in a different order, producing a *different* trie path and therefore a different set ID for an identical attribute combination.
**Impact**: Two costs. Performance: the engine reads via `key2` and then filters, when the declared `key(Key3; AttributeID, AttributeValueID, AttributeSetID)` — or the clustered PK for the filtered case — would serve the read directly. Correctness: duplicate attribute set IDs for identical attribute combinations mean `EntryPageFindVariant` can fail to locate an existing variant and raise "Cannot locate a matching configuration" for a configuration that does exist, and `CreateAllPossibleVariants` can generate two variants representing the same attribute set. This is the higher-impact half of the finding and should be treated as a correctness issue with a performance symptom.
**Recommendations**:
- **Short term (config, no code)**: Audit `PTEStkAttributeTreeNode` and `PTEStkAttributeSetEntry` for duplicate set IDs covering the same attribute/value combination before recommending any code change, so the customer knows whether the correctness risk has already materialised in their data.
- **Medium term (code change)**: Replace `SetCurrentKey(AttributeValueID)` with a key that both matches the filters and pins a deterministic traversal order — `SetCurrentKey(AttributeID, AttributeValueID)` orders by attribute then value, which is the order the trie is conceptually built in, and matches the leading columns of the existing `Key3`. Confirm the same key is used on every path that resolves or inserts a set ID, since the invariant only holds if all callers traverse identically. Treat the existing `key2` as a candidate for removal once no code selects it.

---

## Check 6 — HTTP Timeout Configuration

**No findings.** The `HttpClient|RegisterConnection|CRMInvoice.Get|Dataverse` grep returned **0 hits**. This extension makes no outbound HTTP calls, has no Dataverse or CRM integration, and declares no dependencies in `app.json`. There is no timeout to configure and no external-service failure mode to design around.

This is worth stating positively for the customer: all latency in this extension is database latency and is therefore fully addressable through the indexing and batching changes in Checks 1, 2 and 4. No third-party service, network path or integration endpoint sits between the user and the result.

---

## Check 7 — Job Queue Reliability

One `trigger OnRun()` exists, in Codeunit 50104 `SearchManagement`. It is the only object in the extension that a Job Queue Entry could invoke.

### Issue 11 — `SearchManagement.OnRun` contains hardcoded demo code and is not job-queue safe
**Location**: Codeunit 50104 `SearchManagement`, `trigger OnRun()` (line 7)
**Root Cause**: The `OnRun` trigger is developer scaffolding, not production logic. It hardcodes the search term `'London'` in a label, runs five successive full-table searches over `Customer`, `Vendor`, `Ship-to Address`, `Order Address` and `Item`, and calls `Page.Run(0, …)` after each one to display the results. `Page.Run` requires a client session; a Job Queue Entry runs in a background session with `GuiAllowed() = false`, so the first `Page.Run` errors immediately. There is no `Commit()`, no watermark, no error isolation and no state to resume from.
**Impact**: Against the three job-queue reliability criteria, all three fail:

| Criterion | Result |
|---|---|
| Incremental commit / watermark | None — no `Commit()` anywhere in the codeunit |
| Retry without reprocessing | Not possible — no persisted progress state |
| One failing record halts the batch | Yes — no `if Codeunit.Run()` isolation, any error aborts everything |

Beyond the job-queue question, the presence of live demo code in a shipped extension is a release-hygiene defect. If a customer or partner schedules this codeunit — reasonably, given its name suggests a search service — it fails at the first `Page.Run` after having already executed five unbounded full-table scans (Issue 5). Those scans consume server resources before the failure, and the job queue's automatic retry re-runs them.
**Recommendations**:
- **Short term (config, no code)**: Confirm no Job Queue Entry references Codeunit 50104 in any customer environment. Remove the codeunit from any permission set that grants execute to end users. This is the immediate containment step and needs no release.
- **Medium term (code change)**: Delete the `OnRun` trigger entirely — `PerformSearch` is a `procedure` and is callable without it, so removing `OnRun` costs no functionality and makes the codeunit un-schedulable by construction. If a background search job is genuinely wanted later, build it as a separate codeunit with the standard pattern: parameters read from a setup table rather than hardcoded, `GuiAllowed()` guarded before any UI call, per-record isolation via `Codeunit.Run`, and a committed watermark field so a retry resumes from the last processed record.

---

## Check 8 — Universal Code Initiative (UCI) Compliance

**Result: compliant. Exposure $0.**

### Target

`app.json` declares `"target": "Cloud"` with runtime 9.0 and no dependencies.

### Construct-level check — skipped by design

Per the UCI check procedure, construct-level checking is **not performed** for a Cloud-targeted extension. The AL compiler rejects `DotNet` interop, `SqlConnection`, `System.Net`, `System.Data` and the server file-system APIs (`ServerFilePath`, `ServerTempFileName`, `IsLocalFileSystemAccessible`, `GetServerDirectory`, `GetDirectoryFiles`, `FileManagement.CopyClientFile`, `FileManagement.ClientFileExists`, `FILE.EXISTS/ERASE/COPY/RENAME`) at build time when `target: "Cloud"`. The "implemented code is not cloud-optimized" trigger therefore **cannot fire** — the guarantee is compiler-enforced, not the result of a grep that happened to return clean.

State this precisely to the customer: the $75 module is off because the build gate makes it impossible, which is a stronger assurance than a passing scan.

### Base Application modifications check

Performed separately, since `target: "Cloud"` does not by itself exclude the $125 trigger. Confirmed from the file listing:

| Evidence | Finding |
|---|---|
| `app.json` present, publisher "Dave Sinclair" | Packaged as a proper extension |
| All 38 objects in range 50100..50199 | Inside the declared PTE range, no base object IDs |
| Base-table changes via `tableextension` 50100/50101/50102 | Extension model, not base modification |
| Base-page changes via `pageextension` 50100–50105 | Extension model, not base modification |
| Base-behaviour hooks via 13 `[EventSubscriber]` subscriptions | Event-based, no base code touched |
| No `.txt` / C/AL objects, no base object files | No classic modifications merged into base |

No Base Application modification exists. The $125 module does not apply.

### Exposure

| Module | Trigger | Rate / Full User / Year | Applies? |
|---|---|---|---|
| Implemented code is not in extensions | Base Application modifications | $125 | No |
| Implemented code is not cloud-optimized | OnPrem-only extension code | $75 | No |
| Both | Base mods **and** OnPrem-only code | $200 | No |

**Annual UCI exposure attributable to this extension: $0**, irrespective of Full User count. No `Full Users × rate` calculation is required, and no user-count confirmation is needed for this extension.

One qualification for the customer conversation: UCI is assessed **estate-wide**. A single non-compliant extension anywhere on the tenant surcharges every Full User, including users who never touch that extension. StockedAttributes being clean removes it from the risk register but does not clear the tenant. If the customer holds other PTEs or third-party apps, each needs the same check before an estate-level "$0 exposure" statement can be made. Where any doubt exists, the Full User count should be established up front so the exposure arithmetic is ready.

---

## Priority Summary

| # | Issue | Files Affected | Severity | Effort |
|---|---|---|---|---|
| 10 | `SetCurrentKey(AttributeValueID)` mismatch — non-deterministic trie order can produce duplicate attribute set IDs | `StkAttributeSetEntry.Table.al`, `StkAttributeTemplateEntry.Table.al` | **Critical** | Medium |
| 7 | Document-line insertion not idempotent on retry; description written to wrong record in loop | `StkAttributeDocEntryMgmt.Codeunit.al` | **Critical** | Medium |
| 8 | No index on `Item Variant.PTEStkAttributeSetId` — scan per variant lookup, quadratic during bulk creation | `ItemVariant.TableExt.al` | **High** | Low |
| 6 | Bulk variant creation is one unbounded transaction holding `LockTable()` on shared tables | `StkAttributeMgmt.Codeunit.al` | **High** | Medium |
| 1 | Per-record trie-node `Get`/`Insert` in attribute set resolution — 1–3 round-trips per attribute | `StkAttributeSetEntry.Table.al`, `StkAttributeTemplateEntry.Table.al` | **High** | Medium |
| 11 | `SearchManagement.OnRun` is hardcoded demo code, fails under Job Queue, runs 5 unbounded scans first | `SearchManagement.Codeunit.al` | **High** | Low |
| 4 | `Field` virtual-table lookups uncached — ~11 metadata queries per configurator launch | `StkAttributeDocEntryMgmt.Codeunit.al` | **Medium** | Low |
| 3 | Per-record FlowField `CalcFields` in loops — 2 lookups per attribute per document line | `StkAttributeMgmt.Codeunit.al`, `StkAttributeEntryPageMgmt.Codeunit.al` | **Medium** | Low |
| 5 | Unbounded leading-wildcard search with per-record `Mark` — full scan, no row cap | `SearchManagement.Codeunit.al` | **Medium** | Medium |
| 9 | `Item` `Search` key over two `Text[2048]` fields — unusable for seeks, write amplification; `SearchText2` never written | `Item.TableExt.al`, `StkAttributeMgmt.Codeunit.al` | **Medium** | Medium |
| 2 | `RemoveCurrentVariants` deletes every variant with `Delete(true)` before recreation | `StkAttributeMgmt.Codeunit.al` | **Low** | Medium |
| — | UCI compliance — `target: "Cloud"`, no base modifications, $0 exposure | `app.json` (whole extension) | **None** | — |