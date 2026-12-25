unit ufrmgpopolicyeditor;

{$mode objfpc}{$H+}

// Group Policy Management Editor equivalent: browses the ADMX categories and
// policies, edits the elements of a policy and writes the result to the
// Computer or User Registry.pol of the selected GPO.

interface

uses
  Classes,
  SysUtils,
  Forms,
  Controls,
  StdCtrls,
  ComCtrls,
  ExtCtrls,
  Dialogs,
  Spin,
  Graphics,
  LCLType,
  mormot.core.base,
  mormot.core.text,
  uadmxtemplates,
  ugpocore,
  ugpregpol;

type
  /// Called from a background thread to load the Registry.pol files and to
  /// resolve the folder that contains the ADMX/ADML templates.
  /// Implementations must not touch the UI.
  TGPOPolicyEditorLoadEvent = function(AGPO: TGPO;
    const ARequestedPath: RawUtf8;
    out AMachinePol, AUserPol: TGPRegPol;
    out APath, AError: RawUtf8): Boolean of object;

  /// Loads the Registry.pol files and parses the ADMX/ADML templates in the
  /// background. It never touches the UI: the form polls Finished and applies
  /// the result on the main thread.
  TGPOPolicyEditorLoader = class(TThread)
  private
    fTemplates: TADMXTemplates;
    fLoadEvent: TGPOPolicyEditorLoadEvent;
    fGPO: TGPO;
    fRequestedPath: RawUtf8;
    fForce: Boolean;
    fPath: RawUtf8;
    fError: RawUtf8;
    fMachinePol: TGPRegPol;
    fUserPol: TGPRegPol;
    fSuccess: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(ATemplates: TADMXTemplates;
      ALoadEvent: TGPOPolicyEditorLoadEvent; AGPO: TGPO;
      const ARequestedPath: RawUtf8; AForce: Boolean);
    property Path: RawUtf8 read fPath;
    property Error: RawUtf8 read fError;
    property MachinePol: TGPRegPol read fMachinePol;
    property UserPol: TGPRegPol read fUserPol;
    property Success: Boolean read fSuccess;
  end;

  { TFrmGPOPolicyEditor }

  TFrmGPOPolicyEditor = class(TForm)
  private
    fTemplates: TADMXTemplates;
    fMachinePol: TGPRegPol;
    fUserPol: TGPRegPol;
    fMachineModified: Boolean;
    fUserModified: Boolean;
    fTemplatesPath: RawUtf8;
    fPathChanged: Boolean;

    fCurrentPolicy: TADMXPolicy;
    fCurrentConfig: TADMXPolicyConfig;
    fElementIDs: array of RawUtf8;
    fElementControls: array of TControl;

    fTopPanel: TPanel;
    fPathLabel: TLabel;
    fPathEdit: TEdit;
    fBrowseButton: TButton;
    fReloadButton: TButton;
    fTree: TTreeView;
    fSplitter: TSplitter;
    fRightPanel: TPanel;
    fSearchPanel: TPanel;
    fSearchLabel: TLabel;
    fSearchEdit: TEdit;
    fSearchClearButton: TButton;
    fPolicyList: TListView;
    fGridSplitter: TSplitter;
    fPolicyTitle: TLabel;
    fStatePanel: TPanel;
    fStateLabel: TLabel;
    fStateCombo: TComboBox;
    fExplain: TMemo;
    fScrollBox: TScrollBox;
    fElementPanel: TPanel;
    fBottomPanel: TPanel;
    fApplyButton: TButton;
    fCloseButton: TButton;
    fStatusLabel: TLabel;
    fLoading: Boolean;

    fLoadEvent: TGPOPolicyEditorLoadEvent;
    fLoadGPO: TGPO;
    fLoadThread: TGPOPolicyEditorLoader;
    fLoadTimer: TTimer;

    procedure BuildControls;
    procedure BuildTree;
    procedure AddCategories(ARoot: TTreeNode; AClass: TADMXPolicyClass);
    procedure FillPolicyList;
    procedure SearchChanged(Sender: TObject);
    procedure ClearSearchClick(Sender: TObject);
    function PolicyLocation(APolicy: TADMXPolicy): RawUtf8;
    procedure TreeChanged(Sender: TObject; Node: TTreeNode);
    procedure PolicyListSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure PolicyListResize(Sender: TObject);
    procedure BrowseClick(Sender: TObject);
    procedure ReloadClick(Sender: TObject);
    procedure StateChanged(Sender: TObject);
    procedure ApplyClick(Sender: TObject);
    procedure CloseClick(Sender: TObject);
    procedure ClearElements;
    procedure LoadPolicy(APolicy: TADMXPolicy);
    procedure UpdateElementEnabled;
    function CollectConfig: TADMXPolicyConfig;
    function CurrentPol: TGPRegPol;
    function PolicyState(APolicy: TADMXPolicy): TADMXPolicyState;
    function SelectedClass: TADMXPolicyClass;
    function SelectedCategory: RawUtf8;
    procedure LoadTemplates(AForce: Boolean = False);
    procedure LoadTemplatesSync(AForce: Boolean);
    procedure LoadTimerTick(Sender: TObject);
    procedure FinishTemplateLoad;
    procedure SetBusy(AValue: Boolean);
    procedure UpdateSummary;
    function CompareGPONodes(Node1, Node2: TTreeNode): Integer;
  public
    constructor Create(AOwner: TComponent; ATemplates: TADMXTemplates;
      AMachinePol, AUserPol: TGPRegPol;
      const AInitialPath: RawUtf8 = '';
      ALoadEvent: TGPOPolicyEditorLoadEvent = nil;
      AGPO: TGPO = nil); reintroduce;
    destructor Destroy; override;

    property MachineModified: Boolean read fMachineModified;
    property UserModified: Boolean read fUserModified;
    property TemplatesPath: RawUtf8 read fTemplatesPath;
    property TemplatesPathChanged: Boolean read fPathChanged;
  end;

/// Default directory looked up for the ADMX/ADML files.
function DefaultADMXPath: RawUtf8;

/// True when the directory exists and contains at least one *.admx file.
function ADMXPathHasTemplates(const ADirectory: RawUtf8): Boolean;

implementation

const
  // Node.Data tags for the fixed nodes of the tree. Category nodes use the
  // TADMXCategory object pointer instead.
  TREE_MACHINE_ROOT = Pointer(-1);
  TREE_USER_ROOT = Pointer(-2);
  TREE_ALL_SETTINGS = Pointer(-3);

constructor TGPOPolicyEditorLoader.Create(ATemplates: TADMXTemplates;
  ALoadEvent: TGPOPolicyEditorLoadEvent; AGPO: TGPO;
  const ARequestedPath: RawUtf8; AForce: Boolean);
begin
  inherited Create(True);

  FreeOnTerminate := False;
  fTemplates := ATemplates;
  fLoadEvent := ALoadEvent;
  fGPO := AGPO;
  fRequestedPath := ARequestedPath;
  fForce := AForce;
  fPath := '';
  fError := '';
  fMachinePol := nil;
  fUserPol := nil;
  fSuccess := False;
end;

procedure TGPOPolicyEditorLoader.Execute;
var
  LoadError, LoadPath: RawUtf8;
  LoadMachinePol, LoadUserPol: TGPRegPol;
begin
  try
    try
      if Terminated then
        Exit;

      if not Assigned(fTemplates) then
      begin
        fError := 'No templates object.';
        Exit;
      end;

      if not Assigned(fLoadEvent) then
      begin
        fError := 'No policy editor loader configured.';
        Exit;
      end;

      LoadMachinePol := nil;
      LoadUserPol := nil;
      LoadPath := '';
      LoadError := '';
      if not fLoadEvent(fGPO, fRequestedPath, LoadMachinePol, LoadUserPol,
        LoadPath, LoadError) then
      begin
        fError := LoadError;
        Exit;
      end;

      fMachinePol := LoadMachinePol;
      fUserPol := LoadUserPol;
      fPath := LoadPath;
      fError := LoadError;

      if Terminated then
        Exit;

      if (fPath = '') then
      begin
        fSuccess := True;
        Exit;
      end;

      // LoadDirectory keeps the already parsed templates when the same
      // directory is requested without AForce.
      if not fTemplates.LoadDirectory(fPath, LoadError, fForce) then
      begin
        fError := LoadError;
        Exit;
      end;

      fSuccess := True;
    except
      on E: Exception do
      begin
        fError := E.Message;
        fSuccess := False;
      end;
    end;
  finally
    // The form polls Finished; there is no Synchronize here on purpose.
  end;
end;

function PathHasADMX(const ADirectory: RawUtf8): Boolean;
var
  SearchRec: TSearchRec;
begin
  result := False;
  if (ADirectory = '') or not DirectoryExists(string(ADirectory)) then
    Exit;
  if (FindFirst(IncludeTrailingPathDelimiter(string(ADirectory)) + '*.admx',
    faAnyFile, SearchRec) = 0) then
  begin
    result := (SearchRec.Name <> '.') and (SearchRec.Name <> '..');
    FindClose(SearchRec);
  end;
end;

function ADMXPathHasTemplates(const ADirectory: RawUtf8): Boolean;
begin
  result := PathHasADMX(ADirectory);
end;

function DefaultADMXPath: RawUtf8;
var
  Candidates: array[0..11] of RawUtf8;
  i: Integer;
begin
  {$IFDEF WINDOWS}
  Candidates[0] := RawUtf8(GetEnvironmentVariable('OPENRSAT_ADMX'));
  Candidates[1] := RawUtf8(GetEnvironmentVariable('SystemRoot')) +
    '\PolicyDefinitions';
  Candidates[2] := ExtractFilePath(ParamStr(0)) + 'PolicyDefinitions';
  Candidates[3] := RawUtf8(GetUserDir) + 'PolicyDefinitions';
  for i := 0 to 3 do
    if PathHasADMX(Candidates[i]) then
      Exit(Candidates[i]);
  result := Candidates[1];
  {$ELSE}
  Candidates[0] := RawUtf8(GetEnvironmentVariable('OPENRSAT_ADMX'));
  Candidates[1] := RawUtf8(GetUserDir) + '.local/share/OpenRSAT/PolicyDefinitions';
  Candidates[2] := RawUtf8(GetUserDir) + '.local/share/OpenRSAT';
  Candidates[3] := RawUtf8(GetUserDir) + '.config/OpenRSAT/PolicyDefinitions';
  Candidates[4] := RawUtf8(GetUserDir) + 'PolicyDefinitions';
  Candidates[5] := RawUtf8(GetCurrentDir) + '/PolicyDefinitions';
  Candidates[6] := ExtractFilePath(ParamStr(0)) + 'PolicyDefinitions';
  Candidates[7] := '/usr/local/share/OpenRSAT/PolicyDefinitions';
  Candidates[8] := '/usr/share/OpenRSAT/PolicyDefinitions';
  Candidates[9] := '/usr/local/share/PolicyDefinitions';
  Candidates[10] := '/usr/share/PolicyDefinitions';
  // Debian/Ubuntu samba package ships a valid ADMX/ADML set here.
  Candidates[11] := '/usr/share/samba/admx';
  for i := Low(Candidates) to High(Candidates) do
    if PathHasADMX(Candidates[i]) then
      Exit(Candidates[i]);
  // No local template set: the caller can still fetch the Central Store or
  // let the user choose a folder.
  result := '';
  {$ENDIF}
end;

constructor TFrmGPOPolicyEditor.Create(AOwner: TComponent;
  ATemplates: TADMXTemplates; AMachinePol, AUserPol: TGPRegPol;
  const AInitialPath: RawUtf8; ALoadEvent: TGPOPolicyEditorLoadEvent;
  AGPO: TGPO);
begin
  inherited CreateNew(AOwner, 0);

  fTemplates := ATemplates;
  fMachinePol := AMachinePol;
  fUserPol := AUserPol;
  fLoadEvent := ALoadEvent;
  fLoadGPO := AGPO;

  Caption := 'Group Policy Management Editor';
  Width := 1240;
  Height := 820;
  // Keep the dialog usable on smaller screens (the bottom buttons must stay
  // reachable).
  if (Screen.WorkAreaWidth > 200) and (Width > Screen.WorkAreaWidth - 40) then
    Width := Screen.WorkAreaWidth - 40;
  if (Screen.WorkAreaHeight > 200) and (Height > Screen.WorkAreaHeight - 40) then
    Height := Screen.WorkAreaHeight - 40;
  Constraints.MinWidth := 900;
  Constraints.MinHeight := 600;
  Position := poScreenCenter;
  BorderStyle := bsSizeable;
  KeyPreview := True;

  BuildControls;

  fPathChanged := False;
  if (AInitialPath <> '') then
    fTemplatesPath := AInitialPath
  else
    fTemplatesPath := DefaultADMXPath;
  fPathEdit.Text := string(fTemplatesPath);

  if Assigned(fLoadEvent) then
    // Resolve the path (and fetch the Central Store if needed) and parse the
    // templates in a background thread, so the window opens immediately.
    LoadTemplates
  else if ADMXPathHasTemplates(fTemplatesPath) then
    LoadTemplatesSync(False)
  else
  begin
    // Do not block the user with an error dialog on startup: the editor is
    // still usable, and the user can browse to the right folder.
    BuildTree;
    fStatusLabel.Caption :=
      'No PolicyDefinitions folder loaded. Click Browse... to select it.';
    fExplain.Lines.Text :=
      'Select the folder that contains the ADMX/ADML files, or check that ' +
      'the ADMX Central Store is available on the SYSVOL.';
  end;
end;

destructor TFrmGPOPolicyEditor.Destroy;
begin
  // Stop the background loader before the controls go away. The loader never
  // touches the UI, so waiting here cannot deadlock.
  if Assigned(fLoadTimer) then
  begin
    fLoadTimer.Enabled := False;
    fLoadTimer.OnTimer := nil;
  end;
  if Assigned(fLoadThread) then
  begin
    fLoadThread.Terminate;
    fLoadThread.WaitFor;
    FreeAndNil(fLoadThread);
  end;
  Screen.Cursor := crDefault;

  // The LCL fires OnChange/OnSelectItem while the child controls are being
  // destroyed; the handlers access the element panel and the current policy.
  // Disable them before the controls go away.
  fLoading := True;
  if Assigned(fTree) then
    fTree.OnChange := nil;
  if Assigned(fPolicyList) then
  begin
    fPolicyList.OnSelectItem := nil;
    fPolicyList.OnResize := nil;
  end;
  if Assigned(fStateCombo) then
    fStateCombo.OnChange := nil;
  if Assigned(fApplyButton) then
    fApplyButton.OnClick := nil;
  if Assigned(fCloseButton) then
    fCloseButton.OnClick := nil;
  if Assigned(fBrowseButton) then
    fBrowseButton.OnClick := nil;
  if Assigned(fReloadButton) then
    fReloadButton.OnClick := nil;
  if Assigned(fSearchEdit) then
    fSearchEdit.OnChange := nil;
  if Assigned(fSearchClearButton) then
    fSearchClearButton.OnClick := nil;

  FreeAndNil(fCurrentConfig);

  inherited Destroy;
end;

procedure TFrmGPOPolicyEditor.BuildControls;
begin
  fTopPanel := TPanel.Create(Self);
  fTopPanel.Parent := Self;
  fTopPanel.Align := alTop;
  fTopPanel.Height := 38;
  fTopPanel.BevelOuter := bvNone;

  fReloadButton := TButton.Create(Self);
  fReloadButton.Parent := fTopPanel;
  fReloadButton.Align := alRight;
  fReloadButton.Width := 80;
  fReloadButton.Caption := 'Reload';
  fReloadButton.OnClick := @ReloadClick;

  fBrowseButton := TButton.Create(Self);
  fBrowseButton.Parent := fTopPanel;
  fBrowseButton.Align := alRight;
  fBrowseButton.Width := 80;
  fBrowseButton.Caption := 'Browse...';
  fBrowseButton.OnClick := @BrowseClick;

  fPathLabel := TLabel.Create(Self);
  fPathLabel.Parent := fTopPanel;
  fPathLabel.Align := alLeft;
  fPathLabel.Width := 110;
  fPathLabel.Layout := tlCenter;
  fPathLabel.Caption := 'Templates folder:';

  fPathEdit := TEdit.Create(Self);
  fPathEdit.Parent := fTopPanel;
  fPathEdit.Align := alClient;
  fPathEdit.Text := '';

  fBottomPanel := TPanel.Create(Self);
  fBottomPanel.Parent := Self;
  fBottomPanel.Align := alBottom;
  fBottomPanel.Height := 52;
  fBottomPanel.BevelOuter := bvNone;

  fApplyButton := TButton.Create(Self);
  fApplyButton.Parent := fBottomPanel;
  fApplyButton.Align := alRight;
  fApplyButton.Width := 100;
  fApplyButton.Caption := 'Apply';
  fApplyButton.OnClick := @ApplyClick;

  fCloseButton := TButton.Create(Self);
  fCloseButton.Parent := fBottomPanel;
  fCloseButton.Align := alRight;
  fCloseButton.Width := 100;
  fCloseButton.Caption := 'Close';
  fCloseButton.OnClick := @CloseClick;

  fStatusLabel := TLabel.Create(Self);
  fStatusLabel.Parent := fBottomPanel;
  fStatusLabel.Align := alClient;
  fStatusLabel.Layout := tlCenter;
  fStatusLabel.Caption := '';

  // The LCL aligns the last created control first: create the splitter before
  // the tree so the tree stays on the left and the splitter on its right.
  fSplitter := TSplitter.Create(Self);
  fSplitter.Parent := Self;
  fSplitter.Align := alLeft;
  fSplitter.Width := 8;
  fSplitter.Beveled := True;

  fTree := TTreeView.Create(Self);
  fTree.Parent := Self;
  fTree.Align := alLeft;
  fTree.Width := 340;
  fTree.ReadOnly := True;
  fTree.HideSelection := False;
  fTree.OnChange := @TreeChanged;

  // Right side container. Its children are created bottom-to-top so the
  // alTop alignment puts the policy list on top and the element editor last.
  fRightPanel := TPanel.Create(Self);
  fRightPanel.Parent := Self;
  fRightPanel.Align := alClient;
  fRightPanel.BevelOuter := bvNone;

  fScrollBox := TScrollBox.Create(Self);
  fScrollBox.Parent := fRightPanel;
  fScrollBox.Align := alClient;
  fScrollBox.BorderStyle := bsNone;

  fExplain := TMemo.Create(Self);
  fExplain.Parent := fRightPanel;
  fExplain.Align := alTop;
  fExplain.Height := 90;
  fExplain.ReadOnly := True;
  fExplain.ScrollBars := ssVertical;
  fExplain.BorderStyle := bsSingle;

  // "Policy state" row, as in the Microsoft editor: a compact combo box
  // instead of a large radio group.
  fStatePanel := TPanel.Create(Self);
  fStatePanel.Parent := fRightPanel;
  fStatePanel.Align := alTop;
  fStatePanel.Height := 36;
  fStatePanel.BevelOuter := bvNone;

  fStateCombo := TComboBox.Create(Self);
  fStateCombo.Parent := fStatePanel;
  fStateCombo.Align := alLeft;
  fStateCombo.Width := 180;
  fStateCombo.Style := csDropDownList;
  fStateCombo.Items.Add('Not Configured');
  fStateCombo.Items.Add('Enabled');
  fStateCombo.Items.Add('Disabled');
  fStateCombo.ItemIndex := 0;
  fStateCombo.Enabled := False;
  fStateCombo.OnChange := @StateChanged;

  fStateLabel := TLabel.Create(Self);
  fStateLabel.Parent := fStatePanel;
  fStateLabel.Align := alLeft;
  fStateLabel.Width := 86;
  fStateLabel.Layout := tlCenter;
  fStateLabel.Caption := 'Policy state:';

  fPolicyTitle := TLabel.Create(Self);
  fPolicyTitle.Parent := fRightPanel;
  fPolicyTitle.Align := alTop;
  fPolicyTitle.Height := 26;
  fPolicyTitle.Layout := tlCenter;
  fPolicyTitle.Font.Style := [fsBold];
  fPolicyTitle.ParentFont := False;
  fPolicyTitle.Caption := 'Select a setting to edit it.';

  // Horizontal splitter: drag it to make the policy list taller/shorter.
  fGridSplitter := TSplitter.Create(Self);
  fGridSplitter.Parent := fRightPanel;
  fGridSplitter.Align := alTop;
  fGridSplitter.Height := 8;
  fGridSplitter.Beveled := True;
  fGridSplitter.Cursor := crVSplit;
  fGridSplitter.MinSize := 100;
  fGridSplitter.ResizeAnchor := akTop;

  fPolicyList := TListView.Create(Self);
  fPolicyList.Parent := fRightPanel;
  fPolicyList.Align := alTop;
  fPolicyList.Height := 320;
  fPolicyList.ViewStyle := vsReport;
  fPolicyList.RowSelect := True;
  fPolicyList.ReadOnly := True;
  fPolicyList.HideSelection := False;
  fPolicyList.OnSelectItem := @PolicyListSelect;
  with fPolicyList.Columns.Add do
  begin
    Caption := 'Setting';
    Width := 600;
  end;
  with fPolicyList.Columns.Add do
  begin
    Caption := 'State';
    Width := 130;
  end;
  with fPolicyList.Columns.Add do
  begin
    Caption := 'Location';
    Width := 240;
  end;
  fPolicyList.OnResize := @PolicyListResize;

  // Search bar above the policy list. It is created after the list because
  // the LCL aligns the last created alTop control first.
  fSearchPanel := TPanel.Create(Self);
  fSearchPanel.Parent := fRightPanel;
  fSearchPanel.Align := alTop;
  fSearchPanel.Height := 34;
  fSearchPanel.BevelOuter := bvNone;

  fSearchClearButton := TButton.Create(Self);
  fSearchClearButton.Parent := fSearchPanel;
  fSearchClearButton.Align := alRight;
  fSearchClearButton.Width := 70;
  fSearchClearButton.Caption := 'Clear';
  fSearchClearButton.OnClick := @ClearSearchClick;

  fSearchLabel := TLabel.Create(Self);
  fSearchLabel.Parent := fSearchPanel;
  fSearchLabel.Align := alLeft;
  fSearchLabel.Width := 60;
  fSearchLabel.Layout := tlCenter;
  fSearchLabel.Caption := 'Search:';

  fSearchEdit := TEdit.Create(Self);
  fSearchEdit.Parent := fSearchPanel;
  fSearchEdit.Align := alClient;
  fSearchEdit.TextHint :=
    'Search all settings by name, description, category or element...';
  fSearchEdit.OnChange := @SearchChanged;

  fElementPanel := TPanel.Create(Self);
  fElementPanel.Parent := fScrollBox;
  fElementPanel.Align := alTop;
  fElementPanel.BevelOuter := bvNone;
  fElementPanel.AutoSize := True;
  fElementPanel.Height := 0;

  // Polls the loader; worker threads never call Synchronize, so closing the
  // form while a slow SYSVOL read is in progress cannot deadlock.
  fLoadTimer := TTimer.Create(Self);
  fLoadTimer.Interval := 150;
  fLoadTimer.Enabled := False;
  fLoadTimer.OnTimer := @LoadTimerTick;
end;

procedure TFrmGPOPolicyEditor.LoadTemplates(AForce: Boolean);
begin
  if not Assigned(fTemplates) then
    Exit;

  fTemplatesPath := RawUtf8(fPathEdit.Text);

  if not Assigned(fLoadEvent) then
  begin
    LoadTemplatesSync(AForce);
    Exit;
  end;

  if Assigned(fLoadThread) then
    Exit;

  fLoading := True;

  // Drop the previous template pointers from the UI before the worker loads
  // another folder. The templates themselves stay cached until LoadDirectory
  // decides whether it really has to parse them again.
  fCurrentPolicy := nil;
  FreeAndNil(fCurrentConfig);
  ClearElements;
  fTree.Items.Clear;
  fPolicyList.Items.Clear;
  fExplain.Lines.Clear;
  fPolicyTitle.Caption := 'Select a setting to edit it.';
  fStateCombo.ItemIndex := 0;
  fStateCombo.Enabled := False;

  fStatusLabel.Caption := 'Loading policy definitions...';
  fExplain.Lines.Text :=
    'Reading the ADMX/ADML templates and the GPO Registry.pol...';
  SetBusy(True);
  Screen.Cursor := crHourGlass;

  fLoadThread := TGPOPolicyEditorLoader.Create(fTemplates, fLoadEvent,
    fLoadGPO, fTemplatesPath, AForce);
  fLoadThread.Start;
  fLoadTimer.Enabled := True;
end;

procedure TFrmGPOPolicyEditor.LoadTemplatesSync(AForce: Boolean);
var
  Error: RawUtf8;
begin
  if not Assigned(fTemplates) then
    Exit;

  fTemplatesPath := RawUtf8(fPathEdit.Text);
  if (fTemplatesPath = '') then
    Exit;

  Screen.Cursor := crHourGlass;
  try
    if not fTemplates.LoadDirectory(fTemplatesPath, Error, AForce) then
    begin
      MessageDlg('Group Policy templates',
        FormatUtf8('Unable to load the templates from "%": %',
          [fTemplatesPath, Error]), mtError, [mbOK], 0);
      BuildTree;
      Exit;
    end;
  finally
    Screen.Cursor := crDefault;
  end;

  BuildTree;
  UpdateSummary;
end;

procedure TFrmGPOPolicyEditor.LoadTimerTick(Sender: TObject);
begin
  if Assigned(fLoadThread) and fLoadThread.Finished then
    FinishTemplateLoad;
end;

procedure TFrmGPOPolicyEditor.FinishTemplateLoad;
var
  LoadedPath, LoadError: RawUtf8;
  LoadedMachinePol, LoadedUserPol: TGPRegPol;
  LoadSuccess: Boolean;
begin
  if not Assigned(fLoadThread) then
    Exit;

  fLoadTimer.Enabled := False;
  fLoadThread.WaitFor;

  LoadedPath := fLoadThread.Path;
  LoadError := fLoadThread.Error;
  LoadedMachinePol := fLoadThread.MachinePol;
  LoadedUserPol := fLoadThread.UserPol;
  LoadSuccess := fLoadThread.Success;
  FreeAndNil(fLoadThread);

  if Assigned(LoadedMachinePol) then
    fMachinePol := LoadedMachinePol;
  if Assigned(LoadedUserPol) then
    fUserPol := LoadedUserPol;

  try
    if not LoadSuccess then
    begin
      fTemplates.Clear;
      BuildTree;
      fStatusLabel.Caption := 'Unable to load the policy definitions.';
      if (LoadError <> '') then
        fExplain.Lines.Text := string(LoadError)
      else
        fExplain.Lines.Text := 'Unknown error while loading the templates.';
      MessageDlg('Group Policy templates',
        FormatUtf8('Unable to load the templates from "%": %',
          [fTemplatesPath, LoadError]), mtError, [mbOK], 0);
      Exit;
    end;

    if (LoadedPath <> '') then
    begin
      fTemplatesPath := LoadedPath;
      fPathEdit.Text := string(fTemplatesPath);
      BuildTree;
      UpdateSummary;
    end
    else
    begin
      // No folder could be resolved: do not keep showing stale policies.
      fTemplates.Clear;
      BuildTree;
      fStatusLabel.Caption :=
        'No PolicyDefinitions folder loaded. Click Browse... to select it.';
      fExplain.Lines.Text :=
        'Select the folder that contains the ADMX/ADML files, or check that ' +
        'the ADMX Central Store is available on the SYSVOL.';
      if (LoadError <> '') then
      begin
        fExplain.Lines.Add('');
        fExplain.Lines.Add(string(LoadError));
      end;
    end;
  finally
    fLoading := False;
    SetBusy(False);
    Screen.Cursor := crDefault;
  end;
end;

procedure TFrmGPOPolicyEditor.SetBusy(AValue: Boolean);
begin
  if Assigned(fPathEdit) then
    fPathEdit.Enabled := not AValue;
  if Assigned(fBrowseButton) then
    fBrowseButton.Enabled := not AValue;
  if Assigned(fReloadButton) then
    fReloadButton.Enabled := not AValue;
  if Assigned(fSearchEdit) then
    fSearchEdit.Enabled := not AValue;
  if Assigned(fSearchClearButton) then
    fSearchClearButton.Enabled := not AValue;
  if Assigned(fApplyButton) then
    fApplyButton.Enabled := not AValue;
  if Assigned(fTree) then
    fTree.Enabled := not AValue;
  if Assigned(fPolicyList) then
    fPolicyList.Enabled := not AValue;
  if Assigned(fElementPanel) then
    fElementPanel.Enabled := not AValue;
  if Assigned(fStateCombo) then
    fStateCombo.Enabled := not AValue;
  if Assigned(fScrollBox) then
    fScrollBox.Enabled := not AValue;

  if not AValue then
  begin
    if Assigned(fStateCombo) then
      fStateCombo.Enabled := Assigned(fCurrentPolicy);
    if Assigned(fScrollBox) then
      fScrollBox.Enabled := Assigned(fCurrentPolicy);
  end;
end;

procedure TFrmGPOPolicyEditor.UpdateSummary;
begin
  fStatusLabel.Caption := FormatUtf8('% policies, % categories loaded',
    [fTemplates.PolicyCount, fTemplates.CategoryCount]);
end;

procedure TFrmGPOPolicyEditor.AddCategories(ARoot: TTreeNode;
  AClass: TADMXPolicyClass);
var
  Used: TStringList;
  Nodes: TStringList;
  i: Integer;
  Policy: TADMXPolicy;
  Category, ParentCategory: TADMXCategory;
  CategoryName: RawUtf8;

  function EnsureNode(const AName: RawUtf8): TTreeNode;
  var
    Index, Sep: Integer;
    CategoryData, AltCategory: TADMXCategory;
    ParentNode: TTreeNode;
    DisplayName: RawUtf8;
  begin
    Index := Nodes.IndexOf(string(AName));
    if (Index >= 0) then
      Exit(TTreeNode(Nodes.Objects[Index]));

    CategoryData := fTemplates.FindCategory(AName);
    ParentNode := ARoot;
    if Assigned(CategoryData) and (CategoryData.ParentName <> '') and
       (Used.IndexOf(string(CategoryData.ParentName)) >= 0) then
      ParentNode := EnsureNode(CategoryData.ParentName);

    if Assigned(CategoryData) then
      result := fTree.Items.AddChild(ParentNode, string(ADMXCategoryText(CategoryData)))
    else
    begin
      // A reference without a matching category definition (or with a broken
      // namespace): show the local name instead of the internal namespace.
      DisplayName := AName;
      Sep := Pos('|', DisplayName);
      if (Sep > 0) then
        DisplayName := Copy(DisplayName, Sep + 1, MaxInt);
      Sep := Pos(':', DisplayName);
      if (Sep > 0) then
        DisplayName := Copy(DisplayName, Sep + 1, MaxInt);
      AltCategory := fTemplates.FindCategory(DisplayName);
      if Assigned(AltCategory) then
        DisplayName := ADMXCategoryText(AltCategory);
      result := fTree.Items.AddChild(ParentNode, string(DisplayName));
    end;
    result.Data := CategoryData;
    Nodes.AddObject(string(AName), result);
  end;

begin
  Used := TStringList.Create;
  Nodes := TStringList.Create;
  try
    // Collect the categories used by the policies of this side, and all
    // their ancestors.
    for i := 0 to fTemplates.PolicyCount - 1 do
    begin
      Policy := fTemplates.GetPolicy(i);
      if (Policy.PolicyClass <> AClass) then
        Continue;
      CategoryName := Policy.ParentCategory;
      while (CategoryName <> '') and (Used.IndexOf(string(CategoryName)) < 0) do
      begin
        Used.Add(string(CategoryName));
        Category := fTemplates.FindCategory(CategoryName);
        if Assigned(Category) then
          CategoryName := Category.ParentName
        else
          CategoryName := '';
      end;
    end;

    // Add the categories in a stable order, parents before children.
    for i := 0 to fTemplates.CategoryCount - 1 do
    begin
      Category := fTemplates.GetCategory(i);
      if (Used.IndexOf(string(Category.QualifiedName)) >= 0) then
        EnsureNode(Category.QualifiedName);
    end;

    // Categories referenced by a policy but absent from the ADMX files.
    for i := 0 to Used.Count - 1 do
      EnsureNode(RawUtf8(Used[i]));

    // Policies without a parent category are shown at the root.
    if Assigned(ARoot) and (ARoot.Count > 0) then
      ARoot.Expand(False);
  finally
    FreeAndNil(Nodes);
    FreeAndNil(Used);
  end;
end;

function TFrmGPOPolicyEditor.CompareGPONodes(Node1, Node2: TTreeNode): Integer;
begin
  // Keep "All Settings" as the first child of Administrative Templates.
  if Node1.Data = TREE_ALL_SETTINGS then
    Exit(-1);
  if Node2.Data = TREE_ALL_SETTINGS then
    Exit(1);
  result := CompareText(Node1.Text, Node2.Text);
end;

procedure TFrmGPOPolicyEditor.BuildTree;
var
  MachineRoot, UserRoot: TTreeNode;

  function AddSide(const ACaption: string; ARootTag: Pointer;
    AClass: TADMXPolicyClass): TTreeNode;
  var
    SidePolicies, SideAdmin, SideAll: TTreeNode;
  begin
    result := fTree.Items.Add(nil, ACaption);
    result.Data := ARootTag;
    SidePolicies := fTree.Items.AddChild(result, 'Policies');
    SideAdmin := fTree.Items.AddChild(SidePolicies,
      'Administrative Templates');
    SideAll := fTree.Items.AddChild(SideAdmin, 'All Settings');
    SideAll.Data := TREE_ALL_SETTINGS;
    AddCategories(SideAdmin, AClass);
    SidePolicies.Expand(False);
    SideAdmin.Expand(False);
  end;

begin
  fLoading := True;
  try
    fTree.Items.BeginUpdate;
    try
      fTree.Items.Clear;
      MachineRoot := AddSide('Computer Configuration', TREE_MACHINE_ROOT,
        apcMachine);
      UserRoot := AddSide('User Configuration', TREE_USER_ROOT, apcUser);

      fTree.CustomSort(@CompareGPONodes);
      MachineRoot.Expand(False);
      UserRoot.Expand(False);
      fTree.Selected := MachineRoot;
    finally
      fTree.Items.EndUpdate;
    end;
  finally
    fLoading := False;
  end;

  FillPolicyList;
end;

function TFrmGPOPolicyEditor.SelectedClass: TADMXPolicyClass;
var
  Node: TTreeNode;
begin
  result := apcMachine;
  Node := fTree.Selected;
  while Assigned(Node) and Assigned(Node.Parent) do
    Node := Node.Parent;
  if Assigned(Node) and (Node.Data = TREE_USER_ROOT) then
    result := apcUser;
end;

function TFrmGPOPolicyEditor.SelectedCategory: RawUtf8;
var
  Category: TADMXCategory;
begin
  result := '';
  if not Assigned(fTree.Selected) or not Assigned(fTree.Selected.Parent) then
    Exit;

  // The fixed nodes (root, Policies, Administrative Templates, All Settings)
  // show every setting of their side.
  if (fTree.Selected.Data = nil) or
     (fTree.Selected.Data = TREE_MACHINE_ROOT) or
     (fTree.Selected.Data = TREE_USER_ROOT) or
     (fTree.Selected.Data = TREE_ALL_SETTINGS) then
    Exit;

  Category := TADMXCategory(fTree.Selected.Data);
  if Assigned(Category) then
    result := Category.QualifiedName;
end;

procedure TFrmGPOPolicyEditor.FillPolicyList;
var
  i: Integer;
  Policy: TADMXPolicy;
  Item, CurrentItem: TListItem;
  Side: TADMXPolicyClass;
  CategoryName, Query: RawUtf8;
  State: TADMXPolicyState;
  Count: Integer;
  SearchMode: Boolean;
  SelectedPolicy: TADMXPolicy;

  function PolicyStateText(APolicy: TADMXPolicy): RawUtf8;
  begin
    State := PolicyState(APolicy);
    result := ADMXPolicyStateText(State);
  end;

begin
  fLoading := True;
  Count := 0;
  CurrentItem := nil;
  SelectedPolicy := fCurrentPolicy;
  Query := '';
  if Assigned(fSearchEdit) then
    Query := RawUtf8(Trim(fSearchEdit.Text));
  SearchMode := (Query <> '');
  try
    fPolicyList.Items.BeginUpdate;
    try
      fPolicyList.Items.Clear;
      Side := SelectedClass;
      CategoryName := SelectedCategory;
      for i := 0 to fTemplates.PolicyCount - 1 do
      begin
        Policy := fTemplates.GetPolicy(i);
        if SearchMode then
        begin
          // Search across all templates and both Computer/User sides.
          if not fTemplates.PolicyMatchesSearch(Policy, Query) then
            Continue;
        end
        else
        begin
          if (Policy.PolicyClass <> Side) then
            Continue;
          if (CategoryName <> '') and
             not SameText(Policy.ParentCategory, CategoryName) then
            Continue;
        end;
        Item := fPolicyList.Items.Add;
        Item.Caption := string(ADMXPolicyText(Policy));
        Item.SubItems.Add(string(PolicyStateText(Policy)));
        Item.SubItems.Add(string(PolicyLocation(Policy)));
        Item.Data := Policy;
        if (Policy = SelectedPolicy) then
          CurrentItem := Item;
        Inc(Count);
      end;
      if Assigned(CurrentItem) then
        fPolicyList.Selected := CurrentItem;
    finally
      fPolicyList.Items.EndUpdate;
    end;

    if SearchMode then
    begin
      if (Count = 0) then
        fStatusLabel.Caption := FormatUtf8('No settings match "%".', [Query])
      else
        fStatusLabel.Caption := FormatUtf8('% setting(s) match "%".',
          [Count, Query]);
    end
    else if (Count = 0) then
      fStatusLabel.Caption := 'No settings in the selected node.'
    else
      fStatusLabel.Caption := FormatUtf8('% setting(s) shown', [Count]);
  finally
    fLoading := False;
  end;

  if Assigned(SelectedPolicy) and not Assigned(CurrentItem) then
    LoadPolicy(nil);
end;

function TFrmGPOPolicyEditor.PolicyLocation(APolicy: TADMXPolicy): RawUtf8;
var
  Category: TADMXCategory;
  Path: RawUtf8;
begin
  result := '';
  if not Assigned(APolicy) then
    Exit;
  if (APolicy.PolicyClass = apcUser) then
    result := 'User Configuration'
  else
    result := 'Computer Configuration';
  if not Assigned(fTemplates) then
    Exit;
  Category := fTemplates.FindCategory(APolicy.ParentCategory);
  if Assigned(Category) then
  begin
    Path := fTemplates.CategoryPath(Category);
    if (Path <> '') then
      result := result + ' \ Administrative Templates \ ' + Path;
  end;
end;

procedure TFrmGPOPolicyEditor.SearchChanged(Sender: TObject);
begin
  if fLoading then
    Exit;
  FillPolicyList;
end;

procedure TFrmGPOPolicyEditor.ClearSearchClick(Sender: TObject);
var
  Handler: TNotifyEvent;
begin
  if not Assigned(fSearchEdit) or (fSearchEdit.Text = '') then
    Exit;
  Handler := fSearchEdit.OnChange;
  fSearchEdit.OnChange := nil;
  try
    fSearchEdit.Text := '';
  finally
    fSearchEdit.OnChange := Handler;
  end;
  FillPolicyList;
end;

procedure TFrmGPOPolicyEditor.TreeChanged(Sender: TObject; Node: TTreeNode);
begin
  if fLoading then
    Exit;
  LoadPolicy(nil);
  FillPolicyList;
end;

function TFrmGPOPolicyEditor.CurrentPol: TGPRegPol;
begin
  if Assigned(fCurrentPolicy) and (fCurrentPolicy.PolicyClass = apcUser) then
    result := fUserPol
  else
    result := fMachinePol;
end;

function TFrmGPOPolicyEditor.PolicyState(
  APolicy: TADMXPolicy): TADMXPolicyState;
var
  Pol: TGPRegPol;
begin
  result := apsNotConfigured;
  if not Assigned(APolicy) then
    Exit;
  if APolicy.PolicyClass = apcUser then
    Pol := fUserPol
  else
    Pol := fMachinePol;
  if not Assigned(Pol) then
    Exit;

  result := fTemplates.PolicyState(Pol, APolicy);
end;

procedure TFrmGPOPolicyEditor.ClearElements;
var
  i: Integer;
begin
  for i := 0 to High(fElementControls) do
    fElementControls[i].Free;
  fElementControls := nil;
  fElementIDs := nil;

  // Remove the labels as well (they are not tracked in fElementControls).
  while (fElementPanel.ControlCount > 0) do
    fElementPanel.Controls[0].Free;

  fElementPanel.Height := 0;
end;

function EnumItemValue(AElement: TADMXElement; AIndex: Integer): RawUtf8;
begin
  result := '';
  if (AIndex >= 0) and (AIndex <= High(AElement.EnumItems)) then
    result := AElement.EnumItems[AIndex].Value.Value;
end;

function EnumItemText(AElement: TADMXElement; AIndex: Integer): RawUtf8;
begin
  result := '';
  if (AIndex >= 0) and (AIndex <= High(AElement.EnumItems)) then
  begin
    result := Trim(AElement.EnumItems[AIndex].DisplayName);
    if (result = '') then
      result := AElement.EnumItems[AIndex].Value.Value;
  end;
end;

procedure TFrmGPOPolicyEditor.LoadPolicy(APolicy: TADMXPolicy);
var
  i, j, Y, ItemIndex: Integer;
  Element: TADMXElement;
  LabelControl: TLabel;
  CheckBox: TCheckBox;
  SpinEdit: TSpinEdit;
  Edit: TEdit;
  ComboBox: TComboBox;
  Memo: TMemo;
  Control: TControl;
  Value: RawUtf8;
  Lines: TStringList;
begin
  fCurrentPolicy := APolicy;
  FreeAndNil(fCurrentConfig);
  ClearElements;
  fExplain.Lines.Clear;

  if not Assigned(APolicy) then
  begin
    fPolicyTitle.Caption := 'Select a setting to edit it.';
    fStateCombo.ItemIndex := 0;
    fStateCombo.Enabled := False;
    Exit;
  end;

  fPolicyTitle.Caption := string(ADMXPolicyText(APolicy));
  fCurrentConfig := TADMXPolicyConfig.Create;
  if not fTemplates.LoadPolicyConfig(CurrentPol, APolicy, fCurrentConfig) then
    fCurrentConfig.State := apsNotConfigured;

  fStateCombo.Enabled := True;
  fStateCombo.ItemIndex := Ord(fCurrentConfig.State);
  fExplain.Lines.Text := string(APolicy.Explain);

  Y := 8;
  for i := 0 to High(APolicy.Elements) do
  begin
    Element := APolicy.Elements[i];

    LabelControl := TLabel.Create(Self);
    LabelControl.Parent := fElementPanel;
    LabelControl.Left := 8;
    LabelControl.Top := Y;
    LabelControl.Width := fElementPanel.ClientWidth - 16;
    LabelControl.Anchors := [akLeft, akTop, akRight];
    LabelControl.Caption := string(Element.LabelText);
    Inc(Y, 20);

    Control := nil;
    case Element.Kind of
      aekBoolean:
        begin
          CheckBox := TCheckBox.Create(Self);
          CheckBox.Parent := fElementPanel;
          CheckBox.Left := 8;
          CheckBox.Top := Y;
          CheckBox.Width := fElementPanel.ClientWidth - 16;
          CheckBox.Anchors := [akLeft, akTop, akRight];
          CheckBox.Caption := 'Enabled';
          CheckBox.Checked := SameText(
            fCurrentConfig.GetValue(Element.ID, Element.DefaultValue), '1') or
            SameText(fCurrentConfig.GetValue(Element.ID, Element.DefaultValue), 'true');
          Control := CheckBox;
          Inc(Y, 28);
        end;
      aekDecimal:
        begin
          SpinEdit := TSpinEdit.Create(Self);
          SpinEdit.Parent := fElementPanel;
          SpinEdit.Left := 8;
          SpinEdit.Top := Y;
          SpinEdit.Width := 140;
          if Element.HasMin then
            SpinEdit.MinValue := Element.MinValue
          else
            SpinEdit.MinValue := 0;
          if Element.HasMax then
            SpinEdit.MaxValue := Element.MaxValue
          else
            SpinEdit.MaxValue := High(Integer);
          SpinEdit.Value := StrToIntDef(
            string(fCurrentConfig.GetValue(Element.ID, Element.DefaultValue)), 0);
          Control := SpinEdit;
          Inc(Y, 30);
        end;
      aekText:
        begin
          Edit := TEdit.Create(Self);
          Edit.Parent := fElementPanel;
          Edit.Left := 8;
          Edit.Top := Y;
          Edit.Width := fElementPanel.ClientWidth - 16;
          Edit.Anchors := [akLeft, akTop, akRight];
          Edit.Text := string(fCurrentConfig.GetValue(Element.ID,
            Element.DefaultValue));
          Control := Edit;
          Inc(Y, 30);
        end;
      aekEnum:
        begin
          ComboBox := TComboBox.Create(Self);
          ComboBox.Parent := fElementPanel;
          ComboBox.Left := 8;
          ComboBox.Top := Y;
          ComboBox.Width := fElementPanel.ClientWidth - 16;
          ComboBox.Anchors := [akLeft, akTop, akRight];
          ComboBox.Style := csDropDownList;
          for j := 0 to High(Element.EnumItems) do
            ComboBox.Items.Add(string(EnumItemText(Element, j)));
          Value := fCurrentConfig.GetValue(Element.ID, '');
          ItemIndex := 0;
          for j := 0 to High(Element.EnumItems) do
            if SameText(Element.EnumItems[j].Value.Value, Value) then
            begin
              ItemIndex := j;
              Break;
            end;
          ComboBox.ItemIndex := ItemIndex;
          Control := ComboBox;
          Inc(Y, 30);
        end;
      aekList, aekMultiText:
        begin
          Memo := TMemo.Create(Self);
          Memo.Parent := fElementPanel;
          Memo.Left := 8;
          Memo.Top := Y;
          Memo.Width := fElementPanel.ClientWidth - 16;
          Memo.Height := 70;
          Memo.Anchors := [akLeft, akTop, akRight];
          Memo.ScrollBars := ssBoth;
          Value := fCurrentConfig.GetValue(Element.ID, '');
          if (Value <> '') then
          begin
            Lines := TStringList.Create;
            try
              Lines.Text := StringReplace(string(Value), #10, LineEnding,
                [rfReplaceAll]);
              Memo.Lines.Assign(Lines);
            finally
              FreeAndNil(Lines);
            end;
          end;
          Control := Memo;
          Inc(Y, 78);
        end;
    end;

    if Assigned(Control) then
    begin
      SetLength(fElementIDs, Length(fElementIDs) + 1);
      fElementIDs[High(fElementIDs)] := Element.ID;
      SetLength(fElementControls, Length(fElementControls) + 1);
      fElementControls[High(fElementControls)] := Control;
    end;
  end;

  fElementPanel.Height := Y + 8;
  UpdateElementEnabled;
end;

procedure TFrmGPOPolicyEditor.UpdateElementEnabled;
var
  i: Integer;
  AEnabled: Boolean;
begin
  AEnabled := (fStateCombo.ItemIndex = Ord(apsEnabled));
  for i := 0 to High(fElementControls) do
    fElementControls[i].Enabled := AEnabled;
  fScrollBox.Enabled := Assigned(fCurrentPolicy);
end;

procedure TFrmGPOPolicyEditor.StateChanged(Sender: TObject);
begin
  UpdateElementEnabled;
end;

procedure TFrmGPOPolicyEditor.PolicyListSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
begin
  if fLoading then
    Exit;
  if Assigned(fPolicyList.Selected) then
    LoadPolicy(TADMXPolicy(fPolicyList.Selected.Data))
  else
    LoadPolicy(nil);
end;

function TFrmGPOPolicyEditor.CollectConfig: TADMXPolicyConfig;
var
  i: Integer;
  Element: TADMXElement;
  Lines: TStringList;
  Value: RawUtf8;
  j: Integer;
begin
  result := TADMXPolicyConfig.Create;
  result.State := TADMXPolicyState(fStateCombo.ItemIndex);
  if not Assigned(fCurrentPolicy) then
    Exit;

  for i := 0 to High(fCurrentPolicy.Elements) do
  begin
    Element := fCurrentPolicy.Elements[i];
    if (i > High(fElementControls)) then
      Break;

    case Element.Kind of
      aekBoolean:
        if TCheckBox(fElementControls[i]).Checked then
          result.SetValue(Element.ID, '1')
        else
          result.SetValue(Element.ID, '0');
      aekDecimal:
        result.SetValue(Element.ID,
          RawUtf8(IntToStr(TSpinEdit(fElementControls[i]).Value)));
      aekText:
        result.SetValue(Element.ID, RawUtf8(TEdit(fElementControls[i]).Text));
      aekEnum:
        result.SetValue(Element.ID,
          EnumItemValue(Element, TComboBox(fElementControls[i]).ItemIndex));
      aekList, aekMultiText:
        begin
          Lines := TStringList.Create;
          try
            Lines.Assign(TMemo(fElementControls[i]).Lines);
            Value := '';
            for j := 0 to Lines.Count - 1 do
            begin
              if (j > 0) then
                Value := Value + #10;
              Value := Value + RawUtf8(Lines[j]);
            end;
            result.SetValue(Element.ID, Value);
          finally
            FreeAndNil(Lines);
          end;
        end;
    end;
  end;
end;

procedure TFrmGPOPolicyEditor.PolicyListResize(Sender: TObject);
var
  NewWidth: Integer;
begin
  if not Assigned(fPolicyList) or (fPolicyList.Columns.Count < 3) then
    Exit;
  NewWidth := fPolicyList.ClientWidth - fPolicyList.Columns[1].Width -
    fPolicyList.Columns[2].Width - 4;
  if (NewWidth < 200) then
    NewWidth := 200;
  fPolicyList.Columns[0].Width := NewWidth;
end;

procedure TFrmGPOPolicyEditor.ApplyClick(Sender: TObject);
var
  Config: TADMXPolicyConfig;
  Pol: TGPRegPol;
begin
  if not Assigned(fCurrentPolicy) then
  begin
    MessageDlg('Group Policy', 'Select a policy first.', mtInformation,
      [mbOK], 0);
    Exit;
  end;

  Pol := CurrentPol;
  if not Assigned(Pol) then
  begin
    MessageDlg('Group Policy', 'The Registry.pol of this side is not loaded.',
      mtError, [mbOK], 0);
    Exit;
  end;

  Config := CollectConfig;
  try
    if not fTemplates.ApplyPolicy(Pol, fCurrentPolicy, Config.State, Config) then
    begin
      MessageDlg('Group Policy', 'Unable to apply the policy.', mtError,
        [mbOK], 0);
      Exit;
    end;
  finally
    FreeAndNil(Config);
  end;

  if fCurrentPolicy.PolicyClass = apcUser then
    fUserModified := True
  else
    fMachineModified := True;

  if Assigned(fPolicyList.Selected) then
    fPolicyList.Selected.SubItems[0] :=
      string(ADMXPolicyStateText(PolicyState(fCurrentPolicy)));

  fStatusLabel.Caption := FormatUtf8('Policy "%" applied. Save the GPO to write it to the SYSVOL.',
    [ADMXPolicyText(fCurrentPolicy)]);
end;

procedure TFrmGPOPolicyEditor.BrowseClick(Sender: TObject);
var
  InitialDirectory, SelectedDirectory: string;
begin
  InitialDirectory := fPathEdit.Text;
  if SelectDirectory('Select the PolicyDefinitions folder',
    InitialDirectory, SelectedDirectory) then
  begin
    fPathEdit.Text := SelectedDirectory;
    fPathChanged := True;
    LoadTemplates;
  end;
end;

procedure TFrmGPOPolicyEditor.ReloadClick(Sender: TObject);
begin
  fPathChanged := True;
  LoadTemplates(True);
end;

procedure TFrmGPOPolicyEditor.CloseClick(Sender: TObject);
begin
  Close;
end;

end.
