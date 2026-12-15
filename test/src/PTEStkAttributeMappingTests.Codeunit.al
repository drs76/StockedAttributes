namespace SinclairSoftScotland.StockedAttributes.Tests;

using Microsoft.Inventory.Item;
using Microsoft.Inventory.Item.Attribute;
using SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;
using System.TestLibraries.Utilities;

/// <summary>
/// Codeunit PTEStkAttributeMappingTests (ID 50203).
/// Covers the BC 28 feature: publishing generated variant attribute values into the base
/// table "Item Var. Attr. Value Mapping" (7507), which is what makes these variants visible
/// to BC's own variant attribute UI, the native attribute search and the Sales Order Agent.
/// </summary>
codeunit 50203 PTEStkAttributeMappingTests
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        TestLibrary: Codeunit PTEStkAttributeTestLibrary;
        Assert: Codeunit "Library Assert";

    /// <summary>
    /// Every generated variant must publish one base mapping row per attribute in its set.
    /// </summary>
    [Test]
    procedure GeneratedVariantsPublishBaseAttributeMapping()
    var
        ItemVariant: Record "Item Variant";
        ItemVarAttrValueMapping: Record "Item Var. Attr. Value Mapping";
        StkAttributeMgmt: Codeunit PTEStkAttributeMgmt;
        ItemNo: Code[20];
        VariantCount: Integer;
    begin
        // [GIVEN] An item on a 3 x 2 template
        ItemNo := CreateItemOnThreeByTwoTemplate();

        // [WHEN] Variants are generated
        StkAttributeMgmt.CreateAllPossibleVariants(ItemNo, false);

        // [THEN] Each variant has exactly two mapping rows — one per attribute
        ItemVariant.SetRange("Item No.", ItemNo);
        Assert.AreEqual(6, ItemVariant.Count(), 'Fixture did not produce six variants.');

        ItemVariant.FindSet();
        repeat
            VariantCount += 1;
            ItemVarAttrValueMapping.Reset();
            ItemVarAttrValueMapping.SetRange("Item No.", ItemNo);
            ItemVarAttrValueMapping.SetRange("Variant Code", ItemVariant.Code);
            Assert.AreEqual(2, ItemVarAttrValueMapping.Count(),
                'Variant ' + ItemVariant.Code + ' did not publish one mapping row per attribute.');
        until ItemVariant.Next() = 0;

        Assert.AreEqual(6, VariantCount, 'Did not walk every generated variant.');

        // [THEN] Twelve rows in total for the item
        ItemVarAttrValueMapping.Reset();
        ItemVarAttrValueMapping.SetRange("Item No.", ItemNo);
        Assert.AreEqual(12, ItemVarAttrValueMapping.Count(), 'Expected six variants x two attributes of mapping rows.');
    end;

    /// <summary>
    /// The published rows must carry the same attribute values the extension's own set
    /// entries hold. A mismatch means the two stores have drifted and the agent would read
    /// a different configuration from the one the variant actually represents.
    /// </summary>
    [Test]
    procedure PublishedMappingMatchesAttributeSet()
    var
        ItemVariant: Record "Item Variant";
        ItemVarAttrValueMapping: Record "Item Var. Attr. Value Mapping";
        TempSetEntry: Record PTEStkAttributeSetEntry temporary;
        StkAttributeMgmt: Codeunit PTEStkAttributeMgmt;
        ItemNo: Code[20];
        Checked: Integer;
    begin
        // [GIVEN] A generated set of variants
        ItemNo := CreateItemOnThreeByTwoTemplate();
        StkAttributeMgmt.CreateAllPossibleVariants(ItemNo, false);

        // [WHEN] Each variant's published rows are compared to its attribute set
        ItemVariant.SetRange("Item No.", ItemNo);
        ItemVariant.FindSet();
        repeat
            TempSetEntry.Reset();
            TempSetEntry.DeleteAll();
            StkAttributeMgmt.GetAttributeSet(TempSetEntry, ItemVariant.PTEStkAttributeSetId);

            TempSetEntry.Reset();
            Assert.IsTrue(TempSetEntry.FindSet(), 'Variant ' + ItemVariant.Code + ' resolved an empty attribute set.');
            repeat
                ItemVarAttrValueMapping.Reset();
                ItemVarAttrValueMapping.SetRange("Item No.", ItemNo);
                ItemVarAttrValueMapping.SetRange("Variant Code", ItemVariant.Code);
                ItemVarAttrValueMapping.SetRange("Item Attribute ID", TempSetEntry.AttributeID);
                Assert.IsTrue(ItemVarAttrValueMapping.FindFirst(),
                    'No published mapping row for attribute on variant ' + ItemVariant.Code);
                Assert.AreEqual(TempSetEntry.AttributeValueID, ItemVarAttrValueMapping."Item Attribute Value ID",
                    'Published mapping value differs from the attribute set value.');
                Checked += 1;
            until TempSetEntry.Next() = 0;
        until ItemVariant.Next() = 0;

        // [THEN] Every attribute of every variant was verified
        Assert.AreEqual(12, Checked, 'Did not verify every attribute of every variant.');
    end;

    /// <summary>
    /// The repair action must rebuild the published rows from the attribute sets after they
    /// have been removed — the recovery path when base BC or a user has cleared them.
    /// </summary>
    [Test]
    procedure RebuildRestoresDeletedMapping()
    var
        ItemVarAttrValueMapping: Record "Item Var. Attr. Value Mapping";
        StkAttributeMgmt: Codeunit PTEStkAttributeMgmt;
        ItemNo: Code[20];
        Refreshed: Integer;
    begin
        // [GIVEN] A generated set of variants with published mapping rows
        ItemNo := CreateItemOnThreeByTwoTemplate();
        StkAttributeMgmt.CreateAllPossibleVariants(ItemNo, false);

        ItemVarAttrValueMapping.SetRange("Item No.", ItemNo);
        Assert.AreEqual(12, ItemVarAttrValueMapping.Count(), 'Fixture did not publish twelve mapping rows.');

        // [WHEN] The published rows are wiped and the repair action is run
        ItemVarAttrValueMapping.DeleteAll(true);
        ItemVarAttrValueMapping.Reset();
        ItemVarAttrValueMapping.SetRange("Item No.", ItemNo);
        Assert.AreEqual(0, ItemVarAttrValueMapping.Count(), 'Mapping rows were not cleared by the fixture.');

        Refreshed := StkAttributeMgmt.RebuildVariantAttributeMapping(ItemNo);

        // [THEN] Every variant is refreshed and the rows are back
        Assert.AreEqual(6, Refreshed, 'Rebuild did not report every variant refreshed.');
        ItemVarAttrValueMapping.Reset();
        ItemVarAttrValueMapping.SetRange("Item No.", ItemNo);
        Assert.AreEqual(12, ItemVarAttrValueMapping.Count(), 'Rebuild did not restore every mapping row.');
    end;

    local procedure CreateItemOnThreeByTwoTemplate(): Code[20]
    var
        Template: Record PTEStkAttributeTemplate;
        Suffix: Text;
        TemplateCode: Code[20];
        ItemNo: Code[20];
        AttrA: Integer;
        AttrB: Integer;
        TemplateSetId: Integer;
        i: Integer;
    begin
        Suffix := TestLibrary.UniqueSuffix();
        TemplateCode := CopyStr('MTPL' + Suffix, 1, 20);
        ItemNo := CopyStr('MITM' + Suffix, 1, 20);

        AttrA := TestLibrary.CreateStockedAttribute(CopyStr('MSIZE' + Suffix, 1, 250));
        AttrB := TestLibrary.CreateStockedAttribute(CopyStr('MCOLOUR' + Suffix, 1, 250));

        TestLibrary.CreateTemplate(TemplateCode);
        Template.Get(TemplateCode);
        TemplateSetId := Template.TemplateSetId;
        if TemplateSetId = 0 then begin
            TemplateSetId := Abs(Random(2000000)) + 3000000;
            Template.TemplateSetId := TemplateSetId;
            Template.Modify(true);
        end;

        for i := 1 to 3 do
            TestLibrary.AddTemplateEntry(TemplateSetId, AttrA, TestLibrary.CreateAttributeValue(AttrA, CopyStr('MS' + Format(i) + Suffix, 1, 250)));
        for i := 1 to 2 do
            TestLibrary.AddTemplateEntry(TemplateSetId, AttrB, TestLibrary.CreateAttributeValue(AttrB, CopyStr('MC' + Format(i) + Suffix, 1, 250)));

        TestLibrary.CreateItem(ItemNo, TemplateCode);
        exit(ItemNo);
    end;
}
