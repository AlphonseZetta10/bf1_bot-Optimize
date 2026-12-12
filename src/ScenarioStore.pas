unit ScenarioStore;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes,SysUtils,fpjson,SettingsDocuments;
type
  TPresetInfo=record
    Id, Title, Description: string;
    Personal: Boolean;
  end;
  PPresetInfo=^TPresetInfo;
  TPresetList=array of TPresetInfo;
function ReadPresets(const Root:string):TPresetList;
procedure LoadScenario(const Root:string; const P:TPresetInfo; Schema:TJSONArray; Docs:TSettingsFiles);
procedure SavePersonalDraft(const Root,Title:string; Schema:TJSONArray; Docs:TSettingsFiles);
procedure PrepareOriginal(Schema:TJSONArray; Docs:TSettingsFiles);
procedure SavePersonal(const Root,Dir,Title:string; DraftNames:TStrings=nil);
procedure ImportLegacyPreset(const Root,Path:string);
procedure ExportLegacyPreset(const Root,Path:string; const P:TPresetInfo);
procedure DeletePersonal(const Root:string; const P:TPresetInfo);
implementation
uses BehaviorRules,GameSettings,LocalFiles,jsonparser,RegExpr,BotNames;
const Builtins:array[0..5] of string=('v34_default','vanilla_conservative','no_mortar_infantry',
  'intense_battlefield','training_range','stock_gameplay');
function UserDir(const Root:string):string;
begin Result:=IncludeTrailingPathDelimiter(Root)+'user-presets' end;
function UserFile(const Root,Id:string):string;
var Guid:TGUID;
begin
  Guid:=StringToGUID(Id);
  Result:=UserDir(Root)+'/'+GUIDToString(Guid)+'.json';
end;
function ReadPresets(const Root:string):TPresetList;
var A:TJSONArray; S:TSearchRec; O:TJSONObject; I:Integer;
  procedure Add(Entry:TJSONObject; const Id:string; Personal:Boolean);
  var N:Integer;
  begin
    N:=Length(Result); SetLength(Result,N+1);
    Result[N].Id:=Id; Result[N].Personal:=Personal;
    Result[N].Title:=Entry.Strings['name']; Result[N].Description:=Entry.Get('description','');
  end;
begin
  Result:=nil;
  A:=LoadJSON(Root+'/assets/presets.json') as TJSONArray;
  try for I:=0 to A.Count-1 do Add(A.Objects[I],A.Objects[I].Strings['id'],False)
  finally A.Free end;
  if FindFirst(UserDir(Root)+'/{*}.json',faAnyFile,S)=0 then try
    repeat
      O:=LoadJSON(UserFile(Root,ChangeFileExt(S.Name,''))) as TJSONObject;
      try Add(O,ChangeFileExt(S.Name,''),True) finally O.Free end;
    until FindNext(S)<>0;
  finally FindClose(S) end;
end;
function ScenarioData(const Root:string; const P:TPresetInfo):TJSONObject;
var A:TJSONArray; I:Integer;
begin
  if P.Personal then Exit(LoadJSON(UserFile(Root,P.Id)) as TJSONObject);
  A:=LoadJSON(Root+'/assets/presets.json') as TJSONArray;
  try
    for I:=0 to A.Count-1 do if A.Objects[I].Strings['id']=P.Id then
      Exit(A.Objects[I].Clone as TJSONObject);
    raise Exception.Create('未找到预设。');
  finally A.Free end;
end;
function Capture(Schema:TJSONArray; Docs:TSettingsFiles):TJSONObject;
var I:Integer; S:TJSONObject; V:string;
begin
  Result:=TJSONObject.Create;
  try
    for I:=0 to Schema.Count-1 do begin
      S:=Schema.Objects[I];
      if ReadSetting(Docs,S,V) then Result.Add(S.Strings['id'],NormalizeValue(S,V))
      else if (S.Find('default').JSONType<>jtNull) then
        Result.Add(S.Strings['id'],DefaultValue(S));
    end;
  except Result.Free; raise end;
end;
function ReadEarliestBackup(const Dir:string; out Original:RawByteString):Boolean;
var Root,Path,Id:string; Entries:TStringList; S:TSearchRec; Matcher:TRegExpr;
  Manifest:TJSONObject; Files,Absent:TJSONArray; I:Integer;
  function Listed(A:TJSONArray):Boolean;
  var J:Integer;
  begin
    if A<>nil then for J:=0 to A.Count-1 do if A.Strings[J]='config.txt' then Exit(True);
    Result:=False;
  end;
begin
  Result:=False; Original:='';
  Root:=IncludeTrailingPathDelimiter(Dir)+'.bf1bot_gui_backups/';
  Entries:=TStringList.Create; Matcher:=TRegExpr.Create;
  try
    Matcher.Expression:='^\d{8}_\d{6}(_\d{3,})?$';
    if FindFirst(Root+'*',faDirectory,S)=0 then try
      repeat
        if ((S.Attr and faDirectory)<>0) and Matcher.Exec(S.Name) then Entries.Add(S.Name);
      until FindNext(S)<>0;
    finally FindClose(S) end;
    Entries.Sort;
    for I:=0 to Entries.Count-1 do begin
      Id:=Entries[I];
      if not FileExists(Root+Id+'/manifest.json') then Continue;
      Manifest:=LoadJSON(Root+Id+'/manifest.json') as TJSONObject;
      try
        Files:=Manifest.Find('files',jtArray) as TJSONArray;
        Absent:=Manifest.Find('absent',jtArray) as TJSONArray;
        if Listed(Absent) then Exit(True);
        if not Listed(Files) then Continue;
        if Manifest.Get('config_bak',False) then Path:=IncludeTrailingPathDelimiter(Dir)+'config.txt.'+Id+'.bak'
        else Path:=Root+Id+'/config.txt';
        Original:=ReadSettingsText(Path);
        Exit(True);
      finally Manifest.Free end;
    end;
  finally Matcher.Free; Entries.Free end;
end;

procedure PrepareOriginal(Schema:TJSONArray; Docs:TSettingsFiles);
var Original,V:RawByteString; Snapshot,S:TJSONObject; I:Integer;
begin
  if Docs.Text(sfOriginal)<>'' then Exit;
  if not ReadEarliestBackup(Docs.Directory,Original) then Original:=Docs.Text(sfGame);
  Snapshot:=TJSONObject.Create;
  try
    for I:=0 to Schema.Count-1 do begin
      S:=Schema.Objects[I];
      if (SettingFile(S)=sfGame) and FindValue(Original,S.Strings['section'],S.Strings['key'],V) then
        Snapshot.Add(S.Strings['id'],NormalizeValue(S,V));
    end;
    Docs.SetText(sfOriginal,Snapshot.AsJSON);
  finally Snapshot.Free end;
end;
procedure StageNames(Docs:TSettingsFiles; Items:TStrings);
var Clean:TStringList;
begin
  Clean:=TStringList.Create;
  try
    NormalizeNames(Items,Clean);
    Clean.LineBreak:=#10;
    Docs.SetText(sfNames,Clean.Text);
  finally Clean.Free end;
end;

procedure LoadNames(Entry:TJSONObject; Docs:TSettingsFiles);
var Data:TJSONData; Names:TStringList; I:Integer;
begin
  Data:=Entry.Find('bot_names');
  if (Data=nil) or (Data.JSONType=jtNull) then Exit;
  if Data.JSONType<>jtArray then raise Exception.Create('预设呼号须为数组。');
  Names:=TStringList.Create;
  try
    for I:=0 to Data.Count-1 do begin
      if Data.Items[I].JSONType<>jtString then raise Exception.Create('预设呼号须为文本。');
      Names.Add(Data.Items[I].AsString);
    end;
    StageNames(Docs,Names);
  finally Names.Free end;
end;

procedure CaptureNames(Entry:TJSONObject; Docs:TSettingsFiles);
var Items:TStringList; Data:TJSONArray; Name,Path:string;
begin
  Path:=GameFile(Docs.Directory,'bf1bot_names.txt');
  if not Docs.Loaded(sfNames) and not FileExists(Path) then Exit;
  Items:=TStringList.Create;
  try
    if Docs.Loaded(sfNames) then Items.Text:=Docs.Text(sfNames)
    else ImportNames(Path,Items);
    Data:=TJSONArray.Create;
    Entry.Add('bot_names',Data);
    for Name in Items do Data.Add(Name);
  finally Items.Free end;
end;

procedure LoadScenario(const Root:string; const P:TPresetInfo; Schema:TJSONArray; Docs:TSettingsFiles);
var O,Defaults,Values:TJSONObject; K:TSettingsFile; Text:RawByteString;
  S:TJSONObject; V:TJSONData; I:Integer; Table,Known:string; Matched:Boolean; Model,Behavior:TJSONObject;
begin
  O:=ScenarioData(Root,P);
  Defaults:=nil;
  try
    LoadNames(O,Docs);
    Values:=O.Objects['values'];
    Table:=O.Get('table',P.Id);
    if Table<>'' then begin
      Matched:=False;
      for Known in Builtins do if Table=Known then Matched:=True;
      if not Matched then raise Exception.Create('预设规则表标识无效。');
      Docs.SetText(sfTable,ReadBytes(Root+'/assets/profiles/'+Table+'.txt'));
    end;
    if O.Find('behavior')<>nil then begin
      Model:=LoadJSON(Root+'/assets/behavior.json') as TJSONObject;
      try
        Behavior:=NormalizeBehavior(Model,O.Objects['behavior']);
        try StageBehavior(Model,Behavior,Docs) finally Behavior.Free end;
      finally Model.Free end;
    end;
    PrepareOriginal(Schema,Docs);
    Defaults:=GetJSON(Docs.Text(sfOriginal)) as TJSONObject;
    for I:=0 to Schema.Count-1 do begin
      S:=Schema.Objects[I]; K:=SettingFile(S);
      V:=Values.Find(S.Strings['id']);
      if (Table='stock_gameplay') and not P.Personal and (K=sfGame) then begin
        V:=Defaults.Find(S.Strings['id']);
        if V=nil then begin
          Text:=Docs.Text(K);
          SetValue(Text,S.Strings['section'],S.Strings['key'],'',True);
          Docs.SetText(K,Text);
        end;
      end;
      if V<>nil then ApplySetting(Docs,S,V.AsString);
    end;
    ValidateClasses(Docs);
  finally Defaults.Free; O.Free end;
end;
procedure SavePersonalDraft(const Root,Title:string; Schema:TJSONArray; Docs:TSettingsFiles);
var O,Model:TJSONObject; Id:TGUID; Known,Table:string;
begin
  if (Trim(Title)='') or (Length(Title)>180) then raise Exception.Create('请输入简短的预设名。');
  ValidateClasses(Docs);
  O:=TJSONObject.Create;
  try
    O.Add('name',Trim(Title)); O.Add('description','个人预设');
    CaptureNames(O,Docs);
    O.Add('values',Capture(Schema,Docs)); Table:='';
    for Known in Builtins do if SameBytes(Docs.Text(sfTable),ReadBytes(Root+'/assets/profiles/'+Known+'.txt')) then begin
      Table:=Known; Break;
    end;
    if (Table='') and (Trim(Docs.Text(sfTable))<>'') then begin
      Model:=LoadJSON(Root+'/assets/behavior.json') as TJSONObject;
      try O.Add('behavior',ReadBehavior(Root,Model,Docs)) finally Model.Free end;
    end;
    O.Add('table',Table);
    if not ForceDirectories(UserDir(Root)) then raise Exception.Create('无法创建个人预设目录。');
    CreateGUID(Id); WriteBytesAtomic(UserFile(Root,GUIDToString(Id)),O.FormatJSON);
  finally O.Free end;
end;
procedure SavePersonal(const Root,Dir,Title:string; DraftNames:TStrings);
var Docs:TSettingsFiles; Schema:TJSONArray;
begin
  Docs:=TSettingsFiles.Create(Dir); Schema:=nil;
  try
    Schema:=LoadJSON(Root+'/assets/settings.json') as TJSONArray;
    if DraftNames<>nil then StageNames(Docs,DraftNames);
    SavePersonalDraft(Root,Title,Schema,Docs);
  finally Schema.Free; Docs.Free end;
end;
function LegacyGroup(Config,Spec:TJSONObject; out Key:string):TJSONObject;
var Group,FileKind,Section:string;
  function Child(O:TJSONObject; const K:string):TJSONObject;
  begin
    if O.Find(K)=nil then O.Add(K,TJSONObject.Create);
    Result:=O.Objects[K];
  end;
begin
  FileKind:=Spec.Strings['file']; Section:=Spec.Strings['section']; Key:=Spec.Strings['key']; Group:=Section;
  if FileKind='map' then Group:='map_list'
  else if FileKind='spot' then Group:='spot'
  else if FileKind='game' then begin
    if Section='Operations' then Group:='operations'
    else begin
      Result:=Child(Config,'mod_config');
      if Key='Count' then Key:='bots'
      else if (Section='Bots') and (Spec.Strings['type']='bool') then Result:=Child(Result,'bots_switches');
      Exit;
    end;
  end else if Section='operations' then Group:='tweak_operations'
  else if (Section='support') or (Section='mortar') or (Section='fixed_weapons') then begin
    if (Section='mortar') and (Key='enabled') then begin Key:='mortar_enabled'; Exit(Config) end;
    if Section='mortar' then Group:='mortar_nerf';
    if Key='radius_m' then Key:='search_radius_m' else if Key='ammo_threshold' then Key:='ammo_reserve_threshold';
    Exit(Child(Child(Config,'modules'),Group));
  end;
  Result:=Child(Config,Group);
end;

procedure ExportLegacyPreset(const Root,Path:string; const P:TPresetInfo);
var Model,Entry,Config,Output,Values,Group,Spec:TJSONObject; Schema:TJSONArray;
  I:Integer; Key,V,Table:string; D:TJSONData; FS:TFormatSettings;
begin
  Model:=nil; Entry:=nil; Schema:=nil; Output:=TJSONObject.Create;
  try
    Entry:=ScenarioData(Root,P); Model:=LoadJSON(Root+'/assets/behavior.json') as TJSONObject;
    Schema:=LoadJSON(Root+'/assets/settings.json') as TJSONArray;
    Table:=Entry.Get('table',P.Id);
    if Entry.Find('behavior')<>nil then Config:=NormalizeBehavior(Model,Entry.Objects['behavior'])
    else if Table<>'' then Config:=Model.Objects['builtins'].Objects[Table].Clone as TJSONObject
    else Config:=Model.Objects['builtins'].Objects['v34_default'].Clone as TJSONObject;
    Output.Add('config',Config); Output.Add('name',P.Title); Output.Add('description',P.Description);
    Values:=Entry.Objects['values']; FS:=DefaultFormatSettings; FS.DecimalSeparator:='.';
    for I:=0 to Schema.Count-1 do begin
      Spec:=Schema.Objects[I]; D:=Values.Find(Spec.Strings['id']); if D=nil then Continue;
      Group:=LegacyGroup(Config,Spec,Key); V:=NormalizeValue(Spec,D.AsString);
      case Spec.Strings['type'] of
        'bool':Group.Booleans[Key]:=V='1';
        'int':Group.Int64s[Key]:=StrToInt64(V);
        'float':Group.Floats[Key]:=StrToFloat(V,FS);
        else if (Spec.Strings['type']='enum') and (Spec.Find('default').JSONType=jtNumber) then
          Group.Integers[Key]:=StrToInt(V) else Group.Strings[Key]:=V;
      end;
    end;
    if Entry.Find('bot_names')<>nil then Config.Add('bot_names',Entry.Find('bot_names').Clone);
    WriteBytesAtomic(Path,Output.FormatJSON);
  finally Schema.Free; Model.Free; Entry.Free; Output.Free end;
end;

procedure ImportLegacyPreset(const Root,Path:string);
var Model,Input,Config,Entry,Values,Spec,Group,Behavior:TJSONObject; Schema,A:TJSONArray;
  I:Integer; Key,Title:string; Builtin:Boolean; D:TJSONData; Id:TGUID; Names:TStringList;
begin
  Input:=nil; Model:=nil; Schema:=nil; Names:=nil; Entry:=TJSONObject.Create;
  try
    Input:=LoadJSON(Path) as TJSONObject; Config:=Input.Objects['config'];
    Title:=Trim(Input.Strings['name']); if Title='' then raise Exception.Create('预设缺少名称。');
    Entry.Add('name',Title); Entry.Add('description',Input.Get('description',''));
    Model:=LoadJSON(Root+'/assets/behavior.json') as TJSONObject;
    Schema:=LoadJSON(Root+'/assets/settings.json') as TJSONArray;
    if Config.Find('weapon_extensions')=nil then begin
      Builtin:=False;
      for I:=0 to Model.Objects['legacyBuiltins'].Count-1 do begin
        Group:=Model.Objects['legacyBuiltins'].Items[I] as TJSONObject;
        if (Title=Group.Strings['name']) and (Config.AsJSON=Group.Objects['config'].AsJSON) then Builtin:=True;
      end;
      if not Builtin then Config.Add('weapon_extensions',TJSONObject.Create);
    end;
    Behavior:=NormalizeBehavior(Model,Config); Entry.Add('behavior',Behavior);
    CompileBehavior(Model,Behavior);
    Values:=TJSONObject.Create; Entry.Add('values',Values); Entry.Add('table','');
    for I:=0 to Schema.Count-1 do begin
      Spec:=Schema.Objects[I]; Group:=LegacyGroup(Config,Spec,Key); D:=Group.Find(Key);
      if (D=nil) and (Spec.Strings['file']='tweaks') and
         ((Spec.Strings['section']='support') or (Spec.Strings['section']='mortar') or (Spec.Strings['section']='fixed_weapons')) then begin
        if Key<>'mortar_enabled' then begin Group:=LegacyGroup(Behavior,Spec,Key); D:=Group.Find(Key) end;
      end;
      if D=nil then D:=Spec.Find('default');
      if D.JSONType<>jtNull then Values.Add(Spec.Strings['id'],NormalizeValue(Spec,D.AsString));
    end;
    D:=Config.Find('bot_names');
    if (D<>nil) and (D.JSONType<>jtNull) then begin
      A:=D as TJSONArray; Names:=TStringList.Create;
      for I:=0 to A.Count-1 do begin
        if A.Items[I].JSONType<>jtString then raise Exception.Create('呼号须为文本。');
        Names.Add(A.Strings[I]);
      end;
      NormalizeNames(Names,Names); A:=TJSONArray.Create; Entry.Add('bot_names',A);
      for I:=0 to Names.Count-1 do A.Add(Names[I]);
    end;
    if not ForceDirectories(UserDir(Root)) then raise Exception.Create('无法创建个人预设目录。');
    CreateGUID(Id); WriteBytesAtomic(UserFile(Root,GUIDToString(Id)),Entry.FormatJSON);
  finally Names.Free; Schema.Free; Model.Free; Input.Free; Entry.Free end;
end;
procedure DeletePersonal(const Root:string; const P:TPresetInfo);
begin
  if not P.Personal then raise Exception.Create('只可删除个人预设。');
  if not DeleteFile(UserFile(Root,P.Id)) then RaiseLastOSError;
end;
end.
