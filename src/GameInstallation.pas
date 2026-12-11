unit GameInstallation;
{$mode objfpc}{$H+}{$codepage utf8}
interface

function FindInstalledGame: string;
function FindSteamGame(const SteamRoot: string): string;

implementation

uses Windows, Classes, SysUtils, RegExpr;

const
  // RRF_RT_REG_SZ and RRF_RT_REG_EXPAND_SZ. Windows expands the latter.
  StringTypes = $00000006;
  View64 = $00010000;
  View32 = $00020000;

function RegGetValueW(Key: HKEY; Subkey, Value: PWideChar; Flags: DWORD;
  ValueType: PDWORD; Data: Pointer; Size: PDWORD): Longint; stdcall;
  external 'advapi32' name 'RegGetValueW';

function RegistryPath(Hive: HKEY; View: DWORD; const Key, Name: UnicodeString): string;
var
  Size: DWORD;
  Value: UnicodeString;
begin
  Result := '';
  Size := 0;
  if RegGetValueW(Hive, PWideChar(Key), PWideChar(Name), View or StringTypes,
      nil, nil, @Size) <> ERROR_SUCCESS then Exit;
  if (Size < 2) or (Size > 65536) then Exit;
  SetLength(Value, Size div SizeOf(WideChar));
  if RegGetValueW(Hive, PWideChar(Key), PWideChar(Name), View or StringTypes,
      nil, PWideChar(Value), @Size) = ERROR_SUCCESS then
    Result := Trim(UTF8Encode(UnicodeString(PWideChar(Value)))).DeQuotedString('"');
end;

function AbsoluteDirectory(const Path: string): Boolean;
begin
  Result := ((Length(Path) >= 3) and (Path[2] = ':') and (Path[3] in ['\', '/']))
    or (Copy(Path, 1, 2) = '\\');
end;

function OriginalGame(const Path: string): string;
var Dir: string;
begin
  Result := '';
  if not AbsoluteDirectory(Path) then Exit;
  Dir := ExpandFileName(Path);
  if FileExists(IncludeTrailingPathDelimiter(Dir) + 'bf1.exe') then
    Result := ExcludeTrailingPathDelimiter(Dir);
end;

function SteamLibraryGame(const LibraryRoot: string): string;
begin
  Result := OriginalGame(IncludeTrailingPathDelimiter(LibraryRoot) +
    'steamapps\common\Battlefield 1');
end;

function FindSteamGame(const SteamRoot: string): string;
var
  Stream: TFileStream;
  Contents, LibraryPath: string;
  Paths: TRegExpr;
begin
  Result := '';
  if not AbsoluteDirectory(SteamRoot) then Exit;
  Result := SteamLibraryGame(SteamRoot);
  if Result <> '' then Exit;
  try
    Stream := TFileStream.Create(IncludeTrailingPathDelimiter(SteamRoot) +
      'steamapps\libraryfolders.vdf', fmOpenRead or fmShareDenyNone);
    try
      if (Stream.Size = 0) or (Stream.Size > 4 * 1024 * 1024) then Exit;
      SetLength(Contents, Stream.Size);
      Stream.ReadBuffer(Contents[1], Length(Contents));
    finally
      Stream.Free;
    end;
  except
    on E: EStreamError do Exit;
  end;
  Paths := TRegExpr.Create;
  try
    // Current Steam libraries use "path". Older lists use a numeric key.
    Paths.Expression := '"(?:path|[0-9]+)"\s+"([^"\r\n]+)"';
    if Paths.Exec(Contents) then repeat
      LibraryPath := StringReplace(Paths.Match[1], '\\', '\', [rfReplaceAll]);
      if AbsoluteDirectory(LibraryPath) then begin
        Result := SteamLibraryGame(LibraryPath);
        if Result <> '' then Exit;
      end;
    until not Paths.ExecNext;
  finally
    Paths.Free;
  end;
end;

function FindInstalledGame: string;
const
  Vendors: array[0..2] of string = ('EA Games', 'Origin Games', 'Electronic Arts');
  Names: array[0..2] of string = ('Install Dir', 'InstallDir', 'InstallLocation');
  Hives: array[0..1] of HKEY = (HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE);
  Views: array[0..1] of DWORD = (View64, View32);
var
  Hive: HKEY;
  View: DWORD;
  Vendor, Name, SteamRoot: string;
begin
  for Hive in Hives do
    for View in Views do
      for Vendor in Vendors do
        for Name in Names do begin
          Result := OriginalGame(RegistryPath(Hive, View,
            'SOFTWARE\' + UnicodeString(Vendor) + '\Battlefield 1', UnicodeString(Name)));
          if Result <> '' then Exit;
        end;
  for Hive in Hives do
    for View in Views do begin
      Result := OriginalGame(RegistryPath(Hive, View,
        'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Steam App 1238840', 'InstallLocation'));
      if Result <> '' then Exit;
      if Hive = HKEY_CURRENT_USER then Name := 'SteamPath' else Name := 'InstallPath';
      SteamRoot := RegistryPath(Hive, View, 'SOFTWARE\Valve\Steam', UnicodeString(Name));
      Result := FindSteamGame(SteamRoot);
      if Result <> '' then Exit;
    end;
end;

end.
