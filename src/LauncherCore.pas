unit LauncherCore;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils, Process;
function ReadVersion(const Root: string): string;
function FindProjectRoot(const ExplicitRoot: string): string;
function LoadGameDirectory(const Root: string): string;
procedure RememberGameDirectory(const Root, Dir: string);
function HasGameFile(const Dir, Name: string): Boolean;
procedure StartGame(const Dir: string);
implementation
uses Windows, GameGuard, LazUTF8, GameInstallation, InstallationReport;

function IsRoot(const Dir: string): Boolean;
begin
  Result := (Dir <> '') and FileExists(Dir + '/VERSION') and
    FileExists(Dir + '/assets/settings.json');
end;

function FindProjectRoot(const ExplicitRoot: string): string;
var Dir, Parent: string; I: Integer;
begin
  if ExplicitRoot <> '' then begin
    Result := ExpandFileName(ExplicitRoot);
    if not IsRoot(Result) then raise Exception.Create('请指定包含 VERSION 和 assets/settings.json 的启动器目录。');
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
  raise Exception.Create('找不到启动器文件。请完整解压发行包，或用 --root 指定启动器目录。');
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

procedure StartGame(const Dir: string);
var Game: TProcess; Exe, Issue: string; Guard: THandle;
begin
  if not HasGameFile(Dir,'BF1OFFLINE.exe') then raise Exception.Create('游戏目录缺少 BF1OFFLINE.exe。');
  Exe := ExpandFileName(IncludeTrailingPathDelimiter(Dir) + 'BF1OFFLINE.exe');
  Guard := AcquireGameLock(Dir);
  try
    if GameRunning(UTF8Decode(Exe)) then raise Exception.Create('离线游戏已在运行，请勿重复启动。');
    Issue := InspectInstallation(Dir).Issue;
    if Issue <> '' then raise Exception.Create(Issue);
    Game := TProcess.Create(nil);
    try
      Game.Executable := Exe;
      Game.CurrentDirectory := ExtractFileDir(Exe);
      Game.InheritHandles := False;
      Game.Execute;
    finally Game.Free end;
  finally ReleaseGameLock(Guard) end;
end;

end.
