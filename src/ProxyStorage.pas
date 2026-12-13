unit ProxyStorage;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils, ProxyFiles;
type
  TSlot=(entry,original);
  TPair=array[TSlot] of TDll;
  TSnapshot=record
    Id,Key,Action,Stamp,ZipHash:string;
    Prior:TPair;
    Target,AddedId:array[TSlot] of string;
  end;
const
  Names:array[TSlot] of string=(EntryName,OriginalName);
  BackupName='backup.zip';
  BackupDir='.bf1bot_proxy_backups\';
function CheckedDirectory(const Dir:string):string;
function ReadPair(const Dir:string):TPair;
procedure Preflight(const Dir:string; const Pair:TPair; Space:Int64);
procedure ListSnapshots(const Dir:string; List:TStrings);
function LoadSnapshot(const Dir,Id:string):TSnapshot;
function OwnsCopy(const Dir:string; const D:TDll):Boolean;
function PendingSnapshot(const Dir:string):TSnapshot;
procedure Recover(const Dir,Stamp:string);
function ApplyPair(const Dir,Key,Action,Source:string; const Prior,Target:TPair):string;
{$IFDEF PROXY_TEST}
var TestFailure:string;
{$ENDIF}

implementation
uses Windows, fpjson, jsonparser, RegExpr, GameGuard, LocalFiles;
const MOVEFILE_WRITE_THROUGH=8;
function ReplaceFileW(OldFile,NewFile,Backup:PWideChar; Flags:DWORD; Exclude,Reserved:Pointer):BOOL;
  stdcall; external 'kernel32.dll';

procedure Require(Ok:Boolean; const Msg:string);
begin if not Ok then raise Exception.Create(Msg) end;

procedure CheckFolder(const Path:string);
var Attr:DWORD;
begin
  Attr:=GetFileAttributesW(PWideChar(UTF8Decode(ExcludeTrailingPathDelimiter(Path))));
  if Attr=INVALID_FILE_ATTRIBUTES then raise Exception.CreateFmt('目录检查失败 (%d) %s',[GetLastError,Path]);
  Require((Attr and (FILE_ATTRIBUTE_DIRECTORY or FILE_ATTRIBUTE_REPARSE_POINT))=FILE_ATTRIBUTE_DIRECTORY,
    '目录不可用或经过链接：'+Path);
end;

function CheckedDirectory(const Dir:string):string;
var Drive,Path,WinDir:string; Buf:array[0..MAX_PATH] of WideChar; Flags,MaxLen:DWORD;
begin
  Require(Dir<>'','请先选择游戏目录。');
  Result:=IncludeTrailingPathDelimiter(ExpandFileName(Dir));
  Drive:=ExtractFileDrive(Result)+'\';
  Require((Length(Drive)=3) and (Length(Result)>3) and
    (GetDriveTypeW(PWideChar(UTF8Decode(Drive)))=DRIVE_FIXED),'仅支持本地磁盘上的游戏目录。');
  if not GetVolumeInformationW(PWideChar(UTF8Decode(Drive)),nil,0,nil,MaxLen,Flags,@Buf[0],Length(Buf)) then RaiseLastOSError;
  Require(UnicodeString(PWideChar(@Buf[0]))='NTFS','代理管理仅支持本地 NTFS。');
  if GetWindowsDirectoryW(@Buf[0],Length(Buf))=0 then RaiseLastOSError;
  WinDir:=IncludeTrailingPathDelimiter(UTF8Encode(UnicodeString(PWideChar(@Buf[0]))));
  Require(not SameText(Copy(Result,1,Length(WinDir)),WinDir),'不能在系统目录中管理代理。');
  Path:=ExcludeTrailingPathDelimiter(Result);
  while Length(Path)>3 do begin
    CheckFolder(Path);
    Path:=ExtractFileDir(Path);
  end;
  if ExistsChecked(Result+BackupDir) then CheckFolder(Result+BackupDir);
end;

function ReadPair(const Dir:string):TPair;
var K:TSlot;
begin for K in TSlot do Result[K]:=ReadDll(Dir+Names[K]) end;

procedure Preflight(const Dir:string; const Pair:TPair; Space:Int64);
var FreeSpace,Total:Int64; K:TSlot;
begin
  CheckGameStopped(Dir);
  if not GetDiskFreeSpaceExW(PWideChar(UTF8Decode(Dir)),@FreeSpace,@Total,nil) then RaiseLastOSError;
  Require(FreeSpace>=Space+1048576,'可用空间不足，无法安全备份和切换。');
  for K in TSlot do
    if Pair[K].Kind<>dkMissing then
      Require(FileIdentity(Dir+Names[K],True)=Pair[K].Identity,'文件身份发生变化，请刷新。');
end;

function Token:string;
var G:TGUID;
begin
  if CreateGUID(G)<>0 then raise Exception.Create('无法生成事务编号。');
  Result:=Copy(GUIDToString(G),2,36);
end;

procedure CreateChecked(const Path:string; const Data:RawByteString);
var H:THandle; Written:DWORD;
begin
  H:=CreateFileW(PWideChar(UTF8Decode(Path)),GENERIC_WRITE,0,nil,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,0);
  if H=INVALID_HANDLE_VALUE then RaiseLastOSError;
  try
    if (Data<>'') and not WriteFile(H,Data[1],Length(Data),Written,nil) then RaiseLastOSError;
    if (Data<>'') and (Written<>Length(Data)) then raise Exception.Create('写入不完整。');
    if not FlushFileBuffers(H) then RaiseLastOSError;
  finally CloseHandle(H) end;
  FileIdentity(Path);
  Require(SameBytes(ReadBytes(Path,MaxBackupSize),Data),'写入后校验失败：'+Path);
end;

procedure MoveNew(const Src,Dest:string);
begin
  if not MoveFileExW(PWideChar(UTF8Decode(Src)),PWideChar(UTF8Decode(Dest)),MOVEFILE_WRITE_THROUGH) then
    RaiseLastOSError;
end;

function ValidId(const Id:string):Boolean;
begin
  Result:=ExecRegExpr('^[0-9]{8}_[0-9]{6}_[0-9]{3}_[A-F0-9]{8}$',Id) and (Length(Id)=28);
end;

function Folder(const Dir,Id:string):string;
begin
  Require(ValidId(Id),'代理备份编号无效。');
  CheckFolder(Dir+BackupDir);
  Result:=Dir+BackupDir+Id+'\';
  CheckFolder(Result);
end;

procedure ListSnapshots(const Dir:string; List:TStrings);
var S:TSearchRec; Path:string; Sorted:TStringList; I:Integer;
begin
  List.Clear;
  Path:=CheckedDirectory(Dir)+BackupDir;
  if not ExistsChecked(Path) then Exit;
  Sorted:=TStringList.Create;
  try
    if FindFirst(Path+'*',faDirectory,S)=0 then try
      repeat
        if ValidId(S.Name) and ((S.Attr and faDirectory)<>0) and
           ((S.Attr and FILE_ATTRIBUTE_REPARSE_POINT)=0) and FileExists(Path+S.Name+'\completed') then
          Sorted.Add(S.Name);
      until FindNext(S)<>0;
    finally SysUtils.FindClose(S) end;
    Sorted.Sort;
    for I:=Sorted.Count-1 downto 0 do List.Add(Sorted[I]);
  finally Sorted.Free end;
end;

function RecordData(const Path:string):RawByteString;
begin
  FileIdentity(Path);
  Result:=ReadBytes(Path,16384);
end;

function ReadSnapshot(const Dir,Id:string; Completed:Boolean):TSnapshot;
var Path,Raw:string; J:TJSONData; O:TJSONObject; K:TSlot;
begin
  Result:=Default(TSnapshot);
  Path:=Folder(Dir,Id);
  Raw:=RecordData(Path+'manifest.json');
  Result.Id:=Id;
  Result.Stamp:=Id+' '+Digest(Raw);
  if Completed then Require(RecordData(Path+'completed')=Result.Stamp,'备份摘要不符。');
  J:=GetJSON(Raw);
  try
    O:=J as TJSONObject;
    Result.Key:=O.Strings['directory'];
    Require((O.Strings['id']=Id) and (Result.Key=DirectoryKey(Dir)),'备份与游戏目录不匹配。');
    Result.Action:=O.Strings['action'];
    if O.Find('zip_sha256')<>nil then begin
      Result.ZipHash:=O.Strings['zip_sha256'];
      ReadBackupZip(Path+BackupName,Result.ZipHash,Result.Prior[entry],Result.Prior[original]);
    end else
      Result.Prior:=ReadPair(Path); // Legacy snapshots and interrupted upgrades.
    for K in TSlot do begin
      Require((Result.Prior[K].Hash=O.Strings['before_'+Names[K]]) and
        (Result.Prior[K].Kind<>dkUnknown),'备份损坏或无法识别：'+Names[K]);
      Result.Target[K]:=O.Strings['after_'+Names[K]];
      Result.AddedId[K]:=O.Strings['added_'+Names[K]];
    end;
    Require(Result.Prior[original].Kind<>dkProxy,'备份中的原件无效。');
    if IsOriginal(Result.Prior[entry]) and IsOriginal(Result.Prior[original]) then
      Require(Result.Prior[entry].Hash=Result.Prior[original].Hash,'备份原件不一致。');
  finally J.Free end;
end;

function LoadSnapshot(const Dir,Id:string):TSnapshot;
begin Result:=ReadSnapshot(Dir,Id,True) end;

function OwnsCopy(const Dir:string; const D:TDll):Boolean;
var List:TStringList; Id:string; B:TSnapshot;
begin
  Result:=False;
  if not IsOriginal(D) then Exit;
  List:=TStringList.Create;
  try
    ListSnapshots(Dir,List);
    for Id in List do begin
      try B:=LoadSnapshot(Dir,Id) except on E:Exception do Continue end;
      if (B.Prior[original].Kind=dkMissing) and (B.Target[original]=D.Hash) and
         (B.AddedId[original]=D.Identity) then Exit(True);
    end;
  finally List.Free end;
end;

function PendingSnapshot(const Dir:string):TSnapshot;
var Stamp:string;
begin
  Stamp:=RecordData(Dir+PendingName);
  Require((Length(Stamp)=95) and (Stamp[1]='"') and (Stamp[95]='"'),'未完成的事务记录格式异常。');
  Stamp:=Copy(Stamp,2,93);
  Result:=ReadSnapshot(Dir,Copy(Stamp,1,28),False);
  Require(Result.Stamp=Stamp,'未完成的事务记录已损坏，请保留备份并人工核对。');
end;

procedure CheckCurrent(const Path:string; const Expected:TDll);
var D:TDll;
begin
  D:=ReadDll(Path);
  Require((D.Hash=Expected.Hash) and (D.Identity=Expected.Identity),'文件已被外部修改：'+Path);
end;

procedure SwitchFile(const Dir,Path,Stage:string; K:TSlot; const Old,New:TDll);
var Dest,Saved:string;
begin
  Dest:=Dir+Names[K];
  if Stage=Path+Names[K]+'.stage' then Saved:=Path+Names[K]+'.saved'
  else Saved:=Path+Token+'.saved';
  CheckGameStopped(Dir);
  CheckedDirectory(Dir);
  CheckFolder(Path);
  Require(not ExistsChecked(Saved),'替换备份名冲突。');
  CheckCurrent(Dest,Old);
  if Old.Hash=New.Hash then Exit;
  if New.Kind<>dkMissing then begin
    Require(ReadDll(Stage).Hash=New.Hash,'暂存文件已变化。');
    if Old.Kind=dkMissing then MoveNew(Stage,Dest)
    else if not ReplaceFileW(PWideChar(UTF8Decode(Dest)),PWideChar(UTF8Decode(Stage)),
      PWideChar(UTF8Decode(Saved)),0,nil,nil) then RaiseLastOSError;
  end else MoveNew(Dest,Saved);
  if Old.Kind<>dkMissing then Require(ReadDll(Saved).Hash=Old.Hash,'替换期间原文件已改变，已保留现场。');
  Require(ReadDll(Dest).Hash=New.Hash,'替换后校验失败。');
end;

// The DLL moved aside by ReplaceFileW is needed until the journal closes.
procedure DiscardSavedCopies(const Dir:string; const B:TSnapshot);
var K:TSlot; Path,Saved:string;
begin
  if B.ZipHash='' then Exit;
  try
    Path:=Folder(Dir,B.Id);
    for K in TSlot do begin
      Saved:=Path+Names[K]+'.saved';
      if (B.Prior[K].Kind<>dkMissing) and ExistsChecked(Saved) and
         SameBytes(ReadDll(Saved).Bytes,B.Prior[K].Bytes) then
        DeleteFileW(PWideChar(UTF8Decode(Saved)));
    end;
  except
    // A locked or changed copy is safer to leave in the backup directory.
    on E:Exception do Exit;
  end;
end;

procedure VerifyPending(const Dir:string; const B:TSnapshot);
var Path:string;
begin
  if B.ZipHash='' then begin
    Require(PendingSnapshot(Dir).Stamp=B.Stamp,'事务记录已变化。');
    Exit;
  end;
  // The archive has already been decoded and checked. Only rehash it here.
  Path:=Folder(Dir,B.Id);
  Require((DirectoryKey(Dir)=B.Key) and
    (RecordData(Dir+PendingName)='"'+B.Stamp+'"') and
    (B.Id+' '+Digest(RecordData(Path+'manifest.json'))=B.Stamp),'事务记录已变化。');
  FileIdentity(Path+BackupName);
  Require(Digest(ReadBytes(Path+BackupName,MaxBackupSize))=B.ZipHash,'代理备份 ZIP 已变化。');
end;

procedure Finish(const Dir:string; const B:TSnapshot; Completed:Boolean);
var Path,Receipt,Temp:string;
begin
  VerifyPending(Dir,B);
  Path:=Folder(Dir,B.Id);
  if Completed then Receipt:='completed' else Receipt:='rolled-back';
  if not ExistsChecked(Path+Receipt) then begin
    Temp:=Path+Receipt+'.'+Token+'.tmp';
    CreateChecked(Temp,B.Stamp);
    MoveNew(Temp,Path+Receipt);
  end;
  Require(RecordData(Path+Receipt)=B.Stamp,'事务结束记录无效。');
  MoveNew(Dir+PendingName,Path+'closed');
  DiscardSavedCopies(Dir,B);
end;

procedure Recover(const Dir,Stamp:string);
var B:TSnapshot; Current:TPair; K:TSlot; Path:string; Complete:Boolean;
  procedure Restore(K:TSlot);
  var Temp:string;
  begin
    if Current[K].Hash=B.Prior[K].Hash then Exit;
    Temp:=Path+Token+'.recover';
    if B.Prior[K].Kind<>dkMissing then CreateChecked(Temp,B.Prior[K].Bytes);
    SwitchFile(Dir,Path,Temp,K,Current[K],B.Prior[K]);
  end;
begin
  B:=PendingSnapshot(Dir);
  Require(B.Stamp=Stamp,'事务已变化。');
  Path:=Folder(Dir,B.Id);
  Current:=ReadPair(Dir);
  Preflight(Dir,Current,0);
  Complete:=True;
  for K in TSlot do begin
    if Current[K].Hash<>B.Target[K] then Complete:=False;
    if Current[K].Hash=B.Prior[K].Hash then Continue;
    // ReplaceFileW can leave the old entry under its backup name on failure.
    if (Current[K].Kind=dkMissing) and (B.Target[K]<>'') and
       (B.Prior[K].Hash<>'') and (ReadDll(Path+Names[K]+'.saved').Hash=B.Prior[K].Hash) and
       (ReadDll(Path+Names[K]+'.stage').Hash=B.Target[K]) then Continue;
    Require((Current[K].Kind<>dkUnknown) and (Current[K].Hash=B.Target[K]),
      '文件与事务记录不符，请保留现场并人工核对。');
    if B.Prior[K].Kind=dkMissing then
      Require(Current[K].Identity=B.AddedId[K],'无法确认新增文件的归属。');
  end;
  if Complete then begin
    Require((IsOriginal(Current[entry]) and ((Current[original].Kind=dkMissing) or
      (Current[entry].Hash=Current[original].Hash))) or
      ((Current[entry].Kind=dkProxy) and IsOriginal(Current[original])),'目标布局无效。');
  end else begin
    if IsOriginal(B.Prior[original]) then Restore(original);
    Restore(entry);
    if not IsOriginal(B.Prior[original]) then Restore(original);
    Current:=ReadPair(Dir);
    for K in TSlot do Require(Current[K].Hash=B.Prior[K].Hash,'恢复验证失败。');
  end;
  Finish(Dir,B,Complete);
end;

procedure Checkpoint(const Stage:string);
begin
  {$IFDEF PROXY_TEST}
  if TestFailure=Stage then raise Exception.Create('模拟写入错误');
  if TestFailure='stop-'+Stage then Halt(73);
  {$ENDIF}
end;

function ApplyPair(const Dir,Key,Action,Source:string; const Prior,Target:TPair):string;
var Id,Path,Stamp,Raw:string; K:TSlot; J:TJSONObject; B:TSnapshot; Space:Int64;
  Stages:array[TSlot] of string; ZipData:RawByteString;
  procedure Change(K:TSlot);
  begin
    if Prior[K].Hash=Target[K].Hash then Exit;
    VerifyPending(Dir,B);
    SwitchFile(Dir,Path,Stages[K],K,Prior[K],Target[K]);
    Checkpoint(Names[K]);
  end;
begin
  Space:=0;
  for K in TSlot do Inc(Space,2*(Length(Prior[K].Bytes)+Length(Target[K].Bytes)));
  Require((CheckedDirectory(Dir)=Dir) and (DirectoryKey(Dir)=Key),'游戏目录已改变。');
  Preflight(Dir,Prior,Space);
  Id:=FormatDateTime('yyyymmdd_hhnnss_zzz_',Now)+Copy(Token,1,8);
  if not ExistsChecked(Dir+BackupDir) and not CreateDir(Dir+BackupDir) then RaiseLastOSError;
  CheckFolder(Dir+BackupDir);
  if not CreateDir(Dir+BackupDir+Id) then RaiseLastOSError;
  Path:=Folder(Dir,Id);
  J:=TJSONObject.Create;
  try
    J.Add('id',Id);
    J.Add('directory',Key);
    J.Add('action',Action);
    J.Add('source',Source);
    ZipData:=BackupZip(Prior[entry],Prior[original]);
    CreateChecked(Path+BackupName,ZipData);
    J.Add('zip_sha256',Digest(ZipData));
    ZipData:='';
    for K in TSlot do begin
      J.Add('before_'+Names[K],Prior[K].Hash);
      J.Add('after_'+Names[K],Target[K].Hash);
      Stages[K]:=Path+Names[K]+'.stage';
      if (Target[K].Kind<>dkMissing) and (Prior[K].Hash<>Target[K].Hash) then
        CreateChecked(Stages[K],Target[K].Bytes);
      if (Prior[K].Kind=dkMissing) and (Target[K].Kind<>dkMissing) then
        J.Add('added_'+Names[K],FileIdentity(Stages[K]))
      else J.Add('added_'+Names[K],'');
    end;
    Raw:=J.AsJSON;
    CreateChecked(Path+'manifest.json',Raw);
  finally J.Free end;
  Checkpoint('backup');
  Stamp:=Id+' '+Digest(Raw);
  B:=ReadSnapshot(Dir,Id,False);
  Require(B.Stamp=Stamp,'备份清单已变化。');
  CreateChecked(Path+'pending','"'+Stamp+'"');
  for K in TSlot do CheckCurrent(Dir+Names[K],Prior[K]);
  Require((CheckedDirectory(Dir)=Dir) and (DirectoryKey(Dir)=Key),'游戏目录已改变。');
  MoveNew(Path+'pending',Dir+PendingName);
  try
    if Target[original].Kind<>dkMissing then Change(original);
    if Target[entry].Kind=dkProxy then
      Require(ReadDll(Dir+OriginalName).Hash=Target[original].Hash,'原件已变化。');
    Change(entry);
    if Target[original].Kind=dkMissing then Change(original);
    for K in TSlot do Require(ReadDll(Dir+Names[K]).Hash=Target[K].Hash,'最终验证失败。');
    Checkpoint('verified');
    Finish(Dir,B,True);
    Result:=Id;
  except
    on E:Exception do begin
      try Recover(Dir,Stamp)
      except on R:Exception do raise Exception.Create(E.Message+LineEnding+
        '需要恢复：'+R.Message+LineEnding+'备份：'+Path) end;
      raise Exception.Create(E.Message+LineEnding+'已核对事务结果，请刷新查看当前状态。');
    end;
  end;
end;
end.
