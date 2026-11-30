unit ufrmgpocontainerselector;

{$mode objfpc}{$H+}

// Small container selector used to link a GPO to a domain or an OU.

interface

uses
  Classes,
  SysUtils,
  Forms,
  Controls,
  StdCtrls,
  ComCtrls,
  ExtCtrls,
  Graphics,
  Dialogs,
  mormot.core.base,
  mormot.core.text,
  mormot.core.variants,
  mormot.net.ldap;

type

  TGPOContainerEntry = record
    Name: RawUtf8;
    DistinguishedName: RawUtf8;
  end;

  { TFrmGPOContainerSelector }

  TFrmGPOContainerSelector = class(TForm)
  private
    fLdap: TLdapClient;
    fEntries: array of TGPOContainerEntry;
    fSearch: TEdit;
    fList: TListView;
    fStatus: TLabel;
    fOkButton: TButton;
    fCancelButton: TButton;

    procedure BuildControls;
    procedure LoadContainers;
    procedure RefreshList;
    procedure SearchChange(Sender: TObject);
    procedure ListDblClick(Sender: TObject);
    procedure OkClick(Sender: TObject);
  public
    constructor Create(AOwner: TComponent; ALdap: TLdapClient); reintroduce;
    function GetSelectedDN: RawUtf8;
    property SelectedDN: RawUtf8 read GetSelectedDN;
  end;

implementation

constructor TFrmGPOContainerSelector.Create(AOwner: TComponent;
  ALdap: TLdapClient);
begin
  inherited CreateNew(AOwner, 0);

  fLdap := ALdap;
  Caption := 'Select the container to link the GPO to';
  Width := 760;
  Height := 520;
  Position := poScreenCenter;
  BorderStyle := bsSizeable;

  BuildControls;
  LoadContainers;
  RefreshList;
end;

procedure TFrmGPOContainerSelector.BuildControls;
var
  TopPanel, BottomPanel: TPanel;
  LabelSearch: TLabel;
begin
  TopPanel := TPanel.Create(Self);
  TopPanel.Parent := Self;
  TopPanel.Align := alTop;
  TopPanel.Height := 38;
  TopPanel.BevelOuter := bvNone;

  LabelSearch := TLabel.Create(Self);
  LabelSearch.Parent := TopPanel;
  LabelSearch.Align := alLeft;
  LabelSearch.Width := 60;
  LabelSearch.Layout := tlCenter;
  LabelSearch.Caption := 'Search:';

  fSearch := TEdit.Create(Self);
  fSearch.Parent := TopPanel;
  fSearch.Align := alClient;
  fSearch.OnChange := @SearchChange;

  BottomPanel := TPanel.Create(Self);
  BottomPanel.Parent := Self;
  BottomPanel.Align := alBottom;
  BottomPanel.Height := 46;
  BottomPanel.BevelOuter := bvNone;

  fOkButton := TButton.Create(Self);
  fOkButton.Parent := BottomPanel;
  fOkButton.Align := alRight;
  fOkButton.Width := 100;
  fOkButton.Caption := 'OK';
  fOkButton.ModalResult := mrOk;
  fOkButton.OnClick := @OkClick;

  fCancelButton := TButton.Create(Self);
  fCancelButton.Parent := BottomPanel;
  fCancelButton.Align := alRight;
  fCancelButton.Width := 100;
  fCancelButton.Caption := 'Cancel';
  fCancelButton.ModalResult := mrCancel;

  fStatus := TLabel.Create(Self);
  fStatus.Parent := BottomPanel;
  fStatus.Align := alClient;
  fStatus.Layout := tlCenter;
  fStatus.Caption := '';

  fList := TListView.Create(Self);
  fList.Parent := Self;
  fList.Align := alClient;
  fList.ViewStyle := vsReport;
  fList.RowSelect := True;
  fList.ReadOnly := True;
  fList.HideSelection := False;
  fList.OnDblClick := @ListDblClick;
  with fList.Columns.Add do
  begin
    Caption := 'Name';
    Width := 250;
  end;
  with fList.Columns.Add do
  begin
    Caption := 'Distinguished name';
    Width := 450;
  end;
end;

procedure TFrmGPOContainerSelector.LoadContainers;
var
  Data: TDocVariantData;
  ObjectName: RawUtf8;
  P: PDocVariantData;
  Entry: Integer;
begin
  fEntries := nil;

  if not Assigned(fLdap) or not fLdap.Connected then
    Exit;

  // The domain root is always a valid link target.
  Entry := Length(fEntries);
  SetLength(fEntries, Entry + 1);
  fEntries[Entry].Name := fLdap.DefaultDN;
  fEntries[Entry].DistinguishedName := fLdap.DefaultDN;

  Data.Init;
  if not fLdap.SearchAllDocRaw(Data, fLdap.DefaultDN,
    '(objectClass=organizationalUnit)', ['name', 'distinguishedName'],
    [roAutoRange, roKnownValuesAsArray, roObjectNameAtRoot]) then
    Exit;

  for ObjectName in Data.Names do
  begin
    if (ObjectName = '') then
      Continue;
    P := Data.O[ObjectName];
    if not Assigned(P) then
      Continue;
    Entry := Length(fEntries);
    SetLength(fEntries, Entry + 1);
    fEntries[Entry].Name := P^.U['name'];
    if (fEntries[Entry].Name = '') then
      fEntries[Entry].Name := ObjectName;
    fEntries[Entry].DistinguishedName := P^.U['distinguishedName'];
    if (fEntries[Entry].DistinguishedName = '') then
      fEntries[Entry].DistinguishedName := ObjectName;
  end;
end;

procedure TFrmGPOContainerSelector.RefreshList;
var
  i: Integer;
  Filter, ItemText: RawUtf8;
  Item: TListItem;
begin
  Filter := RawUtf8(LowerCase(string(fSearch.Text)));
  fList.Items.BeginUpdate;
  try
    fList.Items.Clear;
    for i := 0 to High(fEntries) do
    begin
      ItemText := RawUtf8(LowerCase(string(fEntries[i].Name + ' ' +
        fEntries[i].DistinguishedName)));
      if (Filter <> '') and (Pos(Filter, ItemText) = 0) then
        Continue;
      Item := fList.Items.Add;
      Item.Caption := string(fEntries[i].Name);
      Item.SubItems.Add(string(fEntries[i].DistinguishedName));
    end;
  finally
    fList.Items.EndUpdate;
  end;
  fStatus.Caption := FormatUtf8('% container(s)', [fList.Items.Count]);
end;

procedure TFrmGPOContainerSelector.SearchChange(Sender: TObject);
begin
  RefreshList;
end;

procedure TFrmGPOContainerSelector.ListDblClick(Sender: TObject);
begin
  if Assigned(fList.Selected) then
    ModalResult := mrOk;
end;

procedure TFrmGPOContainerSelector.OkClick(Sender: TObject);
begin
  if not Assigned(fList.Selected) then
  begin
    MessageDlg('Group Policy', 'Select a container first.', mtInformation,
      [mbOK], 0);
    ModalResult := mrNone;
  end;
end;

function TFrmGPOContainerSelector.GetSelectedDN: RawUtf8;
begin
  result := '';
  if Assigned(fList.Selected) and (fList.Selected.SubItems.Count > 0) then
    result := RawUtf8(fList.Selected.SubItems[0]);
end;

end.
