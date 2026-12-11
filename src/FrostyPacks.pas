unit FrostyPacks;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils;

procedure ListFrostyPacks(const GameDir: string; Names: TStrings);
function FrostyDataPath(const GameDir, Pack: string): string;

implementation
uses fpjson, jsonparser, LocalFiles;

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
    finally FindClose(Entry) end;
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

function FrostyDataPath(const GameDir, Pack: string): string;
const BaseFiles: array[0..1] of string = ('Data/layout.toc', 'Patch/initfs_Win32');
var Names: TStringList; I: Integer; Manifest: TJSONData; RelativeName: string;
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
  try
    Manifest := GetJSON(ReadBytes(Result + '/Patch/mods.json'));
    try
      if Manifest.JSONType <> jtArray then raise Exception.Create('需要模组清单数组');
    finally Manifest.Free end;
  except on E: Exception do
    raise Exception.Create('Frosty 方案的 Patch/mods.json 缺失或无效。请在 Mod Manager 中重新应用方案。');
  end;
end;
end.
