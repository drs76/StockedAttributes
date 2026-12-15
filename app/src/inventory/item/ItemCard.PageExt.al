namespace SinclairSoftScotland.StockedAttributes.Inventory.Item;

using Microsoft.Inventory.Item;
using SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;

/// <summary>
/// PageExtension PTEItemCard (ID 50102) extends Page Item Card.
/// </summary>
pageextension 50102 PTEItemCard extends "Item Card"
{
    layout
    {
        addlast(content)
        {
            group(PTEStockedAttributeGrp)
            {
                Caption = 'Stocked Attribute';
                Visible = StkAttributeVisible;

                field(PTEStkAttributeTemplateCode; Rec.PTEStkAttributeTemplateCode)
                {
                    ApplicationArea = All;
                    Importance = Promoted;
                    ToolTip = 'Select the stocked attribute template to use for this item';
                }

                field(PTEStkAttributeEntryPageType; Rec.PTEStkAttributeEntryPageType)
                {
                    ToolTip = 'Default: Stocked Attribute Template, Configurator: Configurator Entry Page, Quick Entry: Quick Entry Page, None: BC Standard';
                    ApplicationArea = All;
                }
            }
        }

        // addfirst(FactBoxes)
        // {
        //     part(StockedAttributesFactBox; PTEStkAttributeFactbox)
        //     {
        //         ApplicationArea = All;
        //         SubPageLink = AttributeSetID = field(PTEStkAttributeSetId);
        //     }
        // }

        modify(ItemAttributesFactbox)
        {
            Visible = not StkAttributeVisible;
        }
    }

    actions
    {
        modify("Va&riants")
        {
            ApplicationArea = All;
            Promoted = true;
            PromotedCategory = Category4;
        }

        modify(Attributes)
        {
            Visible = not StkAttributeVisible;
        }

        addlast(processing)
        {
            action(PTERebuildAttributeMapping)
            {
                ApplicationArea = All;
                Caption = 'Rebuild Attribute Mapping';
                ToolTip = 'Refreshes the standard variant attribute values for this item from its stocked attribute sets, without regenerating the variants themselves. Use this after an upgrade, or to repair values edited directly on a variant.';
                Image = UpdateDescription;
                Visible = StkAttributeVisible;

                trigger OnAction()
                var
                    Refreshed: Integer;
                    RebuiltMsg: Label 'Attribute mapping refreshed for %1 variant(s).', Comment = '%1 = number of variants';
                    NothingToDoMsg: Label 'This item has no variants with a stocked attribute set.';
                begin
                    Refreshed := StkAttributeMgmt.RebuildVariantAttributeMapping(Rec."No.");
                    if Refreshed = 0 then
                        Message(NothingToDoMsg)
                    else
                        Message(RebuiltMsg, Refreshed);
                end;
            }
        }
    }

    trigger OnOpenPage()
    begin
        StkAttributeVisible := StkAttributeMgmt.IsEnabled();
    end;

    var
        StkAttributeMgmt: Codeunit PTEStkAttributeMgmt;
        [InDataSet]
        StkAttributeVisible: Boolean;

}