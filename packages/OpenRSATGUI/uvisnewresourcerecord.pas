unit uvisnewresourcerecord;

{$mode objfpc}{$H+}

interface

uses
  Classes,
  SysUtils,
  Forms,
  Controls,
  Graphics,
  Dialogs,
  ComCtrls,
  ExtCtrls,
  Buttons,
  StdCtrls,
  EditBtn,
  ActnList,
  mormot.net.dns,
  mormot.net.ldap,
  mormot.core.log,
  mormot.core.base,
  ursatldapclient,
  udns,
  ulog;

type

  { TVisNewResourceRecord }

  TVisNewResourceRecord = class(TForm)
    Action_Cancel: TAction;
    Action_OK: TAction;
    ActionList1: TActionList;
    BitBtn1: TBitBtn;
    BitBtn2: TBitBtn;
    BitBtn_MXBrowse: TBitBtn;
    BitBtn_PTRBrowse: TBitBtn;
    BitBtn_CNAMEFQDNTARGET: TBitBtn;
    CheckBox1: TCheckBox;
    CheckBox_PTRAllowAny: TCheckBox;
    CheckBox_CNAMEDelete: TCheckBox;
    CheckBox_CNAMEAllow: TCheckBox;
    CheckBox_APtr: TCheckBox;
    CheckBox_ADelete: TCheckBox;
    CheckBox_AAllow: TCheckBox;
    ComboBox1: TComboBox;
    ComboBox2: TComboBox;
    Edit1: TEdit;
    Edit2: TEdit;
    Edit3: TEdit;
    Edit4: TEdit;
    Edit5: TEdit;
    Edit_MXHost: TEdit;
    Edit_MXFQDN: TEdit;
    Edit_MXMailServer: TEdit;
    Edit_MXPriority: TEdit;
    Edit_PTRHost: TEdit;
    Edit_PTRFQDN: TEdit;
    Edit_PTRHostname: TEdit;
    Edit_CNAMEAlias: TEdit;
    Edit_CNAMEFQDN: TEdit;
    Edit_CNAMEFQDNTARGET: TEdit;
    Edit_CNAMETimestamp: TEdit;
    Edit_AHost: TEdit;
    Edit_AFQDN: TEdit;
    Edit_AIPAddress: TEdit;
    Edit_ATimestamp: TEdit;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    Label5: TLabel;
    Label6: TLabel;
    Label7: TLabel;
    Label8: TLabel;
    Label_MXHost: TLabel;
    Label_MXDefault: TLabel;
    Label_MXFQDN: TLabel;
    Label_MXMailServer: TLabel;
    Label_MXPriority: TLabel;
    Label_PTRHost: TLabel;
    Label_PTRFQDN: TLabel;
    Label_PTRHostname: TLabel;
    Label_PTRAllowAny: TLabel;
    Label_CNAMEAlias: TLabel;
    Label_APtr: TLabel;
    Label_ADelete: TLabel;
    Label_ATimestamp: TLabel;
    Label_AAllow: TLabel;
    Label_CNAMEFQDN: TLabel;
    Label_CNAMEFQDNTARGET: TLabel;
    Label_CNAMETimestamp: TLabel;
    Label_CNAMEDelete: TLabel;
    Label_CNAMEAllow: TLabel;
    Label_AHost: TLabel;
    Label_AFQDN: TLabel;
    Label_AIPAddress: TLabel;
    PageControl1: TPageControl;
    Panel1: TPanel;
    TS_SRV: TTabSheet;
    TS_MX: TTabSheet;
    TS_PTR: TTabSheet;
    TS_CNAME: TTabSheet;
    TS_A: TTabSheet;
    procedure Action_OKExecute(Sender: TObject);
    procedure ComboBox1Change(Sender: TObject);
    procedure Edit_AHostChange(Sender: TObject);
    procedure Edit_AIPAddressChange(Sender: TObject);
    procedure Edit_CNAMEAliasChange(Sender: TObject);
    procedure Edit_MXHostChange(Sender: TObject);
    procedure Edit_PTRHostChange(Sender: TObject);
    procedure Label_CNAMEDeleteClick(Sender: TObject);
    procedure Label_CNAMEAllowClick(Sender: TObject);
    procedure TS_AShow(Sender: TObject);
    procedure TS_CNAMEShow(Sender: TObject);
    procedure TS_MXShow(Sender: TObject);
    procedure TS_PTRShow(Sender: TObject);
    procedure TS_SRVShow(Sender: TObject);
  private
    fRecordType: TDnsResourceRecord;
    fSerial: Cardinal;
    fLdapClient: TRsatLdapClient;
    fDcPrefix: String;
    fDistinguishedName: String;
    fDomainName: RawUtf8;
    fLog: TSynLogClass;
    fEditMode: Boolean;
    fObjectName: String;
    fNodeName: String;
    fOldRawData: RawByteString;
    fOriginalRecord: TDNSRecord;

    function UpdateFQDN(HostName: RawUtf8): RawUtf8;

    function BuildDistinguishedName(const HostName: String): String;
    function CreateOrUpdateRecord(const dnsRecord: TDNSRecord; const DistinguishedName: String): Boolean;
    function ReplaceRecord(const dnsRecord: TDNSRecord): Boolean;
    function SaveRecord(const dnsRecord: TDNSRecord; const HostName: String): Boolean;

    function OKExecuteA(var dnsRecord: TDNSRecord): Boolean;
    function OKExecuteCNAME(var dnsRecord: TDNSRecord): Boolean;
    function OKExecutePTR(var dnsRecord: TDNSRecord): Boolean;
    function OKExecuteMX(var dnsRecord: TDNSRecord): Boolean;
    function OKExecuteSRV(var dnsRecord: TDNSRecord): Boolean;

    procedure LoadExistingRecord;
    procedure DisableNameEdition;
  public
    constructor Create(TheOwner: TComponent; RecordType: TDnsResourceRecord; Serial: Cardinal; LdapClient: TRsatLdapClient; distinguishedName, dcPrefix: String); reintroduce;
    constructor CreateForEdit(TheOwner: TComponent; LdapClient: TRsatLdapClient; const ZoneDistinguishedName, ObjectDistinguishedName, NodeName: String; const RawData: RawByteString); reintroduce;

  end;

implementation
uses
  mormot.core.text,
  ursatldapclientui,
  ucommon;

{$R *.lfm}

{ TVisNewResourceRecord }

procedure TVisNewResourceRecord.Label_CNAMEDeleteClick(Sender: TObject);
begin
  CheckBox_CNAMEDelete.Checked := not CheckBox_CNAMEDelete.Checked;
end;

procedure TVisNewResourceRecord.Action_OKExecute(Sender: TObject);
var
  DnsRecord: TDNSRecord;
  Saved: Boolean;
begin
  if Assigned(fLog) then
    fLog.Add.Log(sllTrace, 'OK', Self);

  ModalResult := mrNone;

  if fEditMode then
    DnsRecord := fOriginalRecord
  else
  begin
    DnsRecord.RecType := Ord(fRecordType);
    DnsRecord.Version := $05;
    DnsRecord.Rank := $f0;
    DnsRecord.Flags := $00;
    DnsRecord.Serial := fSerial;
    DnsRecord.TtlSeconds := $e10; // To be defined
    DnsRecord.Reserved := $00;
    DnsRecord.Timestamp := $00;   // To be defined
  end;

  Saved := False;
  case fRecordType of
    drrA, drrAAAA: Saved := OKExecuteA(DnsRecord);
    drrCNAME: Saved := OKExecuteCNAME(DnsRecord);
    drrPTR: Saved := OKExecutePTR(DnsRecord);
    drrMX: Saved := OKExecuteMX(DnsRecord);
    drrSRV: Saved := OKExecuteSRV(DnsRecord);
  end;

  if Saved then
    ModalResult := mrOK;
end;

procedure TVisNewResourceRecord.ComboBox1Change(Sender: TObject);
begin
  case ComboBox1.Text of
    '_finger': Edit4.Text := '79';
    '_ftp': Edit4.Text := '21';
    '_http': Edit4.Text := '80';
    '_kerberos': Edit4.Text := '88';
    '_ldap': Edit4.Text := '389';
    '_msdcs': Edit4.Text := '389';
    '_nntp': Edit4.Text := '119';
    '_telnet': Edit4.Text := '23';
    '_whois': Edit4.Text := '43';
  end;
end;

procedure TVisNewResourceRecord.Edit_AHostChange(Sender: TObject);
begin
  Edit_AFQDN.Text := UpdateFQDN(Edit_AHost.Text);
end;

procedure TVisNewResourceRecord.Edit_AIPAddressChange(Sender: TObject);
begin
  if fRecordType = drrAAAA then
    Action_OK.Enabled := IsValidIP6(Edit_AIPAddress.Text)
  else
    Action_OK.Enabled := IsValidIP4(Edit_AIPAddress.Text);
end;

procedure TVisNewResourceRecord.Edit_CNAMEAliasChange(Sender: TObject);
begin
  Edit_CNAMEFQDN.Text := UpdateFQDN(Edit_CNAMEAlias.Text);
end;

procedure TVisNewResourceRecord.Edit_MXHostChange(Sender: TObject);
begin
  Edit_MXFQDN.Text := UpdateFQDN(Edit_MXHost.Text);
end;

procedure TVisNewResourceRecord.Edit_PTRHostChange(Sender: TObject);
begin
  Edit_PTRFQDN.Text := UpdateFQDN(Edit_PTRHost.Text);
end;

procedure TVisNewResourceRecord.Label_CNAMEAllowClick(Sender: TObject);
begin
  CheckBox_CNAMEAllow.Checked := not CheckBox_CNAMEAllow.Checked;
end;

procedure TVisNewResourceRecord.TS_AShow(Sender: TObject);
begin
  Edit_AHostChange(Sender);
  Edit_AIPAddressChange(Sender);
end;

procedure TVisNewResourceRecord.TS_CNAMEShow(Sender: TObject);
begin
  Edit_CNAMEAliasChange(Sender);
end;

procedure TVisNewResourceRecord.TS_MXShow(Sender: TObject);
begin
  Edit_MXHostChange(Sender);
end;

procedure TVisNewResourceRecord.TS_PTRShow(Sender: TObject);
begin
  Edit_PTRHostChange(Sender);
end;

procedure TVisNewResourceRecord.TS_SRVShow(Sender: TObject);
begin
  Edit1.Text := fDomainName;
end;

function TVisNewResourceRecord.UpdateFQDN(HostName: RawUtf8): RawUtf8;
begin
  result := FormatUtf8('%.', [fDomainName]);
  if fDcPrefix <> '' then
    result := FormatUtf8('%.%', [fDcPrefix, result]);
  if HostName <> '' then
    result := FormatUtf8('%.%', [HostName, result]);
end;

function TVisNewResourceRecord.BuildDistinguishedName(const HostName: String): String;
var
  s: String;
begin
  if fEditMode then
    Exit(fObjectName);

  s := HostName;
  if (s = '') and (fDcPrefix = '') then
    s := '@';
  result := Format('DC=%s%s,%s', [s, fDcPrefix, fDistinguishedName]);
end;

function TVisNewResourceRecord.CreateOrUpdateRecord(
  const dnsRecord: TDNSRecord; const DistinguishedName: String): Boolean;
var
  LdapObj: TLdapResult;
  NewAttribute: TLdapAttribute;
  ARawByteString: RawByteString;
  NewAttributeList: TLdapAttributeList;
  BytesArray: Array[0..$ffff] of Byte;
  Len: Integer;
  BakOnError: TNotifyEvent;
begin
  // Check if object exists
  result := False;

  Len := DNSRecordRecordToBytes(PByteArray(@BytesArray[0])^, dnsRecord);
  if Len <= 0 then
    Exit;

  SetLength(ARawByteString, Len);
  Move(BytesArray[0], ARawByteString[1], Len);

  BakOnError := fLdapClient.OnError;
  fLdapClient.OnError := nil;
  try
    LdapObj := fLdapClient.SearchObject(DistinguishedName, '', ['dnsRecord']);
  finally
    fLdapClient.OnError := BakOnError;
  end;
  if Assigned(LdapObj) then
  begin
    NewAttribute := TLdapAttribute.Create('dnsRecord', atUndefined);
    try
      NewAttribute.Add(ARawByteString);
      if not fLdapClient.Modify(DistinguishedName, lmoAdd, NewAttribute) then
      begin
        if Assigned(fLog) then
          fLog.Add.Log(sllError, 'Ldap Modify Error: %', [fLdapClient.ResultString]);
        Exit;
      end;
    finally
      FreeAndNil(NewAttribute);
    end;
  end
  else
  begin
    NewAttributeList := TLdapAttributeList.Create;
    try
      NewAttribute := NewAttributeList.Add('objectClass', 'top');
      NewAttribute.Add('dnsNode');

      NewAttributeList.Add('dnsRecord', ARawByteString);

      if not fLdapClient.Add(DistinguishedName, NewAttributeList) then
      begin
        if Assigned(fLog) then
          fLog.Add.Log(sllError, 'Ldap Add Error: %', [fLdapClient.ResultString], Self);
        Exit;
      end;
    finally
      FreeAndNil(NewAttributeList);
    end;
  end;
  result := True;
end;

function TVisNewResourceRecord.ReplaceRecord(const dnsRecord: TDNSRecord): Boolean;
var
  BytesArray: Array[0..$ffff] of Byte;
  NewRawData: RawByteString;
  Len: Integer;
begin
  result := False;
  Len := DNSRecordRecordToBytes(PByteArray(@BytesArray[0])^, dnsRecord);
  if Len <= 0 then
    Exit;

  SetLength(NewRawData, Len);
  Move(BytesArray[0], NewRawData[1], Len);

  if NewRawData = fOldRawData then
    Exit(True);

  if not fLdapClient.Modify(fObjectName, [
    Modifier(lmoDelete, 'dnsRecord', fOldRawData),
    Modifier(lmoAdd, 'dnsRecord', NewRawData)
  ]) then
  begin
    if Assigned(fLog) then
      fLog.Add.Log(sllError, 'Ldap Modify Error: %', [fLdapClient.ResultString], Self);
    ShowLdapModifyError(fLdapClient);
    Exit;
  end;
  result := True;
end;

function TVisNewResourceRecord.SaveRecord(const dnsRecord: TDNSRecord;
  const HostName: String): Boolean;
begin
  if fEditMode then
    result := ReplaceRecord(dnsRecord)
  else
    result := CreateOrUpdateRecord(dnsRecord, BuildDistinguishedName(HostName));
end;

function TVisNewResourceRecord.OKExecuteA(var dnsRecord: TDNSRecord): Boolean;
var
  A: TRRA;
  AAAA: TRRAAAA;
begin
  result := False;
  try
    if fRecordType = drrAAAA then
    begin
      DNSRRAAAABuild(AAAA, Edit_AIPAddress.Text);
      Move(AAAA, dnsRecord.RData[0], SizeOf(TRRAAAA));
      dnsRecord.DataLength := SizeOf(TRRAAAA);
    end
    else
    begin
      DNSRRABuild(A, Edit_AIPAddress.Text);
      dnsRecord.DataLength := Word(DNSRRARecordToBytes(PByteArray(@dnsRecord.RData[0])^, A));
    end;
  except
    on E: ExceptionInvalidIPFormat do
    begin
      if Assigned(fLog) then
        fLog.Add.Log(sllError, 'Invalid IP format: %', [E.Message], Self);
      MessageDlg(rsTitleInvalidFormat, rsInvalidIpFormat, mtError, mbOKCancel, 0);
      Exit;
    end;
  end;
  result := SaveRecord(dnsRecord, Edit_AHost.Text);
end;

function TVisNewResourceRecord.OKExecuteCNAME(var dnsRecord: TDNSRecord): Boolean;
var
  CNAME: TRRCname;
begin
  result := False;
  DNSRRCNAMEBuild(CNAME, Edit_CNAMEFQDNTARGET.Text);
  dnsRecord.DataLength := Word(DNSRRCNAMERecordToBytes(PByteArray(@dnsRecord.RData[0])^, CNAME));
  result := SaveRecord(dnsRecord, Edit_CNAMEAlias.Text);
end;

function TVisNewResourceRecord.OKExecutePTR(var dnsRecord: TDNSRecord): Boolean;
var
  APTR: TRRPTR;
begin
  result := False;
  DNSRRPTRBuild(APTR, Edit_PTRHostname.Text);
  dnsRecord.DataLength := Word(DNSRRPTRRecordToBytes(PByteArray(@dnsRecord.RData[0])^, APTR));
  result := SaveRecord(dnsRecord, Edit_PTRHost.Text);
end;

function TVisNewResourceRecord.OKExecuteMX(var dnsRecord: TDNSRecord): Boolean;
var
  MX: TRRMX;
begin
  result := False;
  DNSRRMXBuild(MX, Edit_MXMailServer.Text, StrToInt(Edit_MXPriority.Text));
  dnsRecord.DataLength := Word(DNSRRMXRecordToBytes(PByteArray(@dnsRecord.RData[0])^, MX));
  result := SaveRecord(dnsRecord, Edit_MXHost.Text);
end;

function TVisNewResourceRecord.OKExecuteSRV(var dnsRecord: TDNSRecord): Boolean;
var
  SRV: TRRSRV;
  s: String;
begin
  result := False;
  DNSRRSRVBuild(SRV, StrToInt(Edit2.Text), StrToint(Edit3.Text), StrToInt(Edit4.Text), Edit5.Text);
  dnsRecord.DataLength := Word(DNSRRSRVRecordToBytes(PByteArray(@dnsRecord.RData[0])^, SRV));

  s := '';
  if ComboBox1.Text <> '' then
    s := ComboBox1.Text;
  if ComboBox2.Text <> '' then
  begin
    if s = '' then
      s := ComboBox2.Text
    else
      s := Format('%s.%s', [s, ComboBox2.Text]);
  end;
  result := SaveRecord(dnsRecord, s);
end;

procedure TVisNewResourceRecord.LoadExistingRecord;
var
  Data: RawUtf8;
  CNAME: TRRCname;
  APTR: TRRPTR;
  MX: TRRMX;
  SRV: TRRSRV;
  p: SizeInt;
begin
  Data := DNSRecordDataToString(fOriginalRecord);
  case fRecordType of
    drrA, drrAAAA:
    begin
      if fNodeName = '@' then
        Edit_AHost.Text := ''
      else
        Edit_AHost.Text := fNodeName;
      Edit_AHostChange(nil);
      Edit_AIPAddress.Text := Data;
      Edit_AIPAddressChange(nil);
    end;
    drrCNAME:
    begin
      if fNodeName = '@' then
        Edit_CNAMEAlias.Text := ''
      else
        Edit_CNAMEAlias.Text := fNodeName;
      Edit_CNAMEAliasChange(nil);
      if DNSRRCNAMEBytesToRecord(CNAME, PByteArray(@fOriginalRecord.RData[0])^) then
        Data := DNSRRCNAMEToString(CNAME);
      Edit_CNAMEFQDNTARGET.Text := Data;
    end;
    drrPTR:
    begin
      Edit_PTRHost.Text := fNodeName;
      Edit_PTRHostChange(nil);
      if DNSRRPTRBytesToRecord(APTR, PByteArray(@fOriginalRecord.RData[0])^) then
        Data := DNSRRPTRToString(APTR);
      Edit_PTRHostname.Text := Data;
    end;
    drrMX:
    begin
      if fNodeName = '@' then
        Edit_MXHost.Text := ''
      else
        Edit_MXHost.Text := fNodeName;
      Edit_MXHostChange(nil);
      if DNSRRMXBytesToRecord(MX, PByteArray(@fOriginalRecord.RData[0])^) then
      begin
        Edit_MXMailServer.Text := DNSCOUNTNAMEToString(MX.Exchange);
        Edit_MXPriority.Text := IntToStr(MX.Preference);
      end;
    end;
    drrSRV:
    begin
      p := Pos('.', fNodeName);
      if p > 0 then
      begin
        ComboBox1.Text := Copy(fNodeName, 1, p - 1);
        ComboBox2.Text := Copy(fNodeName, p + 1, Length(fNodeName) - p);
      end
      else
        ComboBox1.Text := fNodeName;
      Edit1.Text := fDomainName;
      if DNSRRSRVBytesToRecord(SRV, PByteArray(@fOriginalRecord.RData[0])^) then
      begin
        Edit2.Text := IntToStr(SRV.wPriority);
        Edit3.Text := IntToStr(SRV.wWeight);
        Edit4.Text := IntToStr(SRV.wPort);
        Edit5.Text := DNSCOUNTNAMEToString(SRV.nameTarget);
      end;
    end;
  end;
end;

procedure TVisNewResourceRecord.DisableNameEdition;
begin
  Edit_AHost.Enabled := False;
  Edit_CNAMEAlias.Enabled := False;
  Edit_PTRHost.Enabled := False;
  Edit_MXHost.Enabled := False;
  ComboBox1.Enabled := False;
  ComboBox2.Enabled := False;
end;

constructor TVisNewResourceRecord.Create(TheOwner: TComponent;
  RecordType: TDnsResourceRecord; Serial: Cardinal;
  LdapClient: TRsatLdapClient; distinguishedName, dcPrefix: String);
var
  pairs: TNameValueDNs;
begin
  Inherited Create(TheOwner);

  fLog := TOpenRSATLog;
  if Assigned(fLog) then
    fLog.Add.Log(sllTrace, 'Create', Self);

  fEditMode := False;
  fSerial := Serial;
  fLdapClient := LdapClient;
  fDcPrefix := dcPrefix;
  fRecordType := RecordType;
  fDistinguishedName := distinguishedName;
  if ParseDN(fDistinguishedName, pairs) then
    fDomainName := pairs[0].Value;

  // Disable active page
  PageControl1.ActivePage := nil;

  if Assigned(fLog) then
    fLog.Add.Log(sllInfo, 'Record Type: %', [fRecordType], Self);

  // Active a page
  case fRecordType of
    drrCNAME: PageControl1.ActivePage := TS_CNAME;
    drrA, drrAAAA: PageControl1.ActivePage := TS_A;
    drrMX: PageControl1.ActivePage := TS_MX;
    drrPTR: PageControl1.ActivePage := TS_PTR;
    drrSRV: PageControl1.ActivePage := TS_SRV;
  end;
  // Show active page
  if Assigned(PageControl1.ActivePage) then
    PageControl1.ActivePage.TabVisible := True
  else
    Close;
end;

constructor TVisNewResourceRecord.CreateForEdit(TheOwner: TComponent;
  LdapClient: TRsatLdapClient; const ZoneDistinguishedName,
  ObjectDistinguishedName, NodeName: String; const RawData: RawByteString);
var
  pairs: TNameValueDNs;
begin
  Inherited Create(TheOwner);

  fLog := TOpenRSATLog;
  if Assigned(fLog) then
    fLog.Add.Log(sllTrace, 'CreateForEdit', Self);

  fEditMode := True;
  fLdapClient := LdapClient;
  fDcPrefix := '';
  fDistinguishedName := ZoneDistinguishedName;
  fObjectName := ObjectDistinguishedName;
  fNodeName := NodeName;
  fOldRawData := RawData;

  if ParseDN(fDistinguishedName, pairs) then
    if Length(pairs) > 0 then
      fDomainName := pairs[0].Value;

  if not DNSRecordBytesToRecord(fOriginalRecord, PByteArray(RawData)^, Length(RawData)) then
  begin
    ModalResult := mrCancel;
    Exit;
  end;
  fRecordType := TDnsResourceRecord(fOriginalRecord.RecType);
  fSerial := fOriginalRecord.Serial;

  Caption := rsDNSRecordEditTitle;

  // Disable active page
  PageControl1.ActivePage := nil;

  // Active a page
  case fRecordType of
    drrCNAME: PageControl1.ActivePage := TS_CNAME;
    drrA, drrAAAA: PageControl1.ActivePage := TS_A;
    drrMX: PageControl1.ActivePage := TS_MX;
    drrPTR: PageControl1.ActivePage := TS_PTR;
    drrSRV: PageControl1.ActivePage := TS_SRV;
  end;
  if Assigned(PageControl1.ActivePage) then
    PageControl1.ActivePage.TabVisible := True;

  LoadExistingRecord;
  DisableNameEdition;
end;

end.

