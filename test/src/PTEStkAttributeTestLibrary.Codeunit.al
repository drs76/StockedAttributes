namespace SinclairSoftScotland.StockedAttributes.Tests;

using Microsoft.Inventory.Item;
using Microsoft.Inventory.Item.Attribute;
using SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;

/// <summary>
/// Codeunit PTEStkAttributeTestLibrary (ID 50200).
/// Shared fixture for the StockedAttributes test suite: stocked item attributes, their
/// values, a template built from them, and an item carrying that template.
/// Every test codeunit initialises through here so no test runs against empty data.
/// </summary>
codeunit 50200 PTEStkAttributeTestLibrary
{
    /// <summary>
    /// CreateStockedAttribute. Creates an Item Attribute flagged as stocked.
    /// </summary>
    /// <param name="AttributeName">Text[250].</param>
    /// <returns>The new attribute's ID.</returns>
    procedure CreateStockedAttribute(AttributeName: Text[250]): Integer
    var
        ItemAttribute: Record "Item Attribute";
    begin
        ItemAttribute.Init();
        ItemAttribute.Validate(Name, AttributeName);
        ItemAttribute.Validate(Type, ItemAttribute.Type::Option);
        ItemAttribute.PTEStkAttribute := true;
        ItemAttribute.Insert(true);
        exit(ItemAttribute.ID);
    end;

    /// <summary>
    /// CreateAttributeValue. Adds one option value to an item attribute.
    /// </summary>
    /// <param name="AttributeID">Integer.</param>
    /// <param name="ValueText">Text[250].</param>
    /// <returns>The new value's ID.</returns>
    procedure CreateAttributeValue(AttributeID: Integer; ValueText: Text[250]): Integer
    var
        ItemAttributeValue: Record "Item Attribute Value";
    begin
        ItemAttributeValue.Init();
        ItemAttributeValue.Validate("Attribute ID", AttributeID);
        ItemAttributeValue.Validate(Value, ValueText);
        ItemAttributeValue.Insert(true);
        exit(ItemAttributeValue.ID);
    end;

    /// <summary>
    /// CreateTemplate. Creates an empty stocked attribute template.
    /// </summary>
    /// <param name="TemplateCode">Code[20].</param>
    procedure CreateTemplate(TemplateCode: Code[20])
    var
        Template: Record PTEStkAttributeTemplate;
    begin
        Template.Init();
        Template.Validate(TemplateCode, TemplateCode);
        Template.Validate(Description, 'Test template ' + TemplateCode);
        Template.Insert(true);
    end;

    /// <summary>
    /// AddTemplateEntry. Adds one attribute/value pair to a template's entry set.
    /// </summary>
    /// <param name="TemplateSetId">Integer.</param>
    /// <param name="AttributeID">Integer.</param>
    /// <param name="AttributeValueID">Integer.</param>
    procedure AddTemplateEntry(TemplateSetId: Integer; AttributeID: Integer; AttributeValueID: Integer)
    var
        TemplateEntry: Record PTEStkAttributeTemplateEntry;
    begin
        TemplateEntry.Init();
        TemplateEntry.TemplateID := TemplateSetId;
        TemplateEntry.AttributeID := AttributeID;
        TemplateEntry.AttributeValueID := AttributeValueID;
        TemplateEntry.Insert(true);
    end;

    /// <summary>
    /// CreateItem. Creates a minimal item, optionally carrying a stocked attribute template.
    /// </summary>
    /// <param name="ItemNo">Code[20].</param>
    /// <param name="TemplateCode">Code[20]. Blank for no template.</param>
    procedure CreateItem(ItemNo: Code[20]; TemplateCode: Code[20])
    var
        Item: Record Item;
    begin
        Item.Init();
        Item."No." := ItemNo;
        Item.Validate(Description, 'Test item ' + ItemNo);
        if TemplateCode <> '' then
            Item.Validate(PTEStkAttributeTemplateCode, TemplateCode);
        Item.Insert(true);
    end;

    /// <summary>
    /// BuildSetEntries. Fills a temporary set-entry buffer from parallel attribute and value arrays.
    /// </summary>
    /// <param name="TempSetEntry">Temporary VAR Record PTEStkAttributeSetEntry.</param>
    /// <param name="AttributeIDs">List of [Integer].</param>
    /// <param name="ValueIDs">List of [Integer].</param>
    procedure BuildSetEntries(var TempSetEntry: Record PTEStkAttributeSetEntry temporary; AttributeIDs: List of [Integer]; ValueIDs: List of [Integer])
    var
        i: Integer;
    begin
        TempSetEntry.Reset();
        TempSetEntry.DeleteAll();
        for i := 1 to AttributeIDs.Count() do begin
            TempSetEntry.Init();
            TempSetEntry.AttributeSetID := 0;
            TempSetEntry.AttributeID := AttributeIDs.Get(i);
            TempSetEntry.AttributeValueID := ValueIDs.Get(i);
            TempSetEntry.Insert();
        end;
    end;

    /// <summary>
    /// UniqueSuffix. A short suffix for building collision-free test codes.
    /// </summary>
    /// <returns>Text.</returns>
    procedure UniqueSuffix(): Text
    begin
        exit(Format(Random(999999)));
    end;
}
