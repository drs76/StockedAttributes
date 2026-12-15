namespace SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;

using Microsoft.Inventory.Item.Attribute;

/// <summary>
/// QueryPTEStkAttributeOptionQry (ID 50101).
/// </summary>
query 50101 PTEStkAttributeOptionQry
{
    QueryType = Normal;

    elements
    {
        dataitem(ItemAttributeValue; "Item Attribute Value") // options
        {
            // filter only column, not included in results.
            filter(Attribute_Value; Value)
            {
            }

            dataitem(StockedAttributeSetEntry; PTEStkAttributeSetEntry) //option set entry
            {

                DataItemLink = AttributeValueID = ItemAttributeValue.ID;
                SqlJoinType = InnerJoin;
                column(Attribute_Set_ID; AttributeSetID)
                {
                }

                // this will group the query by Option Set Id and return a count of matched entries in the set (1 entry per word in filter)
                column(AttributeIdCount)
                {
                    Method = Count;
                }
            }
        }
    }
}

