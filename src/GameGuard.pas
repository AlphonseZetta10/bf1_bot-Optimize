unit GameGuard;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Windows,SysUtils;
type
  TGameRole = (grClient, grServer, grUnknown);
  TGameRoles = set of TGameRole;
function DirectoryKey(const Dir:string):string;
function AcquireGameLock(const Dir:string):THandle;
procedure ReleaseGameLock(Guard:THandle);
function RunningRoles(const Exe:UnicodeString; Identify:Boolean=True):TGameRoles;
procedure CheckGameStopped(const Dir:string);
implementation
uses JwaTlHelp32, LocalFiles, ComObj, Variants, ShellApi;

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

procedure ReleaseGameLock(Guard:THandle);
begin
  ReleaseMutex(Guard);
  CloseHandle(Guard);
end;

function AcquireGameLock(const Dir:string):THandle;
var Key:UnicodeString;
begin
  Key:='Global\BF1BotSrvLauncher.Dir.'+UTF8Decode(DirectoryKey(Dir));
  Result:=CreateMutexW(nil,False,PWideChar(Key));
  if Result=0 then RaiseLastOSError;
  if not (WaitForSingleObject(Result,0) in [WAIT_OBJECT_0,WAIT_ABANDONED]) then begin
    CloseHandle(Result);
    raise Exception.Create('其他窗口正在使用此游戏目录，请稍后重试。');
  end;
end;

function QueryFullProcessImageNameW(Proc:THandle; Flags:DWORD; Name:PWideChar;
  var Size:DWORD):BOOL; stdcall; external 'kernel32' name 'QueryFullProcessImageNameW';

// Client and server use the same executable. Match an entire argument so
// client options such as -Server.OutgoingFrequency do not count as -server.
function ProcessRole(Pid:DWORD):TGameRole;
var Locator,Services,Item:OleVariant; Cmd:UnicodeString;
    Args:PPWideChar; Count,I:LongInt;
begin
  Result:=grUnknown;
  try
    Locator:=CreateOleObject('WbemScripting.SWbemLocator');
    Services:=Locator.ConnectServer(WideString('.'), 'root\cimv2');
    Item:=Services.Get('Win32_Process.Handle="'+IntToStr(Pid)+'"');
    Cmd:=Item.CommandLine;
    if Trim(Cmd)='' then Exit;
    Args:=CommandLineToArgvW(PWideChar(Cmd),@Count);
    if Args=nil then Exit;
    try
      for I:=1 to Count-1 do
        if UnicodeCompareText(UnicodeString(Args[I]),'-server')=0 then Exit(grServer);
      Result:=grClient;
    finally LocalFree(HLOCAL(Args)) end;
  except
    on E:EOleError do Result:=grUnknown;
    on E:EVariantError do Result:=grUnknown;
  end;
end;

function RunningRoles(const Exe:UnicodeString; Identify:Boolean):TGameRoles;
var Snapshot,Proc:THandle; Entry:TProcessEntry32W; Buf,Name:UnicodeString; Size:DWORD;
begin
  Result:=[];
  Name:=UTF8Decode(ExtractFileName(UTF8Encode(Exe)));
  Snapshot:=CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0);
  if Snapshot=INVALID_HANDLE_VALUE then RaiseLastOSError;
  try
    Entry.dwSize:=SizeOf(Entry);
    if not Process32FirstW(Snapshot,Entry) then RaiseLastOSError;
    repeat
      if UnicodeCompareText(UnicodeString(PWideChar(@Entry.szExeFile[0])),Name)<>0 then Continue;
      Proc:=OpenProcess($1000,False,Entry.th32ProcessID);
      if Proc=0 then Exit([grUnknown]);
      try
        Size:=32768;
        SetLength(Buf,Size);
        if QueryFullProcessImageNameW(Proc,0,PWideChar(Buf),Size) then begin
          SetLength(Buf,Size);
          if (UnicodeCompareText(Exe,Buf)=0) or
             (DirectoryKey(ExtractFileDir(UTF8Encode(Exe)))=
              DirectoryKey(ExtractFileDir(UTF8Encode(Buf)))) then begin
            if not Identify then Exit([grUnknown]);
            Include(Result,ProcessRole(Entry.th32ProcessID));
          end;
        end else Exit([grUnknown]);
      finally CloseHandle(Proc) end;
    until not Process32NextW(Snapshot,Entry);
    if GetLastError<>ERROR_NO_MORE_FILES then RaiseLastOSError;
  finally CloseHandle(Snapshot) end;
end;

procedure CheckGameStopped(const Dir:string);
var Prefix:UnicodeString;
begin
  Prefix:=UTF8Decode(IncludeTrailingPathDelimiter(ExpandFileName(Dir)));
  if (RunningRoles(Prefix+OfflineExe,False)<>[]) or (RunningRoles(Prefix+'bf1.exe',False)<>[]) then
    raise Exception.Create('请先退出游戏客户端和服务器，再保存设置。');
end;
end.
