namespace SinclairSoftScotland.StockedAttributes.Setup;

using Microsoft.Inventory.Item.Attribute;
using SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;

/// <summary>
/// PermissionSet PTEStkAttributeAdmin (ID 50113).
/// Full control: define stocked attributes and templates, generate variants, run the audit.
/// Includes write access to the base table "Item Var. Attr. Value Mapping" (7507), which
/// variant generation publishes the attribute values into.
/// </summary>
permissionset 50113 PTEStkAttributeAdmin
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
        tabledata "Item Var. Attr. Value Mapping" = RIMD,
        table PTEStkAttributeSetup = X,
        table PTEStkAttributeTreeNode = X,
        table PTEStkAttributeSetEntry = X,
        table PTEStkAttributeTemplateTree = X,
        table PTEStkAttributeTemplateEntry = X,
        table PTEStkAttributeDocEntryBuffer = X,
        table PTEStkAttributeTemplate = X,
        codeunit PTEStkAttributeMgmt = X,
        codeunit PTEStkAttributeDocEntryMgmt = X,
        codeunit PTEStkAttributePageSubs = X,
        codeunit PTEStkAttributeEntryPageMgmt = X,
        codeunit PTEStkAttributeSearchMgmt = X,
        codeunit PTEStkAttributeSetupSubs = X,
        codeunit PTEStkAttributeAssistSetupSubs = X,
        codeunit PTEStkAttributeAudit = X,
        page PTEStkAttributeSetup = X,
        page PTEStkAttributeSets = X,
        page PTEStkAttributeFactbox = X,
        page PTEStkAttributeTemplateSets = X,
        page PTEStkAttributeConfigurator = X,
        page PTEStkAttributeTemplate = X,
        page PTEStkAttributeTemplates = X,
        page PTEStkAttributeQuickEntry = X,
        page PTEStkAttributeSearchEntry = X,
        page PTEStkAttributeItemSearch = X,
        page PTEStkAttributeFindByValue = X,
        page PTEStkAttributeAssistedSetup = X,
        query PTEStkAttributeItemAttributes = X,
        query PTEStkAttributeOptionQry = X;
}
