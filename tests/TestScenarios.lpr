program TestScenarios;
{$mode objfpc}{$H+}{$codepage utf8}
uses Classes,SysUtils,fpjson,GameSettings,SettingsDocuments,ScenarioStore,LocalFiles,BehaviorRules;
var List:TPresetList; P:TPresetInfo; Dir,Path:string; Id:TGUID; Docs:TSettingsFiles;
  Model,Normalized,Reloaded:TJSONObject; S:TJSONArray; Before,V:RawByteString; I:Integer; History:TStringList;
procedure CopyAsset(const Name:string);
begin WriteBytesAtomic(Dir+'/assets/'+Name,ReadBytes('assets/'+Name)) end;
begin
  CreateGUID(Id); Dir:=GetTempDir+GUIDToString(Id); ForceDirectories(Dir+'/assets/profiles');
  CopyAsset('presets.json'); CopyAsset('settings.json'); CopyAsset('behavior.json');
  List:=ReadPresets(Dir);
  if Length(List)<>6 then Halt(1);
  for P in List do CopyAsset('profiles/'+P.Id+'.txt');
  WriteBytesAtomic(Dir+'/bf1.exe','');
  Before:='[Private]'+#10+'opaque=keep'+#10+'[Bots]'+#10+'AimErrorPercent=77'+#10;
  WriteBytesAtomic(Dir+'/config.txt',Before);
  ForceDirectories(Dir+'/.bf1bot_gui_backups/20240101_170000');
  WriteBytesAtomic(Dir+'/.bf1bot_gui_backups/20240101_170000/manifest.json','{"files":["config.txt"],"absent":[],"config_bak":true}');
  WriteBytesAtomic(Dir+'/config.txt.20240101_170000.bak','[Bots]'+#10+'AimErrorPercent=65'+#10+'[Private]'+#10+'opaque=never_copy');
  S:=LoadJSON(Dir+'/assets/settings.json') as TJSONArray;
  Docs:=TSettingsFiles.Create(Dir);
  try
    Model:=LoadJSON(Dir+'/assets/behavior.json') as TJSONObject;
    try
      for P in List do begin
        Normalized:=NormalizeBehavior(Model,Model.Objects['builtins'].Objects[P.Id]);
        try
          if RuleDiff(CompileBehavior(Model,Normalized),ReadBytes(Dir+'/assets/profiles/'+P.Id+'.txt'))<>'' then
            raise Exception.Create('预设规则不匹配 '+P.Id);
        finally Normalized.Free end;
      end;
      Normalized:=NormalizeBehavior(Model,Model.Objects['builtins'].Objects['v34_default']);
      try
        Normalized.Objects['modules'].Objects['dynamic_deploy'].Floats['crowding_weight']:=3.25;
        StageBehavior(Model,Normalized,Docs);
        Docs.SetText(sfTweaks,'[fixed_weapons]'+#10+'use_frequency_pct=72'+#10);
        Reloaded:=ReadBehavior(Dir,Model,Docs);
        try if Reloaded.Objects['modules'].Objects['fixed_weapons'].Integers['use_frequency_pct']<>72 then Halt(17)
        finally Reloaded.Free end;
        Before:=Docs.Text(sfTable);
        Delete(Before,1,Pos(#10,Before));
        Delete(Before,1,Pos(#10,Before));
        Docs.SetText(sfTable,Before);
        Reloaded:=ReadBehavior(Dir,Model,Docs);
        try if Reloaded.Objects['modules'].Objects['dynamic_deploy'].Floats['crowding_weight']<>3.25 then Halt(10)
        finally Reloaded.Free end;
      finally Normalized.Free end;
    finally Model.Free end;
    Before:=ReadBytes(Dir+'/config.txt');
    for P in List do begin
      LoadScenario(Dir,P,S,Docs);
      if (P.Id='v34_default') and not SameBytes(Before,ReadBytes(Dir+'/config.txt')) then Halt(2);
      Docs.Commit;
      if not SameBytes(ReadBytes(Dir+'/bf1bot_patches.txt'),ReadBytes(Dir+'/assets/profiles/'+P.Id+'.txt')) then Halt(3);
      if P.Id='training_range' then begin
        if not FindValue(Docs.Text(sfTweaks),'rules','player_damage_taken_percent',V) or (V<>'25') then Halt(4);
        Docs.SetText(sfNames,'Alpha'+#10+'Beta'+#10);
        SavePersonalDraft(Dir,'训练快照',S,Docs);
      end;
    end;
    if not FindValue(Docs.Text(sfGame),'Bots','AimErrorPercent',V) or (V<>'65') then Halt(5);
    if Pos('never_copy',Docs.Text(sfOriginal))>0 then Halt(8);
    List:=ReadPresets(Dir);
    if Length(List)<>7 then Halt(6);
    WriteBytesAtomic(Dir+'/bf1bot_names.txt','Other'+#10);
    P:=List[6]; LoadScenario(Dir,P,S,Docs); Docs.Commit;
    if not FindValue(Docs.Text(sfTweaks),'rules','player_damage_taken_percent',V) or (V<>'25') then Halt(7);
    if ReadBytes(Dir+'/bf1bot_names.txt')<>'Alpha'+#10+'Beta'+#10 then Halt(9);
    ExportLegacyPreset(Dir,Dir+'/legacy.json',P);
    DeletePersonal(Dir,P);
    ImportLegacyPreset(Dir,Dir+'/legacy.json');
    List:=ReadPresets(Dir); P:=List[6]; LoadScenario(Dir,P,S,Docs);
    if Docs.Text(sfNames)<>'Alpha'+#10+'Beta'+#10 then Halt(11);
    if not FindValue(Docs.Text(sfTweaks),'rules','player_damage_taken_percent',V) or (V<>'25') then Halt(12);
    DeletePersonal(Dir,P);
    DeleteFile(Dir+'/legacy.json');
    History:=TStringList.Create;
    try
      Docs.SetText(sfTweaks,'before revert');
      Docs.SetText(sfGame,'discarded');
      Before:=ReadBytes(Dir+'/config.txt');
      Before:=Before+#10+'; external change';
      WriteBytesAtomic(Dir+'/config.txt',Before);
      Docs.Commit(False);
      if ReadBytes(Dir+'/config.txt')<>Before then Halt(13);
      ListBackups(Dir,History);
      if History.Count<2 then Halt(14);
      RestoreBackup(Dir,Dir,History[0]);
      if ReadBytes(Dir+'/bf1bot_tweaks.ini')='before revert' then Halt(15);
      RestoreBackup(Dir,Dir,'20240101_170000');
      if Pos('opaque=keep',ReadBytes(Dir+'/config.txt'))=0 then Halt(16);
      Path:=Dir+'/.bf1bot_gui_backups/20240101_180000';
      ForceDirectories(Path);
      WriteBytesAtomic(Path+'/manifest.json','{"files":["bf1bot_names.txt","dinput8.dll"],"absent":["bf1bot.dll"]}');
      WriteBytesAtomic(Path+'/bf1bot_names.txt',''); DeleteFile(Dir+'/bf1bot_names.txt');
      WriteBytesAtomic(Dir+'/dinput8.dll','keep entry');
      WriteBytesAtomic(Dir+'/bf1bot.dll','keep original');
      WriteBytesAtomic(Path+'/dinput8.dll','must not restore');
      if not RestoreBackup(Dir,Dir,'20240101_180000') then Halt(19);
      if (ReadBytes(Dir+'/dinput8.dll')<>'keep entry') or
         (ReadBytes(Dir+'/bf1bot.dll')<>'keep original') then Halt(20);
      DeleteFile(Dir+'/dinput8.dll'); DeleteFile(Dir+'/bf1bot.dll'); DeleteFile(Path+'/dinput8.dll');
      if not FileExists(Dir+'/bf1bot_names.txt') or (ReadBytes(Dir+'/bf1bot_names.txt')<>'') then Halt(18);
    finally History.Free end;
  finally
    S.Free; Docs.Free;
    DeleteFile(Dir+'/config.txt.20240101_170000.bak');
    DeleteFile(Dir+'/.bf1bot_gui_backups/20240101_170000/manifest.json');
    RemoveDir(Dir+'/.bf1bot_gui_backups/20240101_170000'); RemoveDir(Dir+'/.bf1bot_gui_backups');
    for I:=0 to 5 do DeleteFile(Dir+'/assets/profiles/'+List[I].Id+'.txt');
    for Path in ['assets/behavior.json','assets/settings.json','assets/presets.json','bf1.exe','config.txt',
      'bf1bot_patches.txt','bf1bot_tweaks.ini','bf1bot_spot.ini','bf1bot_names.txt','.bf1bot-original-settings.json'] do
      DeleteFile(Dir+'/'+Path);
    RemoveDir(Dir+'/assets/profiles'); RemoveDir(Dir+'/assets'); RemoveDir(Dir+'/user-presets'); RemoveDir(Dir);
  end;
  Writeln('PASS: six profiles, preview isolation, gameplay restore, personal save/load/delete');
end.
