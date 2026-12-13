unit GameGuard;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Windows,SysUtils;
const PendingName='.bf1bot_proxy_pending.json';
function ExistsChecked(const Path:string):Boolean;
function DirectoryKey(const Dir:string):string;
function AcquireGameLock(const Dir:string; Recovery:Boolean=False):THandle;
procedure ReleaseGameLock(Guard:THandle);
function HasPendingChange(const Dir:string):Boolean;
function GameRunning(const Exe:UnicodeString; Strict:Boolean=False):Boolean;
procedure CheckGameStopped(const Dir:string);
implementation
uses JwaTlHelp32;

function ExistsChecked(const Path:string):Boolean;
var E:DWORD;
begin
  Result:=GetFileAttributesW(PWideChar(UTF8Decode(Path)))<>INVALID_FILE_ATTRIBUTES;
  if Result then Exit;
  E:=GetLastError;
  if (E<>ERROR_FILE_NOT_FOUND) and (E<>ERROR_PATH_NOT_FOUND) then RaiseLastOSError(E);
end;

function DirectoryKey(const Dir:string):string;
var H:THandle; Info:BY_HANDLE_FILE_INFORMATION;
begin
  H:=CreateFileW(PWideChar(UTF8Decode(ExcludeTrailingPathDelimiter(ExpandFileName(Dir)))),
    FILE_READ_ATTRIBUTES,FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,nil,
    OPEN_EXISTING,FILE_FLAG_BACKUP_SEMANTICS,0);
  if H=INVALID_HANDLE_VALUE then RaiseLastOSError;
  try
    if not GetFileInformationByHandle(H,Info) then RaiseLastOSError;
    Result:=IntToHex(Info.dwVolumeSerialNumber,8)+IntToHex(Info.nFileIndexHigh,8)+IntToHex(Info.nFileIndexLow,8);
  finally CloseHandle(H) end;
end;

function HasPendingChange(const Dir:string):Boolean;
begin
  Result:=(Dir<>'') and ExistsChecked(IncludeTrailingPathDelimiter(Dir)+PendingName);
end;

procedure ReleaseGameLock(Guard:THandle);
begin
  ReleaseMutex(Guard);
  CloseHandle(Guard);
end;

function AcquireGameLock(const Dir:string; Recovery:Boolean):THandle;
var Key:UnicodeString;
begin
  Key:='Global\BF1BotSrvLauncher.Dir.'+UTF8Decode(DirectoryKey(Dir));
  Result:=CreateMutexW(nil,False,PWideChar(Key));
  if Result=0 then RaiseLastOSError;
  if not (WaitForSingleObject(Result,0) in [WAIT_OBJECT_0,WAIT_ABANDONED]) then begin
    CloseHandle(Result);
    raise Exception.Create('另一窗口正在操作同一游戏目录，请稍后重试。');
  end;
  try
    if not Recovery and HasPendingChange(Dir) then
      raise Exception.Create('代理操作未完成，请在「概览」中恢复后再继续。');
  except ReleaseGameLock(Result); raise end;
end;

function QueryFullProcessImageNameW(Proc:THandle; Flags:DWORD; Name:PWideChar;
  var Size:DWORD):BOOL; stdcall; external 'kernel32' name 'QueryFullProcessImageNameW';

function GameRunning(const Exe:UnicodeString; Strict:Boolean):Boolean;
var Snapshot,Proc:THandle; Entry:TProcessEntry32W; Buf,Name:UnicodeString; Size:DWORD;
begin
  Result:=False;
  Name:=UTF8Decode(ExtractFileName(UTF8Encode(Exe)));
  Snapshot:=CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0);
  if Snapshot=INVALID_HANDLE_VALUE then RaiseLastOSError;
  try
    Entry.dwSize:=SizeOf(Entry);
    if not Process32FirstW(Snapshot,Entry) then RaiseLastOSError;
    repeat
      if UnicodeCompareText(UnicodeString(PWideChar(@Entry.szExeFile[0])),Name)<>0 then Continue;
      Proc:=OpenProcess($1000,False,Entry.th32ProcessID);
      if Proc=0 then begin
        if Strict then raise Exception.Create('无法确认游戏进程状态，请先退出游戏。');
        Continue;
      end;
      try
        Size:=32768;
        SetLength(Buf,Size);
        if QueryFullProcessImageNameW(Proc,0,PWideChar(Buf),Size) then begin
          SetLength(Buf,Size);
          if UnicodeCompareText(Exe,Buf)=0 then Exit(True);
          if Strict and (DirectoryKey(ExtractFileDir(UTF8Encode(Exe)))=
            DirectoryKey(ExtractFileDir(UTF8Encode(Buf)))) then Exit(True);
        end else if Strict then RaiseLastOSError;
      finally CloseHandle(Proc) end;
    until not Process32NextW(Snapshot,Entry);
    if Strict and (GetLastError<>ERROR_NO_MORE_FILES) then RaiseLastOSError;
  finally CloseHandle(Snapshot) end;
end;

procedure CheckGameStopped(const Dir:string);
var Prefix:UnicodeString;
begin
  Prefix:=UTF8Decode(IncludeTrailingPathDelimiter(ExpandFileName(Dir)));
  if GameRunning(Prefix+'BF1OFFLINE.exe',True) or GameRunning(Prefix+'bf1.exe',True) then
    raise Exception.Create('请先退出该目录的游戏，然后刷新。');
end;
end.
