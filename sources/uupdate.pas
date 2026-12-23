unit uupdate;

{$mode ObjFPC}{$H+}

interface

uses
  Classes, SysUtils, Forms, Dialogs, Controls, StdCtrls, ComCtrls, ExtCtrls,
  LCLType, Process,
  mormot.core.base, mormot.core.text, mormot.core.os, mormot.core.variants,
  mormot.core.json, mormot.core.buffers, mormot.net.client,
  mormot.crypt.secure, ulog;

procedure CheckForUpdates(AOwner: TComponent; const ACurrentVersion: string;
  AInteractive: Boolean);

implementation

const
  UPDATE_REPO = 'ValverdeVinicius/OpenRSAT';
  GITHUB_LATEST_RELEASE_URL =
    'https://api.github.com/repos/' + UPDATE_REPO + '/releases/latest';

type
  TUpdateAsset = record
    Name: RawUtf8;
    Url: RawUtf8;
    Size: Int64;
    Digest: RawUtf8;
  end;

  TUpdateAssetDynArray = array of TUpdateAsset;

  TUpdateInfo = record
    LatestVersion: RawUtf8;
    TagName: RawUtf8;
    ReleaseUrl: RawUtf8;
    ReleaseNotes: RawUtf8;
    AssetName: RawUtf8;
    AssetUrl: RawUtf8;
    AssetSize: Int64;
    AssetDigest: RawUtf8;
    ChecksumUrl: RawUtf8;
  end;

  TUpdateCheckThread = class(TThread)
  private
    fInfo: TUpdateInfo;
    fError: RawUtf8;
    fSuccess: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create;
    property Info: TUpdateInfo read fInfo;
    property Error: RawUtf8 read fError;
    property Success: Boolean read fSuccess;
  end;

  TUpdateDownloadThread = class(TThread)
  private
    fUrl: RawUtf8;
    fDestFile: TFileName;
    fAssetName: RawUtf8;
    fChecksumUrl: RawUtf8;
    fAssetDigest: RawUtf8;
    fProgressCurrent: Int64;
    fProgressTotal: Int64;
    fError: RawUtf8;
    fSuccess: Boolean;
    procedure OnDownloadProgress(Sender: TStreamRedirect);
  protected
    procedure Execute; override;
  public
    constructor Create(const AUrl: RawUtf8; const ADestFile: TFileName;
      const AAssetName, AChecksumUrl, AAssetDigest: RawUtf8);
    property ProgressCurrent: Int64 read fProgressCurrent;
    property ProgressTotal: Int64 read fProgressTotal;
    property Error: RawUtf8 read fError;
    property Success: Boolean read fSuccess;
  end;

  TUpdateProgressForm = class(TForm)
  private
    fLabel: TLabel;
    fProgressBar: TProgressBar;
    fLatestVersion: string;
  public
    constructor CreateProgress(AOwner: TComponent; const AVersion: string);
    procedure UpdateProgress(ACurrent, ATotal: Int64);
  end;

  TUpdatePhase = (upIdle, upChecking, upDownloading);

  TUpdateOperation = class(TComponent)
  private
    fTimer: TTimer;
    fThread: TThread;
    fPhase: TUpdatePhase;
    fInteractive: Boolean;
    fCurrentVersion: string;
    fInfo: TUpdateInfo;
    fDownloadFile: TFileName;
    fProgressForm: TUpdateProgressForm;
    procedure TimerTick(Sender: TObject);
    procedure FinishOperation;
    procedure ShowProgressForm;
    procedure HideProgressForm;
    function ApplyDownloadedUpdate(out AError: RawUtf8): Boolean;
    function GetBusy: Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function Start(const ACurrentVersion: string;
      AInteractive: Boolean): Boolean;
    property Busy: Boolean read GetBusy;
  end;

var
  GUpdateOperation: TUpdateOperation = nil;

function NormalizeVersion(const AVersion: RawUtf8): RawUtf8;
var
  i: Integer;
begin
  result := Trim(AVersion);
  if (result <> '') and (result[1] in ['v', 'V']) then
    Delete(result, 1, 1);
  i := Pos('-', result);
  if i > 0 then
    result := Copy(result, 1, i - 1);
  i := Pos('+', result);
  if i > 0 then
    result := Copy(result, 1, i - 1);
  result := Trim(result);
end;

function CompareVersions(const A, B: RawUtf8): Integer;
var
  SA, SB: RawUtf8;
  IA, IB, VA, VB: Integer;
begin
  SA := NormalizeVersion(A);
  SB := NormalizeVersion(B);
  IA := 1;
  IB := 1;
  while (IA <= Length(SA)) or (IB <= Length(SB)) do
  begin
    VA := 0;
    while (IA <= Length(SA)) and (SA[IA] in ['0'..'9']) do
    begin
      VA := VA * 10 + Ord(SA[IA]) - Ord('0');
      Inc(IA);
    end;
    VB := 0;
    while (IB <= Length(SB)) and (SB[IB] in ['0'..'9']) do
    begin
      VB := VB * 10 + Ord(SB[IB]) - Ord('0');
      Inc(IB);
    end;
    if VA < VB then
      Exit(-1);
    if VA > VB then
      Exit(1);
    if IA <= Length(SA) then
      Inc(IA);
    if IB <= Length(SB) then
      Inc(IB);
  end;
  result := 0;
end;

function JsonText(ADoc: PDocVariantData; const AName: RawUtf8): RawUtf8;
begin
  result := '';
  if Assigned(ADoc) and ADoc^.Exists(AName) then
    result := ADoc^.U[AName];
end;

function IsTransientHttpStatus(AStatus: Integer): Boolean;
begin
  result := (AStatus = 0) or (AStatus = 400) or (AStatus = 408) or
    (AStatus = 425) or (AStatus = 429) or (AStatus >= 500);
end;

function Sha256FromDigest(const ADigest: RawUtf8): RawUtf8;
begin
  result := '';
  if (Length(ADigest) > 7) and
     SameText(Copy(ADigest, 1, 7), 'sha256:') then
    result := Trim(Copy(ADigest, 8, MaxInt));
  if Length(result) <> 64 then
    result := '';
end;

function HttpGetText(const AUrl, AHeader: RawUtf8;
  out ABody: RawByteString; out AError: RawUtf8): Integer;
const
  MAX_ATTEMPTS = 5;
var
  Client: TSimpleHttpClient;
  Attempt: Integer;
begin
  result := 0;
  ABody := '';
  AError := '';
  for Attempt := 1 to MAX_ATTEMPTS do
  begin
    Client := TSimpleHttpClient.Create(False);
    try
      try
        if Assigned(Client.Options) then
          Client.Options^.UserAgent := 'OpenRSAT';
        result := Client.Request(AUrl, 'GET', AHeader, '', '', 0);
        ABody := Client.Body;
        if result = 200 then
        begin
          AError := '';
          Exit;
        end;
        AError := FormatUtf8('HTTP % from %: %',
          [result, AUrl, Client.LastError]);
      except
        on E: Exception do
        begin
          result := 0;
          ABody := '';
          AError := E.Message;
        end;
      end;
    finally
      Client.Free;
    end;
    if (Attempt >= MAX_ATTEMPTS) or
       not IsTransientHttpStatus(result) then
      Break;
    Sleep(1000 shl (Attempt - 1)); // 1s, 2s, 4s, 8s
  end;
end;

function WantedAssetNames: TRawUtf8DynArray;
var
  Count: Integer;
  procedure Add(const AName: RawUtf8);
  begin
    SetLength(result, Count + 1);
    result[Count] := AName;
    Inc(Count);
  end;
begin
  result := nil;
  Count := 0;
  {$IFDEF WINDOWS}
    {$IFDEF CPU64}
  Add('OpenRSAT-win64.msi');
  Add('OpenRSAT-windows-x64.msi');
  Add('OpenRSAT-win64.exe');
  Add('OpenRSAT-windows-x64.exe');
    {$ELSE}
  Add('OpenRSAT-win32.exe');
  Add('OpenRSAT-windows-x86.exe');
    {$ENDIF}
  {$ELSE}
    {$IFDEF DARWIN}
      {$IFDEF CPUAARCH64}
  Add('OpenRSAT-macos-arm64.dmg');
      {$ELSE}
  Add('OpenRSAT-macos-x64.dmg');
      {$ENDIF}
    {$ELSE}
      {$IFDEF CPUAARCH64}
  Add('OpenRSAT-linux-arm64');
      {$ELSE}
        {$IFDEF CPU64}
  Add('OpenRSAT-linux-x64');
        {$ELSE}
          {$IFDEF CPUARM}
  Add('OpenRSAT-linux-arm32');
          {$ELSE}
  Add('OpenRSAT-linux-i386');
          {$ENDIF}
        {$ENDIF}
      {$ENDIF}
    {$ENDIF}
  {$ENDIF}
end;

function FetchLatestRelease(out AInfo: TUpdateInfo;
  out AError: RawUtf8): Boolean;
var
  Body: RawByteString;
  Status: Integer;
  VariantDoc: Variant;
  Doc, Assets, AssetDoc: PDocVariantData;
  AssetsList: TUpdateAssetDynArray;
  Wanted: TRawUtf8DynArray;
  i, j: Integer;
  AssetItem: TUpdateAsset;
begin
  result := False;
  FillChar(AInfo, SizeOf(AInfo), 0);
  AError := '';
  Status := HttpGetText(GITHUB_LATEST_RELEASE_URL,
    'Accept: application/vnd.github+json', Body, AError);
  if (Status <> 200) or (Body = '') then
  begin
    if AError = '' then
      AError := FormatUtf8('GitHub API returned HTTP %', [Status]);
    Exit;
  end;
  if not _Json(Body, VariantDoc, JSON_FAST) then
  begin
    AError := 'Invalid JSON response from GitHub.';
    Exit;
  end;
  if not _SafeObject(VariantDoc, Doc) then
  begin
    AError := 'Unexpected JSON response from GitHub.';
    Exit;
  end;

  AInfo.TagName := JsonText(Doc, 'tag_name');
  AInfo.LatestVersion := NormalizeVersion(AInfo.TagName);
  AInfo.ReleaseUrl := JsonText(Doc, 'html_url');
  AInfo.ReleaseNotes := JsonText(Doc, 'body');
  if (AInfo.TagName = '') or (AInfo.LatestVersion = '') then
  begin
    AError := 'The GitHub release has no version tag.';
    Exit;
  end;

  AssetsList := nil;
  if Doc^.Exists('assets') then
  begin
    Assets := Doc^.A['assets'];
    if Assigned(Assets) then
      for i := 0 to Assets^.Count - 1 do
      begin
        AssetDoc := Assets^._[i];
        if not Assigned(AssetDoc) then
          Continue;
        AssetItem.Name := JsonText(AssetDoc, 'name');
        AssetItem.Url := JsonText(AssetDoc, 'browser_download_url');
        AssetItem.Digest := JsonText(AssetDoc, 'digest');
        if AssetDoc^.Exists('size') then
          AssetItem.Size := AssetDoc^.I['size']
        else
          AssetItem.Size := 0;
        if (AssetItem.Name = '') or (AssetItem.Url = '') then
          Continue;
        SetLength(AssetsList, Length(AssetsList) + 1);
        AssetsList[High(AssetsList)] := AssetItem;
        if SameText(AssetItem.Name, 'SHA256SUMS') then
          AInfo.ChecksumUrl := AssetItem.Url;
      end;
  end;

  Wanted := WantedAssetNames;
  for j := 0 to High(Wanted) do
    for i := 0 to High(AssetsList) do
      if SameText(AssetsList[i].Name, Wanted[j]) then
      begin
        AInfo.AssetName := AssetsList[i].Name;
        AInfo.AssetUrl := AssetsList[i].Url;
        AInfo.AssetSize := AssetsList[i].Size;
        AInfo.AssetDigest := AssetsList[i].Digest;
        Exit(True);
      end;

  AError := FormatUtf8(
    'No update asset found for this platform in release %.', [AInfo.TagName]);
end;

function ParseChecksumForFile(const AText: RawUtf8;
  const AFileName: RawUtf8; out AHash: RawUtf8): Boolean;
var
  Lines: TStringList;
  i, p: Integer;
  Line, FileName: string;
begin
  result := False;
  AHash := '';
  Lines := TStringList.Create;
  try
    Lines.Text := string(AText);
    for i := 0 to Lines.Count - 1 do
    begin
      Line := Trim(Lines[i]);
      if Line = '' then
        Continue;
      p := Pos(' ', Line);
      if p = 0 then
        p := Pos(#9, Line);
      if p <= 1 then
        Continue;
      AHash := Trim(Copy(Line, 1, p - 1));
      FileName := Trim(Copy(Line, p + 1, MaxInt));
      if (FileName <> '') and (FileName[1] = '*') then
        Delete(FileName, 1, 1);
      if SameText(ExtractFileName(FileName), string(AFileName)) then
        Exit(True);
    end;
    AHash := '';
  finally
    Lines.Free;
  end;
end;

function ShellQuote(const AValue: string): string;
begin
  result := '''' + StringReplace(AValue, '''', '''\''''', [rfReplaceAll]) + '''';
end;

function RunDetachedProcess(const AExecutable: string;
  const AParams: array of string): Boolean;
var
  Process: TProcess;
  Param: string;
begin
  result := False;
  Process := TProcess.Create(nil);
  try
    Process.Executable := AExecutable;
    for Param in AParams do
      Process.Parameters.Add(Param);
    Process.ShowWindow := swoHIDE;
    {$IFDEF WINDOWS}
    Process.Options := [poNoConsole];
    {$ELSE}
    Process.Options := [poNewProcessGroup];
    {$ENDIF}
    try
      Process.Execute;
      result := True;
    except
      result := False;
    end;
  finally
    Process.Free;
  end;
end;

function DirectoryIsWritable(const ADirectory: TFileName): Boolean;
var
  Probe: TFileName;
  Stream: TFileStream;
begin
  result := False;
  if (ADirectory = '') or not DirectoryExists(ADirectory) then
    Exit;
  Probe := IncludeTrailingPathDelimiter(ADirectory) +
    '.openrsat-write-test-' + IntToStr(GetCurrentProcessId);
  try
    Stream := TFileStream.Create(Probe, fmCreate);
    try
      result := True;
    finally
      Stream.Free;
    end;
    DeleteFile(Probe);
  except
    result := False;
  end;
end;

function RunProcessAndWait(const AExecutable: string;
  const AParams: array of string; out AOutput: RawUtf8;
  out AExitCode: Integer): Boolean;
var
  Process: TProcess;
  Stream: TStringStream;
  Param: string;
begin
  result := False;
  AOutput := '';
  AExitCode := -1;
  Process := TProcess.Create(nil);
  Stream := TStringStream.Create('');
  try
    Process.Executable := AExecutable;
    for Param in AParams do
      Process.Parameters.Add(Param);
    Process.Options := [poUsePipes, poStderrToOutPut];
    Process.ShowWindow := swoHIDE;
    try
      Process.Execute;
      Stream.CopyFrom(Process.Output, 0);
      Process.WaitOnExit;
      AExitCode := Process.ExitStatus;
      AOutput := Trim(Stream.DataString);
      result := AExitCode = 0;
    except
      on E: Exception do
      begin
        AOutput := E.Message;
        result := False;
      end;
    end;
  finally
    Stream.Free;
    Process.Free;
  end;
end;

function FindPkexec: string;
begin
  result := '';
  if FileExists('/usr/bin/pkexec') then
    Exit('/usr/bin/pkexec');
  if FileExists('/bin/pkexec') then
    Exit('/bin/pkexec');
end;

function InstallUpdateWithPkexec(const ADownloaded, ATarget: TFileName;
  out AError: RawUtf8): Boolean;
{$IFDEF UNIX}
const
  PRIVILEGED_INSTALL_SCRIPT =
    'tmp="$2.update.$$"; trap ''rm -f "$tmp"'' EXIT; ' +
    'install -m 0755 "$1" "$tmp" && mv -f "$tmp" "$2" && trap - EXIT';
var
  Pkexec: string;
  Output: RawUtf8;
  ExitCode: Integer;
begin
  result := False;
  AError := '';
  Pkexec := FindPkexec;
  if Pkexec = '' then
  begin
    AError := FormatUtf8(
      'OpenRSAT is installed in a protected directory ("%") and pkexec/polkit is not available. Update using your package manager (deb/rpm) or run OpenRSAT from a writable folder.',
      [ExtractFileDir(ATarget)]);
    Exit;
  end;
  if not RunProcessAndWait(Pkexec, ['/bin/sh', '-c', PRIVILEGED_INSTALL_SCRIPT,
    'openrsat-update', ADownloaded, ATarget], Output, ExitCode) then
  begin
    case ExitCode of
      126:
        AError := 'Administrator authentication was cancelled or not allowed.';
      127:
        AError := 'Unable to start pkexec/polkit to install the update.';
    else
      if Output <> '' then
        AError := FormatUtf8('Unable to install update to "%": %',
          [ATarget, Output])
      else
        AError := FormatUtf8(
          'Unable to install update to "%" (pkexec exit code %).',
          [ATarget, ExitCode]);
    end;
    Exit;
  end;
  result := True;
end;
{$ELSE}
begin
  result := False;
  AError := FormatUtf8('Unable to write update to "%".',
    [ExtractFileDir(ATarget)]);
end;
{$ENDIF}

function PrepareMsiRestart(const ADownloaded, ATarget: TFileName;
  out AError: RawUtf8): Boolean;
{$IFDEF WINDOWS}
var
  Lines: TStringList;
  ScriptFile: TFileName;
  Pid: string;
{$ENDIF}
begin
  result := False;
  AError := '';
  {$IFDEF WINDOWS}
  Pid := IntToStr(GetCurrentProcessId);
  Lines := TStringList.Create;
  try
    ScriptFile := IncludeTrailingPathDelimiter(GetTempDir) +
      'openrsat-msi-update-' + Pid + '.cmd';
    Lines.Add('@echo off');
    Lines.Add(':wait');
    Lines.Add('tasklist /FI "PID eq ' + Pid + '" 2>NUL | find "' + Pid +
      '" >NUL');
    Lines.Add('if not errorlevel 1 (');
    Lines.Add('  ping -n 2 127.0.0.1 >NUL');
    Lines.Add('  goto wait');
    Lines.Add(')');
    Lines.Add('msiexec.exe /i "' + ADownloaded + '" /passive /norestart');
    Lines.Add('del /f /q "' + ADownloaded + '" >NUL 2>&1');
    Lines.Add('start "" "' + ATarget + '"');
    Lines.Add('exit /b 0');
    try
      Lines.SaveToFile(ScriptFile);
    except
      on E: Exception do
      begin
        AError := E.Message;
        Exit;
      end;
    end;
    result := RunDetachedProcess('cmd.exe', ['/c', ScriptFile]);
    if not result then
      AError := 'Unable to start the MSI update helper.';
  finally
    Lines.Free;
  end;
  {$ELSE}
  AError := 'MSI updates are only supported on Windows.';
  {$ENDIF}
end;

function PrepareRestart(const ADownloaded, ATarget: TFileName;
  out AError: RawUtf8): Boolean;
var
  Lines: TStringList;
  ScriptFile, ANewFile: TFileName;
  Pid: string;
  PrivilegedInstallation: Boolean;
begin
  result := False;
  AError := '';
  PrivilegedInstallation := False;

  {$IFDEF UNIX}
  if not DirectoryIsWritable(ExtractFileDir(ATarget)) then
  begin
    if not InstallUpdateWithPkexec(ADownloaded, ATarget, AError) then
      Exit;
    PrivilegedInstallation := True;
  end;
  {$ENDIF}

  ANewFile := ATarget + '.update';
  if not PrivilegedInstallation then
  begin
    if FileExists(ANewFile) and not DeleteFile(ANewFile) then
    begin
      AError := FormatUtf8('Unable to remove old update file "%".', [ANewFile]);
      Exit;
    end;
    try
      if not CopyFile(ADownloaded, ANewFile, False) then
      begin
        AError := FormatUtf8('Unable to copy update to "%".', [ANewFile]);
        Exit;
      end;
    except
      on E: Exception do
      begin
        AError := E.Message;
        Exit;
      end;
    end;
  end;

  Pid := IntToStr(GetCurrentProcessId);
  Lines := TStringList.Create;
  try
    {$IFDEF WINDOWS}
    ScriptFile := IncludeTrailingPathDelimiter(GetTempDir) +
      'openrsat-update-' + Pid + '.cmd';
    Lines.Add('@echo off');
    Lines.Add(':wait');
    Lines.Add('tasklist /FI "PID eq ' + Pid + '" 2>NUL | find "' + Pid +
      '" >NUL');
    Lines.Add('if not errorlevel 1 (');
    Lines.Add('  ping -n 2 127.0.0.1 >NUL');
    Lines.Add('  goto wait');
    Lines.Add(')');
    Lines.Add(':copy');
    Lines.Add('move /Y "' + ANewFile + '" "' + ATarget + '" >NUL 2>&1');
    Lines.Add('if errorlevel 1 (');
    Lines.Add('  ping -n 2 127.0.0.1 >NUL');
    Lines.Add('  goto copy');
    Lines.Add(')');
    Lines.Add('start "" "' + ATarget + '"');
    Lines.Add('exit /b');
    try
      Lines.SaveToFile(ScriptFile);
    except
      on E: Exception do
      begin
        AError := E.Message;
        Exit;
      end;
    end;
    result := RunDetachedProcess('cmd.exe', ['/c', ScriptFile]);
    {$ELSE}
    ScriptFile := IncludeTrailingPathDelimiter(GetTempDir) +
      'openrsat-update-' + Pid + '.sh';
    Lines.Add('#!/bin/sh');
    Lines.Add('while kill -0 ' + Pid + ' 2>/dev/null; do sleep 1; done');
    Lines.Add('sleep 1');
    if not PrivilegedInstallation then
    begin
      Lines.Add('mv -f ' + ShellQuote(ANewFile) + ' ' +
        ShellQuote(ATarget));
      Lines.Add('chmod +x ' + ShellQuote(ATarget));
    end;
    Lines.Add(ShellQuote(ATarget) + ' >/dev/null 2>&1 &');
    Lines.Add('rm -f -- ' + ShellQuote(ScriptFile));
    try
      Lines.SaveToFile(ScriptFile);
    except
      on E: Exception do
      begin
        AError := E.Message;
        Exit;
      end;
    end;
    result := RunDetachedProcess('/bin/sh', [ScriptFile]);
    {$ENDIF}
    if not result then
      AError := 'Unable to start the restart helper.';
  finally
    Lines.Free;
  end;
end;

{ TUpdateCheckThread }

constructor TUpdateCheckThread.Create;
begin
  inherited Create(True);
  FreeOnTerminate := False;
  fError := '';
  fSuccess := False;
end;

procedure TUpdateCheckThread.Execute;
begin
  try
    fSuccess := FetchLatestRelease(fInfo, fError);
  except
    on E: Exception do
    begin
      fSuccess := False;
      fError := E.Message;
    end;
  end;
end;

{ TUpdateDownloadThread }

constructor TUpdateDownloadThread.Create(const AUrl: RawUtf8;
  const ADestFile: TFileName; const AAssetName, AChecksumUrl,
  AAssetDigest: RawUtf8);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  fUrl := AUrl;
  fDestFile := ADestFile;
  fAssetName := AAssetName;
  fChecksumUrl := AChecksumUrl;
  fAssetDigest := AAssetDigest;
  fProgressCurrent := 0;
  fProgressTotal := 0;
  fError := '';
  fSuccess := False;
end;

procedure TUpdateDownloadThread.OnDownloadProgress(Sender: TStreamRedirect);
begin
  fProgressCurrent := Sender.ProcessedSize;
  fProgressTotal := Sender.ExpectedSize;
end;

procedure TUpdateDownloadThread.Execute;
const
  MAX_DOWNLOAD_ATTEMPTS = 5;
var
  Params: THttpClientSocketWGet;
  Body: RawByteString;
  Status, Attempt: Integer;
  ChecksumText, ExpectedHash, ActualHash, FetchError, LastError: RawUtf8;
  DestDir: string;
  Downloaded: Boolean;
begin
  try
    ExpectedHash := Sha256FromDigest(fAssetDigest);
    if (ExpectedHash = '') and (fChecksumUrl <> '') then
    begin
      Status := HttpGetText(fChecksumUrl, '', Body, FetchError);
      if Status <> 200 then
      begin
        fError := FormatUtf8('Unable to download SHA256SUMS: %', [FetchError]);
        Exit;
      end;
      ChecksumText := Body;
      if not ParseChecksumForFile(ChecksumText, fAssetName, ExpectedHash) then
      begin
        fError := FormatUtf8('No checksum found for % in SHA256SUMS.',
          [fAssetName]);
        Exit;
      end;
    end;

    DestDir := ExtractFileDir(fDestFile);
    if (DestDir <> '') and not DirectoryExists(DestDir) then
      ForceDirectories(DestDir);

    Downloaded := False;
    LastError := '';
    for Attempt := 1 to MAX_DOWNLOAD_ATTEMPTS do
    begin
      fProgressCurrent := 0;
      fProgressTotal := 0;
      if FileExists(fDestFile) then
        DeleteFile(fDestFile);
      if FileExists(fDestFile + '.part') then
        DeleteFile(fDestFile + '.part');

      Params.Clear;
      Params.Resume := False;
      Params.OnProgress := @OnDownloadProgress;
      Params.Hasher := TStreamRedirectSha256;
      Params.Hash := ExpectedHash;
      Params.TimeOutSec := 600;
      try
        Params.WGet(fUrl, fDestFile, '', nil, 15000, 5);
        if FileExists(fDestFile) then
        begin
          Downloaded := True;
          Break;
        end;
        LastError := 'The update file was not downloaded.';
      except
        on E: Exception do
        begin
          LastError := E.Message;
          if FileExists(fDestFile) then
            DeleteFile(fDestFile);
          if FileExists(fDestFile + '.part') then
            DeleteFile(fDestFile + '.part');
        end;
      end;
      if Attempt < MAX_DOWNLOAD_ATTEMPTS then
        Sleep(1000 shl (Attempt - 1)); // 1s, 2s, 4s, 8s
    end;

    if not Downloaded then
    begin
      if LastError = '' then
        LastError := 'The update file was not downloaded.';
      fError := LastError;
      Exit;
    end;

    if ExpectedHash <> '' then
    begin
      ActualHash := HashFileSha256(fDestFile);
      if not SameText(ActualHash, ExpectedHash) then
      begin
        DeleteFile(fDestFile);
        fError := 'SHA256 checksum mismatch.';
        Exit;
      end;
    end;
    fSuccess := True;
  except
    on E: Exception do
    begin
      fSuccess := False;
      fError := E.Message;
    end;
  end;
end;

{ TUpdateProgressForm }

constructor TUpdateProgressForm.CreateProgress(AOwner: TComponent;
  const AVersion: string);
begin
  inherited CreateNew(AOwner);
  fLatestVersion := AVersion;
  Caption := 'OpenRSAT update';
  BorderStyle := bsDialog;
  BorderIcons := [];
  Position := poScreenCenter;
  Width := 460;
  Height := 130;
  fLabel := TLabel.Create(Self);
  fLabel.Parent := Self;
  fLabel.AutoSize := False;
  fLabel.SetBounds(16, 12, 428, 44);
  fLabel.WordWrap := True;
  fLabel.Caption := Format('Downloading OpenRSAT %s...', [AVersion]);
  fProgressBar := TProgressBar.Create(Self);
  fProgressBar.Parent := Self;
  fProgressBar.SetBounds(16, 66, 428, 22);
  fProgressBar.Min := 0;
  fProgressBar.Max := 100;
  fProgressBar.Position := 0;
end;

procedure TUpdateProgressForm.UpdateProgress(ACurrent, ATotal: Int64);
var
  Percent: Int64;
begin
  if ATotal > 0 then
  begin
    Percent := (ACurrent * 100) div ATotal;
    if Percent > 100 then
      Percent := 100;
    fProgressBar.Style := pbstNormal;
    fProgressBar.Position := Percent;
    fLabel.Caption := Format(
      'Downloading OpenRSAT %s... %d%% (%d / %d MB)',
      [fLatestVersion, Percent, ACurrent div (1024 * 1024),
       ATotal div (1024 * 1024)]);
  end
  else
  begin
    fLabel.Caption := Format(
      'Downloading OpenRSAT %s... %d MB',
      [fLatestVersion, ACurrent div (1024 * 1024)]);
  end;
end;

{ TUpdateOperation }

constructor TUpdateOperation.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  fPhase := upIdle;
  fInteractive := False;
  fCurrentVersion := '';
  FillChar(fInfo, SizeOf(fInfo), 0);
  fDownloadFile := '';
  fProgressForm := nil;
  fTimer := TTimer.Create(Self);
  fTimer.Interval := 150;
  fTimer.Enabled := False;
  fTimer.OnTimer := @TimerTick;
end;

destructor TUpdateOperation.Destroy;
begin
  if Assigned(fTimer) then
  begin
    fTimer.Enabled := False;
    fTimer.OnTimer := nil;
  end;
  if Assigned(fThread) then
  begin
    fThread.Terminate;
    fThread.WaitFor;
    FreeAndNil(fThread);
  end;
  HideProgressForm;
  if GUpdateOperation = Self then
    GUpdateOperation := nil;
  inherited Destroy;
end;

function TUpdateOperation.Start(const ACurrentVersion: string;
  AInteractive: Boolean): Boolean;
var
  CheckThread: TUpdateCheckThread;
begin
  result := False;
  if fPhase <> upIdle then
    Exit;
  fCurrentVersion := ACurrentVersion;
  fInteractive := AInteractive;
  fPhase := upChecking;
  CheckThread := TUpdateCheckThread.Create;
  fThread := CheckThread;
  CheckThread.Start;
  fTimer.Enabled := True;
  result := True;
end;

procedure TUpdateOperation.FinishOperation;
begin
  fTimer.Enabled := False;
  fPhase := upIdle;
  fThread := nil;
  HideProgressForm;
end;

procedure TUpdateOperation.ShowProgressForm;
begin
  HideProgressForm;
  fProgressForm := TUpdateProgressForm.CreateProgress(Self,
    string(fInfo.LatestVersion));
  fProgressForm.Show;
  fProgressForm.Update;
end;

procedure TUpdateOperation.HideProgressForm;
begin
  if Assigned(fProgressForm) then
  begin
    fProgressForm.Hide;
    FreeAndNil(fProgressForm);
  end;
end;

function TUpdateOperation.GetBusy: Boolean;
begin
  result := fPhase <> upIdle;
end;

function TUpdateOperation.ApplyDownloadedUpdate(out AError: RawUtf8): Boolean;
var
  TargetFile: TFileName;
begin
  AError := '';
  TargetFile := ExpandFileName(ParamStr(0));
  if SameText(ExtractFileExt(string(fInfo.AssetName)), '.msi') then
    result := PrepareMsiRestart(fDownloadFile, TargetFile, AError)
  else
    result := PrepareRestart(fDownloadFile, TargetFile, AError);
end;

procedure TUpdateOperation.TimerTick(Sender: TObject);
var
  CheckThread: TUpdateCheckThread;
  DownloadThread: TUpdateDownloadThread;
  MessageText, Notes, DownloadExt: string;
  UpdateError: RawUtf8;
begin
  if fPhase = upChecking then
  begin
    if not Assigned(fThread) or not fThread.Finished then
      Exit;
    CheckThread := TUpdateCheckThread(fThread);
    CheckThread.WaitFor;
    fInfo := CheckThread.Info;
    UpdateError := CheckThread.Error;
    if not CheckThread.Success then
    begin
      FreeAndNil(fThread);
      FinishOperation;
      if fInteractive then
        MessageDlg(Format('Unable to check for updates: %s', [string(UpdateError)]),
          mtWarning, [mbOK], 0);
      Exit;
    end;
    FreeAndNil(fThread);

    if CompareVersions(fInfo.LatestVersion, fCurrentVersion) <= 0 then
    begin
      FinishOperation;
      if fInteractive then
        MessageDlg(Format('OpenRSAT is up to date (%s).', [fCurrentVersion]),
          mtInformation, [mbOK], 0);
      Exit;
    end;

    fTimer.Enabled := False;
    fPhase := upIdle;
    Notes := Trim(string(fInfo.ReleaseNotes));
    if Length(Notes) > 1500 then
      Notes := Copy(Notes, 1, 1500) + '...';
    MessageText := Format(
      'A new version of OpenRSAT is available: %s' + LineEnding +
      'Current version: %s' + LineEnding + LineEnding,
      [string(fInfo.LatestVersion), fCurrentVersion]);
    if Notes <> '' then
      MessageText := MessageText + 'Release notes:' + LineEnding + Notes +
        LineEnding + LineEnding;
    MessageText := MessageText + 'Download and install it now?';
    if MessageDlg(MessageText, mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
      Exit;

    DownloadExt := LowerCase(ExtractFileExt(string(fInfo.AssetName)));
    if DownloadExt = '' then
      DownloadExt := '.bin';
    fDownloadFile := IncludeTrailingPathDelimiter(GetTempDir) +
      'OpenRSAT-update-' + string(fInfo.LatestVersion) + DownloadExt;
    fPhase := upDownloading;
    DownloadThread := TUpdateDownloadThread.Create(fInfo.AssetUrl,
      fDownloadFile, fInfo.AssetName, fInfo.ChecksumUrl, fInfo.AssetDigest);
    fThread := DownloadThread;
    DownloadThread.Start;
    ShowProgressForm;
    fTimer.Enabled := True;
    Exit;
  end;

  if fPhase = upDownloading then
  begin
    if not Assigned(fThread) then
      Exit;
    DownloadThread := TUpdateDownloadThread(fThread);
    if Assigned(fProgressForm) then
      fProgressForm.UpdateProgress(DownloadThread.ProgressCurrent,
        DownloadThread.ProgressTotal);
    if not fThread.Finished then
      Exit;
    DownloadThread.WaitFor;
    UpdateError := DownloadThread.Error;
    if not DownloadThread.Success then
    begin
      FreeAndNil(fThread);
      FinishOperation;
      MessageDlg(Format('Unable to download the update: %s', [string(UpdateError)]),
        mtError, [mbOK], 0);
      Exit;
    end;
    FreeAndNil(fThread);
    fTimer.Enabled := False;
    fPhase := upIdle;
    HideProgressForm;

    if MessageDlg('The update was downloaded. Restart OpenRSAT now to apply it?',
      mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    begin
      MessageDlg(Format('The update file was saved to:%s%s',
        [LineEnding, fDownloadFile]), mtInformation, [mbOK], 0);
      Exit;
    end;
    if not ApplyDownloadedUpdate(UpdateError) then
    begin
      MessageDlg(Format('Unable to prepare the update: %s', [string(UpdateError)]),
        mtError, [mbOK], 0);
      Exit;
    end;
    Application.Terminate;
  end;
end;

procedure CheckForUpdates(AOwner: TComponent; const ACurrentVersion: string;
  AInteractive: Boolean);
begin
  if not AInteractive then
    if GetEnvironmentVariable('OPENRSAT_NO_UPDATE_CHECK') = '1' then
      Exit;
  if Assigned(GUpdateOperation) and (GUpdateOperation.Busy or
    (GUpdateOperation.Owner <> AOwner)) then
  begin
    if AInteractive and GUpdateOperation.Busy then
      MessageDlg('An update check is already in progress.',
        mtInformation, [mbOK], 0);
    Exit;
  end;
  if not Assigned(GUpdateOperation) then
    GUpdateOperation := TUpdateOperation.Create(AOwner);
  GUpdateOperation.Start(ACurrentVersion, AInteractive);
end;

end.
