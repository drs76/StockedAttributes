namespace SinclairSoftScotland.StockedAttributes.Inventory.Item;

using Microsoft.Inventory.Item;

/// <summary>
/// TableExtension PTEItemVariant (ID 50101) extends Record Item Variant.
/// </summary>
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
        // A tableextension key cannot mix base-table and extension fields (AL0423):
        // since the v23 companion-table model the extension fields live in a separate
        // physical table, so an index cannot span both. Indexing the set ID alone still
        // removes the full variant scan behind every "Item No." + set-ID lookup.
        key(PTEStkAttributeSet; PTEStkAttributeSetId)
        {
        }
    }
}