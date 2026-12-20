unit LauncherCore;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils, Process;
type TLaunchMode = (lmPlay, lmServer, lmJoin);
const DefaultServerPort = '25200';
function ServerAddress(const Input: string): string;
function ReadVersion(const Root: string): string;
function FindProjectRoot(const ExplicitRoot: string): string;
function LoadGameDirectory(const Root: string): string;
procedure RememberGameDirectory(const Root, Dir: string);
function HasGameFile(const Dir, Name: string): Boolean;
procedure StartGame(const Dir: string; Mode: TLaunchMode = lmPlay; const Address: string = '');
implementation
uses Windows, GameGuard, LazUTF8, GameInstallation, InstallationReport, LocalFiles;

function IsRoot(const Dir: string): Boolean;
begin
  Result := (Dir <> '') and FileExists(Dir + '/VERSION') and
    FileExists(Dir + '/LICENSE');
end;

function FindProjectRoot(const ExplicitRoot: string): string;
var Dir, Parent: string; I: Integer;
begin
  if ExplicitRoot <> '' then begin
    Result := ExpandFileName(ExplicitRoot);
    if not IsRoot(Result) then raise Exception.Create('请指定包含 VERSION 和 LICENSE 的启动器目录。');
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
  if not (HasGameFile(Result, 'bf1.exe') or HasGameFile(Result, OfflineExe)) then
    Result := FindInstalledGame;
end;

function HasGameFile(const Dir, Name: string): Boolean;
begin
  Result := (Dir <> '') and FileExists(IncludeTrailingPathDelimiter(Dir) + Name);
end;

procedure RememberGameDirectory(const Root, Dir: string);
var Lines: TStringList; Temp: string; Id: TGUID;
begin
  if not (HasGameFile(Dir,'bf1.exe') or HasGameFile(Dir,OfflineExe)) then
    raise Exception.Create('请选择包含 bf1.exe 或 '+OfflineExe+' 的游戏目录。');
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

function ServerAddress(const Input: string): string;
var Host,Port:string; Octets:TStringArray; P,I:Integer;
  function DecimalInRange(const S:string; MaxDigits,Limit:Integer):Boolean;
  var C:Char;
  begin
    Result:=False;
    if (S='') or (Length(S)>MaxDigits) or ((Length(S)>1) and (S[1]='0')) then Exit;
    for C in S do if not (C in ['0'..'9']) then Exit;
    Result:=StrToInt(S)<=Limit;
  end;
begin
  Host:=Trim(Input);
  Port:=DefaultServerPort;
  P:=Pos(':',Host);
  if P>0 then begin
    Port:=Copy(Host,P+1,MaxInt);
    SetLength(Host,P-1);
    if not DecimalInRange(Port,5,65535) or (Port='0') then
      raise EConvertError.Create('服务器端口须为 1–65535 的整数。');
  end;
  if SameText(Host,'localhost') then Host:='127.0.0.1';
  Octets:=Host.Split('.');
  if Length(Octets)<>4 then
    raise EConvertError.Create('请输入 IPv4 地址，可附加端口，例如 127.0.0.1:25200。');
  for I:=0 to 3 do
    if not DecimalInRange(Octets[I],3,255) then
      raise EConvertError.Create('IPv4 地址无效，请检查每一段数字。');
  Result:=Host+':'+Port;
end;

procedure StartGame(const Dir: string; Mode: TLaunchMode; const Address: string);
var Game: TProcess; Exe, Issue: string; Guard: THandle;
    Roles:TGameRoles;
begin
  if not HasGameFile(Dir,OfflineExe) then raise Exception.Create('游戏目录缺少 '+OfflineExe+'。');
  Exe := ExpandFileName(IncludeTrailingPathDelimiter(Dir) + OfflineExe);
  Guard := AcquireGameLock(Dir);
  try
    Roles:=RunningRoles(UTF8Decode(Exe));
    if grUnknown in Roles then
      raise Exception.Create('无法识别已有游戏进程，请检查权限后重试。');
    if (Mode<>lmServer) and (grClient in Roles) then
      raise Exception.Create('游戏客户端已在运行，请先退出客户端。');
    if (Mode=lmServer) and (grServer in Roles) then
      raise Exception.Create('此目录的服务器已在运行，请勿重复开服。');
    if (Mode=lmPlay) and (grServer in Roles) then
      raise Exception.Create('此目录的服务器已在运行，请在「服务器」页点击「连接服务器」。');
    Issue := InspectInstallation(Dir).Issue;
    if Issue <> '' then raise Exception.Create(Issue);
    Game := TProcess.Create(nil);
    try
      Game.Executable := Exe;
      Game.CurrentDirectory := ExtractFileDir(Exe);
      Game.InheritHandles := False;
      case Mode of
        lmServer: Game.Parameters.Add('-server');
        lmJoin: begin
          Game.Parameters.Add('-Client.ServerIp');
          Game.Parameters.Add(ServerAddress(Address));
        end;
      end;
      Game.Execute;
    finally Game.Free end;
  finally ReleaseGameLock(Guard) end;
end;

end.
