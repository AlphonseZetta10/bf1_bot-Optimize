program TestGameplaySettings;
{$mode objfpc}{$H+}{$codepage utf8}
uses Classes, SysUtils, fpjson, GameSettings, SettingsDocuments, LocalFiles;
var Fields:TJSONArray; S:TJSONObject; Docs:TSettingsFiles; Dir,V:string; Id:TGUID;
  P,Backup:RawByteString; I:Integer; Blocked,HasPassword:Boolean;
  Email,Nickname:string; History:TStringList;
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
    P:='[EA]'+#13#10+'EA_email=first@example.invalid'+#13#10+'EA_password=one#two;three'+#13#10+
       '[Player]'+#13#10+'Name=first'+#13#10+'UnlockAll=1'+#13#10+P;
    WriteBytesAtomic(Dir+'/config.txt',WideLE(P));
    Docs.ReadAccount(Email,Nickname,HasPassword);
    if (Email<>'first@example.invalid') or (Nickname<>'first') or not HasPassword then Halt(6);
    Blocked:=False;
    try Docs.SaveAccount(Email,'x'+#10+'Count=10',Nickname) except on E:Exception do Blocked:=True end;
    if not Blocked or not SameBytes(ReadBytes(Dir+'/config.txt'),WideLE(P)) then Halt(7);
    Docs.SaveAccount('second@example.invalid','changed;#=x','second');
    P:=StringReplace(P,'first','second',[rfReplaceAll]);
    P:=StringReplace(P,'one#two;three','changed;#=x',[]);
    if not SameBytes(ReadBytes(Dir+'/config.txt'),WideLE(P)) then Halt(8);
    Docs.ReadAccount(Email,Nickname,HasPassword);
    WriteBytesAtomic(Dir+'/config.txt',WideLE(P+'; external'));
    Blocked:=False;
    try Docs.SaveAccount(Email,'','conflict') except on E:Exception do Blocked:=True end;
    if not Blocked or not SameBytes(ReadBytes(Dir+'/config.txt'),WideLE(P+'; external')) then Halt(9);
    Docs.Free;
    Docs:=TSettingsFiles.Create(Dir);
    P:=P+'; external';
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
    History:=TStringList.Create;
    try
      ListBackups(Dir,History);
      if History.Count<>1 then Halt(10);
      Backup:=ReadSettingsText(Dir+'/config.txt.'+History[0]+'.bak');
      if (Pos('second',Backup)>0) or (Pos('changed',Backup)>0) or
         (Pos('UnlockAll=1',Backup)=0) or (Pos('AimErrorPercent = 75',Backup)=0) then Halt(11);
    finally History.Free end;
    Docs.Text(sfTweaks);
    WriteBytesAtomic(Dir+'/bf1bot_tweaks.ini','external change');
    Blocked:=False; try Docs.Commit except on E:Exception do Blocked:=True end;
    if not Blocked then Halt(5);
  finally
    Fields.Free; Docs.Free;
    DeleteFile(Dir+'/bf1.exe'); DeleteFile(Dir+'/config.txt');
    DeleteFile(Dir+'/bf1bot_tweaks.ini'); RemoveDir(Dir);
  end;
  Writeln('PASS: gameplay validation, equipment IDs, UTF-16 round trip, concurrent edit, account and backup privacy');
end.
