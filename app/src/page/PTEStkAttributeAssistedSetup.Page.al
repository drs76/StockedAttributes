namespace SinclairSoftScotland.StockedAttributes.Setup;

/// <summary>
/// Page PTEStkAttributeAssistedSetup (ID 50111).
/// </summary>
page 50111 PTEStkAttributeAssistedSetup
{
    Caption = 'Sci-Net Direct Debit Assisted Setup';
    PageType = NavigatePage;
    SourceTable = PTEStkAttributeSetup;
    UsageCategory = None;
    layout
    {
        area(content)
        {
            group(FirstStep)
            {
                Visible = CurrentPage = 1;
                group(Welcome)
                {
                    Caption = 'Welcome to Stocked Attributes Setup';
                    Visible = CurrentPage = 1;

                    group(Control18)
                    {
                        InstructionalText = 'This setup will allow you to specify the basic setup information for this application';
                        ShowCaption = false;
                    }
                }

                group(StartSetup)
                {
                    InstructionalText = 'Choose Next to start.';
                    ShowCaption = false;
                }
            }

            group(Step2)
            {
                Caption = '';
                Visible = CurrentPage = 2;
                InstructionalText = 'Please complete the following settings';

                group(Step2A)
                {
                    Caption = 'Select Default Entry Page Type.';
                    field(EntryPageType; Rec.EntryPageType)
                    {
                        ApplicationArea = All;
                        ShowCaption = false;
                        ToolTip = 'Default Order Entry Page for Stocked Attribute Items.';
                    }
                }

                group(Step2B)
                {
                    Caption = 'Enable Stocked Attributes';
                    field(Enabled; Rec.Enabled)
                    {
                        ApplicationArea = All;
                        ShowCaption = false;
                        ToolTip = 'Enable the Stocked Attribute Extension.';
                    }
                }
            }
            group(Step3)
            {
                ShowCaption = false;
                Visible = CurrentPage = 3;
                group(FinishSetup)
                {
                    InstructionalText = 'Finish setup';
                    group(Complete)
                    {
                        InstructionalText = 'To complete setup, choose Finish.';
                        ShowCaption = false;
                    }
                }
            }
        }
    }

    actions
    {
        area(processing)
        {
            action(BackAction)
            {
                ApplicationArea = All;
                Caption = '&Back';
                Enabled = (CurrentPage > 1) and (CurrentPage < 3);
                Image = PreviousRecord;
                InFooterBar = true;

                trigger OnAction()
                begin
                    ChangePage(-1, true);
                end;
            }
            action(NextAction)
            {
                ApplicationArea = All;
                Caption = '&Next';
                Enabled = (CurrentPage >= 1) and (CurrentPage < 3);
                Image = NextRecord;
                InFooterBar = true;

                trigger OnAction()
                begin
                    ChangePage(1, false);
                end;
            }
            action(FinishAction)
            {
                ApplicationArea = All;
                Caption = '&Finish';
                Enabled = CurrentPage = 3;
                Image = Approve;
                InFooterBar = true;

                trigger OnAction()
                var
                begin
                    Finish();
                end;
            }
        }
    }

    trigger OnOpenPage()
    begin
        CurrentPage := 1;
        if not Rec.Get() then
            Rec.Insert(true);
    end;

    trigger OnQueryClosePage(CloseAction: Action): Boolean
    begin
        // GuidedExperience codeunit is not available, so we skip the check
        exit(false);
    end;

    var
        PTEStkAttributeSetup: Record PTEStkAttributeSetup;
        CurrentPage: Integer;


    /// <summary>
    /// Finish.
    /// </summary>
    local procedure Finish()
    begin
        PTEStkAttributeSetup.Get();
        PTEStkAttributeSetup.Enabled := Rec.Enabled;
        PTEStkAttributeSetup.EntryPageType := Rec.EntryPageType;
        PTEStkAttributeSetup.Modify();

        // GuidedExperience codeunit is not available, so we skip the completion steps
        CurrPage.Close();
    end;

    /// <summary>
    /// MovePage.
    /// </summary>
    /// <param name="Steps">Integer.</param>
    local procedure ChangePage(Steps: Integer; Update: Boolean)
    begin
        CurrentPage := CurrentPage + Steps;
        CurrPage.Update(Update);
    end;
}
