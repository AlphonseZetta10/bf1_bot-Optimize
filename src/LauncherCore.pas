unit LauncherCore;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils, Process;
type
  TPresetInfo = record
    Title, Description: string;
  end;
  TPresetList = array of TPresetInfo;
function ReadVersion(const Root: string): string;
function FindProjectRoot(const ExplicitRoot: string): string;
function LoadGameDirectory(const Root: string): string;
procedure RememberGameDirectory(const Root, Dir: string);
function HasGameFile(const Dir, Name: string): Boolean;
procedure StartGame(const Dir: string);
procedure ReadNames(const Root: string; Names: TStrings);
function ReadPresets(const Root: string): TPresetList;
implementation
uses Windows, JwaTlHelp32, FPJSON, JSONParser, LazUTF8, GameInstallation;

function IsRoot(const Dir: string): Boolean;
begin
  Result := (Dir <> '') and FileExists(Dir + '/VERSION') and
    FileExists(Dir + '/assets/names.txt') and FileExists(Dir + '/assets/presets.json');
end;

function FindProjectRoot(const ExplicitRoot: string): string;
var Dir, Parent: string; I: Integer;
begin
  if ExplicitRoot <> '' then begin
    Result := ExpandFileName(ExplicitRoot);
    if not IsRoot(Result) then raise Exception.Create('目录中应包含 VERSION 和 assets。');
    Exit;
  end;
  for I := 0 to 1 do begin
    case I of
      0: Dir := ExtractFileDir(ParamStrUTF8(0));
      1: Dir := GetCurrentDir;
    end;
    repeat
      if IsRoot(Dir) then Exit(Dir);
      Parent := ExtractFileDir(Dir);
      if Parent = Dir then Break;
      Dir := Parent;
    until Dir = '';
  end;
  raise Exception.Create('找不到补丁目录。请用 --root 指定含 VERSION 和 assets 的程序目录。');
end;

function NativePreference(const Root: string): string;
begin
  Result := Root + '/.lcl-game-directory';
end;

function ReadFirstLine(const Path: string): string;
var Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(Path);
    if Lines.Count > 0 then Result := Trim(Lines[0]) else Result := '';
  finally Lines.Free end;
end;

function ReadVersion(const Root: string): string;
begin
  Result := ReadFirstLine(Root + '/VERSION');
end;

function LoadGameDirectory(const Root: string): string;
begin
  Result := '';
  if FileExists(NativePreference(Root)) then Result := ReadFirstLine(NativePreference(Root));
  if not (HasGameFile(Result, 'bf1.exe') or HasGameFile(Result, 'BF1OFFLINE.exe')) then
    Result := FindInstalledGame;
end;

function HasGameFile(const Dir, Name: string): Boolean;
begin
  Result := (Dir <> '') and FileExists(IncludeTrailingPathDelimiter(Dir) + Name);
end;

procedure RememberGameDirectory(const Root, Dir: string);
var Lines: TStringList; Temp: string; Id: TGUID;
begin
  if not (HasGameFile(Dir,'bf1.exe') or HasGameFile(Dir,'BF1OFFLINE.exe')) then
    raise Exception.Create('请选择包含 bf1.exe 或 BF1OFFLINE.exe 的游戏目录。');
  CreateGUID(Id);
  Temp := NativePreference(Root) + GUIDToString(Id) + '.tmp';
  Lines := TStringList.Create;
  try
    Lines.Add(ExpandFileName(Dir));
    Lines.SaveToFile(Temp);
    if not MoveFileExW(PWideChar(UTF8Decode(Temp)), PWideChar(UTF8Decode(NativePreference(Root))),
      MOVEFILE_REPLACE_EXISTING) then RaiseLastOSError;
  finally Lines.Free; SysUtils.DeleteFile(Temp) end;
end;

function QueryFullProcessImageNameW(Proc: THandle; Flags: DWORD; Name: PWideChar;
  var Size: DWORD): BOOL; stdcall; external 'kernel32' name 'QueryFullProcessImageNameW';

function GameRunning(const Exe: UnicodeString): Boolean;
var Snapshot, Proc: THandle; Entry: TProcessEntry32W; Buf: UnicodeString; Size: DWORD;
begin
  Result := False;
  Snapshot := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Snapshot = INVALID_HANDLE_VALUE then RaiseLastOSError;
  try
    Entry.dwSize := SizeOf(Entry);
    if not Process32FirstW(Snapshot,Entry) then RaiseLastOSError;
    repeat
      if UnicodeCompareText(UnicodeString(PWideChar(@Entry.szExeFile[0])), 'BF1OFFLINE.exe') <> 0 then Continue;
      Proc := OpenProcess($1000,False,Entry.th32ProcessID); // PROCESS_QUERY_LIMITED_INFORMATION
      if Proc = 0 then Continue;
      try
        Size := 32768;
        SetLength(Buf,Size);
        if QueryFullProcessImageNameW(Proc,0,PWideChar(Buf),Size) then begin
          SetLength(Buf,Size);
          if UnicodeCompareText(Exe,Buf) = 0 then Exit(True);
        end;
      finally CloseHandle(Proc) end;
    until not Process32NextW(Snapshot,Entry);
  finally CloseHandle(Snapshot) end;
end;

procedure StartGame(const Dir: string);
var Game: TProcess; Exe: string; Guard: THandle;
begin
  if not HasGameFile(Dir,'BF1OFFLINE.exe') then raise Exception.Create('游戏目录缺少 BF1OFFLINE.exe。');
  Exe := ExpandFileName(IncludeTrailingPathDelimiter(Dir) + 'BF1OFFLINE.exe');
  Guard := CreateMutexW(nil,False,'Local\BF1Native.StartGame');
  if Guard = 0 then RaiseLastOSError;
  try
    case WaitForSingleObject(Guard,0) of
      WAIT_FAILED: RaiseLastOSError;
      WAIT_TIMEOUT: raise Exception.Create('正在处理另一次启动请求。');
    end;
    try
      if GameRunning(UTF8Decode(Exe)) then raise Exception.Create('该目录的离线游戏已在运行。');
      Game := TProcess.Create(nil);
      try
        Game.Executable := Exe;
        Game.CurrentDirectory := ExtractFileDir(Exe);
        Game.InheritHandles := False;
        Game.Execute;
      finally Game.Free end;
    finally ReleaseMutex(Guard) end;
  finally CloseHandle(Guard) end;
end;

procedure ReadNames(const Root: string; Names: TStrings);
begin
  Names.LoadFromFile(Root + '/assets/names.txt');
end;

function ReadPresets(const Root: string): TPresetList;
var Stream: TFileStream; Data: TJSONData; Entry: TJSONObject; I: Integer;
begin
  Result := nil;
  Stream := TFileStream.Create(Root + '/assets/presets.json',fmOpenRead or fmShareDenyWrite);
  try Data := GetJSON(Stream) finally Stream.Free end;
  try
    if not (Data is TJSONArray) then raise Exception.Create('预设目录格式错误。');
    SetLength(Result,Data.Count);
    for I := 0 to Data.Count-1 do begin
      Entry := TJSONArray(Data).Objects[I];
      Result[I].Title := Entry.Get('name','');
      Result[I].Description := Entry.Get('description','');
    end;
  finally Data.Free end;
end;
end.
