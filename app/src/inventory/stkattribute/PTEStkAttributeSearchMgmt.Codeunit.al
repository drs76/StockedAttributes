namespace SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;

using System.Reflection;

/// <summary>
/// Codeunit PTEStkAttributeSearchMgmt (ID 50104).
/// Search any table with OR on multiple fields for a search string.
/// </summary>
codeunit 50104 PTEStkAttributeSearchMgmt
{
    /// <summary>
    /// PerformSearch.
    /// </summary>
    /// <param name="RecordToSearch">Variant.</param>
    /// <param name="SearchFor">Text.</param>
    /// <param name="FieldIdList">VAR List of [Integer].</param>
    /// <param name="Result">VAR RecordRef.</param>
    procedure PerformSearch(RecordToSearch: Variant; SearchFor: Text; var FieldIdList: List of [Integer]; var Result: RecordRef)
    var
        RecRef: RecordRef;
        FldRef: FieldRef;
        SearchFilter: Text;
        FldNo: Integer;
    begin
        Clear(Result);
        if (not RecordToSearch.IsRecord()) and (not RecordToSearch.IsRecordRef()) then
            exit;

        if RecordToSearch.IsRecord() then
            RecRef.GetTable(RecordToSearch)
        else
            RecRef := RecordToSearch;

        if FieldIdList.Count() = 0 then
            FieldIdList.AddRange(GetFieldIdsFilter(RecRef.Number()));

        RecRef.FilterGroup(-1);
        SearchFilter := PrepareFilterString(SearchFor);
        foreach FldNo in FieldIdList do
            if RecRef.FieldExist(FldNo) then begin
                FldRef := RecRef.Field(FldNo);
                FldRef.SetFilter(SearchFilter);
            end;

        MarkRecords(RecRef);

        Result := RecRef;
    end;

    /// <summary>
    /// MarkRecords.
    /// </summary>
    /// <param name="RecRef">VAR RecordRef.</param>
    local procedure MarkRecords(var RecRef: RecordRef)
    begin
        if RecRef.FindSet() then
            repeat
                RecRef.Mark(true);
            until RecRef.Next() = 0;
        RecRef.MarkedOnly(true);
    end;

    /// <summary>
    /// PrepareFilterString.
    /// </summary>
    /// <param name="SearchFor">Text.</param>
    /// <returns>Return value of type Text.</returns>
    local procedure PrepareFilterString(SearchFor: Text): Text
    var
        FilterTB: TextBuilder;
        WordList: List of [Text];
        Word: Text;
        SpaceTxt: Label ' ';
    begin
        WordList := SearchFor.Split(SpaceTxt);
        foreach Word in WordList do
            BuildFilter(FilterTB, Word);

        exit(FilterTB.ToText());
    end;

    /// <summary>
    /// GetFieldIdsFilter.
    /// </summary>
    /// <param name="TableNo">Integer.</param>
    /// <returns>Return variable ReturnValue of type Text.</returns>
    local procedure GetFieldIdsFilter(TableNo: Integer) ReturnValue: List of [Integer]
    var
        Flds: Record Field;
        FldFilterTxt: Label '%1|%2';
    begin
        Flds.SetRange(TableNo, TableNo);
        Flds.SetFilter(Type, FldFilterTxt, Flds.Type::Text, Flds.Type::Code);
        Flds.SetRange(ObsoleteState, Flds.ObsoleteState::No);
        Flds.SetRange(Class, Flds.Class::Normal);
        if Flds.FindSet() then
            repeat
                ReturnValue.Add(Flds."No.");
            until Flds.Next() = 0;
    end;

    /// <summary>
    /// BuildFilter.
    /// </summary>
    /// <param name="FilterTb">VAR TextBuilder.</param>
    /// <param name="TextToAdd">Variant.</param>
    local procedure BuildFilter(var FilterTb: TextBuilder; TextToAdd: Variant)
    var
        OrLbl: Label '|';
        IdFilterLbl: Label '@*%1*';
    begin
        if FilterTB.Length() > 0 then
            FilterTB.Append(OrLbl);

        FilterTB.Append(StrSubstNo(IdFilterLbl, Format(TextToAdd)));
    end;
}