# StockedAttributes — Technical Wiki

## 1. Overview

| Item | Value |
|---|---|
| **Extension** | StockedAttributes |
| **Publisher** | Dave Sinclair |
| **Version** | 28.0.0.0 |
| **Target** | Cloud (SaaS) |
| **Platform / Application** | 28.0.0.0 (Business Central 2026 release wave 1) |
| **Application Runtime** | 17.0 |
| **Object ID range** | 50100..50199 (app), 50200..50249 (test app) |
| **Dependencies** | None (base application only) |
| **Namespace root** | `SinclairSoftScotland.StockedAttributes` |

### Repository layout

The repository holds two AL projects as siblings. They cannot be nested: `alc` compiles every `.al`
file beneath its `/project:` root, so a test project inside the app project would be swallowed by it.

```
app/     app.json + src/   the extension          (50100..50199)
test/    app.json + src/   the test extension     (50200..50249)
```

**Business purpose.** The extension turns Business Central Item Attributes into *stocked* attributes — attributes that define physical, stock-keeping variations of an item (size, colour, finish) rather than descriptive metadata only. It generates the cartesian product of the attribute values assigned to an item through a template, creates one Item Variant per combination, and stamps each variant with an Attribute Set ID. On document and journal lines the user then picks attribute values instead of hunting for a variant code; the extension resolves the selection back to the correct variant and writes it to the line.

Three interchangeable selection UIs are provided (Configurator, Quick Entry, Search Entry), chosen per item, per template, or globally through setup.

The prefix `PTE` is used on all objects and on fields added to standard tables.

### Relationship to base BC 28

BC 28 ships variant-level item attributes natively — table **7507 `Item Var. Attr. Value Mapping`**
(`Item No.`, `Variant Code`, `Item Attribute ID`, `Item Attribute Value ID`), page 7511
`Item Variant Attribute Editor`, and `Item Attribute Management.FindItemsByAttributes`. That storage
overlaps this extension's attribute-set tables.

What remains unique to this extension is **template-driven cartesian variant generation** and the
**document-line attribute entry UIs**. Base BC has neither.

The two stores are reconciled one way: **the extension owns the data and publishes into 7507**.
`CreateVariant` writes one mapping row per attribute, variant removal clears them, and an Item Card
action rebuilds them. This is what makes generated variants visible to BC's own variant attribute UI,
to native attribute search, and to the Sales Order Agent — which otherwise cannot see them at all,
because it reads 7507 and never reads `PTEStkAttributeSetEntry`.

A design note worth recording: the attribute-set tables are modelled on the **Dimension Set**
mechanism (`Dimension Set Entry` 480 / `Dimension Set Tree Node` 481) — the same trie, key-for-key.
Item attributes have never used that model; base BC has always stored them flat, per record. The
trie exists in base BC because a `G/L Entry` needs to point at an arbitrary value set from a *single*
field. An Item Variant is already uniquely keyed, so attribute rows hang off it directly — which is
what table 7507 does.

---

## 2. Architecture Summary

```
                       ┌───────────────────────────────────────┐
                       │   Standard BC Item Attribute framework │
                       │   "Item Attribute" / "Item Attr. Value"│
                       └───────────────┬───────────────────────┘
                                       │ PTEStkAttribute (Boolean, TableExt 50102)
                                       │ marks an attribute as "stocked"
                                       v
   ┌────────────────────┐      ┌──────────────────────────────┐
   │ PTEStkAttribute    │      │ PTEStkAttributeTemplateEntry │
   │ Template (50106)   │─────>│ (50104)  attr + value rows   │
   │ TemplateCode       │ Set  │  GetTemplateSetID()          │
   │ TemplateSetId ─────┼──────┤        │                     │
   └────────────────────┘      └────────┼─────────────────────┘
             ^                          │ set-hashing via tree
             │ Item.PTEStkAttribute     v
             │ TemplateCode      ┌──────────────────────────────┐
   ┌─────────┴──────────┐        │ PTEStkAttributeTemplateTree  │
   │ Item (TableExt     │        │ (50103) parent->child chain  │
   │ 50100)             │        └──────────────────────────────┘
   │ +TemplateCode      │
   │ +EntryPageType     │
   │ +SearchText 1/2    │
   └─────────┬──────────┘
             │  CreateAllPossibleVariants()
             v
   ┌────────────────────────────────────────────────────────────┐
   │ codeunit 50100 PTEStkAttributeMgmt                          │
   │  build combination list -> CreateVariantSet -> CreateVariant│
   └───────────┬─────────────────────────────┬──────────────────┘
               │                             │
               v                             v
   ┌──────────────────────────┐   ┌──────────────────────────────┐
   │ Item Variant (TableExt   │   │ PTEStkAttributeSetEntry      │
   │ 50101) +PTEStkAttribute  │<──┤ (50102) attr+value per set   │
   │ SetId                    │   │  GetAttributeSetID()         │
   └──────────────────────────┘   └────────────┬─────────────────┘
                                               v
                                  ┌──────────────────────────────┐
                                  │ PTEStkAttributeTreeNode      │
                                  │ (50101) parent->child chain  │
                                  │ AutoIncrement StkAttributeSetId│
                                  └──────────────────────────────┘

   ───────────────────  document / journal side  ───────────────────

   Sales/Purch/Transfer/Assembly Subform, Item Journal
        │ OnAfterValidateEvent "No." / "Item No."
        v
   ┌──────────────────────────────┐
   │ cu 50102 PTEStkAttributePage │  IsEnabled? line is Item?
   │ Subs   CheckAndRun()         │  no Variant Code? has Template?
   └───────────┬──────────────────┘
               v  RecordRef of the line
   ┌──────────────────────────────────────────────────────────────┐
   │ cu 50101 PTEStkAttributeDocEntryMgmt                          │
   │  PrepareConfigurator -> JsonObject of key/field values        │
   │  GetPageIdToRun (Item -> Template -> Setup fallback)          │
   │  RunEntryPage -> modal page -> TempDocEntryBuffer (50105)     │
   │  AddSelectionsToDocument -> update line + insert extra lines  │
   └───────────┬──────────────────────────────────────────────────┘
               v
   ┌───────────────┬───────────────┬────────────────┐
   │ 50104         │ 50107         │ 50108          │
   │ Configurator  │ Quick Entry   │ Search Entry   │
   └───────────────┴───────┬───────┴────────────────┘
                           │ shared state
                           v
                ┌──────────────────────────────┐
                │ cu 50103 PTEStkAttributeEntry│
                │ PageMgmt  captions, flow-    │
                │ filters, ValidateEntry,      │
                │ EntryPageFindVariant         │
                └──────────────────────────────┘
```

Key design point: both the *template* side and the *variant* side use the same trick as the standard BC attribute-set framework — a self-referencing tree table (`PTEStkAttributeTreeNode`, `PTEStkAttributeTemplateTree`) walked value-by-value to hash an unordered set of attribute values down to a single `Integer` set ID. That set ID is what gets stored on the Item Variant.

---

## 3. Functional Area — Stocked Attribute Definition & Templates

### Purpose
Define which standard Item Attributes count as "stocked", group the allowed attribute/value pairs into a reusable template, and assign the template to an item.

### Core Tables

| ID | Name | Description |
|---|---|---|
| 50106 | PTEStkAttributeTemplate | Template header. `TemplateCode` (PK), `Description`, `TemplateSetId` (resolved set of entries), `EntryPageType` (per-template UI override, `InitValue = Default`). |
| 50104 | PTEStkAttributeTemplateEntry | Attribute/value rows of a template. PK `TemplateID, AttributeID, AttributeValueID`. FlowFields `AttributeCode`, `AttributeValue` look up Item Attribute / Item Attribute Value. Secondary keys `key2 (AttributeValueID)` and `Key3 (AttributeID, AttributeValueID, TemplateID)`. |
| 50103 | PTEStkAttributeTemplateTree | Set-hashing tree. PK `ParentTemplateSetId, TemplateAttributeId, TemplateValueId`; `TemplateSetID` is `AutoIncrement`; `InUse` marks a set that has been materialised. |
| 50102 | PTEStkAttributeSetEntry | Attribute/value rows of a *variant's* set. PK `AttributeSetID, AttributeID`. FlowFields `AttributeCode`, `AttributeValue`. Keys `key2 (AttributeValueID)`, `Key3 (AttributeID, AttributeValueID, AttributeSetID)`. |
| 50101 | PTEStkAttributeTreeNode | Set-hashing tree for variant sets. PK `ParentAttributeSetId, AttributeValueId`; `StkAttributeSetId` is `AutoIncrement`; `InUse` flag. |

### Table Extensions

| ID | Extends | Fields added |
|---|---|---|
| 50100 | Item | `50100 PTEStkAttributeTemplateCode` (Code[20], relates to template), `50101 PTEStkAttributeEntryPageType` (enum, `InitValue = Default`), `50102 PTEStkAttributeSearchText` (Text[2048]), `50103 PTEStkAttributeSearchText2` (Text[2048]). Extra key `Search` on both search-text fields. |
| 50101 | Item Variant | `50100 PTEStkAttributeSetId` (Integer) — links the variant to its attribute set. |
| 50102 | Item Attribute | `50100 PTEStkAttribute` (Boolean) — flags the attribute as stocked; used as a `TableRelation` filter on both entry tables. |

### Codeunits

**codeunit 50100 `PTEStkAttributeMgmt`** — the core engine.

| Procedure | Scope | Behaviour |
|---|---|---|
| `RunAssistedSetup(Notification)` | public | Opens page 50111 from a notification. |
| `IsEnabled()` | public | Reads `PTEStkAttributeSetup`; returns `false` if no setup record exists. Master on/off switch used by the page subscribers. |
| `CreateAllPossibleVariants(ItemNo; ShowVariants)` | public | `TestField` on the template code, deletes existing variants, builds the combination list, creates one variant per combination behind a `Dialog` progress window, refreshes item search terms, then optionally `Commit()` and shows the Item Variants page. |
| `BuildCombinedAttributesList` | local | Reads the template entries ordered by attribute, and every time `AttributeID` changes calls `CombineLists` to cross-multiply the accumulated per-attribute list into the running combination list. Entries are encoded as `attrID<sep>valueID` with separator char 177. |
| `CombineLists` / `CodeCombine` | local | Cartesian product of two `List of [Text]`. |
| `CreateVariantSet` | local | Decodes a combination string back into temporary `PTEStkAttributeSetEntry` rows, validating each `AttributeID`/`ValueID` against `Item Attribute` and `Item Attribute Value`. |
| `CreateVariant` | local | Resolves the set ID, looks for an existing variant with that set ID on the item, inserts one with the next code if absent, then validates `Description` (item description + set ID) and `PTEStkAttributeSetId`. |
| `GetNextVariantCode` | local | `FindLast` on the item's variants, `IncStr`; seed value `VAR1000000`. |
| `RemoveCurrentVariants` | local | Loops all variants of the item, `Delete(true)` each; returns `false` if any delete failed (blocked by ledger entries etc.). |
| `CheckUpdateItemSearchTerms` | public | Appends item description, description 2 and every template attribute value into `PTEStkAttributeSearchText`. |
| `ModifySearchTerms` | local | Skips values already present, strips `()|&*><"%`, appends if the result fits in the field. |
| `GetAttributeSetID` / `GetAttributeTemplateSetID` | public | Thin wrappers over the table-level `GetAttributeSetID` / `GetTemplateSetID`. |
| `GetAttributeSet` / `GetAttributeTemplateSet` | public | Copy the persisted set/template rows into a temporary record. |
| `GetVariantFullDescription(Item; SetID)` | public | Builds `Item Description; Attr: Value; Attr: Value…` from the set entries via `CalcFields`. Used to stamp the document line description. |
| `EditStockedAttributeTemplate` | public | Filters template entries in FilterGroup 2 by `TemplateSetId` and runs page 50103 modally. |
| `ShowVariantAttributes(SetID)` | public | Filters set entries in FilterGroup 2 and runs page 50101 modally. |
| `CopyAttributesToTemplate` | public | `FilterPageBuilder` over `Item Attribute` (field `ID`), then `TransferAttributesToTemplate`. |
| `TransferAttributesToTemplate` | local | Runs query 50100 `PTEStkAttributeItemAttributes` filtered on the chosen IDs and inserts any attribute/value pair not already in the temporary template entry set. |

**Set-ID resolution (table-level procedures).**
`PTEStkAttributeSetEntry.GetAttributeSetID` and `PTEStkAttributeTemplateEntry.GetTemplateSetID` share one algorithm:

1. Copy the caller's record state so filters can be restored at the end.
2. `SetCurrentKey(AttributeValueID)`, filter out zero attribute and value IDs.
3. Walk the entries; for each one, try to `Get` the tree node keyed by the *running* set ID plus the current value. First miss flips `Found := false` and takes a `LockTable()`.
4. Once in insert mode, chain a new tree node per remaining value (`ParentSetId` = previous set ID, `AutoIncrement` allocates the new one).
5. If the final node is not `InUse`, mark it `InUse` and materialise the set rows (`InsertAttributeSetEntries` / `InsertTemplateSetEntries`) under the new set ID.
6. Restore the caller's filters, return the leaf set ID.

Note a behavioural asymmetry between the two implementations: in `GetAttributeSetID` the re-read after insert is guarded by `if StkAttributeTreeNode.Insert(true) then`, while `GetTemplateSetID` uses `if not StkAttributeTemplateTree.Insert(true) then`. Also `GetAttributeSetID` uses `Modify(true)` on the `InUse` flag where the template version uses `Modify()`.

### Pages
Template maintenance is done through page 50106 `PTEStkAttributeTemplates` (list), page 50105 `PTEStkAttributeTemplate` (card) and page 50103 `PTEStkAttributeTemplateSets` (entry lines, opened modally from `EditStockedAttributeTemplate`). Variant attribute sets are shown by page 50101 `PTEStkAttributeSets` and the factbox page 50102 `PTEStkAttributeFactbox`.

---

## 4. Functional Area — Document & Journal Line Entry

### Purpose
When a user types an item number on a sales, purchase, transfer, assembly or item-journal line, and that item is attribute-driven, pop the attribute selection UI, resolve the chosen combination to a variant, write it back to the line, and add extra lines for any additional combinations chosen.

### Core Tables

| ID | Name | Description |
|---|---|---|
| 50105 | PTEStkAttributeDocEntryBuffer | Temporary transfer buffer between the trigger and the entry page. `EntryNo` (AutoIncrement PK), `Item No.`, `Variant Code`, `Description` (FlowField lookup on Item), `Quantity`, `UnitofMeasureCode` (relates to Item Unit of Measure for the item), `LocationCode`, `Attribute Filter 1..20` (Integer, one slot per displayed attribute column), `Template Filter`, `PageSelections` (Text[2048]), `AttributeSetId`. `Extensible = true`. |

### Codeunits

**codeunit 50102 `PTEStkAttributePageSubs`** — 11 page subscribers, all identical in shape:

| Subscribed page | Field | Line record |
|---|---|---|
| Sales Quote Subform | `No.` | Sales Line |
| Sales Order Subform | `No.` | Sales Line |
| Sales Invoice Subform | `No.` | Sales Line |
| Sales Cr. Memo Subform | `No.` | Sales Line |
| Purchase Quote Subform | `No.` | Purchase Line |
| Purchase Order Subform | `No.` | Purchase Line |
| Purch. Invoice Subform | `No.` | Purchase Line |
| Purch. Cr. Memo Subform | `No.` | Purchase Line |
| Assembly Order Subform | `No.` | Assembly Line |
| Transfer Order Subform | `Item No.` | Transfer Line |
| Item Journal | `Item No.` | Item Journal Line |

Each handler calls `CheckAndRun(Rec.RecordId())` and, on `true`, re-reads the line with `Rec.Find('=')` so the UI shows the values written by the configurator.

`CheckAndRun` gates on `StkAttributeMgmt.IsEnabled()`, then `RecRef.Get(SourceRecordId)` and a per-table `TestLine` call. `TestLine` requires: line type is `Item`, item no. not blank, **variant code still blank** (so re-validating a line that already has a variant does not re-open the dialog), and the item carries a `PTEStkAttributeTemplateCode`. Passing all four, it hands the `RecordRef` to `LaunchStockedAttributeConfigurator`.

**codeunit 50101 `PTEStkAttributeDocEntryMgmt`** — the RecordRef-generic document driver. It never references `Sales Line` or `Purchase Line` by type; it works through field *names* resolved to numbers at runtime.

| Procedure | Behaviour |
|---|---|
| `LaunchStockedAttributeConfigurator(RecordRef)` | `InitFields` → `PrepareConfigurator` → `GetPageIdToRun` → `RunAttributeVariantEntry` → `AddSelectionsToDocument`. |
| `InitFields` | Loads two parallel field-name arrays: document lines use `Document Type / Document No. / Line No. / No.|Item No. / Unit of Measure Code / Location Code`; `Item Journal Line` uses `Journal Template Name / Journal Batch Name / …`. Key names for the two-part document key are stored separately. |
| `PrepareConfigurator` | For each of the six field names, resolves the field number and copies the current value into a `JsonObject`. Option fields are stored as their integer ordinal. |
| `GetPageIdToRun` | Three-level fallback: `Item.PTEStkAttributeEntryPageType`, else the template's `EntryPageType`, else `PTEStkAttributeSetup.EntryPageType`. Maps the enum ordinal to the real page ID (50104 / 50107 / 50108). Returns `false` — suppressing the whole flow — when the resolved page is `None`/0. Errors with *"Mising Item Parameter"* if the item-number parameter is absent. |
| `RunAttributeVariantEntry` | `Commit()` before opening the modal page, then filters the temporary buffer to the item in FilterGroup 2 and dispatches to the right `Run…` helper. |
| `RunConfigurator` / `RunQuickEntry` / `RunSearchEntry` | `SetTableView` + `SetLineDefaults(Location, UOM)`, `RunModal()`, abort if `SaveSelections()` is false, else `GetRecords` into the buffer. |
| `AddSelectionsToDocument` | On the *first* buffer row, re-finds the source line and writes Variant Code, Quantity, UoM, Location and the composed Description, then `Modify()`. For every further row, `AddLine` inserts a new line and the same five fields are written. |
| `UpdateRecordRef` | `Validate`s the field, except for `Description`, which is assigned directly with `CopyStr` truncation and skipped when blank. |
| `AddLine` | Copies the source RecordRef, filters it on the two key fields, `FindLast` to get the highest `Line No.`, adds 10000 (or seeds 10000), then `InsertNewLine`. |
| `InsertNewLine` | `Init()`, then for journal lines defers to `SetupNewLine` on `Item Journal Line`; for documents fills key 1 (validated as Integer for Document Type, assigned as text otherwise) and key 2, sets `Line No.`, sets `Type` to ordinal `2` for Sales/Purchase lines, validates the item number, `Insert(true)`. |
| `GetFieldNumber(TableNo; FieldName)` | Looks the field up in the virtual `Field` table with an exact-match filter `@FieldName`. Called repeatedly. |

**codeunit 50103 `PTEStkAttributeEntryPageMgmt`** — shared state and logic for the three entry pages.

| Procedure | Behaviour |
|---|---|
| `SetupPage` | Walks the temporary template entries, and for each *distinct* `AttributeID` (max 20, the length of `Captions`) registers a column: increments `AttributeCount`, records the attribute ID in the `Attributes` dictionary, sets the matching `Attribute Filter n` on the buffer, and stores the attribute name as the column caption. Handles the trailing entry after the loop. |
| `SetupPageParts` | Per-column registration. Calls `SetFlowFilters` twice for the same column — the second call is redundant. |
| `SetFlowFilters` | 20-branch `case` mapping column number to `Attribute Filter 1..20`. |
| `GetCaptions` / `GetAttributes` / `GetAttributeCount` | Accessors for the page. |
| `SetTempAttributeEntry` / `Set-`/`GetStockedAttributeDocEntryBuffer` | `Copy(…, true)` in and out of the codeunit's shared temporary records. |
| `ValidateEntry(ColumnNo; …)` | Accepts either a numeric value ID or a typed value name; on a non-numeric entry, looks up `Item Attribute Value` by attribute + value text. Clears the cell if the pair cannot be resolved, otherwise stores the ID in `ValueIDs` and echoes the canonical value text back to the control. |
| `EntryPageFindVariant` | Builds a temporary `PTEStkAttributeSetEntry` from the non-zero `ValueIDs`, resolves it via `GetAttributeSetID`, then finds the `Item Variant` for that item and set ID. Writes `Variant Code` and `AttributeSetId` into the buffer, or raises *"Cannot locate a matching configuration"*. |

### Pages
- **50104 `PTEStkAttributeConfigurator`** — cascading configurator; on open it reads the item and its template.
- **50107 `PTEStkAttributeQuickEntry`** — grid entry across up to 20 attribute columns; resolves each cell through `ValidateEntry`.
- **50108 `PTEStkAttributeSearchEntry`** — free-text search entry backed by a `Dictionary` of buffer entry no. → search text.
- **50109 `PTEStkAttributeItemSearch`** — item finder with `Item Category` and `Vendor` lookups.
- **50110 `PTEStkAttributeFindByValue`** — find items/variants by attribute value.

All three entry pages expose the same contract to `PTEStkAttributeDocEntryMgmt`: `SetTableView`, `SetLineDefaults`, `SaveSelections`, `GetRecords`.

---

## 5. Functional Area — Generic Record Search

### Purpose
Free-text search across every Text and Code field of an arbitrary table, OR-combined, used by the Search Entry / Item Search UIs.

### Codeunits

**codeunit 50104 `SearchManagement`** — note this object breaks the `PTE` prefix convention used everywhere else.

| Procedure | Behaviour |
|---|---|
| `OnRun` | A demonstration/harness trigger, not a job-queue worker. Hard-codes the search term `'London'` and runs the search over Customer, Vendor, Ship-to Address, Order Address and Item (the last restricted to `Search Description`), calling `Page.Run(0, …)` after each. |
| `PerformSearch(Variant; Text; var List of [Integer]; var RecordRef)` | Public entry point. Accepts a Record or RecordRef, defaults the field list to all Normal, non-obsolete Text/Code fields via `GetFieldIdsFilter`, switches to `FilterGroup(-1)` so filters OR together, applies the prepared filter to each field, then marks the matches. |
| `MarkRecords` | `FindSet` + `Mark(true)` on every hit, then `MarkedOnly(true)`. |
| `PrepareFilterString` | Splits the search string on spaces and OR-joins each word. |
| `BuildFilter` | Appends `@*word*` (case-insensitive contains) joined with `|`. |
| `GetFieldIdsFilter(TableNo)` | Reads the virtual `Field` table filtered to `Type` Text or Code, `ObsoleteState::No`, `Class::Normal`. |

The `Attribute Filter n` fields on the buffer table plus the item `Search` key (`PTEStkAttributeSearchText, PTEStkAttributeSearchText2`) are the persisted side of this search story: `CheckUpdateItemSearchTerms` denormalises attribute values onto the item so a single filtered read can find items by attribute text.

---

## 6. Functional Area — Setup & Onboarding

### Purpose
Register the extension in the BC setup experience and hold the global switches.

### Core Tables

| ID | Name | Description |
|---|---|---|
| 50100 | PTEStkAttributeSetup | Singleton. `PrimaryKey` (Code[10], PK), `Enabled` (Boolean — master switch read by `IsEnabled`), `EntryPageType` (enum, `InitValue = None`; `OnValidate` errors with *"Cannot select default for the default"* if set to `Default`). |

### Codeunits

| ID | Name | Behaviour |
|---|---|---|
| 50106 | `StkAttributeAssistedSetupSubs` | Subscribes `Guided Experience :: OnRegisterAssistedSetup`. Exits early if already registered, then `InsertAssistedSetup` for page 50111 in the `ReadyForBusiness` group at priority 10000, and adds a description translation for the default application language (temporarily switching `GlobalLanguage` and restoring it). Also breaks the `PTE` prefix convention. |
| 50105 | `PTEStkAttributeSetupSubs` | Subscribes `Guided Experience :: OnRegisterManualSetup`. Registers page 50100 under `Manual Setup Category::Finance`, priority 1000, keywords `'Stocked Attributes, Dave'`. Both the codeunit's XML summary and the internal procedure name (`AddDirectDebitManualSetup`) are copy-paste leftovers from a Direct Debit extension. |

### Pages
- **50100 `PTEStkAttributeSetup`** — the setup card, reached from Manual Setup.
- **50111 `PTEStkAttributeAssistedSetup`** — the onboarding wizard, reached from Assisted Setup or from `RunAssistedSetup`.
- **50105 `PTEStkAttributesSORole`** — page extension surfacing the feature on the *SO Processor Activities* role centre.

---

## 7. End-to-End Business Process Flows

### Flow A — Define a template and generate variants

```
 1. Item Attributes page (PageExt 50101)
      user ticks PTEStkAttribute on the attributes that
      represent stock-keeping variation
                    │
                    v
 2. Stocked Attribute Templates (page 50106) -> New
      set TemplateCode, Description, optional EntryPageType
                    │
                    v
 3. Template card (page 50105) -> Attributes
      PTEStkAttributeMgmt.EditStockedAttributeTemplate
      opens page 50103 filtered on TemplateSetId
                    │
                    v
 4. Add rows, or "Copy Attributes" ->
      CopyAttributesToTemplate -> FilterPageBuilder over
      Item Attribute -> query 50100 -> temp template entries
                    │
                    v
 5. On save: GetTemplateSetID walks PTEStkAttributeTemplateTree
      value by value, allocates a TemplateSetId, marks InUse,
      materialises the rows under that ID
                    │
                    v
 6. Item Card (PageExt 50102): set
      PTEStkAttributeTemplateCode (+ optional EntryPageType)
                    │
                    v
 7. Action -> Create Variants
      PTEStkAttributeMgmt.CreateAllPossibleVariants(ItemNo, true)
        7a. TestField(PTEStkAttributeTemplateCode)
        7b. RemoveCurrentVariants  -> Delete(true) each existing
            variant; warn if any could not be deleted
        7c. BuildCombinedAttributesList -> cartesian product
            of per-attribute value lists (separator char 177)
        7d. per combination:  CreateVariantSet (temp set entries)
                              -> GetAttributeSetID (tree walk)
                              -> CreateVariant (insert/reuse
                                 Item Variant, stamp SetId,
                                 Description = "Item Desc <SetID>")
        7e. CheckUpdateItemSearchTerms -> append descriptions and
            every attribute value to Item search text fields
        7f. Commit(); show Item Variants page
```

### Flow B — Enter a document line by attributes

```
 1. User types an item number on a Sales Order line
                    │  OnAfterValidateEvent('No.')
                    v
 2. cu 50102 CheckAndRun
      IsEnabled?  ──no──> exit, nothing happens
      TestLine:   Type=Item? No.<>''? Variant Code=''?
                  Item.PTEStkAttributeTemplateCode<>''?
      any fail    ──────> exit
                    │ pass
                    v
 3. cu 50101 LaunchStockedAttributeConfigurator(RecRef)
      InitFields          (document vs journal field names)
      PrepareConfigurator (6 field values -> JsonObject)
                    │
                    v
 4. GetPageIdToRun
      Item.EntryPageType  ─Default─> Template.EntryPageType
                                     ─Default─> Setup.EntryPageType
      resolved None/0 ────> exit false, no dialog
                    │
                    v
 5. Commit();  buffer filtered to the item in FilterGroup 2
      RunModal one of:
        50104 Configurator | 50107 Quick Entry | 50108 Search Entry
                    │
                    v
 6. Inside the page (cu 50103)
      SetupPage    -> up to 20 attribute columns + captions
      ValidateEntry-> resolve typed text or ID to an
                      Item Attribute Value
      EntryPageFindVariant
                   -> temp set entries -> GetAttributeSetID
                   -> Item Variant where Item No. + SetId
                   -> Variant Code into the buffer
                      (else "Cannot locate a matching
                       configuration")
                    │
      SaveSelections false ──> whole flow aborts, line untouched
                    │ true
                    v
 7. AddSelectionsToDocument
      first buffer row  -> SourceRecordRef.Find('=')
                           write Variant Code, Quantity, UoM,
                           Location, Description
                           (GetVariantFullDescription)
                           Modify()
      each further row  -> AddLine: filter on the 2 key fields,
                           FindLast, Line No. += 10000,
                           InsertNewLine (Type=Item, validate
                           item no.), Insert(true), then write
                           the same 5 fields, Modify(true)
                    │
                    v
 8. Back in the subscriber: Rec.Find('=') refreshes the subform
```

### Flow C — Find an item by attribute text

```
 1. Search Entry (50108) / Item Search (50109) / Find By Value (50110)
                    │
                    v
 2. cu 50104 PerformSearch(RecordToSearch, SearchFor, FieldIdList, Result)
      empty FieldIdList -> GetFieldIdsFilter: all Normal,
      non-obsolete Text/Code fields of the table
                    │
                    v
 3. FilterGroup(-1)  -> filters across fields OR together
      PrepareFilterString: "red 42" -> "@*red*|@*42*"
      applied to every field in the list
                    │
                    v
 4. MarkRecords: FindSet + Mark(true) per row, MarkedOnly(true)
                    │
                    v
 5. RecordRef returned to the caller, SetTable back to the
      concrete record, page shows the marked subset
```

---

## 8. Job Queue Entries

| Job | Codeunit | Recommended Frequency | Description |
|---|---|---|---|
| — | — | — | **None.** |

The extension ships no job-queue-ready codeunit. The single `trigger OnRun()` in the extension — codeunit 50104 `SearchManagement` — is not a batch worker: it hard-codes the search term `'London'` and calls `Page.Run` five times, so it requires a UI session and would fail or hang under a job queue. It should be read as developer scaffolding, and it is the only reason the `trigger OnRun` grep returns a hit.

All processing in this extension is interactive and user-triggered: variant generation from the Item Card, and attribute entry from a document or journal line.

---

## 9. Configuration & Setup

### Setup table

**Table 50100 `PTEStkAttributeSetup`** (singleton, surfaced by page 50100, registered in Manual Setup under *Finance*):

| Field | Type | Purpose |
|---|---|---|
| `PrimaryKey` | Code[10] | Singleton key. |
| `Enabled` | Boolean | Master switch. `PTEStkAttributeMgmt.IsEnabled()` returns `false` when the record is missing *or* the flag is off, and every document/journal subscriber exits immediately. This is the kill switch. |
| `EntryPageType` | Enum 50100 | Tenant-wide default entry UI. `InitValue = None`; setting it to `Default` is blocked by `OnValidate` ("Cannot select default for the default"). |

### Entry-page resolution

`PTEStkAttributeEntryPageType` (enum 50100, `Extensible = true`) has values `0 None`, `1 Default`, `2 Configurator`, `3 Quick Entry`, `4 Search Entry`. It appears in three places, resolved most-specific-first by `GetPageIdToRun`:

| Level | Field | InitValue | Meaning |
|---|---|---|---|
| Item | `Item.PTEStkAttributeEntryPageType` | `Default` | `Default` → fall through to template. `None` → no dialog for this item. Anything else wins. |
| Template | `PTEStkAttributeTemplate.EntryPageType` | `Default` | `Default` → fall through to setup. |
| Tenant | `PTEStkAttributeSetup.EntryPageType` | `None` | Final fallback. If left at `None`, **no entry page ever opens**, regardless of the `Enabled` flag. |

Consequence for a new install: ticking `Enabled` alone is not enough — the setup `EntryPageType` must also be moved off `None`, or overridden per item/template.

### Per-item configuration

| Field | Where | Purpose |
|---|---|---|
| `PTEStkAttributeTemplateCode` | Item Card (PageExt 50102) | Required; drives the whole feature for that item. `TestField`ed by `CreateAllPossibleVariants`, and its emptiness is the last gate in `TestLine`. |
| `PTEStkAttributeEntryPageType` | Item Card | Per-item UI override. |
| `PTEStkAttributeSearchText` / `…SearchText2` | Item (maintained by code) | Denormalised search terms; a `Search` key covers both. Populated by `CheckUpdateItemSearchTerms`; `ModifySearchTerms` strips `()|&*><"%` and errors with *"We need another PTEStkAttributeSearchText field!"* when the text no longer fits. |
| `PTEStkAttribute` | Item Attribute (PageExt 50100 / TableExt 50102) | Marks an attribute as stocked. Both entry tables filter their `TableRelation` on `PTEStkAttribute = const(true)`, so an attribute not ticked here cannot be added to a template. |

### Onboarding

- **Assisted Setup** — "Stocked Attributes Setup", group *Ready For Business*, priority 10000 → page 50111.
- **Manual Setup** — "Stocked Attributes Setup", category *Finance*, priority 1000, keywords `Stocked Attributes, Dave` → page 50100.
- **Role Centre** — PageExt 50105 adds the feature to *SO Processor Activities*.

### Permissions

Two permission sets ship with the extension: `PTEStkAttributeAdmin` (50113) and
`PTEStkAttributeUser` (50114). See the Permission Sets table in the object inventory for the
rationale behind the user set's insert rights — it is not, and must not become, read-only.

---

## 10. Web API / OData Pages

**None.**

No page in the extension carries `PageType = API`, no `APIPublisher` / `APIGroup` / `APIVersion` properties are declared, and no `EntityName`/`EntitySetName` are set. There are no web services registered by code, and the FACTS PACK grep for HTTP/Dataverse calls returned zero hits — the extension makes no outbound calls either.

The two queries (50100, 50101) are internal helpers consumed from AL, not published as OData endpoints.

Integration with the extension is therefore only possible through the standard Item, Item Variant, Item Attribute and Item Attribute Value APIs, plus the extension's own fields on those tables where they have been exposed.

---

## 11. Object Inventory

### Tables

| ID | Name | Purpose |
|---|---|---|
| 50100 | PTEStkAttributeSetup | Singleton setup — `Enabled` master switch, tenant default entry page type. |
| 50101 | PTEStkAttributeTreeNode | Set-hashing tree for variant attribute sets; `AutoIncrement` allocates `StkAttributeSetId`. |
| 50102 | PTEStkAttributeSetEntry | Attribute/value rows belonging to a variant's attribute set; hosts `GetAttributeSetID`. |
| 50103 | PTEStkAttributeTemplateTree | Set-hashing tree for template sets; `AutoIncrement` allocates `TemplateSetID`. |
| 50104 | PTEStkAttributeTemplateEntry | Attribute/value rows of a template; hosts `GetTemplateSetID`. |
| 50105 | PTEStkAttributeDocEntryBuffer | Temporary buffer passed to the entry pages; 20 attribute filter slots, quantity, UoM, location, resolved variant. |
| 50106 | PTEStkAttributeTemplate | Template header — code, description, resolved `TemplateSetId`, entry page type. |

### Table Extensions

| ID | Name | Extends | Purpose |
|---|---|---|---|
| 50100 | PTEItem | Item | Template code, entry page type, two search-text fields + `Search` key. |
| 50101 | PTEItemVariant | Item Variant | `PTEStkAttributeSetId` linking the variant to its attribute set. |
| 50102 | PTEItemAttribute | Item Attribute | `PTEStkAttribute` boolean marking an attribute as stocked. |

### Codeunits

| ID | Name | Purpose |
|---|---|---|
| 50100 | PTEStkAttributeMgmt | Core engine — variant generation, set-ID resolution wrappers, search-term maintenance, description composition. |
| 50101 | PTEStkAttributeDocEntryMgmt | RecordRef-generic document/journal driver — parameter marshalling, entry-page dispatch, write-back and extra-line insertion. |
| 50102 | PTEStkAttributePageSubs | 11 subform `OnAfterValidateEvent` subscribers plus the `CheckAndRun`/`TestLine` gate. |
| 50103 | PTEStkAttributeEntryPageMgmt | Shared state for the three entry pages — columns, captions, flow filters, cell validation, variant lookup. |
| 50104 | PTEStkAttributeSearchMgmt | Generic multi-field OR text search over any table. The hard-coded demo `OnRun` was removed, so the codeunit can no longer be scheduled as a job queue entry. |
| 50105 | PTEStkAttributeSetupSubs | Registers the Manual Setup entry. |
| 50106 | PTEStkAttributeAssistSetupSubs | Registers the Assisted Setup entry and its translation. |
| 50112 | PTEStkAttributeAudit | Read-only diagnostic: reports attribute sets covering an identical value combination under more than one set id. No `OnRun`, so it cannot be scheduled. |

### Pages

| ID | Name | Purpose |
|---|---|---|
| 50100 | PTEStkAttributeSetup | Setup card (Manual Setup target). |
| 50101 | PTEStkAttributeSets | Attribute set entries for a variant (modal, from `ShowVariantAttributes`). |
| 50102 | PTEStkAttributeFactbox | Factbox showing the attributes of the selected record. |
| 50103 | PTEStkAttributeTemplateSets | Template entry lines (modal, from `EditStockedAttributeTemplate`). |
| 50104 | PTEStkAttributeConfigurator | Entry UI — cascading configurator. |
| 50105 | PTEStkAttributeTemplate | Template card. |
| 50106 | PTEStkAttributeTemplates | Template list. |
| 50107 | PTEStkAttributeQuickEntry | Entry UI — grid quick entry across attribute columns. |
| 50108 | PTEStkAttributeSearchEntry | Entry UI — free-text search entry. |
| 50109 | PTEStkAttributeItemSearch | Item finder with category/vendor lookups. |
| 50110 | PTEStkAttributeFindByValue | Find items or variants by attribute value. |
| 50111 | PTEStkAttributeAssistedSetup | Onboarding wizard (Assisted Setup target). |

### Page Extensions

| ID | Name | Extends | Purpose |
|---|---|---|---|
| 50100 | PTEItemAttribute | Item Attribute | Expose the `PTEStkAttribute` flag. |
| 50101 | PTEStkItemAttributes | Item Attributes | Stocked-attribute handling on the item's attribute list. |
| 50102 | PTEItemCard | Item Card | Template code, entry page type, variant-generation action. |
| 50103 | PTEItemVariants | Item Variants | Attribute set display/maintenance per variant. |
| 50104 | PTEItemList | Item List | Attribute search/navigation from the item list. |
| 50105 | PTEStkAttributesSORole | SO Processor Activities | Role centre surfacing. |

### Queries

| ID | Name | Purpose |
|---|---|---|
| 50100 | PTEStkAttributeItemAttributes | Item attribute + value pairs; drives `TransferAttributesToTemplate`. |
| 50101 | PTEStkAttributeOptionQry | Attribute option values for the entry pages. |

### Enums

| ID | Name | Purpose |
|---|---|---|
| 50100 | PTEStkAttributeEntryPageType | `None`/`Default`/`Configurator`/`Quick Entry`/`Search Entry`; `Extensible = true`. Used on Setup, Template and Item. |

### Permission Sets

| ID | Name | Purpose |
|---|---|---|
| 50113 | PTEStkAttributeAdmin | Full control, plus `RIMD` on base table 7507 `Item Var. Attr. Value Mapping`, which variant generation writes into. |
| 50114 | PTEStkAttributeUser | Day-to-day entry. Deliberately **not** read-only: resolving a never-before-generated combination inserts trie nodes and materialises set rows, so this set grants `RIM` on `PTEStkAttributeTreeNode` and `RI` on `PTEStkAttributeSetEntry`. A read-only user would fail part-way through configuring a document line. |

### Test extension (`test/`, 50200..50249)

| ID | Name | Covers |
|---|---|---|
| 50200 | PTEStkAttributeTestLibrary | Shared fixture — stocked attributes, values, template, item. |
| 50201 | PTEStkAttributeSetIdTests | Set-id determinism: same combination resolves identically, entry order is irrelevant, different combinations do not collide, and the cached walk agrees with the uncached one. |
| 50202 | PTEStkAttributeVariantTests | A 3 x 2 template yields exactly six variants with six distinct set ids; regeneration reconciles rather than duplicating. |
| 50203 | PTEStkAttributeMappingTests | The 7507 write-through: one row per attribute per variant, values matching the attribute set, and the rebuild action restoring deleted rows. |

Dependencies: `Library Assert`, `Any`, `Test Runner`, and StockedAttributes itself.

### Reports and XMLPorts

| Type | Count |
|---|---|
| Report | None |
| XMLPort | None |