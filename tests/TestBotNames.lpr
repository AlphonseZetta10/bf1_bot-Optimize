program TestBotNames;
{$mode objfpc}{$H+}{$codepage utf8}
uses Classes, SysUtils, LazUTF8, LocalFiles, BotNames;
var L: TStringList; Dir: string; Id: TGUID; Rejected: Boolean;
begin
  CreateGUID(Id);
  Dir := GetTempDir + GUIDToString(Id);
  CreateDir(Dir);
  L := TStringList.Create;
  try
    WriteBytesAtomic(Dir+'/bf1.exe','');
    WriteBytesAtomic(Dir+'/list.txt',#$EF#$BB#$BF+' Alpha '+#10+'alpha'+#10+'Bravo');
    ImportNames(Dir+'/list.txt',L);
    if L.Count<>2 then Halt(1);
    SaveNames(Dir,L);
    if ReadBytes(Dir+'/bf1bot_names.txt')<>'Alpha'+#10+'Bravo'+#10 then Halt(2);
    WriteBytesAtomic(Dir+'/list.txt','alpha'+#0+'private');
    Rejected:=False;
    try ImportNames(Dir+'/list.txt',L) except on E:Exception do Rejected:=True end;
    if not Rejected then Halt(5);
    L.Add(StringOfChar('a',24));
    Rejected := False;
    try SaveNames(Dir,L) except on E: Exception do Rejected := True end;
    if not Rejected then Halt(3);
    if ReadBytes(Dir+'/bf1bot_names.txt')<>'Alpha'+#10+'Bravo'+#10 then Halt(4);
  finally
    L.Free;
    DeleteFile(Dir+'/list.txt'); DeleteFile(Dir+'/bf1.exe');
    DeleteFile(Dir+'/bf1bot_names.txt'); RemoveDir(Dir);
  end;
  WriteLn('PASS: import, deduplicate, save and reject invalid callsigns');
end.
