unit unittest.uadmxtemplates;

{$mode objfpc}{$H+}

interface

uses
  Classes,
  SysUtils,
  mormot.core.test,
  mormot.core.base,
  mormot.core.text,
  uadmxtemplates,
  ugpocore,
  ugpregpol;

type

  { TUnitTestADMXTemplates }

  TUnitTestADMXTemplates = class(TSynTestCase)
  private
    FDirectory: RawUtf8;
    function WriteFixture: Boolean;
    function LoadTemplates: TADMXTemplates;
  published
    procedure LoadDirectory_LoadsPoliciesAndCategories;
    procedure LoadDirectory_MissingDirectory;
    procedure Resolve_AdmlStrings;
    procedure ApplyPolicy_EnabledWritesValues;
    procedure ApplyPolicy_DisabledWritesDisabledValue;
    procedure ApplyPolicy_NotConfiguredWritesDeleteDirectives;
    procedure ApplyPolicy_ListWritesPrefixAndDeleteValues;
    procedure LoadPolicyConfig_RoundTrip;
    procedure CategoryPath_ReturnsParentChain;
    procedure PolicyMatchesSearch_MatchesNameExplainAndElements;
    procedure PolicyMatchesSearch_MatchesCategoryPath;
    procedure PolicyMatchesSearch_RequiresAllTerms;
    procedure PolicyMatchesSearch_IgnoresCaseAndAccents;
  end;

implementation

const
  ADMX_CONTENT =
    '<?xml version="1.0" encoding="utf-8"?>' + #10 +
    '<policyDefinitions xmlns="http://schemas.microsoft.com/GroupPolicy/2006/07/PolicyDefinitions" revision="1.0" schemaVersion="1.0">' + #10 +
    '  <policyNamespaces><target prefix="test" namespace="Microsoft.Policies.Test" /></policyNamespaces>' + #10 +
    '  <resources minRequiredRevision="1.0" />' + #10 +
    '  <categories>' + #10 +
    '    <category name="TestCategory" displayName="$(string.TestCategory)" />' + #10 +
    '    <category name="TestSub" displayName="$(string.TestSub)"><parentCategory ref="TestCategory" /></category>' + #10 +
    '  </categories>' + #10 +
    '  <policies>' + #10 +
    '    <policy name="TestSimple" class="Machine" displayName="$(string.TestSimple)" explain="$(string.TestSimpleExplain)" key="Software\Policies\Test" valueName="Enabled">' + #10 +
    '      <parentCategory ref="TestSub" />' + #10 +
    '      <enabledValue><decimal value="1" /></enabledValue>' + #10 +
    '      <disabledValue><decimal value="0" /></disabledValue>' + #10 +
    '    </policy>' + #10 +
    '    <policy name="TestElements" class="Machine" displayName="$(string.TestElements)" explain="$(string.TestElementsExplain)" key="Software\Policies\Test\Elements" valueName="Enabled" presentation="$(presentation.TestElements)">' + #10 +
    '      <parentCategory ref="TestSub" />' + #10 +
    '      <enabledValue><decimal value="1" /></enabledValue>' + #10 +
    '      <elements>' + #10 +
    '        <boolean id="Bool1" valueName="BoolValue" />' + #10 +
    '        <decimal id="Num1" valueName="NumValue" minValue="1" maxValue="100" />' + #10 +
    '        <text id="Text1" valueName="TextValue" />' + #10 +
    '        <enum id="Enum1" valueName="EnumValue">' + #10 +
    '          <item displayName="$(string.EnumItem1)"><value><decimal value="1"/></value></item>' + #10 +
    '          <item displayName="$(string.EnumItem2)"><value><decimal value="2"/></value></item>' + #10 +
    '        </enum>' + #10 +
    '        <list id="List1" key="Software\Policies\Test\List" valuePrefix="Item" additive="false" />' + #10 +
    '      </elements>' + #10 +
    '    </policy>' + #10 +
    '  </policies>' + #10 +
    '</policyDefinitions>' + #10;

  ADML_CONTENT =
    '<?xml version="1.0" encoding="utf-8"?>' + #10 +
    '<policyDefinitionResources xmlns="http://schemas.microsoft.com/GroupPolicy/2006/07/PolicyDefinitions" revision="1.0" schemaVersion="1.0">' + #10 +
    '  <resources>' + #10 +
    '    <stringTable>' + #10 +
    '      <string id="TestCategory">Test Category</string>' + #10 +
    '      <string id="TestSub">Test Subcategory</string>' + #10 +
    '      <string id="TestSimple">Test Simple Policy</string>' + #10 +
    '      <string id="TestSimpleExplain">This is a simple test policy. Configura&#231;&#227;o e seguran&#231;a.</string>' + #10 +
    '      <string id="TestElements">Test Elements Policy</string>' + #10 +
    '      <string id="TestElementsExplain">This policy has elements.</string>' + #10 +
    '      <string id="Bool1">Enable the boolean</string>' + #10 +
    '      <string id="Num1">Enter a number</string>' + #10 +
    '      <string id="Text1">Enter some text</string>' + #10 +
    '      <string id="Enum1">Pick a value</string>' + #10 +
    '      <string id="EnumItem1">First</string>' + #10 +
    '      <string id="EnumItem2">Second</string>' + #10 +
    '    </stringTable>' + #10 +
    '    <presentationTable>' + #10 +
    '      <presentation id="TestElements">' + #10 +
    '        <boolean id="Bool1" label="$(string.Bool1)" />' + #10 +
    '        <decimal id="Num1" label="$(string.Num1)" />' + #10 +
    '        <text id="Text1" label="$(string.Text1)" />' + #10 +
    '        <enum id="Enum1" label="$(string.Enum1)">' + #10 +
    '          <item id="1" displayName="$(string.EnumItem1)" />' + #10 +
    '          <item id="2" displayName="$(string.EnumItem2)" />' + #10 +
    '        </enum>' + #10 +
    '      </presentation>' + #10 +
    '    </presentationTable>' + #10 +
    '  </resources>' + #10 +
    '</policyDefinitionResources>' + #10;

function WriteTextFile(const AFileName, AContent: RawUtf8): Boolean;
var
  Stream: TFileStream;
begin
  result := False;
  try
    Stream := TFileStream.Create(AFileName, fmCreate);
    try
      if (AContent <> '') then
        Stream.WriteBuffer(AContent[1], Length(AContent));
    finally
      Stream.Free;
    end;
    result := True;
  except
    result := False;
  end;
end;

{ TUnitTestADMXTemplates }

function TUnitTestADMXTemplates.WriteFixture: Boolean;
begin
  FDirectory := IncludeTrailingPathDelimiter(GetTempDir) +
    'openrsat-admx-test-' + IntToStr(GetProcessID);
  ForceDirectories(FDirectory + PathDelim + 'en-US');
  result := DirectoryExists(string(FDirectory)) and
    WriteTextFile(FDirectory + PathDelim + 'Test.admx', ADMX_CONTENT) and
    WriteTextFile(FDirectory + PathDelim + 'en-US' + PathDelim + 'Test.adml', ADML_CONTENT);
end;

function TUnitTestADMXTemplates.LoadTemplates: TADMXTemplates;
var
  Error: RawUtf8;
begin
  result := TADMXTemplates.Create;
  if not result.LoadDirectory(FDirectory, Error) then
  begin
    FreeAndNil(result);
    raise Exception.CreateFmt('Unable to load ADMX fixture: %s', [Error]);
  end;
end;

procedure TUnitTestADMXTemplates.LoadDirectory_LoadsPoliciesAndCategories;
var
  Templates: TADMXTemplates;
begin
  if not WriteFixture then
    raise Exception.Create('Unable to write the ADMX fixture');
  Templates := LoadTemplates;
  try
    CheckEqual(Templates.PolicyCount, 2);
    CheckEqual(Templates.CategoryCount, 2);
    CheckEqual(Templates.FindPolicy('TestSimple').DisplayName,
      RawUtf8('Test Simple Policy'));
    CheckEqual(Templates.FindCategory('TestSub').DisplayName,
      RawUtf8('Test Subcategory'));
  finally
    Templates.Free;
  end;
end;

procedure TUnitTestADMXTemplates.LoadDirectory_MissingDirectory;
var
  Templates: TADMXTemplates;
  Error: RawUtf8;
begin
  Templates := TADMXTemplates.Create;
  try
    Check(not Templates.LoadDirectory('/this/path/does/not/exist', Error));
    Check(Error <> '');
  finally
    Templates.Free;
  end;
end;

procedure TUnitTestADMXTemplates.Resolve_AdmlStrings;
var
  Templates: TADMXTemplates;
  Policy: TADMXPolicy;
begin
  if not WriteFixture then
    raise Exception.Create('Unable to write the ADMX fixture');
  Templates := LoadTemplates;
  try
    Policy := Templates.FindPolicy('TestElements');
    Check(Assigned(Policy));
    CheckEqual(Policy.Explain, RawUtf8('This policy has elements.'));
    CheckEqual(Length(Policy.Elements), 5);
    CheckEqual(Policy.Elements[0].LabelText, RawUtf8('Enable the boolean'));
    CheckEqual(Policy.Elements[3].EnumItems[1].DisplayName, RawUtf8('Second'));
  finally
    Templates.Free;
  end;
end;

procedure TUnitTestADMXTemplates.ApplyPolicy_EnabledWritesValues;
var
  Templates: TADMXTemplates;
  Policy: TADMXPolicy;
  Pol: TGPRegPol;
  Config: TADMXPolicyConfig;
  Key: TGPRegPolKey;
begin
  if not WriteFixture then
    raise Exception.Create('Unable to write the ADMX fixture');
  Templates := LoadTemplates;
  Pol := TGPRegPol.Create;
  Config := TADMXPolicyConfig.Create;
  try
    Policy := Templates.FindPolicy('TestElements');
    Config.State := apsEnabled;
    Config.SetValue('Bool1', '1');
    Config.SetValue('Num1', '42');
    Config.SetValue('Text1', 'hello');
    Config.SetValue('Enum1', '2');

    Check(Templates.ApplyPolicy(Pol, Policy, apsEnabled, Config));

    Key := Pol.FindKey('Software\Policies\Test\Elements');
    Check(Assigned(Key));
    CheckEqual(Key.GetValue('Enabled').AsDWord, 1);
    CheckEqual(Key.GetValue('BoolValue').AsDWord, 1);
    CheckEqual(Key.GetValue('NumValue').AsDWord, 42);
    CheckEqual(Key.GetValue('TextValue').AsString, RawUtf8('hello'));
    CheckEqual(Key.GetValue('EnumValue').AsDWord, 2);
  finally
    Config.Free;
    Pol.Free;
    Templates.Free;
  end;
end;

procedure TUnitTestADMXTemplates.ApplyPolicy_DisabledWritesDisabledValue;
var
  Templates: TADMXTemplates;
  Policy: TADMXPolicy;
  Pol: TGPRegPol;
  Key: TGPRegPolKey;
begin
  if not WriteFixture then
    raise Exception.Create('Unable to write the ADMX fixture');
  Templates := LoadTemplates;
  Pol := TGPRegPol.Create;
  try
    Policy := Templates.FindPolicy('TestSimple');
    Check(Templates.ApplyPolicy(Pol, Policy, apsDisabled, nil));

    Key := Pol.FindKey('Software\Policies\Test');
    Check(Assigned(Key));
    CheckEqual(Key.GetValue('Enabled').AsDWord, 0);
    Check(not Assigned(Key.GetValue('**del.Enabled')));
  finally
    Pol.Free;
    Templates.Free;
  end;
end;

procedure TUnitTestADMXTemplates.ApplyPolicy_NotConfiguredWritesDeleteDirectives;
var
  Templates: TADMXTemplates;
  Policy: TADMXPolicy;
  Pol: TGPRegPol;
  Key: TGPRegPolKey;
begin
  if not WriteFixture then
    raise Exception.Create('Unable to write the ADMX fixture');
  Templates := LoadTemplates;
  Pol := TGPRegPol.Create;
  try
    Policy := Templates.FindPolicy('TestSimple');
    Check(Templates.ApplyPolicy(Pol, Policy, apsEnabled, nil));
    Check(Templates.ApplyPolicy(Pol, Policy, apsNotConfigured, nil));

    Key := Pol.FindKey('Software\Policies\Test');
    Check(Assigned(Key));
    Check(not Assigned(Key.GetValue('Enabled')));
    Check(Assigned(Key.GetValue('**del.Enabled')));
  finally
    Pol.Free;
    Templates.Free;
  end;
end;

procedure TUnitTestADMXTemplates.ApplyPolicy_ListWritesPrefixAndDeleteValues;
var
  Templates: TADMXTemplates;
  Policy: TADMXPolicy;
  Pol: TGPRegPol;
  Config: TADMXPolicyConfig;
  Key: TGPRegPolKey;
begin
  if not WriteFixture then
    raise Exception.Create('Unable to write the ADMX fixture');
  Templates := LoadTemplates;
  Pol := TGPRegPol.Create;
  Config := TADMXPolicyConfig.Create;
  try
    Policy := Templates.FindPolicy('TestElements');
    Config.State := apsEnabled;
    Config.SetValue('List1', 'alpha' + #10 + 'beta');

    Check(Templates.ApplyPolicy(Pol, Policy, apsEnabled, Config));

    Key := Pol.FindKey('Software\Policies\Test\List');
    Check(Assigned(Key));
    Check(Assigned(Key.GetValue('**delvals.')));
    CheckEqual(Key.GetValue('Item1').AsString, RawUtf8('alpha'));
    CheckEqual(Key.GetValue('Item2').AsString, RawUtf8('beta'));
  finally
    Config.Free;
    Pol.Free;
    Templates.Free;
  end;
end;

procedure TUnitTestADMXTemplates.LoadPolicyConfig_RoundTrip;
var
  Templates: TADMXTemplates;
  Policy: TADMXPolicy;
  Pol: TGPRegPol;
  Config, Loaded: TADMXPolicyConfig;
  Bytes: RawByteString;
begin
  if not WriteFixture then
    raise Exception.Create('Unable to write the ADMX fixture');
  Templates := LoadTemplates;
  Pol := TGPRegPol.Create;
  Config := TADMXPolicyConfig.Create;
  Loaded := TADMXPolicyConfig.Create;
  try
    Policy := Templates.FindPolicy('TestElements');
    Config.State := apsEnabled;
    Config.SetValue('Bool1', '1');
    Config.SetValue('Num1', '7');
    Config.SetValue('Text1', 'value');
    Config.SetValue('Enum1', '2');
    Config.SetValue('List1', 'one' + #10 + 'two');

    Check(Templates.ApplyPolicy(Pol, Policy, apsEnabled, Config));

    Bytes := Pol.SaveToBytes;
    Pol.Free;
    Pol := TGPRegPol.LoadFromBytes(Bytes);

    Check(Templates.LoadPolicyConfig(Pol, Policy, Loaded));
    CheckEqual(Ord(Loaded.State), Ord(apsEnabled));
    CheckEqual(Loaded.GetValue('Bool1', ''), RawUtf8('1'));
    CheckEqual(Loaded.GetValue('Num1', ''), RawUtf8('7'));
    CheckEqual(Loaded.GetValue('Text1', ''), RawUtf8('value'));
    CheckEqual(Loaded.GetValue('Enum1', ''), RawUtf8('2'));
    CheckEqual(Loaded.GetValue('List1', ''), RawUtf8('one' + #10 + 'two'));
  finally
    Loaded.Free;
    Config.Free;
    Pol.Free;
    Templates.Free;
  end;
end;

procedure TUnitTestADMXTemplates.CategoryPath_ReturnsParentChain;
var
  Templates: TADMXTemplates;
  Category: TADMXCategory;
begin
  if not WriteFixture then
    raise Exception.Create('Unable to write the ADMX fixture');
  Templates := LoadTemplates;
  try
    Category := Templates.FindCategory('TestSub');
    Check(Assigned(Category));
    CheckEqual(Templates.CategoryPath(Category),
      RawUtf8('Test Category \ Test Subcategory'));
    CheckEqual(Templates.CategoryPath(nil), RawUtf8(''));
  finally
    Templates.Free;
  end;
end;

procedure TUnitTestADMXTemplates.PolicyMatchesSearch_MatchesNameExplainAndElements;
var
  Templates: TADMXTemplates;
  Simple, Elements: TADMXPolicy;
begin
  if not WriteFixture then
    raise Exception.Create('Unable to write the ADMX fixture');
  Templates := LoadTemplates;
  try
    Simple := Templates.FindPolicy('TestSimple');
    Elements := Templates.FindPolicy('TestElements');

    Check(Templates.PolicyMatchesSearch(Simple, 'simple policy'));
    Check(Templates.PolicyMatchesSearch(Simple, 'TestSimple'));
    Check(Templates.PolicyMatchesSearch(Elements, 'has elements'));
    Check(Templates.PolicyMatchesSearch(Elements, 'Enable the boolean'));
    Check(Templates.PolicyMatchesSearch(Elements, 'First'));
    Check(not Templates.PolicyMatchesSearch(Simple, 'boolean'));
  finally
    Templates.Free;
  end;
end;

procedure TUnitTestADMXTemplates.PolicyMatchesSearch_MatchesCategoryPath;
var
  Templates: TADMXTemplates;
  Simple: TADMXPolicy;
begin
  if not WriteFixture then
    raise Exception.Create('Unable to write the ADMX fixture');
  Templates := LoadTemplates;
  try
    Simple := Templates.FindPolicy('TestSimple');
    Check(Templates.PolicyMatchesSearch(Simple, 'Test Subcategory'));
    Check(Templates.PolicyMatchesSearch(Simple, 'TestSub'));
  finally
    Templates.Free;
  end;
end;

procedure TUnitTestADMXTemplates.PolicyMatchesSearch_RequiresAllTerms;
var
  Templates: TADMXTemplates;
  Simple, Elements: TADMXPolicy;
begin
  if not WriteFixture then
    raise Exception.Create('Unable to write the ADMX fixture');
  Templates := LoadTemplates;
  try
    Simple := Templates.FindPolicy('TestSimple');
    Elements := Templates.FindPolicy('TestElements');

    Check(Templates.PolicyMatchesSearch(Elements, 'elements boolean'));
    Check(not Templates.PolicyMatchesSearch(Elements, 'elements simple'));
    Check(Templates.PolicyMatchesSearch(Simple, 'simple missing') = False);
    Check(Templates.PolicyMatchesSearch(Simple, '   '));
    Check(Templates.PolicyMatchesSearch(nil, 'simple') = False);
  finally
    Templates.Free;
  end;
end;

procedure TUnitTestADMXTemplates.PolicyMatchesSearch_IgnoresCaseAndAccents;
var
  Templates: TADMXTemplates;
  Simple: TADMXPolicy;
begin
  if not WriteFixture then
    raise Exception.Create('Unable to write the ADMX fixture');
  Templates := LoadTemplates;
  try
    Simple := Templates.FindPolicy('TestSimple');
    // The explanation contains "Configuracao e seguranca" with accents via
    // XML character references.
    Check(Templates.PolicyMatchesSearch(Simple, 'configuracao'));
    Check(Templates.PolicyMatchesSearch(Simple, 'SEGURANCA'));
    Check(Templates.PolicyMatchesSearch(Simple, 'SIMPLE'));
  finally
    Templates.Free;
  end;
end;

end.
