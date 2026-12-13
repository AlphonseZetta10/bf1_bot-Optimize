program TestFrostyPacks;
{$mode objfpc}{$H+}{$codepage utf8}
uses SysUtils, Classes, Windows, FrostyPacks, FrostyLayout, LocalFiles;
const AI='BF1 Bot Elite Deployment'; Player='BF1 Player Elite Menu';
var Root,Game,Pack,Ini,Manifest,ScoreFile:string; Head:LongInt; IsDefault:Boolean;
procedure Check(OK:Boolean; const Msg:string);
begin if not OK then raise Exception.Create(Msg) end;
function Layout(Value:LongInt):RawByteString;
begin
  Result:=#$82#11#8'head'#0#0#0#0#0#0;
  Move(Value,Result[9],4);
end;
function ModEntry(const Name,Category,Version:string):string;
begin Result:='{"Name":"'+Name+'","Category":"'+Category+'","Version":"'+Version+'"}' end;
procedure Reject(const Profile:string);
begin
  try FrostyDataPath(Game,Profile) except on E:Exception do Exit end;
  raise Exception.Create('Unexpected success for '+Profile);
end;
procedure CheckRejectedScore(Value:Integer);
begin
  try SaveConquestTarget(Value) except on E:Exception do Exit end;
  raise Exception.CreateFmt('Invalid score accepted: %d',[Value]);
end;
begin
  Root:=GetTempDir(False)+'frosty-profiles'; Game:=Root+'/game';
  Pack:=Game+'/ModData/BF1Bot-Elite-AI';
  ForceDirectories(Game+'/Patch'); ForceDirectories(Pack+'/Patch'); ForceDirectories(Pack+'/Data');
  WriteBytesAtomic(Game+'/Patch/layout.toc',Layout(123));
  Check(PatchHead(Game+'/Patch/layout.toc',Head) and (Head=123),'game head');
  WriteBytesAtomic(Pack+'/Patch/layout.toc',Layout(123));
  Ini:=Game+'/bf1bot_tweaks.ini'; Manifest:=Pack+'/Patch/mods.json';
  WriteBytesAtomic(Ini,'[elite_kits]'#10'enabled=0x1'#10'classes=Runner');
  WriteBytesAtomic(Manifest,'['+ModEntry(AI,'Gameplay','1.1')+']');
  Check(SameText(FrostyDataPath(Game,AutoPack),ExpandFileName(Pack)),'auto AI');
  WriteBytesAtomic(Pack+'/Patch/layout.toc',Layout(124)); Reject(AutoPack);
  WriteBytesAtomic(Pack+'/Patch/layout.toc',Layout(123));
  WriteBytesAtomic(Manifest,'['+ModEntry(Player,'Gameplay','1.2')+']'); Reject(AutoPack);
  WriteBytesAtomic(Ini,'[elite_kits]'#10'enabled=2'); Check(FrostyDataPath(Game,AutoPack)='','disabled');
  WriteBytesAtomic(Ini,'[elite_kits]'#10'enabled=1'#10'classes=unknown'); Check(FrostyDataPath(Game,AutoPack)='','unknown kit');
  WriteBytesAtomic(Ini,'[elite_kits]'#10'enabled=1'#10'player_enabled=1');
  WriteBytesAtomic(Manifest,'['+ModEntry(AI,'Gameplay','1.2')+','+ModEntry(Player,'Gameplay','1.3')+']'); Reject(AutoPack);
  WriteBytesAtomic(Manifest,'['+ModEntry(AI,'Gameplay','1.2')+','+ModEntry(Player,'Gameplay','1.2.0')+']');
  Check(FrostyDataPath(Game,AutoPack)<>'','paired releases');
  Pack:=Game+'/ModData/BF1Bot-Elite-AI-PostSpawn';
  ForceDirectories(Pack+'/Patch'); ForceDirectories(Pack+'/Data');
  WriteBytesAtomic(Pack+'/Patch/layout.toc',Layout(123)); Manifest:=Pack+'/Patch/mods.json';
  WriteBytesAtomic(Manifest,'['+ModEntry(AI,'BF1BOT Elite Resources','0.4.0-beta.0')+']'); Reject(ExtractFileName(Pack));
  WriteBytesAtomic(Manifest,'['+ModEntry(AI,'BF1BOT Elite Resources','0.4.0-beta.01')+']'); Reject(ExtractFileName(Pack));
  WriteBytesAtomic(Manifest,'['+ModEntry(AI,'BF1BOT Elite Resources','0.4.0-beta.1')+']');
  Check(FrostyDataPath(Game,ExtractFileName(Pack))<>'','PostSpawn release');
  Check(RememberedPack(Root,Game)=AutoPack,'default preference');
  RememberPack(Root,Game,''); Check(RememberedPack(Root,Game)='','remember vanilla');
  Check(RememberedPack(Root,Root)=AutoPack,'directory changed');
  if not SetEnvironmentVariableW('LOCALAPPDATA',PWideChar(UTF8Decode(Root))) then RaiseLastOSError;
  ScoreFile:=Root+'/BF1BotPatch/conquest-target.txt';
  Check((ReadConquestTarget(IsDefault)=1000) and IsDefault and not FileExists(ScoreFile),'default score without writes');
  SaveConquestTarget(1000);
  Check((ReadConquestTarget(IsDefault)=1000) and not IsDefault,'explicit default score');
  SaveConquestTarget(1); Check(ConquestTarget=1,'minimum score');
  SaveConquestTarget(100000); Check(ConquestTarget=100000,'maximum score');
  CheckRejectedScore(0); CheckRejectedScore(100001);
  Check(ConquestTarget=100000,'invalid score does not overwrite saved score');
  SaveConquestTarget(2500);
  Check((ConquestTarget=2500) and (Trim(ReadBytes(ScoreFile))='2500'),'export score');
  WriteLn('PASS Frosty auto selection, layouts, resource versions, preferences and conquest target');
end.
