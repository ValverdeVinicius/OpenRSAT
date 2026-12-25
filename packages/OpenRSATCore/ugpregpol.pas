unit ugpregpol;

{$mode objfpc}{$H+}

interface

uses
  Classes,
  SysUtils,
  StrUtils,
  mormot.core.base,
  mormot.core.text,
  mormot.core.unicode,
  ugpocore;

const
  // Registry value types (winreg.h)
  REG_NONE = 0;
  REG_SZ = 1;
  REG_EXPAND_SZ = 2;
  REG_BINARY = 3;
  REG_DWORD = 4;
  REG_DWORD_BIG_ENDIAN = 5;
  REG_LINK = 6;
  REG_MULTI_SZ = 7;
  REG_QWORD = 11;

  // [MS-GPREG] Registry Policy file records: the markers are stored as
  // UTF-16LE characters, i.e. two bytes (low byte first).
  REGDF_MARK_KEY = $005B;   // '['
  REGDF_MARK_VALUE = $003B; // ';'
  REGDF_MARK_END = $005D;   // ']'

  // Header layout of a Registry.pol file: "PReg" + DWORD version 1.
  REGDF_HEADER_SIZE = 8;
  REGDF_HEADER_SIGNATURE = 'PReg';
  REGDF_HEADER_VERSION = 1;

type

  { TGPRegPolValue }

  /// A single value of a Registry.pol key.
  TGPRegPolValue = class
  private
    fName: RawUtf8;
    fValueType: Cardinal;
    fData: RawByteString;
  public
    constructor Create(const AName: RawUtf8; AValueType: Cardinal;
      const AData: RawByteString); overload;
    constructor Create(const AName: RawUtf8); overload;

    /// Set the value as a REG_SZ string.
    procedure SetString(const AValue: RawUtf8);
    /// Set the value as a REG_DWORD (little endian).
    procedure SetDWord(AValue: Cardinal);
    /// Set the value as a REG_BINARY blob.
    procedure SetBinary(const AData: RawByteString);
    /// Set the raw value type and data (used by the visual editor).
    procedure SetData(AValueType: Cardinal; const AData: RawByteString);

    /// Read the value as a string (REG_SZ / REG_EXPAND_SZ).
    function AsString: RawUtf8;
    /// Read the value as a DWORD (REG_DWORD).
    function AsDWord: Cardinal;

    property Name: RawUtf8 read fName;
    property ValueType: Cardinal read fValueType;
    property Data: RawByteString read fData;
  end;
  TGPRegPolValueArray = array of TGPRegPolValue;

  TGPRegPolKey = class;
  TGPRegPolKeyArray = array of TGPRegPolKey;

  { TGPRegPolKey }

  /// A key of a Registry.pol file, holding values and nested sub keys.
TGPRegPolKey = class
  private
    fPath: RawUtf8;
    fValues: TGPRegPolValueArray;
    fSubKeys: TGPRegPolKeyArray;

    function GetName: RawUtf8;
    function FindValue(const AName: RawUtf8): TGPRegPolValue;
    function FindSubKey(const AName: RawUtf8): TGPRegPolKey;
  public
    constructor Create(const APath: RawUtf8);
    destructor Destroy; override;

    /// Set a REG_SZ value (creates it when missing).
    procedure SetStringValue(const AName, AValue: RawUtf8);
    /// Set a REG_DWORD value (creates it when missing).
    procedure SetDWordValue(const AName: RawUtf8; AValue: Cardinal);
    /// Set the raw type and data of a value (creates it when missing).
    procedure SetValueData(const AName: RawUtf8; AType: Cardinal;
      const AData: RawByteString);
    /// Remove a value of the key.
    procedure RemoveValue(const AName: RawUtf8);

    /// Retrieve a value of the key, or nil.
    function GetValue(const AName: RawUtf8): TGPRegPolValue;
    /// Retrieve a sub key by its name (not the full path), or nil.
    function GetSubKey(const AName: RawUtf8): TGPRegPolKey;
    /// Create (or retrieve) a sub key by its name.
    function AddSubKey(const AName: RawUtf8): TGPRegPolKey;

    /// Full key path (e.g. Software\Policies\Test)
    property Path: RawUtf8 read fPath;
    /// Simple key name (the last segment of the path)
    property Name: RawUtf8 read GetName;
    property Values: TGPRegPolValueArray read fValues;
    property SubKeys: TGPRegPolKeyArray read fSubKeys;
  end;

  { TGPRegPol }

  /// A complete Registry.pol file (REGF format), as stored in the GPT.
  TGPRegPol = class
  private
    fMachine: Boolean;
    fRootKeys: array of TGPRegPolKey;
  public
    destructor Destroy; override;

    /// Parse a Registry.pol binary content. Raises EGPOException on an
    /// invalid file. The caller owns the returned instance.
    class function LoadFromBytes(const ABytes: RawByteString): TGPRegPol;

    /// Serialize the policy back to the REGF binary format.
    function SaveToBytes: RawByteString;

    /// Retrieve a key by its full path (e.g. Software\Policies\Test), or nil.
    function FindKey(const APath: RawUtf8): TGPRegPolKey;

    /// Create (or retrieve) a key by its full path.
    function AddKey(const APath: RawUtf8): TGPRegPolKey;

    /// True when the file targets the machine side, False for the user side.
    property Machine: Boolean read fMachine write fMachine;
    property RootKeys: TGPRegPolKeyArray read fRootKeys;
  end;

implementation

{ String encoding helpers }

// The .pol file format stores keys, value names and string values as
// UTF-16LE. OpenRSAT itself manipulates UTF-8; these helpers convert.

function Utf8ToUtf16Le(const AValue: RawUtf8): RawByteString;
var
  W: SynUnicode;
begin
  // Utf8ToSynUnicode() converts the raw UTF-8 bytes without any RTL
  // codepage conversion, unlike UTF8Decode() on an AnsiString.
  W := Utf8ToSynUnicode(AValue);
  SetLength(result, Length(W) * 2);
  if (Length(W) > 0) then
    Move(W[1], result[1], Length(W) * 2);
end;

function Utf16LeToUtf8(const ABytes: RawByteString): RawUtf8;
var
  W: SynUnicode;
begin
  SetLength(W, Length(ABytes) div 2);
  if (Length(ABytes) >= 2) then
    Move(ABytes[1], W[1], (Length(ABytes) div 2) * 2);
  result := SynUnicodeToUtf8(W);
end;

/// Decode a UTF-16LE string and strip its single trailing null terminator.
function Utf16LeToUtf8Trimmed(const ABytes: RawByteString): RawUtf8;
begin
  result := Utf16LeToUtf8(ABytes);
  if (result <> '') and (result[Length(result)] = #0) then
    Delete(result, Length(result), 1);
end;

/// True when AData looks like a UTF-16LE string, as written by Windows in
/// the .pol files: an even number of bytes, and re-encoding the decoded
/// text yields the exact same bytes. OpenRSAT itself stores strings as
/// UTF-8, which never matches.
function LooksLikeUtf16Le(const AData: RawByteString): Boolean;
begin
  result := (Length(AData) >= 2) and (not Odd(Length(AData))) and
    (Utf8ToUtf16Le(Utf16LeToUtf8Trimmed(AData) + #0) = AData);
end;

/// Decode a REG_MULTI_SZ value (a sequence of null-terminated UTF-16LE
/// strings) into a list of lines.
function Utf16LeMultiToUtf8(const ABytes: RawByteString): RawUtf8;
var
  S: RawUtf8;
  i, PartStart: Integer;
begin
  result := '';
  S := Utf16LeToUtf8(ABytes);
  PartStart := 1;
  for i := 1 to Length(S) do
    if (S[i] = #0) then
    begin
      if (i > PartStart) then
      begin
        if (result <> '') then
          result := result + #10;
        result := result + Copy(S, PartStart, i - PartStart);
      end;
      PartStart := i + 1;
    end;
end;

/// Encode a multi-line text (REG_MULTI_SZ) as a sequence of null-terminated
/// UTF-16LE strings, ending with a final null terminator.
function Utf8MultiToUtf16Le(const AValue: RawUtf8): RawByteString;
var
  i, LineStart: Integer;
begin
  result := '';
  LineStart := 1;
  for i := 1 to Length(AValue) do
    if (AValue[i] = #10) then
    begin
      result := result + Utf8ToUtf16Le(Copy(AValue, LineStart, i - LineStart) + #0);
      LineStart := i + 1;
    end;
  result := result + Utf8ToUtf16Le(Copy(AValue, LineStart, MaxInt) + #0);
  result := result + #0#0;
end;

{ TGPRegPolValue }

constructor TGPRegPolValue.Create(const AName: RawUtf8; AValueType: Cardinal;
  const AData: RawByteString);
begin
  fName := AName;
  fValueType := AValueType;
  fData := AData;
end;

constructor TGPRegPolValue.Create(const AName: RawUtf8);
begin
  Create(AName, REG_SZ, '');
end;

procedure TGPRegPolValue.SetString(const AValue: RawUtf8);
begin
  fValueType := REG_SZ;
  fData := AValue;
end;

procedure TGPRegPolValue.SetDWord(AValue: Cardinal);
begin
  fValueType := REG_DWORD;
  SetLength(fData, SizeOf(Cardinal));
  PCardinal(@fData[1])^ := AValue;
end;

procedure TGPRegPolValue.SetBinary(const AData: RawByteString);
begin
  fValueType := REG_BINARY;
  fData := AData;
end;

procedure TGPRegPolValue.SetData(AValueType: Cardinal; const AData: RawByteString);
begin
  fValueType := AValueType;
  fData := AData;
end;

function TGPRegPolValue.AsString: RawUtf8;
begin
  case fValueType of
    REG_SZ, REG_EXPAND_SZ:
      if LooksLikeUtf16Le(fData) then
        result := Utf16LeToUtf8Trimmed(fData)
      else
        result := fData;
    REG_MULTI_SZ:
      if LooksLikeUtf16Le(fData) then
        result := Utf16LeMultiToUtf8(fData)
      else
        result := fData;
    else
      result := '';
  end;
end;

function TGPRegPolValue.AsDWord: Cardinal;
begin
  result := 0;
  if (fValueType = REG_DWORD) and (Length(fData) >= SizeOf(Cardinal)) then
    result := PCardinal(@fData[1])^;
end;

{ TGPRegPolKey }

constructor TGPRegPolKey.Create(const APath: RawUtf8);
begin
  fPath := APath;
end;

destructor TGPRegPolKey.Destroy;
var
  i: Integer;
begin
  for i := 0 to High(fValues) do
    fValues[i].Free;
  fValues := nil;

  for i := 0 to High(fSubKeys) do
    fSubKeys[i].Free;
  fSubKeys := nil;

  inherited Destroy;
end;

function TGPRegPolKey.FindValue(const AName: RawUtf8): TGPRegPolValue;
var
  i: Integer;
begin
  result := nil;
  for i := 0 to High(fValues) do
    if (fValues[i].fName = AName) then
      Exit(fValues[i]);
end;

function TGPRegPolKey.GetName: RawUtf8;
var
  Sep: Integer;
begin
  Sep := RPos('\', fPath);
  if (Sep = 0) then
    result := fPath
  else
    result := Copy(fPath, Sep + 1, MaxInt);
end;

function TGPRegPolKey.FindSubKey(const AName: RawUtf8): TGPRegPolKey;
var
  i: Integer;
begin
  result := nil;
  for i := 0 to High(fSubKeys) do
    if SameText(fSubKeys[i].GetName, AName) then
      Exit(fSubKeys[i]);
end;

procedure TGPRegPolKey.SetStringValue(const AName, AValue: RawUtf8);
var
  Value: TGPRegPolValue;
begin
  Value := FindValue(AName);
  if not Assigned(Value) then
  begin
    Value := TGPRegPolValue.Create(AName);
    SetLength(fValues, Length(fValues) + 1);
    fValues[High(fValues)] := Value;
  end;
  Value.SetString(AValue);
end;

procedure TGPRegPolKey.SetDWordValue(const AName: RawUtf8; AValue: Cardinal);
var
  Value: TGPRegPolValue;
begin
  Value := FindValue(AName);
  if not Assigned(Value) then
  begin
    Value := TGPRegPolValue.Create(AName);
    SetLength(fValues, Length(fValues) + 1);
    fValues[High(fValues)] := Value;
  end;
  Value.SetDWord(AValue);
end;

procedure TGPRegPolKey.SetValueData(const AName: RawUtf8; AType: Cardinal;
  const AData: RawByteString);
var
  Value: TGPRegPolValue;
begin
  Value := FindValue(AName);
  if not Assigned(Value) then
  begin
    Value := TGPRegPolValue.Create(AName);
    SetLength(fValues, Length(fValues) + 1);
    fValues[High(fValues)] := Value;
  end;
  Value.SetData(AType, AData);
end;

procedure TGPRegPolKey.RemoveValue(const AName: RawUtf8);
var
  i: Integer;
begin
  for i := High(fValues) downto 0 do
    if (fValues[i].fName = AName) then
    begin
      fValues[i].Free;
      fValues[i] := fValues[High(fValues)];
      SetLength(fValues, Length(fValues) - 1);
    end;
end;

function TGPRegPolKey.GetValue(const AName: RawUtf8): TGPRegPolValue;
begin
  result := FindValue(AName);
end;

function TGPRegPolKey.GetSubKey(const AName: RawUtf8): TGPRegPolKey;
begin
  result := FindSubKey(AName);
end;

function TGPRegPolKey.AddSubKey(const AName: RawUtf8): TGPRegPolKey;
begin
  result := FindSubKey(AName);
  if Assigned(result) then
    Exit;

  result := TGPRegPolKey.Create(fPath + '\' + AName);
  SetLength(fSubKeys, Length(fSubKeys) + 1);
  fSubKeys[High(fSubKeys)] := result;
end;

{ TGPRegPol }

destructor TGPRegPol.Destroy;
var
  i: Integer;
begin
  for i := 0 to High(fRootKeys) do
    fRootKeys[i].Free;
  fRootKeys := nil;

  inherited Destroy;
end;

function TGPRegPol.FindKey(const APath: RawUtf8): TGPRegPolKey;
var
  i, Start, Sep: Integer;
  Part, ChildName: RawUtf8;
  Current: TGPRegPolKey;
  Parts: array of RawUtf8;
begin
  result := nil;

  if (APath = '') then
    Exit;

  // Split the path on '\' and walk the sub keys.
  Start := 1;
  repeat
    Sep := PosEx('\', APath, Start);
    if (Sep = 0) then
      Part := Copy(APath, Start, MaxInt)
    else
    begin
      Part := Copy(APath, Start, Sep - Start);
      Start := Sep + 1;
    end;

    SetLength(Parts, Length(Parts) + 1);
    Parts[High(Parts)] := Part;
  until (Sep = 0);

  if (Length(Parts) = 0) then
    Exit;

  // First part is a root key.
  Current := nil;
  for i := 0 to High(fRootKeys) do
    if SameText(fRootKeys[i].fPath, Parts[0]) then
      Current := fRootKeys[i];
  if not Assigned(Current) then
    Exit;

  // Remaining parts: sub keys.
  for i := 1 to High(Parts) do
  begin
    ChildName := Parts[i];
    if SameText(Current.fPath, ChildName) then
      Continue;
    Current := Current.FindSubKey(ChildName);
    if not Assigned(Current) then
      Exit;
  end;

  result := Current;
end;

function TGPRegPol.AddKey(const APath: RawUtf8): TGPRegPolKey;
var
  i, Start, Sep: Integer;
  Part, ChildName: RawUtf8;
  Current: TGPRegPolKey;
  Parts: array of RawUtf8;
begin
  result := nil;

  if (APath = '') then
    Exit;

  // Split the path on '\'.
  Start := 1;
  repeat
    Sep := PosEx('\', APath, Start);
    if (Sep = 0) then
      Part := Copy(APath, Start, MaxInt)
    else
    begin
      Part := Copy(APath, Start, Sep - Start);
      Start := Sep + 1;
    end;
    SetLength(Parts, Length(Parts) + 1);
    Parts[High(Parts)] := Part;
  until (Sep = 0);

  if (Length(Parts) = 0) then
    Exit;

  // First part: root key.
  Current := nil;
  for i := 0 to High(fRootKeys) do
    if SameText(fRootKeys[i].fPath, Parts[0]) then
      Current := fRootKeys[i];

  if not Assigned(Current) then
  begin
    Current := TGPRegPolKey.Create(Parts[0]);
    SetLength(fRootKeys, Length(fRootKeys) + 1);
    fRootKeys[High(fRootKeys)] := Current;
  end;

  // Remaining parts: sub keys.
  for i := 1 to High(Parts) do
  begin
    ChildName := Parts[i];
    if SameText(Current.fPath, ChildName) then
      Continue;
    Current := Current.AddSubKey(ChildName);
  end;

  result := Current;
end;

{ [MS-GPREG] binary reading/writing }

// All offsets below are 0-based byte positions. RawByteString indexing is
// 1-based, hence the systematic AOffset + 1 in string accesses.

function ReadWordLE(const ABytes: RawByteString; AOffset: Integer): Word; inline;
begin
  result := Ord(ABytes[AOffset + 1]) or
    (Ord(ABytes[AOffset + 2]) shl 8);
end;

function ReadDWordLE(const ABytes: RawByteString; AOffset: Integer): Cardinal; inline;
begin
  result := Ord(ABytes[AOffset + 1]) or
    (Cardinal(Ord(ABytes[AOffset + 2])) shl 8) or
    (Cardinal(Ord(ABytes[AOffset + 3])) shl 16) or
    (Cardinal(Ord(ABytes[AOffset + 4])) shl 24);
end;

procedure AppendWordLE(var AOutput: RawByteString; AValue: Word);
begin
  AOutput := AOutput + AnsiChar(AValue and $FF) +
    AnsiChar((AValue shr 8) and $FF);
end;

procedure AppendDWordLE(var AOutput: RawByteString; AValue: Cardinal);
begin
  AOutput := AOutput + AnsiChar(AValue and $FF) +
    AnsiChar((AValue shr 8) and $FF) +
    AnsiChar((AValue shr 16) and $FF) +
    AnsiChar((AValue shr 24) and $FF);
end;

/// Read a UTF-16LE null-terminated string at AOffset. Advances AOffset past
/// the null terminator. Returns False when no terminator is found.
function ReadUtf16Z(const ABytes: RawByteString; var AOffset, ALimit: Integer;
  out AText: RawUtf8): Boolean;
var
  Start, i: Integer;
begin
  result := False;
  AText := '';
  Start := AOffset;
  i := AOffset;
  while (i + 1 < ALimit) do
  begin
    if (Ord(ABytes[i + 1]) = 0) and (Ord(ABytes[i + 2]) = 0) then
    begin
      AText := Utf16LeToUtf8(Copy(ABytes, Start + 1, i - Start));
      Inc(i, 2);
      AOffset := i;
      Exit(True);
    end;
    Inc(i, 2);
  end;
end;

procedure ExpectRegPolMarker(const ABytes: RawByteString; var AOffset: Integer;
  AMarker: Word; const AName: RawUtf8);
begin
  if (AOffset + 2 > Length(ABytes)) then
    raise EGPOException.Create('Invalid Registry.pol: truncated % record', [AName]);
  if (ReadWordLE(ABytes, AOffset) <> AMarker) then
    raise EGPOException.Create('Invalid Registry.pol: expected % marker', [AName]);
  Inc(AOffset, 2);
end;

class function TGPRegPol.LoadFromBytes(const ABytes: RawByteString): TGPRegPol;
var
  Pos, Limit: Integer;
  KeyPath, ValueName: RawUtf8;
  ValueType, ValueSize: Cardinal;
  Data: RawByteString;
  Key: TGPRegPolKey;
begin
  result := TGPRegPol.Create;

  if (Length(ABytes) < REGDF_HEADER_SIZE) then
    raise EGPOException.Create('Invalid Registry.pol: file too short', []);

  if (Copy(ABytes, 1, 4) <> REGDF_HEADER_SIGNATURE) then
    raise EGPOException.Create('Invalid Registry.pol: bad signature', []);

  if (ReadDWordLE(ABytes, 4) <> REGDF_HEADER_VERSION) then
    raise EGPOException.Create('Invalid Registry.pol: unsupported version %',
      [ReadDWordLE(ABytes, 4)]);

  Pos := REGDF_HEADER_SIZE;
  Limit := Length(ABytes);
  while (Pos < Limit) do
  begin
    ExpectRegPolMarker(ABytes, Pos, REGDF_MARK_KEY, 'key');
    if not ReadUtf16Z(ABytes, Pos, Limit, KeyPath) then
      raise EGPOException.Create('Invalid Registry.pol: unterminated key name', []);

    ExpectRegPolMarker(ABytes, Pos, REGDF_MARK_VALUE, 'value');
    if not ReadUtf16Z(ABytes, Pos, Limit, ValueName) then
      raise EGPOException.Create('Invalid Registry.pol: unterminated value name', []);

    ExpectRegPolMarker(ABytes, Pos, REGDF_MARK_VALUE, 'type');
    if (Pos + 4 > Limit) then
      raise EGPOException.Create('Invalid Registry.pol: truncated value type', []);
    ValueType := ReadDWordLE(ABytes, Pos);
    Inc(Pos, 4);

    ExpectRegPolMarker(ABytes, Pos, REGDF_MARK_VALUE, 'size');
    if (Pos + 4 > Limit) then
      raise EGPOException.Create('Invalid Registry.pol: truncated value size', []);
    ValueSize := ReadDWordLE(ABytes, Pos);
    Inc(Pos, 4);

    ExpectRegPolMarker(ABytes, Pos, REGDF_MARK_VALUE, 'data');
    if (ValueSize > Cardinal(Limit - Pos)) then
      raise EGPOException.Create('Invalid Registry.pol: value data out of bounds', []);
    Data := Copy(ABytes, Pos + 1, ValueSize);
    Inc(Pos, ValueSize);

    ExpectRegPolMarker(ABytes, Pos, REGDF_MARK_END, 'end');

    if (KeyPath = '') then
      raise EGPOException.Create('Invalid Registry.pol: empty key name', []);
    Key := result.AddKey(KeyPath);
    if not Assigned(Key) then
      raise EGPOException.Create('Invalid Registry.pol: unable to add key', []);
    if (ValueName <> '') then
      Key.SetValueData(ValueName, ValueType, Data);
  end;
end;

function TGPRegPol.SaveToBytes: RawByteString;

  procedure AppendInstruction(const AKeyPath, AValueName: RawUtf8;
    AType: Cardinal; const AData: RawByteString);
  begin
    AppendWordLE(result, REGDF_MARK_KEY);
    result := result + Utf8ToUtf16Le(AKeyPath + #0);
    AppendWordLE(result, REGDF_MARK_VALUE);
    result := result + Utf8ToUtf16Le(AValueName + #0);
    AppendWordLE(result, REGDF_MARK_VALUE);
    AppendDWordLE(result, AType);
    AppendWordLE(result, REGDF_MARK_VALUE);
    AppendDWordLE(result, Length(AData));
    AppendWordLE(result, REGDF_MARK_VALUE);
    result := result + AData;
    AppendWordLE(result, REGDF_MARK_END);
  end;

  procedure EmitKey(const AKey: TGPRegPolKey);
  var
    i: Integer;
    Value: TGPRegPolValue;
    ValueData: RawByteString;
  begin
    for i := 0 to High(AKey.fValues) do
    begin
      Value := AKey.fValues[i];
      case Value.fValueType of
        REG_SZ, REG_EXPAND_SZ:
          // Windows stores string values as null-terminated UTF-16LE and
          // includes the null terminator in the size field.
          ValueData := Utf8ToUtf16Le(Value.AsString + #0);
        REG_MULTI_SZ:
          ValueData := Utf8MultiToUtf16Le(Value.AsString);
        else
          ValueData := Value.fData;
      end;
      AppendInstruction(AKey.fPath, Value.fName, Value.fValueType, ValueData);
    end;

    for i := 0 to High(AKey.fSubKeys) do
      EmitKey(AKey.fSubKeys[i]);
  end;

var
  i: Integer;
begin
  // 8-byte header: "PReg" signature followed by the DWORD version 1.
  result := REGDF_HEADER_SIGNATURE + #1#0#0#0;

  for i := 0 to High(fRootKeys) do
    EmitKey(fRootKeys[i]);
end;

end.