# Larry Handover — StockedAttributes BC 28+ uplift

## What you are building

You are **editing an existing, working AL extension in place** — not writing a new one. StockedAttributes
turns Business Central Item Attributes into *stocked* attributes: it generates the cartesian product of a
template's attribute values, creates one Item Variant per combination, stamps each variant with an
Attribute Set ID resolved through a self-referencing tree (the same trick base BC uses for Dimension Sets),
and lets users pick attribute values on document lines instead of hunting for variant codes. This job
moves it from BC 20 (runtime 9.0) to BC 28 (runtime 17.0), fixes defects, modernises the object surface,
and adds one new feature: writing variant attribute values into base table 7507
`Item Var. Attr. Value Mapping` so Microsoft's Sales Order Agent and native attribute search can see the
generated variants.

The full reasoning, failure modes and counter-moves are in `war-plans/stocked-attributes-bc28.md`.
Acceptance criteria are in `success.md`. **You do not need to read either** — everything you must do is
in the tasks below.

## Filesystem tool rules

Use your built-in **write** and **edit** tools. Do not invoke any `*_mcp_filesystem` tool — those do not
exist here.

ALWAYS use absolute paths starting with `/mnt/rojaws/Code/AL/StockedAttributes` for ALL tool calls.
NEVER use relative paths.

File names must use EXACT extensions — NEVER append `.txt`. AL files end in `.al`.
Example: `PTEStkAttributeAdmin.PermissionSet.al` NOT `PTEStkAttributeAdmin.PermissionSet.al.txt`

Do NOT run the compiler, `al`, or any build command yourself — the pipeline does that after you write.

**This is an edit flow.** The repo already compiles. Never rewrite a whole file. Emit the smallest
possible change. If a task gives you `FIND:`/`REPLACE:` blocks, they are applied deterministically
without you — do not restate them.

## Read first

The AL syntax rules you must follow are **already injected at the top of this prompt**. Do NOT go and
read `AL-REFERENCE.md` or its topic files yourself.

Read only the file each task names, and only the procedure named. Do not read the whole 5,859-line
source tree.

## Blocker — resolve before writing code

**One ledger answer is ambiguous and the operator must confirm it before Task 1 is trusted.**

`(bc28-minimum-minor: 18.0)` — "18.0" is not a BC 28 minor version. Two readings:
- the **al compiler** version — `al --version` on this box reports `18.0.37.11445`, which fits; or
- the **runtime** — but `al GetLatestSupportedRuntimeVersion 28.0` returns `17.0`, so runtime 18.0 is
  *not* BC 28, and using it would target BC 29.

This handover proceeds with **runtime `17.0`, application/platform `28.0.0.0`**, which is what the recon
verified: a probe project at those values downloaded Microsoft Application, Base Application, Business
Foundation, System and System Application at 28.4 from NuGet Global Sources. If the operator meant
something else, Task 1 changes and everything downstream recompiles against different symbols.

The residual risk that answer was meant to settle is **unresolved**: NuGet resolves "latest at or above",
so declaring `28.0.0.0` compiles against 28.4 symbols. If table 7507 or pages 7511/7514 arrived in a
28.x minor rather than 28.0, Task 12 compiles clean and fails to install on a 28.0 tenant. Raise the
manifest to that minor if confirmed.

## Preflight — the operator must run this once before `alw edit`

The tracked tree is not clean: 66 files show as modified, but the diff is **file-mode only**
(`100644` → `100755`), zero content change. `run-edit.py` preflight requires a clean tracked tree and
will abort. Fix without touching content:

```bash
git -C /mnt/rojaws/Code/AL/StockedAttributes config core.fileMode false
```

Verified: after this, `git status --short` reports only untracked files.

## Suffix convention

Use the `PTE` prefix on all new objects, matching every existing object. Example:
`PTEStkAttributeAdmin`, `PTEStkAttributeAudit`.

## Object ID range

Main app: `50100..50199`. In use: `50100..50111`. New objects in this job take `50112` upward.
Test app (Task 13): `50200..50249` — a separate extension with its own `app.json`.

## Namespace root

`SinclairSoftScotland.StockedAttributes.<area>`, area mirroring the folder:

| Folder | Namespace |
|---|---|
| `src/applicationsetup/` | `SinclairSoftScotland.StockedAttributes.Setup` |
| `src/inventory/item/` | `SinclairSoftScotland.StockedAttributes.Inventory.Item` |
| `src/inventory/stkattribute/` | `SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute` |

## app.json

```json
{
  "id": "12c48b50-270a-4bc0-a9f6-f12571719f58",
  "name": "StockedAttributes",
  "publisher": "Dave Sinclair",
  "version": "28.0.0.0",
  "brief": "Stocked attributes drive item variants",
  "description": "Turns Business Central Item Attributes into stocked attributes that define item variants, with template-driven variant generation and attribute-based document line entry.",
  "privacyStatement": "",
  "EULA": "",
  "help": "",
  "url": "",
  "logo": "./src/img/Dave.png",
  "dependencies": [],
  "screenshots": [],
  "platform": "28.0.0.0",
  "application": "28.0.0.0",
  "idRanges": [
    {
      "from": 50100,
      "to": 50199
    }
  ],
  "contextSensitiveHelpUrl": "https://StockedAttributes.com/help/",
  "resourceExposurePolicy": {
    "allowDebugging": true,
    "allowDownloadingSource": false
  },
  "runtime": "17.0",
  "target": "Cloud"
}
```

`"target": "Cloud"` is deliberate and must stay. The al compiler on this box is **18.0**, which rejects
`"OnPrem"` with `PTE0005` and accepts `"Cloud"`. The extension's $0 Universal Code exposure also depends
on the Cloud target. Do not remove this field.

**Note for the edit flow:** `write_canonical_app_json()` is a `run-build.py` (greenfield) behaviour.
`run-edit.py` does **not** rewrite `app.json` from the block above — the block is reference only. The
actual bump is performed by Task 1's `FIND`/`REPLACE` pairs.

---

## Task 1 — Bump the manifest to BC 28

File: `app.json`

This is the mission's premise: the extension currently targets BC 20 (`runtime 9.0`,
`application 20.0.0.0`). Everything downstream — above all Task 13, which uses base table 7507, an
object that does not exist in BC 20 — needs BC 28 symbols. Symbol download is driven by
`application`, so this task must land before the compile gate runs.

Verified during recon: a probe project at these exact values pulled Microsoft Application, Base
Application, Business Foundation, System and System Application at 28.4 from NuGet Global Sources,
with no server and no authentication.

Keep `"target": "Cloud"` — the al compiler here is 18.0, which rejects `"OnPrem"` with `PTE0005`, and
the extension's $0 Universal Code exposure depends on the Cloud target.

FIND:
```json
  "version": "18.3.25246.0",
```
REPLACE:
```json
  "version": "28.0.0.0",
```

FIND:
```json
  "platform": "20.0.0.0",
  "application": "20.0.0.0",
```
REPLACE:
```json
  "platform": "28.0.0.0",
  "application": "28.0.0.0",
```

FIND:
```json
  "runtime": "9.0",
```
REPLACE:
```json
  "runtime": "17.0",
```

---

## Task 2 — Fix the tree-node insert race

File: `src/inventory/stkattribute/StkAttributeSetEntry.Table.al`

`GetAttributeSetID` re-reads the tree node only when `Insert` **succeeds**. That is backwards. After a
successful `Insert(true)` AL has already populated the `AutoIncrement` field on the record, so no re-read
is needed. The re-read is needed when `Insert` returns **false** — a concurrent session already created
that node — because then `StkAttributeSetId` is still `0` and the next loop iteration walks from parent
`0`, producing a wrong trie path and a wrong set ID.

`GetTemplateSetID` in `StkAttributeTemplateEntry.Table.al:106` already has this the right way round. This
edit makes the two consistent.

**Do NOT change `SetCurrentKey(AttributeValueID)` on line 69.** `PERFORMANCE_IMPROVEMENTS.md` Issue 10
recommends changing it to `SetCurrentKey(AttributeID, AttributeValueID)`. **That recommendation is wrong
and must not be applied.** `Item Attribute Value.ID` carries `AutoIncrement`, which is a table-level SQL
IDENTITY, so value IDs are globally unique and sorting on them alone already gives one total order with
no ties. Changing the key would re-hash every existing attribute set and orphan every existing Item
Variant.

FIND:
```al
                if StkAttributeTreeNode.Insert(true) then
                    StkAttributeTreeNode.Get(StkAttributeTreeNode.ParentAttributeSetId, StkAttributeTreeNode.AttributeValueId);
```
REPLACE:
```al
                if not StkAttributeTreeNode.Insert(true) then
                    StkAttributeTreeNode.Get(StkAttributeTreeNode.ParentAttributeSetId, StkAttributeTreeNode.AttributeValueId);
```

---

## Task 3 — Add the index on Item Variant

File: `src/inventory/item/ItemVariant.TableExt.al`

Every variant lookup filters `Item Variant` on `"Item No."` **and** `PTEStkAttributeSetId`, then calls
`FindFirst()`. No index covers the set ID, so SQL seeks on `"Item No."` and scans every variant of that
item — precisely the population this extension inflates into the thousands.

FIND:
```al
        field(50100; PTEStkAttributeSetId; Integer)
        {
            Caption = 'Attribute Set Id';
            DataClassification = CustomerContent;
        }
    }
}
```
REPLACE:
```al
        field(50100; PTEStkAttributeSetId; Integer)
        {
            Caption = 'Attribute Set Id';
            DataClassification = CustomerContent;
        }
    }

    keys
    {
        key(PTEStkAttributeSet; "Item No.", PTEStkAttributeSetId)
        {
        }
    }
}
```

---

## Task 4 — Write the line description to the new line, not the source line

File: `src/inventory/stkattribute/StkAttributeDocEntryMgmt.Codeunit.al`

Inside the loop that inserts additional document lines, four fields are written to `NewLineRecordRef` and
the fifth — the description — is written to `SourceRecordRef`. Every extra line therefore overwrites the
first line's description instead of setting its own.

FIND:
```al
                    UpdateRecordRef(SourceRecordRef, DescriptionFieldNo, PTEStkAttributeMgmt.GetVariantFullDescription(Item, TempDocEntryBuffer.AttributeSetId));
                    NewLineRecordRef.Modify(true);
```
REPLACE:
```al
                    UpdateRecordRef(NewLineRecordRef, DescriptionFieldNo, PTEStkAttributeMgmt.GetVariantFullDescription(Item, TempDocEntryBuffer.AttributeSetId));
                    NewLineRecordRef.Modify(true);
```

---

## Task 5 — Delete the demo OnRun trigger

File: `src/inventory/stkattribute/SearchManagement.Codeunit.al`

The `OnRun` trigger is developer scaffolding: it hardcodes the search term `'London'`, runs five unbounded
full-table scans, and calls `Page.Run` five times. A Job Queue Entry scheduling this codeunit — reasonable,
given the name — burns the scans and then fails at the first `Page.Run`, because a background session has
no client. `PerformSearch` is a `procedure` and is callable without `OnRun`, so deleting it costs no
functionality and makes the codeunit unschedulable by construction.

FIND:
```al
    trigger OnRun()
    var
        Customer: Record Customer;
        Vendor: Record Vendor;
        ShipToAddress: Record "Ship-to Address";
        OrderAddress: Record "Order Address";
        Item: Record Item;
        RecRef: RecordRef;
        FieldIdList: List of [Integer];
        SearchTxt: Label 'London';
    begin
        //Search all code and text fields in customer
        PerformSearch(Customer, SearchTxt, FieldIdList, RecRef);
        RecRef.SetTable(Customer);
        Page.Run(0, Customer);

        //Search all code and text fields in vendor
        Clear(FieldIdList);
        PerformSearch(Vendor, SearchTxt, FieldIdList, RecRef);
        RecRef.SetTable(Vendor);
        Page.Run(0, Vendor);

        //Search all code and text fields in ship-to address
        Clear(FieldIdList);
        PerformSearch(ShipToAddress, SearchTxt, FieldIdList, RecRef);
        RecRef.SetTable(ShipToAddress);
        Page.Run(0, ShipToAddress);

        //Search all code and text fields in order address
        Clear(FieldIdList);
        PerformSearch(OrderAddress, SearchTxt, FieldIdList, RecRef);
        RecRef.SetTable(OrderAddress);
        Page.Run(0, OrderAddress);

        //Search on search description and description 2 fields only.
        Clear(FieldIdList);
        FieldIdList.Add(Item.FieldNo("Search Description"));
        PerformSearch(Item, SearchTxt, FieldIdList, RecRef);
        RecRef.SetTable(Item);
        Page.Run(0, Item);
    end;

    /// <summary>
```
REPLACE:
```al
    /// <summary>
```

---

## Task 6 — Guard the configurator against non-interactive sessions

File: `src/inventory/stkattribute/StkAttributePageSubs.Codeunit.al`

`CheckAndRun` leads to `RunModal()` on a modal entry page. In an agent, job-queue or web-service session
there is no client to answer that dialog, so the task stalls or errors. This matters more after Task 12:
once the extension's variants are visible to Microsoft's Sales Order Agent, the agent will select one and
then hit this modal.

In `CheckAndRun`, immediately after the existing `StkAttributeMgmt.IsEnabled()` check and before any
`RecordRef` work, add a guard that exits `false` when the session cannot show a dialog:

```al
        if not GuiAllowed() then
            exit(false);
```

The line is left untouched and no variant is written, so a human can complete it later. Do not change any
other logic in the procedure.

---

## Task 7 — Stop deleting every variant before regeneration

File: `src/inventory/stkattribute/StkAttributeMgmt.Codeunit.al`

`CreateAllPossibleVariants` calls `RemoveCurrentVariants(ItemNo)`, which loops every variant of the item
and calls `Delete(true)` on each, firing the full delete-trigger chain. It runs unconditionally, so every
regeneration destroys and recreates the whole variant set — including variants that carry ledger history.

`CreateVariant` already reuses an existing variant when one matches the target set ID (it filters on
`"Item No."` + `PTEStkAttributeSetId` and only inserts when `FindFirst()` fails). The destructive
teardown is therefore unnecessary.

Remove the `RemoveCurrentVariants` call and the `NotAllRemovedMsg` message it guards, so generation
reconciles over the existing set instead of rebuilding it. Leave the `RemoveCurrentVariants` procedure
itself in place — Task 12 needs it for variant deletion, and removing a procedure is a wider change than
this task needs.

This task is a prerequisite for Task 8. Do not attempt them in the other order: batching commits while an
unconditional delete still runs first means a mid-run failure leaves the item with **no** variants and the
deletion committed, which is worse than the current all-or-nothing behaviour.

---

## Task 8 — Batch the bulk variant transaction

File: `src/inventory/stkattribute/StkAttributeMgmt.Codeunit.al`

In `CreateAllPossibleVariants`, the `for x := 1 to CombinedAttributeList.Count()` loop creates every
variant with no intermediate `Commit()`. `GetAttributeSetID` takes `LockTable()` on
`PTEStkAttributeTreeNode`, so those shared tables stay locked from the first combination to the last —
any other user configuring a document line blocks for the whole run.

Add a watermark commit every 100 combinations inside the loop. Declare the batch size as a local
constant-style variable; do not hardcode `100` inline more than once.

Do not commit inside `GetAttributeSetID` or `CreateVariant` — the commit belongs in the driving loop only.

---

## Task 9 — Cache the trie walk

File: `src/inventory/stkattribute/StkAttributeMgmt.Codeunit.al`

Each attribute in a set costs a separate `PTEStkAttributeTreeNode.Get` round trip, and a bulk run repeats
the same prefix walks thousands of times. Add a `Dictionary of [Text, Integer]` keyed on
`Format(ParentSetId) + '|' + Format(AttributeValueID)`.

The dictionary must be a **codeunit-level global** on codeunit 50100 so it survives a whole
`CreateAllPossibleVariants` run. Clear it at the start of that procedure. Do **not** declare it inside a
procedure and do not put it on the table object — either way it is rebuilt per call and caches nothing.

Consult the dictionary in the codeunit's `GetAttributeSetID` wrapper before delegating to the table
procedure, and populate it with the resolved set ID afterwards.

---

## Task 10 — Namespace every object

File: `src/applicationsetup/StkAttributeAssistedSetup.Page.al`
File: `src/applicationsetup/StkAttributeAssistedSetupSubs.Codeunit.al`
File: `src/applicationsetup/StkAttributeSetup.Page.al`
File: `src/applicationsetup/StkAttributeSetupSubs.Codeunit.al`
File: `src/applicationsetup/StkAttributeSetup.Table.al`
File: `src/applicationsetup/StkAttributesSORole.PageExt.al`
File: `src/inventory/item/ItemAttribute.PageExt.al`
File: `src/inventory/item/ItemAttributes.PageExt.al`
File: `src/inventory/item/ItemAttribute.TableExt.al`
File: `src/inventory/item/ItemCard.PageExt.al`
File: `src/inventory/item/ItemList.PageExt.al`
File: `src/inventory/item/Item.TableExt.al`
File: `src/inventory/item/ItemVariants.PageExt.al`
File: `src/inventory/item/ItemVariant.TableExt.al`
File: `src/inventory/stkattribute/SearchManagement.Codeunit.al`
File: `src/inventory/stkattribute/StkAttributeConfigurator.Page.al`
File: `src/inventory/stkattribute/StkAttributeDocEntryBuffer.Table.al`
File: `src/inventory/stkattribute/StkAttributeDocEntryMgmt.Codeunit.al`
File: `src/inventory/stkattribute/StkAttributeEntryPageMgmt.Codeunit.al`
File: `src/inventory/stkattribute/StkAttributeEntryPageType.Enum.al`
File: `src/inventory/stkattribute/StkAttributeFactbox.Page.al`
File: `src/inventory/stkattribute/StkAttributeFindByValue.Page.al`
File: `src/inventory/stkattribute/StkAttributeItemAttributeValues.Query.al`
File: `src/inventory/stkattribute/StkAttributeItemSearch.Page.al`
File: `src/inventory/stkattribute/StkAttributeMgmt.Codeunit.al`
File: `src/inventory/stkattribute/StkAttributeOptionQuery.Query.al`
File: `src/inventory/stkattribute/StkAttributePageSubs.Codeunit.al`
File: `src/inventory/stkattribute/StkAttributeQuickEntry.Page.al`
File: `src/inventory/stkattribute/StkAttributeSearchEntry.Page.al`
File: `src/inventory/stkattribute/StkAttributeSetEntry.Table.al`
File: `src/inventory/stkattribute/StkAttributeSets.Page.al`
File: `src/inventory/stkattribute/StkAttributeTemplateCard.Page.al`
File: `src/inventory/stkattribute/StkAttributeTemplateEntry.Table.al`
File: `src/inventory/stkattribute/StkAttributeTemplateSets.Page.al`
File: `src/inventory/stkattribute/StkAttributeTemplates.Page.al`
File: `src/inventory/stkattribute/StkAttributeTemplate.Table.al`
File: `src/inventory/stkattribute/StkAttributeTemplateTree.Table.al`
File: `src/inventory/stkattribute/StkAttributeTreeNode.Table.al`

**The only permitted edit in this task is inserting lines at the top of a file.** Do not touch any
existing line. Do not reorder procedures. Do not remove XML doc comments.

For each file insert, before the first `///` or object declaration line:

```al
namespace SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;

using Microsoft.Inventory.Item;
using Microsoft.Inventory.Item.Attribute;
```

Use the namespace for that file's folder from the table above. Add only the `using` lines that file
actually needs — base namespaces in play are `Microsoft.Inventory.Item`,
`Microsoft.Inventory.Item.Attribute`, `Microsoft.Sales.Document`, `Microsoft.Purchases.Document`,
`Microsoft.Inventory.Journal`, `Microsoft.Inventory.Transfer`, `Microsoft.Assembly.Document`,
`Microsoft.Sales.Customer`, `Microsoft.Purchases.Vendor`, `System.Environment.Configuration`.

Order is `namespace` → `using` lines → blank line → object. A `using` after the object's opening `{`
causes a cascade of `AL0104` / `AL0114` / `AL0107`.

Work in batches of five files. This task is the one with a known regression mode: whole-file rewrites.
If the diff for any file shows deleted lines, that file is wrong — revert it and redo it alone.

---

## Task 11 — Rename the two non-conforming codeunits

File: `src/inventory/stkattribute/SearchManagement.Codeunit.al`
File: `src/applicationsetup/StkAttributeAssistedSetupSubs.Codeunit.al`
File: `src/applicationsetup/PTEStkAttributeSearchMgmt.Codeunit.al`
File: `src/applicationsetup/PTEStkAttributeAssistSetupSubs.Codeunit.al`
File: `src/applicationsetup/StkAttributeSetupSubs.Codeunit.al`
File: `src/inventory/stkattribute/StkAttributeMgmt.Codeunit.al`
File: `src/inventory/stkattribute/StkAttributeItemSearch.Page.al`
File: `src/inventory/stkattribute/StkAttributeSearchEntry.Page.al`
File: `src/inventory/stkattribute/StkAttributeFindByValue.Page.al`
File: `src/inventory/item/ItemList.PageExt.al`

Rename codeunit 50104 `SearchManagement` → `PTEStkAttributeSearchMgmt` and codeunit 50106
`StkAttributeAssistedSetupSubs` → `PTEStkAttributeAssistSetupSubs`. **Object IDs stay 50104 and 50106.**
Update every reference across `src/`.

Also clear the Direct Debit copy-paste leftovers: in
`src/applicationsetup/StkAttributeSetupSubs.Codeunit.al` rename the internal procedure
`AddDirectDebitManualSetup` and correct its XML summary; in
`src/inventory/stkattribute/StkAttributeMgmt.Codeunit.al` rename the `DirectDebitNotify` parameter on
`RunAssistedSetup`. After this task, `grep -rin "directdebit" src/` must return nothing.

Rename the two files to match their new object names.

---

## Task 12 — Permission sets

File: `src/applicationsetup/PTEStkAttributeAdmin.PermissionSet.al`
File: `src/applicationsetup/PTEStkAttributeUser.PermissionSet.al`

The extension ships no permission set. `PerTenantExtensionCop` makes that a hard error (`PTE0004`) once
the app adds tables, and Task 13 cannot write to base table 7507 without an explicit grant.

Write both files complete. Object entries (`table`, `page`, `codeunit`, `query`) take only `= X`; data
access goes on `tabledata … = RIMD`.

```al
namespace SinclairSoftScotland.StockedAttributes.Setup;

using Microsoft.Inventory.Item.Attribute;

permissionset 50112 PTEStkAttributeAdmin
{
    Assignable = true;
    Caption = 'Stocked Attributes - Admin';
    Permissions =
        tabledata PTEStkAttributeSetup = RIMD,
        tabledata PTEStkAttributeTreeNode = RIMD,
        tabledata PTEStkAttributeSetEntry = RIMD,
        tabledata PTEStkAttributeTemplateTree = RIMD,
        tabledata PTEStkAttributeTemplateEntry = RIMD,
        tabledata PTEStkAttributeDocEntryBuffer = RIMD,
        tabledata PTEStkAttributeTemplate = RIMD,
        tabledata "Item Var. Attr. Value Mapping" = RIMD;
}
```

`PTEStkAttributeUser` follows the same shape but is the day-to-day entry role. It must still grant
**Insert** on `PTEStkAttributeTreeNode` and `PTEStkAttributeSetEntry`, not read-only: resolving a
combination that has never been generated inserts new trie nodes, so a read-only user hits a permission
error mid-configuration. Grant `RIMD` on `PTEStkAttributeDocEntryBuffer`, `RI` on the two trie tables and
`PTEStkAttributeSetEntry`, and `R` on the template and setup tables.

List every table the extension owns in both sets.

---

## Task 13 — Write variant attributes into base table 7507

File: `src/inventory/stkattribute/StkAttributeMgmt.Codeunit.al`
File: `src/inventory/item/ItemCard.PageExt.al`

This is the new feature. Base BC 28 stores variant-level attribute values in table 7507
`Item Var. Attr. Value Mapping`, with fields `Item No.` (Code[20]), `Variant Code` (Code[10]),
`Item Attribute ID` (Integer), `Item Attribute Value ID` (Integer), plus `Inherited-From Table ID`
(Integer) and `Inherited-From Key Value` (Code[20]). Primary key is
`Item No., Variant Code, Item Attribute ID`.

In `CreateVariant`, after the existing `ItemVariant.Modify(true)`, write the attribute set into 7507:
delete any existing rows for that `Item No.` + `Variant Code`, then insert one row per entry in
`tempAttributeSetEntry`, mapping `AttributeID` → `Item Attribute ID` and `AttributeValueID` →
`Item Attribute Value ID`.

**Leave `Inherited-From Table ID` and `Inherited-From Key Value` at their initialised values — do not
set them.** Base BC uses them to distinguish a value inherited from the Item or Item Category from one set
directly on the variant, and writing them wrongly makes base BC delete the extension's rows on the next
item attribute change, silently and with no error.

Also extend `RemoveCurrentVariants` so deleting a variant removes its 7507 rows, leaving no orphans.

Add a **Rebuild Attribute Mapping** action to `src/inventory/item/ItemCard.PageExt.al` that regenerates
the 7507 rows for the current item from the existing attribute sets, without regenerating variants.

---

## Task 14 — Audit codeunit for duplicate attribute sets

File: `src/inventory/stkattribute/StkAttributeAudit.Codeunit.al`

Write codeunit 50113 `PTEStkAttributeAudit`, **read-only** — it must not insert, modify or delete
anything. It walks `PTEStkAttributeSetEntry` and reports any case where two different `AttributeSetID`
values cover an identical set of `AttributeID` + `AttributeValueID` pairs. Surface the result as a message
listing the colliding set IDs, or a "no duplicates found" message.

This tells the operator whether the insert race fixed in Task 2 has already corrupted live data. It has no
`OnRun` trigger — expose a single public procedure so it cannot be scheduled as a job queue entry.

---

## Task 15 — Remove the AL-Go CI wiring

File: `.AL-Go/settings.json`
File: `.github/AL-Go-Settings.json`

The operator has decided AL-Go is not required. Delete these files and the `.github/workflows/` directory.

Two reasons this is not merely tidying: `versioningStrategy: 15` makes AL-Go rewrite the version in
`app.json`, so the `28.0.0.0` set in Task 1 would not survive a CI build; and `artifact: "////latest"`
pulls whatever BC 28.x is current at CI time, which may differ from the 28.4 symbols compiled against
locally.

Do not delete `.github/` itself if it holds anything else, and do not touch `SECURITY.md`, `SUPPORT.md`
or `README.MD`.

---

## Task 16 — Test app

File: `test/app.json`
File: `test/src/PTEStkAttributeTestLibrary.Codeunit.al`
File: `test/src/PTEStkAttributeSetIdTests.Codeunit.al`
File: `test/src/PTEStkAttributeVariantTests.Codeunit.al`
File: `test/src/PTEStkAttributeDocLineTests.Codeunit.al`
File: `test/src/PTEStkAttributeMappingTests.Codeunit.al`

A separate test extension in ID range `50200..50249`. Its `app.json` declares `"application": "28.0.0.0"`,
`"runtime": "17.0"`, `"target": "Cloud"`, and dependencies on `Library Assert`, `Any`, `Test Runner` and
StockedAttributes itself. All three Microsoft test libraries are confirmed resolvable from the same NuGet
global source as the base symbols.

`PTEStkAttributeTestLibrary` builds the shared fixture: Item Attributes flagged `PTEStkAttribute`,
attribute values, a template, and an item carrying that template. Every test codeunit calls it during
initialisation.

Four test codeunits:

1. **Set-ID determinism** — resolve the same attribute/value combination twice by different read paths;
   assert one set ID. This is the regression test for Task 2.
2. **Variant generation** — a 3×2 template yields exactly 6 variants with 6 distinct set IDs; running
   generation a second time still yields 6, not 12. This covers Task 7's reconcile behaviour.
3. **Document line insertion** — a 3-combination selection writes 3 lines with 3 **distinct** descriptions,
   covering Task 4.
4. **7507 write-through** — after generation, `Item Var. Attr. Value Mapping` holds one row per attribute
   per variant, and those rows survive an attribute change on the parent Item. Covers Task 13.

Every test must assert a **non-zero** fixture count before asserting anything about it, so an empty
fixture fails loudly instead of passing vacuously.

---

## STOP

You have completed all 16 tasks. Do not create any additional files. Do not run compiler tools. The
pipeline runs compile and review — you only write and fix.

## Target environment

Business Central SaaS. `DataClassification` is required on every new table field. No `SecretText` as a
table field type. No filesystem, SFTP or SMB APIs.

## AL Syntax Essentials — compiler requirements

**`using` directives go at the TOP — never inside the object body.** Order: `namespace` → `using` lines →
blank line → object → `{`. A `using` after the opening `{` causes a cascade of `AL0104 '}' expected` plus
`AL0114` and `AL0107`. This is the single most common failure on this kind of task.

**Object structure — declaration line THEN a brace body:**

```al
namespace SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;

using Microsoft.Inventory.Item;

codeunit 50113 PTEStkAttributeAudit
{
    var
        StkAttributeSetEntry: Record PTEStkAttributeSetEntry;

    procedure FindDuplicateSets(): Boolean
    begin
        if StkAttributeSetEntry.IsEmpty() then
            exit(false);
        exit(true);
    end;
}
```

Layout inside `{ }`: triggers, then the codeunit-level `var` section, then procedures. Lowercase keywords.

**Namespace + base-app objects need `using`.** A page extension declaring a namespace and extending a
base-app page must add that base namespace, or the base object will not resolve.

**Permission set entries:** object entries take only `= X`; data access goes on `tabledata … = RIMD`.
`table X = RIMD` is `AL0195`.

**Page extensions:** `addlast`/`addfirst` must nest inside `layout { }` or `actions { }`. Use
`OnInsert`/`OnModify`/`OnDelete`, never `OnAfterInsert`/`OnAfterModify`/`OnAfterDelete`.

## Expected files — machine-readable manifest

This is a **may-modify whitelist**, not a delete list. Nothing outside it may be changed; nothing is
cleared.

```
/mnt/rojaws/Code/AL/StockedAttributes/app/app.json
/mnt/rojaws/Code/AL/StockedAttributes/app/src/applicationsetup/StkAttributeAssistedSetup.Page.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/applicationsetup/StkAttributeAssistedSetupSubs.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/applicationsetup/StkAttributeSetup.Page.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/applicationsetup/StkAttributeSetupSubs.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/applicationsetup/StkAttributeSetup.Table.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/applicationsetup/StkAttributesSORole.PageExt.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/applicationsetup/PTEStkAttributeSearchMgmt.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/applicationsetup/PTEStkAttributeAssistSetupSubs.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/applicationsetup/PTEStkAttributeAdmin.PermissionSet.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/applicationsetup/PTEStkAttributeUser.PermissionSet.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/item/ItemAttribute.PageExt.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/item/ItemAttributes.PageExt.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/item/ItemAttribute.TableExt.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/item/ItemCard.PageExt.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/item/ItemList.PageExt.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/item/Item.TableExt.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/item/ItemVariants.PageExt.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/item/ItemVariant.TableExt.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/SearchManagement.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeConfigurator.Page.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeDocEntryBuffer.Table.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeDocEntryMgmt.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeEntryPageMgmt.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeEntryPageType.Enum.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeFactbox.Page.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeFindByValue.Page.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeItemAttributeValues.Query.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeItemSearch.Page.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeMgmt.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeOptionQuery.Query.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributePageSubs.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeQuickEntry.Page.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeSearchEntry.Page.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeSetEntry.Table.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeSets.Page.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeTemplateCard.Page.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeTemplateEntry.Table.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeTemplateSets.Page.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeTemplates.Page.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeTemplate.Table.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeTemplateTree.Table.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeTreeNode.Table.al
/mnt/rojaws/Code/AL/StockedAttributes/app/src/inventory/stkattribute/StkAttributeAudit.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/.AL-Go/settings.json
/mnt/rojaws/Code/AL/StockedAttributes/.github/AL-Go-Settings.json
/mnt/rojaws/Code/AL/StockedAttributes/test/app.json
/mnt/rojaws/Code/AL/StockedAttributes/test/src/PTEStkAttributeTestLibrary.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/test/src/PTEStkAttributeSetIdTests.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/test/src/PTEStkAttributeVariantTests.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/test/src/PTEStkAttributeDocLineTests.Codeunit.al
/mnt/rojaws/Code/AL/StockedAttributes/test/src/PTEStkAttributeMappingTests.Codeunit.al
```

## When done

All 16 tasks complete. STOP. Do not run compiler tools. Do not create additional files.

## Compile check

Before reporting any task complete:

1. `SetCurrentKey(AttributeValueID)` is still present and unchanged in both `GetAttributeSetID` and
   `GetTemplateSetID`. `grep -rn 'SetCurrentKey(AttributeID' src/` returns nothing.
2. No `trigger OnRun` exists anywhere in `src/`. The string `'London'` does not appear in `src/`.
3. `grep -rin "directdebit" src/` returns nothing.
4. Every new object ID is unique and inside `50100..50199` (main app) or `50200..50249` (test app).
5. Object IDs 50104 and 50106 are unchanged despite the renames.
6. Every `.al` file under `src/` starts with a `namespace` line, and no file gained a body rewrite.
7. Permission set entries use `= X` for objects and `tabledata … = RIMD` for data.
8. `Inherited-From Table ID` and `Inherited-From Key Value` are not assigned anywhere.
9. `"target": "Cloud"`, `"runtime": "17.0"` and `"application": "28.0.0.0"` are intact in `app.json`.
10. No base-application object is modified — every base hook is an event subscriber or an extension object.
