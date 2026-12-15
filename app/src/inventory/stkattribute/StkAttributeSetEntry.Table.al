namespace SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;

using Microsoft.Inventory.Item.Attribute;

/// <summary>
/// TablePTEStkAttributeSetEntry (ID 50102).
/// </summary>
table 50102 PTEStkAttributeSetEntry
{
    Caption = 'Stocked Attribute Set Entry';
    DataClassification = CustomerContent;

    fields
    {
        field(1; AttributeSetID; Integer)
        {
            Caption = 'Attribute Set ID';
            DataClassification = CustomerContent;
        }
        field(2; AttributeID; Integer)
        {
            Caption = 'Attribute ID';
            DataClassification = CustomerContent;
            TableRelation = "Item Attribute".ID where(PTEStkAttribute = Const(true));
        }

        field(3; AttributeValueID; Integer)
        {
            Caption = 'Attribute Value ID';
            DataClassification = CustomerContent;
            TableRelation = "Item Attribute Value".ID where("Attribute ID" = Field(AttributeID));
        }
        field(4; AttributeCode; Text[250])
        {
            Caption = 'Attribute';
            FieldClass = FlowField;
            CalcFormula = lookup("Item Attribute".Name where(ID = field(AttributeID)));
            Editable = false;
        }
        field(5; AttributeValue; Text[250])
        {
            Caption = 'Attribute Value';
            FieldClass = FlowField;
            CalcFormula = lookup("Item Attribute Value".Value where(ID = field(AttributeValueID), "Attribute ID" = field(AttributeID)));
            Editable = false;
        }
    }
    keys
    {
        key(PK; AttributeSetID, AttributeID)
        {
            Clustered = true;
        }
        key(key2; AttributeValueID) { }
        key(Key3; AttributeID, AttributeValueID, AttributeSetID) { }
    }

    /// <summary>
    /// GetAttributeSetID.
    /// </summary>
    /// <param name="StkAttributeSetEntry">VAR Record PTEStkAttributeSetEntry.</param>
    /// <returns>Return value of type Integer.</returns>
    procedure GetAttributeSetID(var StkAttributeSetEntry: Record PTEStkAttributeSetEntry): Integer;
    var
        NodeCache: Dictionary of [Text, Integer];
    begin
        // No caller-supplied cache: use a throw-away one so the walk is identical.
        exit(GetAttributeSetIDCached(StkAttributeSetEntry, NodeCache));
    end;

    /// <summary>
    /// GetAttributeSetIDCached. As GetAttributeSetID, but consults a caller-owned cache of
    /// resolved trie nodes so a bulk run does not re-read the shared prefixes of every
    /// combination. A (parent set id, attribute value id) pair maps to an immutable child
    /// set id once the node exists, so caching it is safe for the lifetime of the caller.
    /// </summary>
    /// <param name="StkAttributeSetEntry">VAR Record PTEStkAttributeSetEntry.</param>
    /// <param name="NodeCache">VAR Dictionary of [Text, Integer]. Keyed ParentSetId + '|' + AttributeValueID.</param>
    /// <returns>Return value of type Integer.</returns>
    procedure GetAttributeSetIDCached(var StkAttributeSetEntry: Record PTEStkAttributeSetEntry; var NodeCache: Dictionary of [Text, Integer]): Integer;
    var
        StkAttributeTreeNode: Record PTEStkAttributeTreeNode;
        StkAttributeSetEntry2: Record PTEStkAttributeSetEntry;
        Found: Boolean;
        CurrentSetId: Integer;
        ParentSetId: Integer;
        LastParentSetId: Integer;
        LastValueId: Integer;
        CacheKey: Text;
    begin
        StkAttributeSetEntry2.Copy(StkAttributeSetEntry);
        if StkAttributeSetEntry.AttributeSetID > 0 then
            StkAttributeSetEntry.SetRange(AttributeSetID, StkAttributeSetEntry.AttributeSetID);

        // Deliberately keyed on AttributeValueID alone: Item Attribute Value."ID" is
        // AutoIncrement, hence globally unique, so this is a total order with no ties and
        // the trie path is identical on every read path. Do not "fix" this to
        // (AttributeID, AttributeValueID) — that reorders the walk and re-hashes every
        // existing set, orphaning every Item Variant already stamped with a set id.
        StkAttributeSetEntry.SetCurrentKey(AttributeValueID);
        StkAttributeSetEntry.SetFilter(AttributeID, '<>%1', 0);
        StkAttributeSetEntry.SetFilter(AttributeValueID, '<>%1', 0);
        if not StkAttributeSetEntry.FindSet() then
            exit(0);

        Found := true;
        CurrentSetId := 0;
        repeat
            StkAttributeSetEntry.TestField(AttributeValueID);
            ParentSetId := CurrentSetId;
            LastParentSetId := ParentSetId;
            LastValueId := StkAttributeSetEntry.AttributeValueID;
            CacheKey := Format(ParentSetId) + '|' + Format(LastValueId);

            if Found then
                if NodeCache.ContainsKey(CacheKey) then
                    CurrentSetId := NodeCache.Get(CacheKey)
                else
                    if StkAttributeTreeNode.Get(ParentSetId, LastValueId) then begin
                        CurrentSetId := StkAttributeTreeNode.StkAttributeSetId;
                        NodeCache.Set(CacheKey, CurrentSetId);
                    end else begin
                        Found := false;
                        StkAttributeTreeNode.LockTable();
                    end;

            if not Found then begin
                StkAttributeTreeNode.Init();
                StkAttributeTreeNode.ParentAttributeSetId := ParentSetId;
                StkAttributeTreeNode.AttributeValueId := LastValueId;
                StkAttributeTreeNode.StkAttributeSetId := 0;
                StkAttributeTreeNode.InUse := false;
                // Insert returning false means a concurrent session created this node
                // first; either way the node must be re-read to pick up its set id.
                if not StkAttributeTreeNode.Insert(true) then
                    StkAttributeTreeNode.Get(ParentSetId, LastValueId);
                CurrentSetId := StkAttributeTreeNode.StkAttributeSetId;
                NodeCache.Set(CacheKey, CurrentSetId);
            end;
        until StkAttributeSetEntry.Next() = 0;

        // The walk may have been served from the cache, so the leaf record is not
        // guaranteed to be loaded here. Re-read it before testing InUse.
        StkAttributeTreeNode.Get(LastParentSetId, LastValueId);
        if not StkAttributeTreeNode.InUse then begin
            StkAttributeTreeNode.LockTable();
            // Re-read under the lock: another session may have materialised the set
            // between the test above and the lock being taken.
            StkAttributeTreeNode.Get(LastParentSetId, LastValueId);
            if not StkAttributeTreeNode.InUse then begin
                StkAttributeTreeNode.InUse := true;
                StkAttributeTreeNode.Modify(true);

                InsertAttributeSetEntries(StkAttributeSetEntry, StkAttributeTreeNode.StkAttributeSetId);
            end;
        end;

        CurrentSetId := StkAttributeTreeNode.StkAttributeSetId;
        StkAttributeSetEntry.Copy(StkAttributeSetEntry2);

        exit(CurrentSetId);
    end;

    /// <summary>
    /// InsertAttributeSetEntries.
    /// </summary>
    /// <param name="StkAttributeSetEntry">VAR Record PTEStkAttributeSetEntry.</param>
    /// <param name="NewId">Integer.</param>
    local procedure InsertAttributeSetEntries(var StkAttributeSetEntry: Record PTEStkAttributeSetEntry; NewId: Integer)
    var
        StkAttributeSetEntry2: Record PTEStkAttributeSetEntry;
    begin
        StkAttributeSetEntry2.LockTable();
        if StkAttributeSetEntry.FindSet() then
            repeat
                StkAttributeSetEntry2 := StkAttributeSetEntry;
                StkAttributeSetEntry2.AttributeSetID := NewID;
                StkAttributeSetEntry2.Insert();
            until StkAttributeSetEntry.Next() = 0;
    end;
}

