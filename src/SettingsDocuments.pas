unit SettingsDocuments;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils;
type
  TSettingsFile = (sfTweaks,sfSpot,sfGame,sfTable,sfOriginal,sfMaps,sfNames,sfProxy);
  TSettingsFiles = class
  private
    FDir: string;
    FOriginal, FText: array[TSettingsFile] of RawByteString;
    FRestoreExisting:array[TSettingsFile] of Boolean;
    FRemove:array[TSettingsFile] of Boolean;
    FExists, FLoaded: array[TSettingsFile] of Boolean;
    FCodec: array[TSettingsFile] of Byte;
    function FilePath(K: TSettingsFile): string;
    procedure Load(K: TSettingsFile);
    procedure CommitChanges(SyncConfig, AccountOnly: Boolean);
  public
    property Directory:string read FDir;
    constructor Create(const Dir: string);
    function Loaded(K: TSettingsFile): Boolean;
    function Text(K: TSettingsFile): RawByteString;
    procedure SetText(K: TSettingsFile; const Value: RawByteString);
    procedure ReadAccount(out Email, PlayerName: string; out HasPassword: Boolean);
    procedure SaveAccount(const Email, Password, PlayerName: string);
    procedure Commit(SyncConfig:Boolean=True);
  end;
procedure ListBackups(const Dir:string; List:TStrings);
procedure RestoreBackup(const Root,Dir,Id:string);
function ReadSettingsText(const Path:string):RawByteString;
function FindValue(const Text, Section, Key: RawByteString; out Value: RawByteString): Boolean;
procedure SetValue(var Text: RawByteString; const Section, Key, Value: RawByteString; Remove: Boolean=False);
implementation
uses Windows, LocalFiles,fpjson,jsonparser,RegExpr;
const Names: array[TSettingsFile] of string =
  ('bf1bot_tweaks.ini','bf1bot_spot.ini','config.txt','bf1bot_patches.txt','.bf1bot-original-settings.json','MapList.txt','bf1bot_names.txt','dinput8.dll');

function WideBytes(const W: UnicodeString; Big: Boolean): RawByteString;
var I,N: Integer;
begin
  SetLength(Result,Length(W)*2);
  for I:=1 to Length(W) do begin
    N:=Ord(W[I]);
    Result[2*I-1+Ord(Big)]:=AnsiChar(N and 255);
    Result[2*I-Ord(Big)]:=AnsiChar(N shr 8);
  end;
end;
function Decode(var Data: RawByteString): Byte;
var W: UnicodeString; I: Integer; Big: Boolean;
begin
  Result:=0;
  if (Length(Data)>=3) and (Byte(Data[1])=$EF) and (Byte(Data[2])=$BB) and (Byte(Data[3])=$BF) then begin Delete(Data,1,3); Exit(1) end;
  if Length(Data)<2 then Exit;
  Big:=(Byte(Data[1])=$FE) and (Byte(Data[2])=$FF);
  if not Big and not ((Byte(Data[1])=$FF) and (Byte(Data[2])=$FE)) then Exit;
  Delete(Data,1,2);
  if Odd(Length(Data)) then raise Exception.Create('UTF-16 配置不完整。');
  SetLength(W,Length(Data) div 2);
  for I:=1 to Length(W) do
    W[I]:=WideChar(Ord(Data[2*I-1+Ord(Big)]) or (Ord(Data[2*I-Ord(Big)]) shl 8));
  Data:=UTF8Encode(W);
  if UTF8Decode(Data)<>W then raise Exception.Create('UTF-16 配置无法无损转换。');
  Result:=2+Ord(Big);
end;
function ReadSettingsText(const Path:string):RawByteString;
begin Result:=ReadBytes(Path); Decode(Result) end;
function Encode(const Text: RawByteString; Codec: Byte): RawByteString;
begin
  case Codec of
    1: begin Result:='   '+Text; Result[1]:=AnsiChar($EF); Result[2]:=AnsiChar($BB); Result[3]:=AnsiChar($BF) end;
    2,3: begin
      Result:='  '+WideBytes(UTF8Decode(Text),Codec=3);
      Result[1+Ord(Codec=3)]:=AnsiChar($FF);
      Result[2-Ord(Codec=3)]:=AnsiChar($FE);
    end;
    else Result:=Text;
  end;
end;
constructor TSettingsFiles.Create(const Dir: string);
begin
  inherited Create;
  FDir:=Dir;
end;
function TSettingsFiles.FilePath(K: TSettingsFile): string;
begin Result:=GameFile(FDir,Names[K]) end;
procedure TSettingsFiles.Load(K: TSettingsFile);
var P: string;
begin
  if FLoaded[K] then Exit;
  P:=FilePath(K);
  FExists[K]:=FileExists(P);
  if FExists[K] then FOriginal[K]:=ReadBytes(P);
  FText[K]:=FOriginal[K]; if K<>sfProxy then FCodec[K]:=Decode(FText[K]); FLoaded[K]:=True;
end;
function TSettingsFiles.Loaded(K:TSettingsFile):Boolean;
begin Result:=FLoaded[K] end;
function TSettingsFiles.Text(K: TSettingsFile): RawByteString;
begin Load(K); Result:=FText[K] end;
procedure TSettingsFiles.SetText(K: TSettingsFile; const Value: RawByteString);
begin Load(K); FText[K]:=Value; FRemove[K]:=False end;

procedure CheckLocalEntry(const Path:string);
var Attr:DWORD;
begin
  Attr:=GetFileAttributesW(PWideChar(UTF8Decode(Path)));
  if (Attr<>INVALID_FILE_ATTRIBUTES) and ((Attr and FILE_ATTRIBUTE_REPARSE_POINT)<>0) then
    raise Exception.Create('备份路径不能经过链接：'+ExtractFileName(Path));
end;

function BackupRoot(const Dir:string):string;
begin
  Result:=GameFile(Dir,'.bf1bot_gui_backups'); CheckLocalEntry(Result);
end;

procedure ListBackups(const Dir:string; List:TStrings);
var Root:string; S:TSearchRec; ReId:TRegExpr; Sorted:TStringList; I:Integer;
begin
  List.Clear; Root:=BackupRoot(Dir); ReId:=TRegExpr.Create; Sorted:=TStringList.Create;
  try
    ReId.Expression:='^[0-9]{8}_[0-9]{6}(_[0-9]{3,})?$';
    if FindFirst(Root+'/*',faDirectory,S)=0 then try
      repeat
        if ((S.Attr and faDirectory)<>0) and ReId.Exec(S.Name) then begin
          CheckLocalEntry(Root+'/'+S.Name);
          if FileExists(Root+'/'+S.Name+'/manifest.json') then Sorted.Add(S.Name);
        end;
      until FindNext(S)<>0;
    finally SysUtils.FindClose(S) end;
    Sorted.Sort; for I:=Sorted.Count-1 downto 0 do List.Add(Sorted[I]);
  finally Sorted.Free; ReId.Free end;
end;

function NewBackupFolder(const Dir:string; out Id:string):string;
var Root,Stamp:string; N:Integer;
begin
  Root:=BackupRoot(Dir);
  if not ForceDirectories(Root) then raise Exception.Create('无法建立备份目录。');
  Stamp:=FormatDateTime('yyyymmdd_hhnnss',Now); N:=0;
  repeat
    Id:=Stamp; if N>0 then Id:=Stamp+'_'+Format('%.3d',[N]);
    Result:=Root+'/'+Id;
    if CreateDir(Result) then Exit;
    if not DirectoryExists(Result) then RaiseLastOSError;
    Inc(N);
  until False;
end;

procedure RestoreBackup(const Root,Dir,Id:string);
var IDs,Seen:TStringList; Folder,Path,Name,Key,Section:string; Prior,Current:RawByteString;
  Manifest:TJSONObject; Schema,A:TJSONArray; Spec:TJSONObject;
  Docs:TSettingsFiles; K:TSettingsFile; I,J,G:Integer; V:RawByteString; Data:TJSONData;
begin
  IDs:=TStringList.Create; Seen:=TStringList.Create; Docs:=TSettingsFiles.Create(Dir);
  Manifest:=nil; Schema:=nil;
  try
    ListBackups(Dir,IDs); if IDs.IndexOf(Id)<0 then raise Exception.Create('备份编号无效。');
    Folder:=BackupRoot(Dir)+'/'+Id; Path:=Folder+'/manifest.json'; CheckLocalEntry(Path);
    Manifest:=GetJSON(ReadBytes(Path)) as TJSONObject;
    Schema:=GetJSON(ReadBytes(Root+'/assets/settings.json')) as TJSONArray;
    for G:=0 to 1 do begin
      if G=0 then A:=Manifest.Arrays['files'] else A:=Manifest.Arrays['absent'];
      for I:=0 to A.Count-1 do begin
        Data:=A.Items[I]; if Data.JSONType<>jtString then raise Exception.Create('备份文件名无效。');
        Name:=Data.AsString;
        K:=Low(TSettingsFile);
        while (K<High(TSettingsFile)) and (Names[K]<>Name) do Inc(K);
        if (Name<>Names[K]) or (K=sfOriginal) or (Seen.IndexOf(Name)>=0) then
          raise Exception.Create('备份清单含不支持或重复的文件。');
        Seen.Add(Name); CheckLocalEntry(GameFile(Dir,Name));
        Path:=Folder+'/'+Name;
        if (K=sfGame) and Manifest.Get('config_bak',False) then Path:=GameFile(Dir,Name+'.'+Id+'.bak');
        if G=0 then CheckLocalEntry(Path);
        Docs.FRestoreExisting[K]:=G=0;
        if K=sfGame then begin
          Prior:=''; if G=0 then Prior:=ReadSettingsText(Path);
          Current:=Docs.Text(K);
          for J:=0 to Schema.Count-1 do begin
            Spec:=Schema.Objects[J]; if Spec.Strings['file']<>'game' then Continue;
            Key:=Spec.Strings['key']; Section:=Spec.Strings['section'];
            if FindValue(Prior,Section,Key,V) then SetValue(Current,Section,Key,V)
            else SetValue(Current,Section,Key,'',True);
          end;
          Docs.SetText(K,Current);
          Docs.FRemove[K]:=(Trim(Current)='') and (G=1);
        end else begin
          Docs.Load(K); Docs.FRemove[K]:=G=1;
          if G=0 then begin Docs.FText[K]:=ReadBytes(Path); Docs.FCodec[K]:=0 end;
        end;
      end;
    end;
    Docs.Commit;
  finally Schema.Free; Manifest.Free; Docs.Free; Seen.Free; IDs.Free end;
end;

function ConfigBackup(const Original: RawByteString): RawByteString;
var Codec: Byte;
begin
  Result := Original;
  Codec := Decode(Result);
  SetValue(Result, 'EA', 'EA_email', '', True);
  SetValue(Result, 'EA', 'EA_password', '', True);
  SetValue(Result, 'Player', 'Name', '', True);
  Result := Encode(Result, Codec);
end;

procedure TSettingsFiles.ReadAccount(out Email, PlayerName: string; out HasPassword: Boolean);
var Config, Value: RawByteString;
begin
  Config := Text(sfGame);
  Email := '';
  PlayerName := '';
  if FindValue(Config, 'EA', 'EA_email', Value) then Email := Value;
  if FindValue(Config, 'Player', 'Name', Value) then PlayerName := Value;
  HasPassword := FindValue(Config, 'EA', 'EA_password', Value) and (Value <> '');
end;

procedure TSettingsFiles.SaveAccount(const Email, Password, PlayerName: string);
var
  Config, Original: RawByteString;
  OldEmail, OldName, Address, Nickname: string;
  HasPassword: Boolean;
  AtPos: Integer;
  procedure CheckSingleLine(const Value: string);
  var C: Char;
  begin
    for C in Value do
      if C < ' ' then raise Exception.Create('账号设置不能包含换行或控制字符。');
  end;
begin
  CheckSingleLine(Email);
  CheckSingleLine(PlayerName);
  CheckSingleLine(Password);
  ReadAccount(OldEmail, OldName, HasPassword);
  Address := Trim(Email);
  Nickname := Trim(PlayerName);
  AtPos := Pos('@', Address);
  if (AtPos <= 1) or (AtPos = Length(Address)) or (Pos('@', Address, AtPos+1) > 0)
    or (Pos(' ', Address) > 0) then raise Exception.Create('请输入有效的 EA 邮箱。');
  if (Password = '') and not HasPassword then raise Exception.Create('首次设置时请输入 EA 密码。');
  if Nickname = '' then raise Exception.Create('请输入玩家昵称。');

  Original := Text(sfGame);
  Config := Original;
  if Address <> OldEmail then SetValue(Config, 'EA', 'EA_email', Address);
  if Password <> '' then SetValue(Config, 'EA', 'EA_password', Password);
  if Nickname <> OldName then SetValue(Config, 'Player', 'Name', Nickname);
  SetText(sfGame, Config);
  try
    CommitChanges(True, True);
  except
    SetText(sfGame, Original);
    raise;
  end;
end;

procedure TSettingsFiles.Commit(SyncConfig:Boolean);
begin
  CommitChanges(SyncConfig, False);
end;

procedure TSettingsFiles.CommitChanges(SyncConfig, AccountOnly: Boolean);
var K: TSettingsFile; Done: set of TSettingsFile; Path: string; Bytes: RawByteString; Guard: THandle;
  Folder,Id,BackupPath:string; Manifest:TJSONObject; Existing,Absent:TJSONArray;
  Changed:set of TSettingsFile;
begin
  Guard:=CreateMutexW(nil,False,'Local\BF1BotSrvLauncher.Settings');
  if Guard=0 then RaiseLastOSError;
  try
    if not (WaitForSingleObject(Guard,5000) in [WAIT_OBJECT_0,WAIT_ABANDONED]) then
      raise Exception.Create('配置正在由其他窗口保存。');
    try
      for K in TSettingsFile do if FLoaded[K] and ((K<>sfGame) or SyncConfig) then begin
        Path:=FilePath(K);
        if (FileExists(Path)<>FExists[K]) or (FExists[K] and not SameBytes(ReadBytes(Path),FOriginal[K])) then
          raise Exception.Create('配置已变化，请重新读取。');
      end;
      Changed:=[];
      for K in TSettingsFile do if FLoaded[K] and ((K<>sfGame) or SyncConfig) then begin
        if FRemove[K] then begin if FExists[K] then Include(Changed,K) end
        else if (FRestoreExisting[K] and not FExists[K]) or
          not SameBytes(Encode(FText[K],FCodec[K]),FOriginal[K]) then Include(Changed,K);
      end;
      if AccountOnly and (Changed - [sfGame] <> []) then
        raise Exception.Create('账号设置须单独保存。');
      if not AccountOnly and (Changed-[sfOriginal]<>[]) then begin
        Folder:=NewBackupFolder(FDir,Id); Manifest:=TJSONObject.Create;
        try
          Existing:=TJSONArray.Create; Absent:=TJSONArray.Create;
          Manifest.Add('files',Existing); Manifest.Add('absent',Absent);
          Manifest.Add('config_bak',(sfGame in Changed) and FExists[sfGame]);
          for K in Changed-[sfOriginal] do begin
            if not FExists[K] then begin Absent.Add(Names[K]); Continue end;
            Existing.Add(Names[K]); BackupPath:=Folder+'/'+Names[K];
            if K=sfGame then begin
              BackupPath:=FilePath(K)+'.'+Id+'.bak';
              WriteBytesAtomic(BackupPath, ConfigBackup(FOriginal[K]));
            end else WriteBytesAtomic(BackupPath,FOriginal[K]);
          end;
          WriteBytesAtomic(Folder+'/manifest.json',Manifest.FormatJSON);
        finally Manifest.Free end;
      end;
      Done:=[];
      try
        for K in Changed do begin
          if FRemove[K] then begin
            if not SysUtils.DeleteFile(FilePath(K)) then RaiseLastOSError;
            Include(Done,K); Continue;
          end;
          Bytes:=Encode(FText[K],FCodec[K]);
          WriteBytesAtomic(FilePath(K),Bytes); Include(Done,K);
        end;
      except
        for K in TSettingsFile do if K in Done then begin
          if FExists[K] then WriteBytesAtomic(FilePath(K),FOriginal[K])
          else if not SysUtils.DeleteFile(FilePath(K)) then RaiseLastOSError;
        end;
        raise;
      end;
      for K in TSettingsFile do begin FLoaded[K]:=False; FRemove[K]:=False; FRestoreExisting[K]:=False; FOriginal[K]:='' end;
    finally ReleaseMutex(Guard) end;
  finally CloseHandle(Guard) end;
end;

function Field(var Text: RawByteString; const Section,Key: RawByteString;
  var Value: RawByteString; WriteValue,Remove: Boolean): Boolean;
var P,Start,Last,Eq,Left,Right,Close,InsertAt: Integer;
  Line,Trimmed,Newline,Prefix,Replacement: RawByteString; InSection,Seen: Boolean;
begin
  Result:=False; InSection:=False; Seen:=False; InsertAt:=0;
  Newline:=#13#10;
  if (Pos(#10,Text)>0) and (Pos(#13#10,Text)=0) then Newline:=#10;
  P:=1;
  while P<=Length(Text) do begin
    Start:=P;
    while (P<=Length(Text)) and not (Text[P] in [#13,#10]) do Inc(P);
    Last:=P;
    if (P<=Length(Text)) and (Text[P]=#13) then Inc(P);
    if (P<=Length(Text)) and (Text[P]=#10) then Inc(P);
    Line:=Copy(Text,Start,Last-Start); Trimmed:=Trim(Line);
    if (Trimmed<>'') and (Trimmed[1]='[') then begin
      Close:=Pos(']',Trimmed);
      InSection:=SameText(Trim(Copy(Trimmed,2,Close-2)),Section);
      if InSection then begin Seen:=True; InsertAt:=P end;
      Continue;
    end;
    if not InSection then Continue;
    InsertAt:=P;
    Eq:=Pos('=',Line);
    if (Eq=0) or not SameText(Trim(Copy(Line,1,Eq-1)),Key) then Continue;
    Left:=Eq+1;
    while (Left<=Length(Line)) and (Line[Left] in [' ',#9]) do Inc(Left);
    // Account values can contain semicolons, hashes and additional equals signs.
    if SameText(Section,'EA') or (SameText(Section,'Player') and SameText(Key,'Name')) then
      Right:=Length(Line)+1
    else begin
      Right:=Left;
      while (Right<=Length(Line)) and not (Line[Right] in [';','#']) do Inc(Right);
      while (Right>Left) and (Line[Right-1] in [' ',#9]) do Dec(Right);
    end;
    Result:=True;
    if not WriteValue then Value:=Trim(Copy(Line,Left,Right-Left)).DeQuotedString('"')
    else if Remove then begin
      Delete(Text,Start,P-Start);
      P:=Start;
      Continue;
    end else begin
      Delete(Text,Start+Left-1,Right-Left); Insert(Value,Text,Start+Left-1);
    end;
    Exit;
  end;
  if not WriteValue or Remove then Exit;
  Prefix:='';
  if not Seen then begin InsertAt:=Length(Text)+1; Prefix:='['+Section+']'+Newline end;
  if (InsertAt>1) and not (Text[InsertAt-1] in [#10,#13]) then Prefix:=Newline+Prefix;
  Replacement:=Prefix+Key+'='+Value+Newline;
  Insert(Replacement,Text,InsertAt);
end;
function FindValue(const Text,Section,Key: RawByteString; out Value: RawByteString): Boolean;
var Buffer: RawByteString;
begin Buffer:=Text; Result:=Field(Buffer,Section,Key,Value,False,False) end;
procedure SetValue(var Text: RawByteString; const Section,Key,Value: RawByteString; Remove: Boolean);
var V: RawByteString;
begin V:=Value; Field(Text,Section,Key,V,True,Remove) end;
end.
