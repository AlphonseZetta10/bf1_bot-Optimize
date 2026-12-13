unit FrostyPacks;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils;

const AutoPack=':auto';
function RememberedPack(const Root,Dir:string):string;
procedure RememberPack(const Root,Dir,Key:string);
function ConquestTarget:Integer;
function ReadConquestTarget(out IsDefault:Boolean):Integer;
procedure SaveConquestTarget(Value:Integer);
procedure ListFrostyPacks(const GameDir: string; Names: TStrings);
function FrostyDataPath(const GameDir, Pack: string): string;

implementation
uses Windows, fpjson, jsonparser, LocalFiles,SettingsDocuments,FrostyLayout,RegExpr;

procedure ListFrostyPacks(const GameDir: string; Names: TStrings);
var Entry: TSearchRec; Found: TStringList;
begin
  Names.Clear;
  if GameDir = '' then Exit;
  Found := TStringList.Create;
  try
    Found.Sorted := True;
    if FindFirst(IncludeTrailingPathDelimiter(GameDir) + 'ModData/*', faAnyFile, Entry) = 0 then
    try
      repeat
        if ((Entry.Attr and faDirectory) <> 0) and (Entry.Name <> '.') and (Entry.Name <> '..') then
          Found.Add(Entry.Name);
      until FindNext(Entry) <> 0;
    finally SysUtils.FindClose(Entry) end;
    Names.Assign(Found);
  finally Found.Free end;
end;

procedure CheckResource(const Base, RelativeName: string);
var Stream: TFileStream;
begin
  try
    Stream := TFileStream.Create(Base + '/' + RelativeName, fmOpenRead or fmShareDenyNone);
    try
      if Stream.Size > 0 then Exit;
    finally Stream.Free end;
  except on EFOpenError do ; end;
  raise Exception.CreateFmt('Frosty 方案资源缺失、为空或无法读取：%s。请在当前游戏目录重新应用方案。', [RelativeName]);
end;

const AIName='BF1 Bot Elite Deployment'; PlayerName='BF1 Player Elite Menu';
  FrontName='BF1 Verdun Frontline Spawns';
  PostPack='BF1Bot-Elite-AI-PostSpawn'; FrontPack='BF1Bot-Frontline'; BothPack='BF1Bot-Elite-AI-PostSpawn-Frontline';
type TModKind=(mkAI,mkPlayer,mkFront);
  TModKinds=set of TModKind;

function RememberedPack(const Root,Dir:string):string;
var FileName:string; O:TJSONObject;
begin
  Result:=AutoPack; FileName:=Root+'/.lcl-frosty.json';
  if (Dir='') or not FileExists(FileName) then Exit;
  O:=GetJSON(ReadBytes(FileName)) as TJSONObject;
  try if SameText(O.Get('game_dir',''),ExpandFileName(Dir)) then Result:=O.Get('pack',AutoPack)
  finally O.Free end;
end;
procedure RememberPack(const Root,Dir,Key:string);
var O:TJSONObject;
begin
  if Dir='' then Exit;
  O:=TJSONObject.Create;
  try O.Add('game_dir',ExpandFileName(Dir)); O.Add('pack',Key); WriteBytesAtomic(Root+'/.lcl-frosty.json',O.AsJSON)
  finally O.Free end;
end;

function TargetFile:string;
var Local:string;
begin
  Local:=SysUtils.GetEnvironmentVariable('LOCALAPPDATA'); if Local='' then raise Exception.Create('无法定位本地应用资料目录。');
  Result:=Local+'/BF1BotPatch/conquest-target.txt';
end;
function ConquestTarget:Integer;
var IsDefault:Boolean;
begin
  Result:=ReadConquestTarget(IsDefault);
end;
function ReadConquestTarget(out IsDefault:Boolean):Integer;
var Path,Value:string; Err:DWORD;
begin
  IsDefault:=False;
  Path:=TargetFile;
  if GetFileAttributesW(PWideChar(UTF8Decode(Path)))=INVALID_FILE_ATTRIBUTES then begin
    Err:=GetLastError;
    if (Err<>ERROR_FILE_NOT_FOUND) and (Err<>ERROR_PATH_NOT_FOUND) then RaiseLastOSError(Err);
    IsDefault:=True;
    Exit(1000);
  end;
  Value:=Trim(ReadBytes(Path,64));
  if not TryStrToInt(Value,Result) or (Result<1) or (Result>100000) then
    raise EConvertError.Create('征服目标分须为 1 至 100000。');
end;
procedure SaveConquestTarget(Value:Integer);
var Path:string;
begin
  if (Value<1) or (Value>100000) then raise Exception.Create('征服目标分须为 1 至 100000。');
  Path:=TargetFile;
  if not ForceDirectories(ExtractFileDir(Path)) then raise Exception.Create('无法建立 Frosty 偏好目录。');
  WriteBytesAtomic(Path,IntToStr(Value)+#10);
end;

function ModField(O:TJSONObject; const Key:string):string;
var I:Integer;
begin
  for I:=0 to O.Count-1 do if SameText(O.Names[I],Key) then Exit(O.Items[I].AsString);
  Result:='';
end;

function NumericId(const S:string):Boolean;
var C:Char;
begin
  if S='' then Exit(False);
  for C in S do if not (C in ['0'..'9']) then Exit(False);
  Result:=True;
end;

function ValidPostSpawnRelease(const Pre:string):Boolean;
var Ids:TStringArray;
begin
  if Pre='' then Exit(True);
  Ids:=Pre.Split('.');
  if NumericId(Ids[0]) then Exit(False);
  if Ids[0]<>'beta' then Exit(CompareStr(Ids[0],'beta')>0);
  Result:=(Length(Ids)>1) and (Ids[1]<>'0');
end;

function CheckVersion(O:TJSONObject; NeedPlayer,PostSpawn:Boolean; const Patch:string):string;
var V,C,Pre:string; R:TRegExpr; A,B,N,Build:Integer; Id:string;
begin
  V:=ModField(O,'version'); C:=ModField(O,'category');
  if PostSpawn and (V='1.0') and (C='Gameplay') and HasPostSpawnGraph(Patch) then Exit('legacy-graph');
  R:=TRegExpr.Create;
  try
    if C='BF1BOT Elite Resources' then begin
      R.Expression:='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-([a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)*))?(\+[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)*)?$';
      if not R.Exec(V) then raise Exception.Create('精英兵资源发行版本无效。');
      Pre:=R.Match[5];
      for Id in Pre.Split('.') do
        if (Length(Id)>1) and (Id[1]='0') and NumericId(Id) then
          raise Exception.Create('精英兵资源发行版本含无效的前导零。');
      if PostSpawn and (R.Match[1]='0') and (Length(R.Match[2])=1) and
        ((R.Match[2]<'4') or ((R.Match[2]='4') and (R.Match[3]='0') and not ValidPostSpawnRelease(Pre))) then
        raise Exception.Create('该精英兵资源早于 PostSpawn 版本。');
      Exit(V);
    end;
    R.Expression:='^([0-9]{1,4})\.([0-9]{1,4})(\.([0-9]{1,4}))?(\.([0-9]{1,4}))?$';
    if PostSpawn or ((C<>'') and (C<>'Gameplay')) or not R.Exec(Trim(V)) then
      raise Exception.Create('精英兵资源的分类或版本不匹配。');
    A:=StrToInt(R.Match[1]); B:=StrToInt(R.Match[2]); N:=StrToIntDef(R.Match[4],0); Build:=StrToIntDef(R.Match[6],0);
    if (A<1) or ((A=1) and (B<1+Ord(NeedPlayer))) then raise Exception.Create('精英兵资源版本过低。');
    Result:=Format('legacy:%d.%d.%d.%d',[A,B,N,Build]);
  finally R.Free end;
end;

procedure CheckMods(Manifest:TJSONArray; Expected:TModKinds; Check,PostSpawn,IgnoreFront:Boolean; const Patch:string);
var I:Integer; O:TJSONObject; Name,V,Version:string; Kind:TModKind; Found:TModKinds;
begin
  Found:=[]; Version:='';
  for I:=0 to Manifest.Count-1 do begin
    O:=Manifest.Objects[I]; Name:=ModField(O,'name');
    if Name='' then raise Exception.Create('Frosty 清单中的模组缺少名称。');
    if not Check then Continue;
    if Name=AIName then Kind:=mkAI else if Name=PlayerName then Kind:=mkPlayer
    else if (Name=FrontName) and not IgnoreFront then Kind:=mkFront else Continue;
    if Kind in Found then raise Exception.Create('Frosty 方案含有重复的指定模组。');
    Include(Found,Kind);
    if Kind=mkFront then Continue;
    V:=CheckVersion(O,mkPlayer in Expected,PostSpawn,Patch);
    if (Version<>'') and (Version<>V) then raise Exception.Create('人机与玩家精英兵资源版本不一致。');
    Version:=V;
  end;
  if Check and (Found<>Expected) then raise Exception.Create('Frosty 方案的精英兵或出生点模组组合不符。');
end;

function InspectPack(const GameDir, Pack: string; Expected:TModKinds; Check,PostSpawn,IgnoreFront:Boolean): string;
const BaseFiles: array[0..1] of string = ('Data/layout.toc', 'Patch/initfs_Win32');
var Names: TStringList; I: Integer; Manifest: TJSONData; RelativeName: string; GameHead,PackHead:LongInt;
begin
  Result := '';
  if Pack = '' then Exit;
  Names := TStringList.Create;
  try
    ListFrostyPacks(GameDir, Names);
    I := Names.IndexOf(Pack);
    if I < 0 then raise Exception.CreateFmt('找不到 Frosty 方案「%s」。请在 Mod Manager 中应用后刷新。', [Pack]);
    Result := ExpandFileName(IncludeTrailingPathDelimiter(GameDir) + 'ModData/' + Names[I]);
  finally Names.Free end;
  if not DirectoryExists(Result + '/Data') then
    raise Exception.Create('Frosty 方案缺少 Data。请在 Mod Manager 中重新应用方案。');
  if DirectoryExists(GameDir + '/Update') and not DirectoryExists(Result + '/Update') then
    raise Exception.Create('Frosty 方案缺少 Update。请在 Mod Manager 中重新应用方案。');
  CheckResource(Result, 'Patch/layout.toc');
  for RelativeName in BaseFiles do
    if FileExists(GameDir + '/' + RelativeName) then CheckResource(Result, RelativeName);
  if PatchHead(GameDir+'/Patch/layout.toc',GameHead) and PatchHead(Result+'/Patch/layout.toc',PackHead)
    and (GameHead<>PackHead) then raise Exception.Create('Frosty 方案的游戏补丁版本与当前安装不同。');
  Manifest:=nil;
  try
    if not Check and not FileExists(Result+'/Patch/mods.json') then Exit;
    try Manifest:=GetJSON(ReadBytes(Result+'/Patch/mods.json'))
    except on E:Exception do raise Exception.Create('无法读取 Frosty 方案的 Patch/mods.json。') end;
    if Manifest.JSONType<>jtArray then raise Exception.Create('Frosty 清单须为数组。');
    CheckMods(TJSONArray(Manifest),Expected,Check,PostSpawn,IgnoreFront,Result+'/Patch');
  finally Manifest.Free end;
end;

function HasEliteClass(const Value:string):Boolean;
var Item,Key:string;
begin
  if Length(Value)>=159 then Exit(False);
  for Item in Value.Split(',') do begin
    Key:=LowerCase(Trim(Item));
    if (Key='sentry') or (Key='flamethrower') or (Key='antitank') or (Key='raider') or (Key='runner') then Exit(True);
  end;
  Result:=False;
end;

function ProfileNumber(const Value:string; Default:LongWord):LongWord;
var R:TRegExpr; Token:string; I,Base,Digit:Integer; Neg:Boolean;
begin
  R:=TRegExpr.Create;
  try
    R.Expression:='^[+-]?(0[xX][a-fA-F0-9]+|[0-9]+)';
    if not R.Exec(TrimLeft(Value)) then Exit(Default);
    Token:=R.Match[0]; if Length(Token)>32 then Exit(Default);
    Neg:=Token[1]='-'; I:=1+Ord(Token[1] in ['+','-']); Base:=10;
    if SameText(Copy(Token,I,2),'0x') then begin Base:=16; Inc(I,2) end;
    Result:=0;
    while I<=Length(Token) do begin
      Digit:=Pos(UpCase(Token[I]),'0123456789ABCDEF')-1;
      Result:=LongWord(QWord(Result)*Base+Digit); Inc(I);
    end;
    if Neg then Result:=LongWord(-Int64(Result));
  finally R.Free end;
end;

function AutoDataPath(const Dir:string):string;
var Ini,Value:RawByteString; Required:TModKinds; I:Integer; Slots:LongWord; List,Preferred:TStringList;
  Name,Candidate,Failure:string;
  function Opt(const K,Default:string):string;
  begin
    if not FindValue(Ini,'elite_kits',K,Value) then Exit(Default);
    Result:=Trim(Value);
    if (Length(Result)>=2) and (Result[1] in [#34,#39]) and (Result[1]=Result[Length(Result)]) then
      Result:=Copy(Result,2,Length(Result)-2);
  end;
begin
  Result:=''; if not FileExists(Dir+'/bf1bot_tweaks.ini') then Exit;
  Ini:=ReadSettingsText(Dir+'/bf1bot_tweaks.ini'); Required:=[];
  Slots:=ProfileNumber(Opt('max_per_team','1'),1);
  if (ProfileNumber(Opt('enabled','0'),0)=1) and (Slots>=1) and (Slots<=256) and
    HasEliteClass(Opt('classes','Sentry,Flamethrower')) then Include(Required,mkAI);
  if ProfileNumber(Opt('player_enabled','0'),0)=1 then Include(Required,mkPlayer);
  if Required=[] then Exit;
  Preferred:=TStringList.Create; List:=TStringList.Create;
  try
    if Required=[mkAI,mkPlayer] then begin Preferred.Add('BF1Bot-Elite-Both'); Preferred.Add('BF1Bot-Elite-Player') end
    else if Required=[mkAI] then begin Preferred.Add('BF1Bot-Elite-AI'); Preferred.Add(PostPack) end
    else Preferred.Add('BF1Bot-Elite-Player');
    ListFrostyPacks(Dir,List); Failure:='';
    for I:=0 to Preferred.Count-1 do if List.IndexOf(Preferred[I])>=0 then try
      Candidate:=InspectPack(Dir,Preferred[I],Required,True,SameText(Preferred[I],PostPack),True);
      Exit(Candidate)
    except on E:Exception do if Failure='' then Failure:=E.Message end;
    for Name in List do begin
      if (Preferred.IndexOf(Name)>=0) or SameText(Name,BothPack) or SameText(Name,FrontPack) or SameText(Name,PostPack) then Continue;
      try Candidate:=InspectPack(Dir,Name,Required,True,False,True)
      except on E:Exception do Continue end;
      if Result<>'' then raise Exception.Create('多个 Frosty 方案匹配，请手动选择。');
      Result:=Candidate;
    end;
    if Result='' then begin
      if Failure<>'' then raise Exception.Create(Failure);
      raise Exception.Create('未找到与当前精英兵配置匹配的 Frosty 方案。');
    end;
  finally List.Free; Preferred.Free end;
end;

function FrostyDataPath(const GameDir, Pack:string):string;
begin
  if Pack=AutoPack then Exit(AutoDataPath(GameDir));
  if SameText(Pack,FrontPack) then Exit(InspectPack(GameDir,Pack,[mkFront],True,False,False));
  if SameText(Pack,PostPack) then Exit(InspectPack(GameDir,Pack,[mkAI],True,True,False));
  if SameText(Pack,BothPack) then Exit(InspectPack(GameDir,Pack,[mkAI,mkFront],True,True,False));
  Result:=InspectPack(GameDir,Pack,[],False,False,False);
end;
end.
