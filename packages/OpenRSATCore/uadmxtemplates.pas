unit uadmxtemplates;

{$mode objfpc}{$H+}

// ADMX / ADML policy template support.
//
// ADMX files describe the policy settings (registry key, values, elements),
// while ADML files provide the localized strings and presentation labels.
// This unit loads a PolicyDefinitions directory, exposes the categories and
// policies, and applies a policy state (Not Configured / Enabled / Disabled)
// to a TGPRegPol (Registry.pol) instance.
//
// The unit is intentionally independent from the GUI: it can be unit-tested
// without LCL and reused by any front-end.

interface

uses
  Classes,
  Contnrs,
  SysUtils,
  Generics.Collections,
  Generics.Defaults,
  DOM,
  XMLRead,
  mormot.core.base,
  mormot.core.text,
  mormot.core.unicode,
  ugpocore,
  ugpregpol;

type
  /// Side of the policy: Computer (HKLM) or User (HKCU).
  TADMXPolicyClass = (apcMachine, apcUser);

  /// State of a policy in the editor.
  TADMXPolicyState = (apsNotConfigured, apsEnabled, apsDisabled);

  /// Kind of an ADMX element (the controls shown in the policy editor).
  TADMXElementKind = (aekBoolean, aekDecimal, aekText, aekEnum, aekList,
    aekMultiText);

  /// Kind of a registry value declared by an ADMX file.
  TADMXValueKind = (avkDecimal, avkLongDecimal, avkString, avkList, avkDelete);

  /// A registry value to write when a policy is enabled or disabled.
  TADMXValueSpec = record
    Name: RawUtf8;
    Kind: TADMXValueKind;
    Value: RawUtf8;
  end;
  TADMXValueSpecDynArray = array of TADMXValueSpec;

  /// One item of an enum element.
  TADMXEnumItem = record
    DisplayName: RawUtf8;
    Value: TADMXValueSpec;
  end;
  TADMXEnumItemDynArray = array of TADMXEnumItem;

  { TADMXElement }

  /// One configurable element of a policy (checkbox, edit, combo, list...).
  TADMXElement = class
  public
    Kind: TADMXElementKind;
    ID: RawUtf8;
    ValueName: RawUtf8;
    Key: RawUtf8;
    LabelText: RawUtf8;
    DefaultValue: RawUtf8;
    ValuePrefix: RawUtf8;
    MinValue: Int64;
    MaxValue: Int64;
    HasMin: Boolean;
    HasMax: Boolean;
    Expandable: Boolean;
    Additive: Boolean;
    ExplicitValue: Boolean;
    EnumItems: TADMXEnumItemDynArray;
    destructor Destroy; override;
  end;

  { TADMXPolicy }

  /// A policy definition, as read from an ADMX file.
  TADMXPolicy = class
  public
    Name: RawUtf8;
    PolicyClass: TADMXPolicyClass;
    DisplayName: RawUtf8;
    Explain: RawUtf8;
    Key: RawUtf8;
    ValueName: RawUtf8;
    ParentCategory: RawUtf8;
    PresentationID: RawUtf8;
    EnabledValues: TADMXValueSpecDynArray;
    DisabledValues: TADMXValueSpecDynArray;
    EnabledList: TADMXValueSpecDynArray;
    DisabledList: TADMXValueSpecDynArray;
    Elements: array of TADMXElement;
    destructor Destroy; override;
  end;

  { TADMXCategory }

  /// A category of the ADMX tree.
  TADMXCategory = class
  public
    Name: RawUtf8;
    /// Namespace-qualified key ("namespace|name") used to resolve references
    /// between ADMX files (e.g. backup:Backup -> Microsoft.Policies.Backup|Backup).
    QualifiedName: RawUtf8;
    ParentName: RawUtf8;
    DisplayName: RawUtf8;
    Explain: RawUtf8;
  end;

  { TADMXPolicyConfig }

  /// Values entered by the user for the elements of one policy.
  TADMXPolicyConfig = class
  public
    State: TADMXPolicyState;
    Values: TStringList;
    constructor Create;
    destructor Destroy; override;
    function GetValue(const AID, ADefault: RawUtf8): RawUtf8;
    procedure SetValue(const AID, AValue: RawUtf8);
  end;

  { TADMXTemplates }

  /// Loads a PolicyDefinitions directory and applies ADMX policies to a
  /// Registry.pol.
  TADMXTemplates = class
  private
    fPolicies: TObjectList;
    fCategories: TObjectList;
    fStrings: specialize TDictionary<string, string>;
    fPresentationLabels: specialize TDictionary<string, string>;
    fPresentationDefaults: specialize TDictionary<string, string>;

    fPolicyIndex: TStringList;
    fCategoryIndex: TStringList;
    fCategoryNameIndex: TStringList;
    fNamespaceByPrefix: specialize TDictionary<string, string>;
    fCurrentNamespace: RawUtf8;
    fLoadedDirectory: RawUtf8;

    function ParseAdmxFile(const AFileName: RawUtf8): Boolean;
    function ParseAdmlFile(const AFileName: RawUtf8): Boolean;
    procedure ParseNamespaces(ANode: TDOMNode);
    function ResolveCategoryRef(const ARef: RawUtf8): RawUtf8;
    function QualifyCategoryName(const AName: RawUtf8): RawUtf8;
    procedure IndexPolicy(APolicy: TADMXPolicy);
    procedure IndexCategory(ACategory: TADMXCategory);
    procedure ParseCategory(ANode: TDOMNode);
    procedure ParsePolicy(ANode: TDOMNode);
    procedure ParseElements(APolicy: TADMXPolicy; ANode: TDOMNode);
    procedure ParseValueContainer(AParent: TDOMNode;
      const ADefaultName: RawUtf8; var AValues: TADMXValueSpecDynArray);
    procedure ParseValueNode(ANode: TDOMNode; const ADefaultName: RawUtf8;
      out ASpec: TADMXValueSpec);
    procedure ResolveAll;
    function ResolveText(const AValue: RawUtf8): RawUtf8;
    function PresentationLabel(const APresentationID, AElementID: RawUtf8): RawUtf8;
    function PresentationDefault(const APresentationID, AElementID: RawUtf8): RawUtf8;
    function PolicySearchText(APolicy: TADMXPolicy): RawUtf8;
  public
    constructor Create;
    destructor Destroy; override;

    /// Forget all loaded templates.
    procedure Clear;

    /// Load every *.admx of a directory and the *.adml of the best matching
    /// culture subdirectory. Returns False when no policy could be loaded.
    /// When AForce is False and ADir is already loaded, this is a no-op.
    function LoadDirectory(const ADir: RawUtf8; out AError: RawUtf8;
      AForce: Boolean = False): Boolean;

    /// Directory of the templates currently loaded ('' when empty).
    property LoadedDirectory: RawUtf8 read fLoadedDirectory;

    function FindPolicy(const AName: RawUtf8): TADMXPolicy;
    function FindCategory(const AName: RawUtf8): TADMXCategory;
    function PolicyCount: Integer;
    function GetPolicy(AIndex: Integer): TADMXPolicy;
    function CategoryCount: Integer;
    function GetCategory(AIndex: Integer): TADMXCategory;

    /// Read the current state and element values of a policy from a
    /// Registry.pol. Returns False when the policy has no registry key.
    function LoadPolicyConfig(APol: TGPRegPol; APolicy: TADMXPolicy;
      AConfig: TADMXPolicyConfig): Boolean;

    /// Return only the state of a policy (cheaper than LoadPolicyConfig).
    function PolicyState(APol: TGPRegPol; APolicy: TADMXPolicy): TADMXPolicyState;

    /// Write a policy state and its element values into a Registry.pol.
    /// When a setting is removed, the **del. / **delvals. directives are
    /// written so that the Group Policy client removes the old value.
    function ApplyPolicy(APol: TGPRegPol; APolicy: TADMXPolicy;
      AState: TADMXPolicyState; AConfig: TADMXPolicyConfig): Boolean;

    /// Display path of a category, from its root parent to the category
    /// itself ("Parent \ Child"). Returns '' when ACategory is nil.
    function CategoryPath(ACategory: TADMXCategory): RawUtf8;

    /// True when APolicy matches every whitespace-separated term of AQuery.
    /// The search covers the display name, technical name, explanation,
    /// element labels, enum item labels and the parent category path. It is
    /// case- and accent-insensitive. An empty query matches every policy.
    function PolicyMatchesSearch(APolicy: TADMXPolicy;
      const AQuery: RawUtf8): Boolean;
  end;

/// Text used in the interface for a policy state.
function ADMXPolicyStateText(AState: TADMXPolicyState): RawUtf8;

/// Text of a category, falling back to its technical name.
function ADMXCategoryText(ACategory: TADMXCategory): RawUtf8;

/// Text of a policy, falling back to its technical name.
function ADMXPolicyText(APolicy: TADMXPolicy): RawUtf8;

implementation

const
  ADMX_VALUE_DELETE_PREFIX = '**del.';
  ADMX_VALUE_DELETE_ALL = '**delvals.';

function DomToUtf8(const AValue: DOMString): RawUtf8;
begin
  result := RawUtf8(UTF8Encode(AValue));
end;

function LocalNameOf(const AName: DOMString): RawUtf8;
var
  Sep: Integer;
begin
  result := DomToUtf8(AName);
  Sep := Pos(':', result);
  if (Sep > 0) then
    result := Copy(result, Sep + 1, MaxInt);
end;

function FindChild(AParent: TDOMNode; const AName: RawUtf8): TDOMNode;
var
  Child: TDOMNode;
begin
  result := nil;
  if not Assigned(AParent) then
    Exit;
  Child := AParent.FirstChild;
  while Assigned(Child) do
  begin
    if (Child.NodeType = ELEMENT_NODE) and
       SameText(LocalNameOf(Child.NodeName), AName) then
      Exit(Child);
    Child := Child.NextSibling;
  end;
end;

function FindChildElement(AParent: TDOMNode; const AName: RawUtf8): TDOMNode;
begin
  result := FindChild(AParent, AName);
end;

function AttributeText(ANode: TDOMNode; const AName: RawUtf8): RawUtf8;
begin
  result := '';
  if Assigned(ANode) and (ANode.NodeType = ELEMENT_NODE) then
    result := DomToUtf8(TDOMElement(ANode).GetAttribute(DOMString(AName)));
end;

function NodeText(ANode: TDOMNode): RawUtf8;
begin
  result := '';
  if Assigned(ANode) then
    result := DomToUtf8(ANode.TextContent);
end;

function TrimUtf8(const AValue: RawUtf8): RawUtf8;
begin
  result := RawUtf8(Trim(string(AValue)));
end;

function StripPresentationRef(const AValue: RawUtf8): RawUtf8;
begin
  result := AValue;
  if (Length(result) > 16) and (Copy(result, 1, 15) = '$(presentation.') and
     (result[Length(result)] = ')') then
    result := Copy(result, 16, Length(result) - 16);
end;

function SplitLines(const AValue: RawUtf8): TStringList;
begin
  result := TStringList.Create;
  result.Text := string(AValue);
end;

function JoinLines(ALines: TStrings): RawUtf8;
var
  i: Integer;
begin
  result := '';
  for i := 0 to ALines.Count - 1 do
  begin
    if (i > 0) then
      result := result + #10;
    result := result + RawUtf8(ALines[i]);
  end;
end;

procedure CollectFiles(const ADirectory, AMask: RawUtf8;
  ADepth: Integer; AFiles: TStrings);
var
  SearchRec: TSearchRec;
  Directory: RawUtf8;

  procedure Scan(const APath: RawUtf8; ASubDepth: Integer);
  begin
    if (ASubDepth < 0) then
      Exit;
    if (FindFirst(APath + AMask, faAnyFile, SearchRec) = 0) then
    try
      repeat
        if (SearchRec.Name <> '.') and (SearchRec.Name <> '..') and
           ((SearchRec.Attr and faDirectory) = 0) then
          AFiles.Add(string(APath + RawUtf8(SearchRec.Name)));
      until (FindNext(SearchRec) <> 0);
    finally
      FindClose(SearchRec);
    end;

    if (ASubDepth = 0) then
      Exit;
    if (FindFirst(APath + '*', faAnyFile, SearchRec) = 0) then
    try
      repeat
        if (SearchRec.Name = '.') or (SearchRec.Name = '..') then
          Continue;
        if ((SearchRec.Attr and faDirectory) <> 0) then
        begin
          Directory := APath + RawUtf8(SearchRec.Name) + PathDelim;
          Scan(Directory, ASubDepth - 1);
        end;
      until (FindNext(SearchRec) <> 0);
    finally
      FindClose(SearchRec);
    end;
  end;

begin
  Directory := IncludeTrailingPathDelimiter(string(ADirectory));
  Scan(RawUtf8(Directory), ADepth);
end;

function PreferredCulture: RawUtf8;
var
  Value: RawUtf8;
  Sep: Integer;
begin
  result := '';
  Value := RawUtf8(GetEnvironmentVariable('LC_ALL'));
  if (Value = '') then
    Value := RawUtf8(GetEnvironmentVariable('LANG'));
  if (Value = '') then
    Exit;
  Sep := Pos('.', Value);
  if (Sep > 0) then
    Value := Copy(Value, 1, Sep - 1);
  Value := StringReplace(string(Value), '_', '-', [rfReplaceAll]);
  result := Value;
end;

/// Choose the culture subdirectory that best matches the current locale.
/// Only one culture is parsed: ADMX stores one ADML per language, and loading
/// all of them (a Windows Central Store can have thousands) is very slow.
function SelectCultureDirectory(const ADir, APreferred: RawUtf8): RawUtf8;
var
  SearchRec: TSearchRec;
  Names, LowerNames: TStringList;
  i, Index: Integer;
  LowerPreferred, BaseLanguage: string;

  function PathOf(AIndex: Integer): RawUtf8;
  begin
    result := IncludeTrailingPathDelimiter(ADir) +
      RawUtf8(Names[AIndex]);
  end;

  function FindName(const AName: string): Integer;
  begin
    if (AName = '') then
      Exit(-1);
    result := LowerNames.IndexOf(AName);
  end;

begin
  result := '';
  if not DirectoryExists(string(ADir)) then
    Exit;

  Names := TStringList.Create;
  LowerNames := TStringList.Create;
  try
    if (FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faDirectory,
      SearchRec) = 0) then
    try
      repeat
        if (SearchRec.Name = '.') or (SearchRec.Name = '..') then
          Continue;
        if ((SearchRec.Attr and faDirectory) <> 0) then
        begin
          Names.Add(SearchRec.Name);
          LowerNames.Add(LowerCase(SearchRec.Name));
        end;
      until (FindNext(SearchRec) <> 0);
    finally
      FindClose(SearchRec);
    end;

    LowerPreferred := LowerCase(string(APreferred));
    // 1. Exact locale, e.g. pt-BR.
    Index := FindName(LowerPreferred);
    if (Index >= 0) then
      Exit(PathOf(Index));

    // 2. Language only, e.g. pt when the preferred locale is pt-BR.
    BaseLanguage := LowerPreferred;
    i := Pos('-', BaseLanguage);
    if (i > 0) then
      BaseLanguage := Copy(BaseLanguage, 1, i - 1);
    Index := FindName(BaseLanguage);
    if (Index >= 0) then
      Exit(PathOf(Index));

    // 3. English, the usual fallback for ADMX templates.
    Index := FindName('en-us');
    if (Index >= 0) then
      Exit(PathOf(Index));
    for i := 0 to LowerNames.Count - 1 do
      if (Copy(LowerNames[i], 1, 3) = 'en-') then
        Exit(PathOf(i));

    // 4. Any available culture, so the editor is never left without labels.
    if (LowerNames.Count > 0) then
      result := PathOf(0);
  finally
    FreeAndNil(LowerNames);
    FreeAndNil(Names);
  end;
end;

{ TADMXElement }

destructor TADMXElement.Destroy;
begin
  EnumItems := nil;
  inherited Destroy;
end;

{ TADMXPolicy }

destructor TADMXPolicy.Destroy;
var
  i: Integer;
begin
  for i := 0 to High(Elements) do
    Elements[i].Free;
  Elements := nil;
  inherited Destroy;
end;

{ TADMXPolicyConfig }

constructor TADMXPolicyConfig.Create;
begin
  Values := TStringList.Create;
  Values.NameValueSeparator := '=';
  State := apsNotConfigured;
end;

destructor TADMXPolicyConfig.Destroy;
begin
  FreeAndNil(Values);
  inherited Destroy;
end;

function TADMXPolicyConfig.GetValue(const AID, ADefault: RawUtf8): RawUtf8;
begin
  result := RawUtf8(Values.Values[string(AID)]);
  if (result = '') then
    result := ADefault;
end;

procedure TADMXPolicyConfig.SetValue(const AID, AValue: RawUtf8);
begin
  Values.Values[string(AID)] := string(AValue);
end;

{ TADMXTemplates }

constructor TADMXTemplates.Create;
begin
  fPolicies := TObjectList.Create(True);
  fCategories := TObjectList.Create(True);
  fStrings := specialize TDictionary<string, string>.Create;
  fPresentationLabels := specialize TDictionary<string, string>.Create;
  fPresentationDefaults := specialize TDictionary<string, string>.Create;
  fPolicyIndex := TStringList.Create;
  fPolicyIndex.Sorted := True;
  fPolicyIndex.CaseSensitive := False;
  fPolicyIndex.Duplicates := dupIgnore;
  fCategoryIndex := TStringList.Create;
  fCategoryIndex.Sorted := True;
  fCategoryIndex.CaseSensitive := False;
  fCategoryIndex.Duplicates := dupIgnore;
  fCategoryNameIndex := TStringList.Create;
  fCategoryNameIndex.Sorted := True;
  fCategoryNameIndex.CaseSensitive := False;
  fCategoryNameIndex.Duplicates := dupIgnore;
  fNamespaceByPrefix := specialize TDictionary<string, string>.Create;
end;

destructor TADMXTemplates.Destroy;
begin
  FreeAndNil(fNamespaceByPrefix);
  FreeAndNil(fCategoryNameIndex);
  FreeAndNil(fCategoryIndex);
  FreeAndNil(fPolicyIndex);
  FreeAndNil(fPresentationDefaults);
  FreeAndNil(fPresentationLabels);
  FreeAndNil(fStrings);
  FreeAndNil(fCategories);
  FreeAndNil(fPolicies);
  inherited Destroy;
end;

procedure TADMXTemplates.Clear;
begin
  fPolicies.Clear;
  fCategories.Clear;
  fStrings.Clear;
  fPresentationLabels.Clear;
  fPresentationDefaults.Clear;
  fPolicyIndex.Clear;
  fCategoryIndex.Clear;
  fCategoryNameIndex.Clear;
  fNamespaceByPrefix.Clear;
  fCurrentNamespace := '';
  fLoadedDirectory := '';
end;

procedure TADMXTemplates.IndexPolicy(APolicy: TADMXPolicy);
begin
  if Assigned(APolicy) and (APolicy.Name <> '') then
    fPolicyIndex.AddObject(string(APolicy.Name), APolicy);
end;

procedure TADMXTemplates.IndexCategory(ACategory: TADMXCategory);
begin
  if not Assigned(ACategory) or (ACategory.Name = '') then
    Exit;
  if (ACategory.QualifiedName <> '') then
    fCategoryIndex.AddObject(string(ACategory.QualifiedName), ACategory);
  fCategoryNameIndex.AddObject(string(ACategory.Name), ACategory);
end;

function TADMXTemplates.LoadDirectory(const ADir: RawUtf8;
  out AError: RawUtf8; AForce: Boolean): Boolean;
var
  Files: TStringList;
  CultureDirectory: string;
  i: Integer;
  Errors: string;
begin
  AError := '';
  Errors := '';

  // Reuse the templates already in memory when the same folder is opened
  // again (e.g. the editor is reopened from the GPO module).
  if not AForce and (fLoadedDirectory <> '') and
     SameFileName(ExcludeTrailingPathDelimiter(string(ADir)),
       ExcludeTrailingPathDelimiter(string(fLoadedDirectory))) then
    Exit(fPolicies.Count > 0);

  Clear;

  if not DirectoryExists(string(ADir)) then
  begin
    AError := FormatUtf8('Directory "%" not found', [ADir]);
    Exit(False);
  end;

  // Fill the resource dictionaries from the ADML files. They are hash maps,
  // so the thousands of $(string.*) references are resolved in O(1).
  Files := TStringList.Create;
  try
    CollectFiles(ADir, '*.admx', 0, Files);
    for i := 0 to Files.Count - 1 do
      if not ParseAdmxFile(RawUtf8(Files[i])) then
        Errors := Errors + Files[i] + sLineBreak;

    if (fPolicies.Count = 0) then
    begin
      AError := FormatUtf8('No policy could be read from "%"', [ADir]);
      if (Errors <> '') then
        AError := AError + ': ' + RawUtf8(Errors);
      Exit(False);
    end;

    // ADML files are stored per culture. Parsing every culture is both
    // useless (only one language is displayed) and very slow, so load the
    // best match for the current locale only.
    CultureDirectory := string(SelectCultureDirectory(ADir, PreferredCulture));
    Files.Clear;
    if (CultureDirectory <> '') then
      CollectFiles(RawUtf8(CultureDirectory), '*.adml', 0, Files)
    else
      // Some template packs keep the ADML next to the ADMX.
      CollectFiles(ADir, '*.adml', 0, Files);

    for i := 0 to Files.Count - 1 do
      ParseAdmlFile(RawUtf8(Files[i]));

    ResolveAll;
    fLoadedDirectory := ADir;
    result := True;
  finally
    FreeAndNil(Files);
  end;
end;

procedure TADMXTemplates.ParseNamespaces(ANode: TDOMNode);
var
  Node, Target: TDOMNode;
  Prefix, Namespace: RawUtf8;
begin
  Target := FindChild(ANode, 'target');
  if Assigned(Target) then
  begin
    Namespace := AttributeText(Target, 'namespace');
    Prefix := AttributeText(Target, 'prefix');
    fCurrentNamespace := Namespace;
    if (Prefix <> '') and (Namespace <> '') then
      fNamespaceByPrefix.AddOrSetValue(string(Prefix), string(Namespace));
  end;

  Node := ANode.FirstChild;
  while Assigned(Node) do
  begin
    if (Node.NodeType = ELEMENT_NODE) and
       SameText(LocalNameOf(Node.NodeName), 'using') then
    begin
      Prefix := AttributeText(Node, 'prefix');
      Namespace := AttributeText(Node, 'namespace');
      if (Prefix <> '') and (Namespace <> '') then
        fNamespaceByPrefix.AddOrSetValue(string(Prefix), string(Namespace));
    end;
    Node := Node.NextSibling;
  end;
end;

function TADMXTemplates.ResolveCategoryRef(const ARef: RawUtf8): RawUtf8;
var
  Sep: Integer;
  Prefix, Namespace: RawUtf8;
  Found: string;
begin
  result := ARef;
  if (ARef = '') then
    Exit;

  Sep := Pos(':', ARef);
  if (Sep > 0) then
  begin
    Prefix := Copy(ARef, 1, Sep - 1);
    if fNamespaceByPrefix.TryGetValue(string(Prefix), Found) then
    begin
      Namespace := RawUtf8(Found);
      result := Namespace + '|' + Copy(ARef, Sep + 1, MaxInt);
    end;
    Exit;
  end;

  if (fCurrentNamespace <> '') then
    result := fCurrentNamespace + '|' + ARef;
end;

function TADMXTemplates.QualifyCategoryName(const AName: RawUtf8): RawUtf8;
begin
  if (fCurrentNamespace <> '') then
    result := fCurrentNamespace + '|' + AName
  else
    result := AName;
end;

function TADMXTemplates.ParseAdmxFile(const AFileName: RawUtf8): Boolean;
var
  Doc: TXMLDocument;
  Root: TDOMNode;
  Node: TDOMNode;
begin
  result := False;
  Doc := nil;
  try
    try
      ReadXMLFile(Doc, string(AFileName));
    except
      Exit;
    end;

    Root := Doc.DocumentElement;
    if not Assigned(Root) then
      Exit;

    fCurrentNamespace := '';
    Node := Root.FirstChild;
    while Assigned(Node) do
    begin
      if (Node.NodeType = ELEMENT_NODE) then
      begin
        if SameText(LocalNameOf(Node.NodeName), 'policyNamespaces') then
          ParseNamespaces(Node)
        else if SameText(LocalNameOf(Node.NodeName), 'categories') then
          ParseCategory(Node)
        else if SameText(LocalNameOf(Node.NodeName), 'policies') then
          ParsePolicy(Node);
      end;
      Node := Node.NextSibling;
    end;
    result := True;
  finally
    FreeAndNil(Doc);
  end;
end;

function TADMXTemplates.ParseAdmlFile(const AFileName: RawUtf8): Boolean;
var
  Doc: TXMLDocument;
  Root, Resources, Table, Node, Item, LabelNode: TDOMNode;
  ID, ElementID, LabelText, DefaultValue: RawUtf8;
begin
  result := False;
  Doc := nil;
  try
    try
      ReadXMLFile(Doc, string(AFileName));
    except
      Exit;
    end;

    Root := Doc.DocumentElement;
    Resources := FindChild(Root, 'resources');
    if not Assigned(Resources) then
      Exit;

    Table := FindChild(Resources, 'stringTable');
    if Assigned(Table) then
    begin
      Node := Table.FirstChild;
      while Assigned(Node) do
      begin
        if (Node.NodeType = ELEMENT_NODE) and
           SameText(LocalNameOf(Node.NodeName), 'string') then
        begin
          ID := AttributeText(Node, 'id');
          if (ID <> '') then
            fStrings.AddOrSetValue(string(ID),
              string(TrimUtf8(NodeText(Node))));
        end;
        Node := Node.NextSibling;
      end;
    end;

    Table := FindChild(Resources, 'presentationTable');
    if Assigned(Table) then
    begin
      Node := Table.FirstChild;
      while Assigned(Node) do
      begin
        if (Node.NodeType = ELEMENT_NODE) and
           SameText(LocalNameOf(Node.NodeName), 'presentation') then
        begin
          ID := AttributeText(Node, 'id');
          Item := Node.FirstChild;
          while Assigned(Item) do
          begin
            if (Item.NodeType = ELEMENT_NODE) then
            begin
              // Modern ADML uses refId + a nested <label> (or the element
              // text); older templates use id + label="" attributes.
              ElementID := AttributeText(Item, 'refId');
              if (ElementID = '') then
                ElementID := AttributeText(Item, 'id');

              DefaultValue := AttributeText(Item, 'defaultValue');
              LabelText := AttributeText(Item, 'label');
              if (LabelText = '') then
              begin
                LabelNode := FindChild(Item, 'label');
                if Assigned(LabelNode) then
                  LabelText := TrimUtf8(NodeText(LabelNode))
                else
                  LabelText := TrimUtf8(NodeText(Item));
              end;

              if (ElementID <> '') then
              begin
                if (LabelText <> '') then
                  fPresentationLabels.AddOrSetValue(string(ID + '/' + ElementID),
                    string(LabelText));
                if (DefaultValue <> '') then
                  fPresentationDefaults.AddOrSetValue(
                    string(ID + '/' + ElementID), string(DefaultValue));
              end;
            end;
            Item := Item.NextSibling;
          end;
        end;
        Node := Node.NextSibling;
      end;
    end;
    result := True;
  finally
    FreeAndNil(Doc);
  end;
end;

procedure TADMXTemplates.ParseCategory(ANode: TDOMNode);
var
  Node: TDOMNode;
  Category: TADMXCategory;
  ParentNode: TDOMNode;
begin
  Node := ANode.FirstChild;
  while Assigned(Node) do
  begin
    if (Node.NodeType = ELEMENT_NODE) and
       SameText(LocalNameOf(Node.NodeName), 'category') then
    begin
      Category := TADMXCategory.Create;
      Category.Name := AttributeText(Node, 'name');
      Category.QualifiedName := QualifyCategoryName(Category.Name);
      Category.DisplayName := AttributeText(Node, 'displayName');
      Category.Explain := AttributeText(Node, 'explain');
      ParentNode := FindChild(Node, 'parentCategory');
      if Assigned(ParentNode) then
        Category.ParentName := ResolveCategoryRef(AttributeText(ParentNode, 'ref'));
      if (Category.Name <> '') then
      begin
        fCategories.Add(Category);
        IndexCategory(Category);
      end
      else
        Category.Free;
    end;
    Node := Node.NextSibling;
  end;
end;

procedure TADMXTemplates.ParseValueNode(ANode: TDOMNode;
  const ADefaultName: RawUtf8; out ASpec: TADMXValueSpec);
var
  KindName: RawUtf8;
begin
  FillChar(ASpec, SizeOf(ASpec), 0);
  ASpec.Name := ADefaultName;
  if not Assigned(ANode) or (ANode.NodeType <> ELEMENT_NODE) then
    Exit;

  KindName := LocalNameOf(ANode.NodeName);
  if (AttributeText(ANode, 'valueName') <> '') then
    ASpec.Name := AttributeText(ANode, 'valueName');

  if SameText(KindName, 'decimal') then
  begin
    ASpec.Kind := avkDecimal;
    ASpec.Value := AttributeText(ANode, 'value');
  end
  else if SameText(KindName, 'longDecimal') then
  begin
    ASpec.Kind := avkLongDecimal;
    ASpec.Value := AttributeText(ANode, 'value');
  end
  else if SameText(KindName, 'string') then
  begin
    ASpec.Kind := avkString;
    ASpec.Value := AttributeText(ANode, 'value');
  end
  else if SameText(KindName, 'list') then
  begin
    ASpec.Kind := avkList;
    ASpec.Value := AttributeText(ANode, 'value');
  end
  else if SameText(KindName, 'delete') then
  begin
    ASpec.Kind := avkDelete;
    ASpec.Value := '';
  end;
end;

procedure TADMXTemplates.ParseValueContainer(AParent: TDOMNode;
  const ADefaultName: RawUtf8; var AValues: TADMXValueSpecDynArray);
var
  Node, ValueNode: TDOMNode;
  Spec: TADMXValueSpec;
begin
  AValues := nil;
  if not Assigned(AParent) then
    Exit;

  Node := AParent.FirstChild;
  while Assigned(Node) do
  begin
    if (Node.NodeType = ELEMENT_NODE) then
    begin
      if SameText(LocalNameOf(Node.NodeName), 'item') then
      begin
        ValueNode := FindChild(Node, 'value');
        if Assigned(ValueNode) then
        begin
          // <item valueName="X"><value><decimal value="1"/></value></item>
          ParseValueNode(ValueNode.FirstChild, AttributeText(Node, 'valueName'),
            Spec);
          if (Spec.Name <> '') then
          begin
            SetLength(AValues, Length(AValues) + 1);
            AValues[High(AValues)] := Spec;
          end;
        end;
      end
      else
      begin
        ParseValueNode(Node, ADefaultName, Spec);
        if (Spec.Name <> '') then
        begin
          SetLength(AValues, Length(AValues) + 1);
          AValues[High(AValues)] := Spec;
        end;
      end;
    end;
    Node := Node.NextSibling;
  end;
end;

procedure TADMXTemplates.ParseElements(APolicy: TADMXPolicy; ANode: TDOMNode);
var
  Node, ItemNode, ValueNode, EnumItem: TDOMNode;
  Element: TADMXElement;
  KindName: RawUtf8;
  EnumItemData: TADMXEnumItem;
begin
  Node := ANode.FirstChild;
  while Assigned(Node) do
  begin
    if (Node.NodeType <> ELEMENT_NODE) then
    begin
      Node := Node.NextSibling;
      Continue;
    end;

    KindName := LocalNameOf(Node.NodeName);
    Element := nil;
    if SameText(KindName, 'boolean') then
    begin
      Element := TADMXElement.Create;
      Element.Kind := aekBoolean;
    end
    else if SameText(KindName, 'decimal') then
    begin
      Element := TADMXElement.Create;
      Element.Kind := aekDecimal;
    end
    else if SameText(KindName, 'text') then
    begin
      Element := TADMXElement.Create;
      Element.Kind := aekText;
    end
    else if SameText(KindName, 'enum') then
    begin
      Element := TADMXElement.Create;
      Element.Kind := aekEnum;
    end
    else if SameText(KindName, 'list') then
    begin
      Element := TADMXElement.Create;
      Element.Kind := aekList;
    end
    else if SameText(KindName, 'multiText') then
    begin
      Element := TADMXElement.Create;
      Element.Kind := aekMultiText;
    end;

    if not Assigned(Element) then
    begin
      Node := Node.NextSibling;
      Continue;
    end;

    Element.ID := AttributeText(Node, 'id');
    Element.ValueName := AttributeText(Node, 'valueName');
    Element.Key := AttributeText(Node, 'key');
    Element.DefaultValue := AttributeText(Node, 'defaultValue');
    Element.ValuePrefix := AttributeText(Node, 'valuePrefix');
    Element.HasMin := AttributeText(Node, 'minValue') <> '';
    Element.HasMax := AttributeText(Node, 'maxValue') <> '';
    if Element.HasMin then
      Element.MinValue := StrToInt64Def(string(AttributeText(Node, 'minValue')), 0);
    if Element.HasMax then
      Element.MaxValue := StrToInt64Def(string(AttributeText(Node, 'maxValue')), 0);
    Element.Expandable := SameText(AttributeText(Node, 'expandable'), 'true');
    Element.Additive := not SameText(AttributeText(Node, 'additive'), 'false');
    Element.ExplicitValue := SameText(AttributeText(Node, 'explicitValue'), 'true');

    if (Element.Kind = aekEnum) then
    begin
      ItemNode := Node.FirstChild;
      while Assigned(ItemNode) do
      begin
        if (ItemNode.NodeType = ELEMENT_NODE) and
           SameText(LocalNameOf(ItemNode.NodeName), 'item') then
        begin
          ValueNode := FindChild(ItemNode, 'value');
          if Assigned(ValueNode) then
          begin
            FillChar(EnumItemData, SizeOf(EnumItemData), 0);
            EnumItemData.DisplayName := AttributeText(ItemNode, 'displayName');
            ParseValueNode(ValueNode.FirstChild, '', EnumItemData.Value);
            SetLength(Element.EnumItems, Length(Element.EnumItems) + 1);
            Element.EnumItems[High(Element.EnumItems)] := EnumItemData;
          end;
        end;
        ItemNode := ItemNode.NextSibling;
      end;
    end;

    if (Element.ID <> '') then
    begin
      SetLength(APolicy.Elements, Length(APolicy.Elements) + 1);
      APolicy.Elements[High(APolicy.Elements)] := Element;
    end
    else
      Element.Free;

    Node := Node.NextSibling;
  end;
end;

procedure TADMXTemplates.ParsePolicy(ANode: TDOMNode);
var
  Node, Child, ParentNode: TDOMNode;
  Policy: TADMXPolicy;
  PolicyClassName: RawUtf8;
begin
  Node := ANode.FirstChild;
  while Assigned(Node) do
  begin
    if (Node.NodeType <> ELEMENT_NODE) or
       not SameText(LocalNameOf(Node.NodeName), 'policy') then
    begin
      Node := Node.NextSibling;
      Continue;
    end;

    Policy := TADMXPolicy.Create;
    Policy.Name := AttributeText(Node, 'name');
    Policy.DisplayName := AttributeText(Node, 'displayName');
    Policy.Explain := AttributeText(Node, 'explain');
    Policy.Key := AttributeText(Node, 'key');
    Policy.ValueName := AttributeText(Node, 'valueName');
    Policy.PresentationID := StripPresentationRef(
      AttributeText(Node, 'presentation'));
    PolicyClassName := AttributeText(Node, 'class');
    if SameText(PolicyClassName, 'User') then
      Policy.PolicyClass := apcUser
    else
      Policy.PolicyClass := apcMachine;

    Child := Node.FirstChild;
    while Assigned(Child) do
    begin
      if (Child.NodeType = ELEMENT_NODE) then
      begin
        if SameText(LocalNameOf(Child.NodeName), 'parentCategory') then
          Policy.ParentCategory := ResolveCategoryRef(AttributeText(Child, 'ref'))
        else if SameText(LocalNameOf(Child.NodeName), 'enabledValue') then
          ParseValueContainer(Child, Policy.ValueName, Policy.EnabledValues)
        else if SameText(LocalNameOf(Child.NodeName), 'disabledValue') then
          ParseValueContainer(Child, Policy.ValueName, Policy.DisabledValues)
        else if SameText(LocalNameOf(Child.NodeName), 'enabledList') then
          ParseValueContainer(Child, Policy.ValueName, Policy.EnabledList)
        else if SameText(LocalNameOf(Child.NodeName), 'disabledList') then
          ParseValueContainer(Child, Policy.ValueName, Policy.DisabledList)
        else if SameText(LocalNameOf(Child.NodeName), 'elements') then
          ParseElements(Policy, Child);
      end;
      Child := Child.NextSibling;
    end;

    if (Policy.Name <> '') then
    begin
      fPolicies.Add(Policy);
      IndexPolicy(Policy);
    end
    else
      Policy.Free;

    Node := Node.NextSibling;
  end;
end;

function TADMXTemplates.ResolveText(const AValue: RawUtf8): RawUtf8;
var
  StartPos, EndPos: Integer;
  Key, Replacement: RawUtf8;
  Found: string;
begin
  result := AValue;
  StartPos := Pos('$(string.', result);
  while (StartPos > 0) do
  begin
    EndPos := PosEx(')', result, StartPos);
    if (EndPos = 0) then
      Break;
    Key := Copy(result, StartPos + 9, EndPos - StartPos - 9);
    if fStrings.TryGetValue(string(Key), Found) then
      Replacement := RawUtf8(Found)
    else
      Replacement := Key;
    result := Copy(result, 1, StartPos - 1) + Replacement +
      Copy(result, EndPos + 1, MaxInt);
    StartPos := PosEx('$(string.', result, StartPos + Length(Replacement));
  end;
end;

function TADMXTemplates.PresentationLabel(const APresentationID,
  AElementID: RawUtf8): RawUtf8;
var
  Found: string;
begin
  result := '';
  if fPresentationLabels.TryGetValue(string(APresentationID + '/' + AElementID),
    Found) then
    result := RawUtf8(Found);
end;

function TADMXTemplates.PresentationDefault(const APresentationID,
  AElementID: RawUtf8): RawUtf8;
var
  Found: string;
begin
  result := '';
  if fPresentationDefaults.TryGetValue(
    string(APresentationID + '/' + AElementID), Found) then
    result := RawUtf8(Found);
end;

procedure TADMXTemplates.ResolveAll;
var
  i, j, k: Integer;
  Policy: TADMXPolicy;
  Category: TADMXCategory;
  Element: TADMXElement;
  LabelText: RawUtf8;
begin
  for i := 0 to fCategories.Count - 1 do
  begin
    Category := TADMXCategory(fCategories[i]);
    Category.DisplayName := ResolveText(Category.DisplayName);
    Category.Explain := ResolveText(Category.Explain);
  end;

  for i := 0 to fPolicies.Count - 1 do
  begin
    Policy := TADMXPolicy(fPolicies[i]);
    Policy.DisplayName := ResolveText(Policy.DisplayName);
    Policy.Explain := ResolveText(Policy.Explain);
    for j := 0 to High(Policy.Elements) do
    begin
      Element := Policy.Elements[j];
      LabelText := PresentationLabel(Policy.PresentationID, Element.ID);
      if (LabelText = '') then
        LabelText := Element.ID;
      Element.LabelText := ResolveText(LabelText);
      if (Element.DefaultValue = '') then
        Element.DefaultValue := ResolveText(
          PresentationDefault(Policy.PresentationID, Element.ID));
      for k := 0 to High(Element.EnumItems) do
        Element.EnumItems[k].DisplayName :=
          ResolveText(Element.EnumItems[k].DisplayName);
    end;
  end;
end;

function TADMXTemplates.FindPolicy(const AName: RawUtf8): TADMXPolicy;
var
  Index: Integer;
begin
  result := nil;
  Index := fPolicyIndex.IndexOf(string(AName));
  if (Index >= 0) then
    result := TADMXPolicy(fPolicyIndex.Objects[Index]);
end;

function TADMXTemplates.FindCategory(const AName: RawUtf8): TADMXCategory;
var
  Index: Integer;
begin
  result := nil;
  if (AName = '') then
    Exit;

  // Qualified references ("namespace|name") use the namespace index. Plain
  // names are kept for callers/tests that only know the local category name.
  if (Pos('|', AName) > 0) then
    Index := fCategoryIndex.IndexOf(string(AName))
  else
    Index := fCategoryNameIndex.IndexOf(string(AName));

  if (Index >= 0) then
    if (Pos('|', AName) > 0) then
      result := TADMXCategory(fCategoryIndex.Objects[Index])
    else
      result := TADMXCategory(fCategoryNameIndex.Objects[Index]);
end;

function TADMXTemplates.PolicyCount: Integer;
begin
  result := fPolicies.Count;
end;

function TADMXTemplates.GetPolicy(AIndex: Integer): TADMXPolicy;
begin
  result := TADMXPolicy(fPolicies[AIndex]);
end;

function TADMXTemplates.CategoryCount: Integer;
begin
  result := fCategories.Count;
end;

function TADMXTemplates.GetCategory(AIndex: Integer): TADMXCategory;
begin
  result := TADMXCategory(fCategories[AIndex]);
end;

function GetElementKey(APol: TGPRegPol; APolicy: TADMXPolicy;
  AElement: TADMXElement): TGPRegPolKey;
var
  Path: RawUtf8;
begin
  Path := AElement.Key;
  if (Path = '') then
    Path := APolicy.Key;
  if (Path = '') then
    Exit(nil);
  result := APol.AddKey(Path);
end;

procedure MarkValueDeleted(AKey: TGPRegPolKey; const AName: RawUtf8);
begin
  if not Assigned(AKey) or (AName = '') then
    Exit;
  AKey.RemoveValue(RawUtf8(ADMX_VALUE_DELETE_PREFIX + AName));
  AKey.SetStringValue(RawUtf8(ADMX_VALUE_DELETE_PREFIX + AName), ' ');
end;

procedure MarkAllValuesDeleted(AKey: TGPRegPolKey);
begin
  if not Assigned(AKey) then
    Exit;
  AKey.RemoveValue(ADMX_VALUE_DELETE_ALL);
  AKey.SetStringValue(ADMX_VALUE_DELETE_ALL, ' ');
end;

procedure ClearValue(AKey: TGPRegPolKey; const AName: RawUtf8);
begin
  if not Assigned(AKey) or (AName = '') then
    Exit;
  AKey.RemoveValue(AName);
  MarkValueDeleted(AKey, AName);
end;

procedure WriteValue(AKey: TGPRegPolKey; const AName: RawUtf8;
  AKind: TADMXValueKind; const AValue: RawUtf8; AExpandable: Boolean);
var
  Number: Int64;
  Data: RawByteString;
begin
  if not Assigned(AKey) or (AName = '') then
    Exit;

  AKey.RemoveValue(RawUtf8(ADMX_VALUE_DELETE_PREFIX + AName));

  case AKind of
    avkDecimal:
      AKey.SetDWordValue(AName, Cardinal(StrToInt64Def(string(AValue), 0)));
    avkLongDecimal:
      begin
        Number := StrToInt64Def(string(AValue), 0);
        SetLength(Data, SizeOf(Int64));
        PInt64(@Data[1])^ := Number;
        AKey.SetValueData(AName, REG_QWORD, Data);
      end;
    avkString:
      if AExpandable then
        AKey.SetValueData(AName, REG_EXPAND_SZ, AValue)
      else
        AKey.SetStringValue(AName, AValue);
    avkDelete:
      MarkValueDeleted(AKey, AName);
  end;
end;

procedure WriteSpec(APol: TGPRegPol; APolicy: TADMXPolicy;
  const ASpec: TADMXValueSpec);
var
  AKey: TGPRegPolKey;
begin
  if (ASpec.Name = '') then
    Exit;
  if (APolicy.Key = '') then
    Exit;
  AKey := APol.AddKey(APolicy.Key);
  WriteValue(AKey, ASpec.Name, ASpec.Kind, ASpec.Value, False);
end;

procedure ClearSpec(APol: TGPRegPol; APolicy: TADMXPolicy;
  const ASpec: TADMXValueSpec);
var
  AKey: TGPRegPolKey;
begin
  if (ASpec.Name = '') or (APolicy.Key = '') then
    Exit;
  AKey := APol.AddKey(APolicy.Key);
  ClearValue(AKey, ASpec.Name);
end;

function ElementConfigured(const AConfig: TADMXPolicyConfig;
  const AElement: TADMXElement): Boolean;
begin
  // An element may legitimately be configured with an empty text value, so
  // only the presence of the name matters here.
  result := (AConfig <> nil) and
    (AConfig.Values.IndexOfName(string(AElement.ID)) >= 0);
end;

procedure ApplyListElement(APol: TGPRegPol; APolicy: TADMXPolicy;
  AElement: TADMXElement; AConfig: TADMXPolicyConfig);
var
  AKey: TGPRegPolKey;
  Lines: TStringList;
  i: Integer;
  ValueName: RawUtf8;
  Prefix: RawUtf8;
begin
  AKey := GetElementKey(APol, APolicy, AElement);
  if not Assigned(AKey) then
    Exit;

  Prefix := AElement.ValuePrefix;
  Lines := TStringList.Create;
  try
    if ElementConfigured(AConfig, AElement) then
      Lines.Text := string(AConfig.Values.Values[string(AElement.ID)]);

    if not AElement.Additive then
    begin
      // Remove the values of a previous list and ask the client to clear
      // them before applying the new ones.
      for i := High(AKey.Values) downto 0 do
        if (Prefix = '') or (Copy(AKey.Values[i].Name, 1, Length(Prefix)) = Prefix) then
          AKey.RemoveValue(AKey.Values[i].Name);
      MarkAllValuesDeleted(AKey);
    end;

    for i := 0 to Lines.Count - 1 do
    begin
      ValueName := Prefix + RawUtf8(IntToStr(i + 1));
      WriteValue(AKey, ValueName, avkString, RawUtf8(Lines[i]),
        AElement.Expandable);
    end;
  finally
    FreeAndNil(Lines);
  end;
end;

procedure ApplyElement(APol: TGPRegPol; APolicy: TADMXPolicy;
  AElement: TADMXElement; AState: TADMXPolicyState;
  AConfig: TADMXPolicyConfig);
var
  AKey: TGPRegPolKey;
  Value: RawUtf8;
  ItemIndex: Integer;
  ItemValue: RawUtf8;
  i: Integer;
begin
  if (AElement.Kind = aekList) then
  begin
    if (AState = apsEnabled) then
      ApplyListElement(APol, APolicy, AElement, AConfig)
    else
      ApplyListElement(APol, APolicy, AElement, nil);
    Exit;
  end;

  AKey := GetElementKey(APol, APolicy, AElement);
  if not Assigned(AKey) then
    Exit;

  if (AState <> apsEnabled) or not ElementConfigured(AConfig, AElement) then
  begin
    ClearValue(AKey, AElement.ValueName);
    Exit;
  end;

  Value := AConfig.Values.Values[string(AElement.ID)];

  case AElement.Kind of
    aekBoolean:
      WriteValue(AKey, AElement.ValueName, avkDecimal,
        BoolToStr(SameText(Value, '1') or SameText(Value, 'true'), '1', '0'),
        False);
    aekDecimal:
      WriteValue(AKey, AElement.ValueName, avkDecimal, Value, False);
    aekText:
      WriteValue(AKey, AElement.ValueName, avkString, Value,
        AElement.Expandable);
    aekMultiText:
      AKey.SetValueData(AElement.ValueName, REG_MULTI_SZ, Value);
    aekEnum:
      begin
        ItemIndex := -1;
        for i := 0 to High(AElement.EnumItems) do
          if SameText(AElement.EnumItems[i].Value.Value, Value) then
          begin
            ItemIndex := i;
            Break;
          end;
        if (ItemIndex < 0) then
        begin
          ItemIndex := StrToIntDef(string(Value), -1) - 1;
          if (ItemIndex < 0) or (ItemIndex > High(AElement.EnumItems)) then
            ItemIndex := 0;
        end;
        if (ItemIndex >= 0) and (ItemIndex <= High(AElement.EnumItems)) then
        begin
          ItemValue := AElement.EnumItems[ItemIndex].Value.Value;
          WriteValue(AKey, AElement.ValueName,
            AElement.EnumItems[ItemIndex].Value.Kind, ItemValue, False);
        end;
      end;
  end;
end;

function TADMXTemplates.ApplyPolicy(APol: TGPRegPol; APolicy: TADMXPolicy;
  AState: TADMXPolicyState; AConfig: TADMXPolicyConfig): Boolean;
var
  i: Integer;
  AKey: TGPRegPolKey;
begin
  result := False;
  if not Assigned(APol) or not Assigned(APolicy) or (APolicy.Key = '') then
    Exit;

  AKey := APol.AddKey(APolicy.Key);

  // Remove the values of the opposite state, then apply the target values.
  case AState of
    apsEnabled:
      begin
        for i := 0 to High(APolicy.DisabledValues) do
          ClearSpec(APol, APolicy, APolicy.DisabledValues[i]);
        for i := 0 to High(APolicy.DisabledList) do
          ClearSpec(APol, APolicy, APolicy.DisabledList[i]);
        for i := 0 to High(APolicy.EnabledValues) do
          WriteSpec(APol, APolicy, APolicy.EnabledValues[i]);
        for i := 0 to High(APolicy.EnabledList) do
          WriteSpec(APol, APolicy, APolicy.EnabledList[i]);
      end;
    apsDisabled:
      begin
        for i := 0 to High(APolicy.EnabledValues) do
          ClearSpec(APol, APolicy, APolicy.EnabledValues[i]);
        for i := 0 to High(APolicy.EnabledList) do
          ClearSpec(APol, APolicy, APolicy.EnabledList[i]);
        for i := 0 to High(APolicy.DisabledValues) do
          WriteSpec(APol, APolicy, APolicy.DisabledValues[i]);
        for i := 0 to High(APolicy.DisabledList) do
          WriteSpec(APol, APolicy, APolicy.DisabledList[i]);
      end;
    else
      begin
        for i := 0 to High(APolicy.EnabledValues) do
          ClearSpec(APol, APolicy, APolicy.EnabledValues[i]);
        for i := 0 to High(APolicy.DisabledValues) do
          ClearSpec(APol, APolicy, APolicy.DisabledValues[i]);
        for i := 0 to High(APolicy.EnabledList) do
          ClearSpec(APol, APolicy, APolicy.EnabledList[i]);
        for i := 0 to High(APolicy.DisabledList) do
          ClearSpec(APol, APolicy, APolicy.DisabledList[i]);
      end;
  end;

  // Legacy policy: no explicit enabled/disabled value, just valueName=1.
  if (Length(APolicy.EnabledValues) = 0) and
     (Length(APolicy.DisabledValues) = 0) and
     (APolicy.ValueName <> '') then
  begin
    if (AState = apsEnabled) then
      WriteValue(AKey, APolicy.ValueName, avkDecimal, '1', False)
    else
      ClearValue(AKey, APolicy.ValueName);
  end;

  for i := 0 to High(APolicy.Elements) do
    ApplyElement(APol, APolicy, APolicy.Elements[i], AState, AConfig);

  result := True;
end;

function ValueMatches(AValue: TGPRegPolValue; const ASpec: TADMXValueSpec): Boolean;
begin
  result := False;
  if not Assigned(AValue) then
    Exit;
  case ASpec.Kind of
    avkDecimal, avkLongDecimal:
      result := (AValue.ValueType = REG_DWORD) and
        (IntToStr(AValue.AsDWord) = ASpec.Value);
    avkString, avkList:
      result := SameText(AValue.AsString, ASpec.Value);
    avkDelete:
      result := True;
  end;
end;

function AllValuesMatch(AKey: TGPRegPolKey;
  const AValues: TADMXValueSpecDynArray): Boolean;
var
  i: Integer;
begin
  result := Length(AValues) > 0;
  if not Assigned(AKey) then
    Exit(False);
  for i := 0 to High(AValues) do
  begin
    if (AValues[i].Name = '') then
      Continue;
    if not ValueMatches(AKey.GetValue(AValues[i].Name), AValues[i]) then
      Exit(False);
  end;
end;

function ElementHasValue(AKey: TGPRegPolKey;
  const AElement: TADMXElement): Boolean;
var
  i: Integer;
begin
  result := False;
  if not Assigned(AKey) then
    Exit;
  if (AElement.Kind = aekList) then
  begin
    for i := 0 to High(AKey.Values) do
      if (AElement.ValuePrefix = '') or
         (Copy(AKey.Values[i].Name, 1, Length(AElement.ValuePrefix)) =
          AElement.ValuePrefix) then
        Exit(True);
    Exit;
  end;
  result := Assigned(AKey.GetValue(AElement.ValueName));
end;

function TADMXTemplates.PolicyState(APol: TGPRegPol;
  APolicy: TADMXPolicy): TADMXPolicyState;
var
  AKey: TGPRegPolKey;
  i: Integer;
  Value: TGPRegPolValue;
begin
  result := apsNotConfigured;
  if not Assigned(APol) or not Assigned(APolicy) then
    Exit;

  if (APolicy.Key = '') then
    Exit;

  AKey := APol.FindKey(APolicy.Key);
  if not Assigned(AKey) then
    Exit;

  if AllValuesMatch(AKey, APolicy.EnabledValues) then
    result := apsEnabled
  else if AllValuesMatch(AKey, APolicy.DisabledValues) then
    result := apsDisabled
  else
  begin
    // Policies without enabled/disabled values: look at valueName/elements.
    if (APolicy.ValueName <> '') then
    begin
      Value := AKey.GetValue(APolicy.ValueName);
      if Assigned(Value) and (Value.ValueType = REG_DWORD) and
         (Value.AsDWord <> 0) then
        result := apsEnabled;
    end
    else
      for i := 0 to High(APolicy.Elements) do
        if ElementHasValue(AKey, APolicy.Elements[i]) then
        begin
          result := apsEnabled;
          Break;
        end;
  end;
end;

function TADMXTemplates.LoadPolicyConfig(APol: TGPRegPol;
  APolicy: TADMXPolicy; AConfig: TADMXPolicyConfig): Boolean;
var
  AKey: TGPRegPolKey;
  i, j: Integer;
  Value: TGPRegPolValue;
  Element: TADMXElement;
  Lines: TStringList;
  Prefix: RawUtf8;
begin
  result := False;
  if not Assigned(APol) or not Assigned(APolicy) or
     not Assigned(AConfig) then
    Exit;

  AConfig.Values.Clear;
  AConfig.State := PolicyState(APol, APolicy);

  if (APolicy.Key = '') then
  begin
    result := True;
    Exit;
  end;

  AKey := APol.FindKey(APolicy.Key);
  if not Assigned(AKey) then
  begin
    result := True;
    Exit;
  end;

  for i := 0 to High(APolicy.Elements) do
  begin
    Element := APolicy.Elements[i];
    AKey := GetElementKey(APol, APolicy, Element);
    if not Assigned(AKey) then
      Continue;

    if (Element.Kind = aekList) then
    begin
      Lines := TStringList.Create;
      try
        Prefix := Element.ValuePrefix;
        for j := 0 to High(AKey.Values) do
          if (Copy(AKey.Values[j].Name, 1, Length(Prefix)) = Prefix) and
             (AKey.Values[j].Name <> ADMX_VALUE_DELETE_ALL) then
            Lines.Add(string(AKey.Values[j].AsString));
        if (Lines.Count > 0) then
          AConfig.SetValue(Element.ID, JoinLines(Lines));
      finally
        FreeAndNil(Lines);
      end;
      Continue;
    end;

    Value := AKey.GetValue(Element.ValueName);
    if not Assigned(Value) then
      Continue;

    case Element.Kind of
      aekBoolean:
        AConfig.SetValue(Element.ID, BoolToStr(Value.AsDWord <> 0, '1', '0'));
      aekDecimal:
        AConfig.SetValue(Element.ID, RawUtf8(IntToStr(Value.AsDWord)));
      aekText:
        AConfig.SetValue(Element.ID, Value.AsString);
      aekMultiText:
        AConfig.SetValue(Element.ID, Value.AsString);
      aekEnum:
        for j := 0 to High(Element.EnumItems) do
          if ((Element.EnumItems[j].Value.Kind in [avkDecimal, avkLongDecimal]) and
              (Value.ValueType = REG_DWORD) and
              (Element.EnumItems[j].Value.Value = RawUtf8(IntToStr(Value.AsDWord))))
             or
             ((Element.EnumItems[j].Value.Kind = avkString) and
              SameText(Element.EnumItems[j].Value.Value, Value.AsString)) then
          begin
            AConfig.SetValue(Element.ID, Element.EnumItems[j].Value.Value);
            Break;
          end;
    end;
  end;

  result := True;
end;

function TADMXTemplates.CategoryPath(ACategory: TADMXCategory): RawUtf8;
var
  Current: TADMXCategory;
  Segment: RawUtf8;
  Depth: Integer;
begin
  result := '';
  Current := ACategory;
  Depth := 0;
  while Assigned(Current) and (Depth < 64) do
  begin
    Segment := ADMXCategoryText(Current);
    if (Segment <> '') then
    begin
      if (result <> '') then
        result := Segment + ' \ ' + result
      else
        result := Segment;
    end;
    if (Current.ParentName = '') then
      Break;
    Current := FindCategory(Current.ParentName);
    Inc(Depth);
  end;
end;

function TADMXTemplates.PolicySearchText(APolicy: TADMXPolicy): RawUtf8;
var
  i, j: Integer;
  Category: TADMXCategory;
  Element: TADMXElement;
begin
  result := '';
  if not Assigned(APolicy) then
    Exit;

  result := ADMXPolicyText(APolicy) + #10 + APolicy.Name + #10 + APolicy.Explain;
  Category := FindCategory(APolicy.ParentCategory);
  if Assigned(Category) then
    result := result + #10 + CategoryPath(Category) + #10 + Category.Name +
      #10 + Category.Explain;
  for i := 0 to High(APolicy.Elements) do
  begin
    Element := APolicy.Elements[i];
    result := result + #10 + Element.LabelText + #10 + Element.ID;
    for j := 0 to High(Element.EnumItems) do
      result := result + #10 + Element.EnumItems[j].DisplayName;
  end;
end;

function NextSearchTerm(var AText: RawUtf8; out ATerm: RawUtf8): Boolean;
var
  StartPos, EndPos, Len: Integer;
begin
  result := False;
  ATerm := '';
  Len := Length(AText);
  StartPos := 1;
  while (StartPos <= Len) and (AText[StartPos] in [' ', #9, #10, #13]) do
    Inc(StartPos);
  if (StartPos > Len) then
  begin
    AText := '';
    Exit;
  end;
  EndPos := StartPos;
  while (EndPos <= Len) and not (AText[EndPos] in [' ', #9, #10, #13]) do
    Inc(EndPos);
  ATerm := Copy(AText, StartPos, EndPos - StartPos);
  if (EndPos > Len) then
    AText := ''
  else
    AText := Copy(AText, EndPos + 1, MaxInt);
  result := True;
end;

function TADMXTemplates.PolicyMatchesSearch(APolicy: TADMXPolicy;
  const AQuery: RawUtf8): Boolean;
var
  Haystack, Remaining, RawTerm, Term: RawUtf8;
begin
  result := False;
  if not Assigned(APolicy) then
    Exit;
  Remaining := TrimUtf8(AQuery);
  if (Remaining = '') then
    Exit(True);

  // UpperCaseU folds case and removes WinAnsi/Latin accents, so searching
  // "configuracao" also finds the accented form "Configuracao".
  Haystack := UpperCaseU(PolicySearchText(APolicy));
  RawTerm := '';
  while NextSearchTerm(Remaining, RawTerm) do
  begin
    Term := UpperCaseU(RawTerm);
    if (Term = '') then
      Continue;
    if (Pos(Term, Haystack) = 0) then
      Exit;
  end;
  result := True;
end;

function ADMXPolicyStateText(AState: TADMXPolicyState): RawUtf8;
begin
  case AState of
    apsEnabled: result := 'Enabled';
    apsDisabled: result := 'Disabled';
    else result := 'Not Configured';
  end;
end;

function ADMXCategoryText(ACategory: TADMXCategory): RawUtf8;
begin
  result := '';
  if Assigned(ACategory) then
  begin
    result := TrimUtf8(ACategory.DisplayName);
    if (result = '') then
      result := ACategory.Name;
  end;
end;

function ADMXPolicyText(APolicy: TADMXPolicy): RawUtf8;
begin
  result := '';
  if Assigned(APolicy) then
  begin
    result := TrimUtf8(APolicy.DisplayName);
    if (result = '') then
      result := APolicy.Name;
  end;
end;

end.
