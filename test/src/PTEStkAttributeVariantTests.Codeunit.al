namespace SinclairSoftScotland.StockedAttributes.Tests;

using Microsoft.Inventory.Item;
using SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;
using System.TestLibraries.Utilities;

/// <summary>
/// Codeunit PTEStkAttributeVariantTests (ID 50202).
/// Covers template-driven variant generation: the cartesian product is complete, each
/// combination gets its own set id, and regeneration reconciles rather than duplicating.
/// The regeneration test is the one that matters most — it guards the change that removed
/// the destructive delete-then-recreate teardown.
/// </summary>
codeunit 50202 PTEStkAttributeVariantTests
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        TestLibrary: Codeunit PTEStkAttributeTestLibrary;
        Assert: Codeunit "Library Assert";

    /// <summary>
    /// A 3 x 2 template must produce exactly 6 variants, each with a distinct set id.
    /// </summary>
    [Test]
    procedure ThreeByTwoTemplateProducesSixVariants()
    var
        ItemVariant: Record "Item Variant";
        StkAttributeMgmt: Codeunit PTEStkAttributeMgmt;
        ItemNo: Code[20];
        DistinctSetIds: List of [Integer];
    begin
        // [GIVEN] An item on a template of one 3-value attribute and one 2-value attribute
        ItemNo := CreateItemOnThreeByTwoTemplate();

        // [WHEN] All possible variants are generated
        StkAttributeMgmt.CreateAllPossibleVariants(ItemNo, false);

        // [THEN] There are exactly six, with six distinct set ids
        ItemVariant.SetRange("Item No.", ItemNo);
        Assert.AreEqual(6, ItemVariant.Count(), 'Expected the 3 x 2 cartesian product to be six variants.');

        ItemVariant.FindSet();
        repeat
            Assert.AreNotEqual(0, ItemVariant.PTEStkAttributeSetId, 'A generated variant carries no attribute set id.');
            if DistinctSetIds.Contains(ItemVariant.PTEStkAttributeSetId) then
                Assert.Fail('Two variants share one attribute set id.');
            DistinctSetIds.Add(ItemVariant.PTEStkAttributeSetId);
        until ItemVariant.Next() = 0;

        Assert.AreEqual(6, DistinctSetIds.Count(), 'Expected six distinct attribute set ids.');
    end;

    /// <summary>
    /// Regenerating must reconcile onto the existing variants, not append a second set.
    /// Before the teardown change this produced twelve variants, or destroyed and rebuilt
    /// variants that carried ledger history.
    /// </summary>
    [Test]
    procedure RegeneratingDoesNotDuplicateVariants()
    var
        ItemVariant: Record "Item Variant";
        StkAttributeMgmt: Codeunit PTEStkAttributeMgmt;
        ItemNo: Code[20];
        FirstPassCodes: List of [Code[10]];
    begin
        // [GIVEN] An item whose variants have already been generated once
        ItemNo := CreateItemOnThreeByTwoTemplate();
        StkAttributeMgmt.CreateAllPossibleVariants(ItemNo, false);

        ItemVariant.SetRange("Item No.", ItemNo);
        Assert.AreEqual(6, ItemVariant.Count(), 'Fixture did not produce six variants on the first pass.');
        ItemVariant.FindSet();
        repeat
            FirstPassCodes.Add(ItemVariant.Code);
        until ItemVariant.Next() = 0;

        // [WHEN] Generation is run a second time
        StkAttributeMgmt.CreateAllPossibleVariants(ItemNo, false);

        // [THEN] Still six variants, and the original variant codes are still there
        ItemVariant.Reset();
        ItemVariant.SetRange("Item No.", ItemNo);
        Assert.AreEqual(6, ItemVariant.Count(), 'Regeneration changed the variant count.');

        ItemVariant.FindSet();
        repeat
            if not FirstPassCodes.Contains(ItemVariant.Code) then
                Assert.Fail('Regeneration replaced an existing variant instead of reusing it.');
        until ItemVariant.Next() = 0;
    end;

    /// <summary>
    /// Builds a template of one 3-value attribute and one 2-value attribute, and an item on it.
    /// </summary>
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
        TemplateCode := CopyStr('TPL' + Suffix, 1, 20);
        ItemNo := CopyStr('ITM' + Suffix, 1, 20);

        AttrA := TestLibrary.CreateStockedAttribute(CopyStr('SIZE' + Suffix, 1, 250));
        AttrB := TestLibrary.CreateStockedAttribute(CopyStr('COLOUR' + Suffix, 1, 250));

        TestLibrary.CreateTemplate(TemplateCode);
        Template.Get(TemplateCode);
        // The template's entries are keyed by TemplateSetId; any distinct id will do for a
        // test, so long as the header and the entries agree.
        TemplateSetId := Template.TemplateSetId;
        if TemplateSetId = 0 then begin
            TemplateSetId := Abs(Random(2000000)) + 1000000;
            Template.TemplateSetId := TemplateSetId;
            Template.Modify(true);
        end;

        for i := 1 to 3 do
            TestLibrary.AddTemplateEntry(TemplateSetId, AttrA, TestLibrary.CreateAttributeValue(AttrA, CopyStr('S' + Format(i) + Suffix, 1, 250)));
        for i := 1 to 2 do
            TestLibrary.AddTemplateEntry(TemplateSetId, AttrB, TestLibrary.CreateAttributeValue(AttrB, CopyStr('C' + Format(i) + Suffix, 1, 250)));

        TestLibrary.CreateItem(ItemNo, TemplateCode);
        exit(ItemNo);
    end;
}
