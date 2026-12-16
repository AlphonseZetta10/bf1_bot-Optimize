program TestSteamInstallation;
{$mode objfpc}{$H+}{$codepage utf8}

uses SysUtils, Classes, GameInstallation;

procedure WriteFixture(const Name, Contents: string);
var Stream: TFileStream;
begin
  ForceDirectories(ExtractFileDir(Name));
  Stream := TFileStream.Create(Name, fmCreate);
  try
    if Contents <> '' then Stream.WriteBuffer(Contents[1], Length(Contents));
  finally
    Stream.Free;
  end;
end;

procedure Check(const Actual, Expected: string);
begin
  if Actual <> Expected then
    raise Exception.CreateFmt('Expected "%s", got "%s"', [Expected, Actual]);
end;

var SteamRoot, LibraryRoot, Entry, Game, DefaultGame, Manifest: string;
begin
  // Match the Windows UTF-8 filesystem settings used by Lazarus.
  SetMultiByteConversionCodePage(CP_UTF8);
  SetMultiByteRTLFileSystemCodePage(CP_UTF8);
  SteamRoot := ExpandFileName('test-steam');
  LibraryRoot := ExpandFileName(UTF8String('游戏 library'));
  Entry := StringReplace(LibraryRoot, '\', '\\', [rfReplaceAll]);
  Game := LibraryRoot + '\steamapps\common\Battlefield 1';
  DefaultGame := SteamRoot + '\steamapps\common\Battlefield 1';
  Manifest := SteamRoot + '\steamapps\libraryfolders.vdf';
  Check(FindSteamGame(SteamRoot), '');
  WriteFixture(Manifest, '"libraryfolders" { "1" { "path" "' + Entry + '" } }');
  WriteFixture(Game + '\bf1_no_drm.exe', '');
  Check(FindSteamGame(SteamRoot), '');
  WriteFixture(Game + '\bf1.exe', '');
  Check(FindSteamGame(SteamRoot), Game);
  WriteFixture(Manifest, '"LibraryFolders" { "1" "' + Entry + '" }');
  Check(FindSteamGame(SteamRoot), Game);
  WriteFixture(DefaultGame + '\bf1.exe', '');
  Check(FindSteamGame(SteamRoot), DefaultGame);
end.
