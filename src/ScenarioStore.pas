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
procedure SavePersonal(const Root,Dir,Title:string);
procedure DeletePersonal(const Root:string; const P:TPresetInfo);
implementation
uses GameSettings,LocalFiles,jsonparser;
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
function Capture(Schema:TJSONArray; Docs:TSettingsFiles; GameOnly:Boolean):TJSONObject;
var I:Integer; S:TJSONObject; V:string;
begin
  Result:=TJSONObject.Create;
  try
    for I:=0 to Schema.Count-1 do begin
      S:=Schema.Objects[I];
      if GameOnly and (SettingFile(S)<>sfGame) then Continue;
      if ReadSetting(Docs,S,V) then Result.Add(S.Strings['id'],NormalizeValue(S,V))
      else if not GameOnly and (S.Find('default').JSONType<>jtNull) then
        Result.Add(S.Strings['id'],DefaultValue(S));
    end;
  except Result.Free; raise end;
end;
procedure LoadScenario(const Root:string; const P:TPresetInfo; Schema:TJSONArray; Docs:TSettingsFiles);
var O,Defaults,Values:TJSONObject; K:TSettingsFile; Text:RawByteString;
  S:TJSONObject; V:TJSONData; I:Integer; Table,Known:string; Matched:Boolean;
begin
  O:=ScenarioData(Root,P);
  Defaults:=nil;
  try
    Values:=O.Objects['values'];
    Table:=O.Get('table',P.Id);
    if Table<>'' then begin
      Matched:=False;
      for Known in Builtins do if Table=Known then Matched:=True;
      if not Matched then raise Exception.Create('预设规则表标识无效。');
      Docs.SetText(sfTable,ReadBytes(Root+'/assets/profiles/'+Table+'.txt'));
    end;
    Text:=Docs.Text(sfOriginal);
    if Text='' then begin
      Defaults:=Capture(Schema,Docs,True);
      Docs.SetText(sfOriginal,Defaults.AsJSON);
    end else Defaults:=GetJSON(Text) as TJSONObject;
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
procedure SavePersonal(const Root,Dir,Title:string);
var Docs:TSettingsFiles; Schema:TJSONArray; O:TJSONObject; Id:TGUID; Known,Table:string;
begin
  if (Trim(Title)='') or (Length(Title)>180) then raise Exception.Create('请输入简短的预设名。');
  Docs:=TSettingsFiles.Create(Dir); O:=TJSONObject.Create; Schema:=nil;
  try
    Schema:=LoadJSON(Root+'/assets/settings.json') as TJSONArray;
    O.Add('name',Trim(Title)); O.Add('description','个人预设');
    O.Add('values',Capture(Schema,Docs,False)); Table:='';
    for Known in Builtins do if SameBytes(Docs.Text(sfTable),ReadBytes(Root+'/assets/profiles/'+Known+'.txt')) then begin
      Table:=Known; Break;
    end;
    O.Add('table',Table);
    if not ForceDirectories(UserDir(Root)) then raise Exception.Create('无法创建个人预设目录。');
    CreateGUID(Id); WriteBytesAtomic(UserFile(Root,GUIDToString(Id)),O.FormatJSON);
  finally Schema.Free; O.Free; Docs.Free end;
end;
procedure DeletePersonal(const Root:string; const P:TPresetInfo);
begin
  if not P.Personal then raise Exception.Create('只可删除个人预设。');
  if not DeleteFile(UserFile(Root,P.Id)) then RaiseLastOSError;
end;
end.
