namespace SinclairSoftScotland.StockedAttributes.Setup;

using System.Environment.Configuration;

/// <summary>
/// Codeunit PTEStkAttributeSetupSubs (ID 50105).
/// Registers the Stocked Attributes setup page in Manual Setup.
/// </summary>
codeunit 50105 PTEStkAttributeSetupSubs
{
    /// <summary>
    /// GuidedExperience_OnRegisterManualSetup.
    /// </summary>
    /// <param name="sender">Codeunit "Guided Experience".</param>
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Guided Experience", 'OnRegisterManualSetup', '', true, false)]
    local procedure GuidedExperience_OnRegisterManualSetup(sender: Codeunit "Guided Experience")
    begin
        AddStockedAttributeManualSetup(Sender);
    end;

    /// <summary>
    /// AddStockedAttributeManualSetup.
    /// </summary>
    /// <param name="GuidedSetup">VAR Codeunit "Guided Experience".</param>
    local procedure AddStockedAttributeManualSetup(var GuidedSetup: Codeunit "Guided Experience")
    var
        Info: ModuleInfo;
        ManualSetupCategory: Enum "Manual Setup Category";
        SetupTxt: Label 'Stocked Attributes Setup';
        SetupDescTxt: Label 'Set up Stocked Attributes extension functionality.';
        SetupKeywordsTxt: Label 'Stocked Attributes, Dave';
    begin
        NavApp.GetCurrentModuleInfo(Info);
        GuidedSetup.InsertManualSetup(SetupTxt, SetupTxt, SetupDescTxt, 1000, ObjectType::Page, Page::PTEStkAttributeSetup, ManualSetupCategory::Finance, SetupKeywordsTxt);
    end;
}
