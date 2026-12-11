program TestGameplaySettings;
{$mode objfpc}{$H+}{$codepage utf8}
uses Classes, SysUtils, fpjson, GameSettings, SettingsDocuments, LocalFiles;
var Fields:TJSONArray; S:TJSONObject; Docs:TSettingsFiles; Dir,V:string; Id:TGUID;
  P:RawByteString; I:Integer; Blocked:Boolean;
function WideLE(const S:RawByteString):RawByteString;
var I:Integer;
begin Result:=#$ff#$fe; for I:=1 to Length(S) do Result:=Result+S[I]+#0 end;
begin
  CreateGUID(Id); Dir:=GetTempDir+GUIDToString(Id); CreateDir(Dir);
  Fields:=LoadJSON('assets/settings.json') as TJSONArray;
  Docs:=TSettingsFiles.Create(Dir);
  try
    WriteBytesAtomic(Dir+'/bf1.exe','');
    P:='[Account]'+#13#10+'opaque=keep'+#13#10+'[Bots]'+#13#10+'AimErrorPercent = 75 ; abc'+#13#10;
    WriteBytesAtomic(Dir+'/config.txt',WideLE(P));
    for I:=0 to Fields.Count-1 do begin
      S:=Fields.Objects[I];
      if S.Strings['key']='AimErrorPercent' then begin
        if not ReadSetting(Docs,S,V) or (V<>'75') then Halt(1);
        ApplySetting(Docs,S,'150');
        Blocked:=False; try ApplySetting(Docs,S,'401') except on E:Exception do Blocked:=True end;
        if not Blocked then Halt(2);
      end;
      if S.Strings['key']='banned_weapons' then ApplySetting(Docs,S,'U_M1911,U_M1911');
    end;
    ValidateClasses(Docs); Docs.Commit;
    if not SameBytes(ReadBytes(Dir+'/config.txt'),WideLE(StringReplace(P,'75','150',[]))) then Halt(3);
    if Pos('banned_weapons=U_M1911'+#13#10,ReadBytes(Dir+'/bf1bot_tweaks.ini'))=0 then Halt(4);
    Docs.Text(sfTweaks);
    WriteBytesAtomic(Dir+'/bf1bot_tweaks.ini','external change');
    Blocked:=False; try Docs.Commit except on E:Exception do Blocked:=True end;
    if not Blocked then Halt(5);
  finally
    Fields.Free; Docs.Free;
    DeleteFile(Dir+'/bf1.exe'); DeleteFile(Dir+'/config.txt');
    DeleteFile(Dir+'/bf1bot_tweaks.ini'); RemoveDir(Dir);
  end;
  Writeln('PASS: gameplay validation, equipment IDs, UTF-16 round trip, concurrent edit');
end.
