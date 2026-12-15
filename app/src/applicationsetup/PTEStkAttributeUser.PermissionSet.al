namespace SinclairSoftScotland.StockedAttributes.Setup;

using Microsoft.Inventory.Item.Attribute;
using SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;

/// <summary>
/// PermissionSet PTEStkAttributeUser (ID 50114).
/// Day-to-day entry role: pick attribute values on document and journal lines.
///
/// Note the Insert and Modify rights on PTEStkAttributeTreeNode and the Insert right on
/// PTEStkAttributeSetEntry. These are NOT optional and this set is deliberately not
/// read-only: resolving a combination that has never been generated before walks the trie
/// and inserts the missing nodes, then marks the leaf InUse and materialises the set rows.
/// A read-only user would hit a permission error part-way through configuring a line —
/// a runtime failure that compiles perfectly.
/// </summary>
permissionset 50114 PTEStkAttributeUser
{
    Assignable = true;
    Caption = 'Stocked Attributes - User';

    Permissions =
        tabledata PTEStkAttributeSetup = R,
        tabledata PTEStkAttributeTreeNode = RIM,
        tabledata PTEStkAttributeSetEntry = RI,
        tabledata PTEStkAttributeTemplateTree = RIM,
        tabledata PTEStkAttributeTemplateEntry = R,
        tabledata PTEStkAttributeDocEntryBuffer = RIMD,
        tabledata PTEStkAttributeTemplate = R,
        tabledata "Item Var. Attr. Value Mapping" = R,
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
        page PTEStkAttributeSets = X,
        page PTEStkAttributeFactbox = X,
        page PTEStkAttributeConfigurator = X,
        page PTEStkAttributeQuickEntry = X,
        page PTEStkAttributeSearchEntry = X,
        page PTEStkAttributeItemSearch = X,
        page PTEStkAttributeFindByValue = X,
        query PTEStkAttributeItemAttributes = X,
        query PTEStkAttributeOptionQry = X;
}
