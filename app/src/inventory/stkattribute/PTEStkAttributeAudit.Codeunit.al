namespace SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;

/// <summary>
/// Codeunit PTEStkAttributeAudit (ID 50112).
/// Read-only diagnostic. Reports attribute sets that cover an identical combination of
/// attribute values under more than one set id — the symptom of a trie node having been
/// resolved from a partially-written walk. Nothing here inserts, modifies or deletes.
/// There is deliberately no OnRun trigger, so this codeunit cannot be scheduled as a
/// job queue entry.
/// </summary>
codeunit 50112 PTEStkAttributeAudit
{
    Permissions = tabledata PTEStkAttributeSetEntry = r,
                  tabledata PTEStkAttributeTreeNode = r;

    /// <summary>
    /// FindDuplicateSets. Builds a signature per attribute set and reports any signature
    /// held by more than one set id.
    /// </summary>
    /// <param name="DuplicateReport">VAR Text. Human-readable list of the colliding set ids.</param>
    /// <returns>Number of signatures found under more than one set id.</returns>
    procedure FindDuplicateSets(var DuplicateReport: Text): Integer
    var
        StkAttributeSetEntry: Record PTEStkAttributeSetEntry;
        SignatureToSetIds: Dictionary of [Text, Text];
        Signature: Text;
        CurrentSetId: Integer;
        ExistingIds: Text;
        DuplicateCount: Integer;
        SigKey: Text;
        Sep: Text[2];
    begin
        Clear(DuplicateReport);
        StkAttributeSetEntry.SetCurrentKey(AttributeSetID, AttributeID);
        if not StkAttributeSetEntry.FindSet() then
            exit(0);

        CurrentSetId := StkAttributeSetEntry.AttributeSetID;
        repeat
            if StkAttributeSetEntry.AttributeSetID <> CurrentSetId then begin
                RegisterSignature(SignatureToSetIds, Signature, CurrentSetId);
                Clear(Signature);
                CurrentSetId := StkAttributeSetEntry.AttributeSetID;
            end;
            Signature += Format(StkAttributeSetEntry.AttributeID) + ':' + Format(StkAttributeSetEntry.AttributeValueID) + ';';
        until StkAttributeSetEntry.Next() = 0;
        RegisterSignature(SignatureToSetIds, Signature, CurrentSetId);

        Sep := '';
        foreach SigKey in SignatureToSetIds.Keys() do begin
            ExistingIds := SignatureToSetIds.Get(SigKey);
            if ExistingIds.Contains(',') then begin
                DuplicateCount += 1;
                DuplicateReport += Sep + 'set ids ' + ExistingIds + ' share ' + SigKey;
                Sep := '\';
            end;
        end;

        exit(DuplicateCount);
    end;

    /// <summary>
    /// RunAudit. Interactive entry point — runs the audit and reports the outcome.
    /// </summary>
    procedure RunAudit()
    var
        DuplicateReport: Text;
        DuplicateCount: Integer;
        CleanMsg: Label 'No duplicate attribute sets found.';
        FoundMsg: Label '%1 duplicated attribute set(s) found:\%2', Comment = '%1 = count, %2 = detail';
    begin
        DuplicateCount := FindDuplicateSets(DuplicateReport);
        if DuplicateCount = 0 then
            Message(CleanMsg)
        else
            Message(FoundMsg, DuplicateCount, DuplicateReport);
    end;

    local procedure RegisterSignature(var SignatureToSetIds: Dictionary of [Text, Text]; Signature: Text; SetId: Integer)
    var
        ExistingIds: Text;
    begin
        if Signature = '' then
            exit;

        if SignatureToSetIds.ContainsKey(Signature) then begin
            ExistingIds := SignatureToSetIds.Get(Signature);
            SignatureToSetIds.Set(Signature, ExistingIds + ',' + Format(SetId));
        end else
            SignatureToSetIds.Set(Signature, Format(SetId));
    end;
}
