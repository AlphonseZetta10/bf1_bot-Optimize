unit BehaviorRules;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes,SysUtils,fpjson,SettingsDocuments;

function NormalizeBehavior(Model,Config:TJSONObject):TJSONObject;
function CompileBehavior(Model,Config:TJSONObject):string;
function ReadBehavior(const Root:string; Model:TJSONObject; Docs:TSettingsFiles):TJSONObject;
procedure StageBehavior(Model,Config:TJSONObject; Docs:TSettingsFiles);
function RuleDiff(const Before,After:string):string;

implementation
uses Math,GameSettings,LocalFiles,jsonparser;

procedure KnownKeys(Input,Allowed:TJSONObject);
var I:Integer;
begin
  if Input=nil then Exit;
  for I:=0 to Input.Count-1 do
    if Allowed.Find(Input.Names[I])=nil then raise Exception.CreateFmt('未知行为字段 %s',[Input.Names[I]]);
end;

function NormalizeBehavior(Model,Config:TJSONObject):TJSONObject;
var Mods,Ext,OutModules,OutExt,Fields,InModule,OutModule,Source,SourceExt,Spec:TJSONObject;
  I,J:Integer; M,K,V:string; D:TJSONData; FS:TFormatSettings;
begin
  Result:=TJSONObject.Create;
  try
    Mods:=Model.Objects['modules']; Ext:=Model.Objects['extensions'];
    Source:=Config.Get('modules',TJSONObject(nil)); SourceExt:=Config.Get('weapon_extensions',TJSONObject(nil));
    KnownKeys(Source,Mods); KnownKeys(SourceExt,Ext);
    OutModules:=TJSONObject.Create; Result.Add('modules',OutModules);
    OutExt:=TJSONObject.Create; Result.Add('weapon_extensions',OutExt);
    FS:=DefaultFormatSettings; FS.DecimalSeparator:='.';
    for I:=0 to Mods.Count-1 do begin
      M:=Mods.Names[I]; Fields:=Mods.Objects[M].Objects['fields'];
      InModule:=nil; if Source<>nil then InModule:=Source.Get(M,TJSONObject(nil));
      KnownKeys(InModule,Fields);
      OutModule:=TJSONObject.Create; OutModules.Add(M,OutModule);
      for J:=0 to Fields.Count-1 do begin
        K:=Fields.Names[J]; Spec:=Fields.Objects[K]; D:=nil;
        if InModule<>nil then D:=InModule.Find(K);
        if D=nil then D:=Spec.Find('default');
        V:=NormalizeValue(Spec,D.AsString);
        case Spec.Strings['type'] of
          'bool':OutModule.Add(K,V='1');
          'int':OutModule.Add(K,StrToInt(V));
          'float':OutModule.Add(K,StrToFloat(V,FS));
          'enum':if Spec.Find('default').JSONType=jtNumber then OutModule.Add(K,StrToInt(V))
                 else OutModule.Add(K,V);
        end;
      end;
    end;
    OutModule:=OutModules.Objects['vault_optimization'];
    if OutModule.Floats['candidate_min_height_m']>=OutModule.Floats['candidate_max_height_m'] then
      raise Exception.Create('翻越候选的最小高度须低于最大高度。');
    for I:=0 to Ext.Count-1 do begin
      K:=Ext.Names[I];
      if SourceExt=nil then begin
        if not Ext.Objects[K].Booleans['default'] then Continue;
      end else if not SourceExt.Get(K,False) then Continue;
      OutExt.Add(K,True);
      for J:=0 to Ext.Objects[K].Arrays['required'].Count-1 do begin
        M:=Ext.Objects[K].Arrays['required'].Strings[J];
        if not OutModules.Objects[M].Booleans['enabled'] then
          raise Exception.CreateFmt('%s 需要启用 %s。',[K,M]);
      end;
    end;
  except Result.Free; raise end;
end;

function Replacement(Row,Options:TJSONObject):string;
var I,J,N:Integer; Bits:LongWord; F:Single; X:Double; Op:TJSONObject; Key:string;
begin
  Result:=Row.Strings['bytes'];
  if Row.Find('distances')<>nil then Exit(Row.Objects['distances'].Strings[Options.Strings['max_distance_m']]);
  if Row.Find('operands')=nil then Exit;
  UniqueString(Result);
  for I:=0 to Row.Arrays['operands'].Count-1 do begin
    Op:=Row.Arrays['operands'].Objects[I]; Key:=Op.Strings['key'];
    if Op.Strings['kind']='f' then begin
      X:=Options.Floats[Key]; if Op.Booleans['squared'] then X:=Sqr(X);
      F:=X; Move(F,Bits,4); N:=4;
    end else begin
      Bits:=Options.Integers[Key]; if Op.Strings['kind']='b' then N:=1 else N:=4;
    end;
    for J:=0 to N-1 do begin
      Key:=IntToHex((Bits shr (8*J)) and $ff,2);
      Move(Key[1],Result[1+3*(Op.Integers['offset']+J)],2);
    end;
  end;
end;

procedure AppendDormantSettings(Model,Modules:TJSONObject; Lines:TStrings);
var I,J:Integer; M,K:string; Fields,Options,Entry,Dormant:TJSONObject;
begin
  for I:=0 to Modules.Count-1 do begin
    M:=Modules.Names[I]; Options:=Modules.Objects[M]; if Options.Booleans['enabled'] then Continue;
    Fields:=Model.Objects['modules'].Objects[M].Objects['fields'];
    Entry:=TJSONObject.Create; Dormant:=TJSONObject.Create; Entry.Add(M,Dormant);
    try
      for J:=0 to Fields.Count-1 do begin
        K:=Fields.Names[J]; if K='enabled' then Continue;
        if Options.Find(K).AsString<>Fields.Objects[K].Find('default').AsString then
          Dormant.Add(K,Options.Find(K).Clone);
      end;
      if Dormant.Count>0 then Lines.Add('# bf1bot-gui dormant parameters: '+Entry.AsJSON);
    finally Entry.Free end;
  end;
end;

function CompileBehavior(Model,Config:TJSONObject):string;
var I,J:Integer; Rows:TJSONArray; Mods,Ext,Row,Options:TJSONObject; M,K,B:string;
  Lines,Active:TStringList;
begin
  Rows:=Model.Arrays['rows']; Mods:=Config.Objects['modules']; Ext:=Config.Objects['weapon_extensions'];
  Lines:=TStringList.Create; Active:=TStringList.Create;
  try
    Lines.LineBreak:=#10;
    Lines.Add('# BF1BOT v0.5.21'); Lines.Add('# BF1BOT settings '+Config.AsJSON);
    AppendDormantSettings(Model,Mods,Lines);
    for I:=0 to Rows.Count-1 do begin
      Row:=Rows.Objects[I]; M:=Row.Strings['module']; Options:=Mods.Get(M,TJSONObject(nil));
      if Options=nil then begin
        if not Ext.Get(M,False) then Continue;
        B:=Row.Strings['bytes'];
      end else begin
        if not Options.Booleans['enabled'] then Continue;
        K:=Row.Get('when','');
        if (K<>'') and not SameText(Options.Strings[K],Row.Strings['active']) then Continue;
        B:=Replacement(Row,Options);
      end;
      Active.Add(Row.Strings['rva']);
      Lines.Add(Row.Strings['rva']+' | '+Row.Strings['expect']+' | '+B+' | '+Row.Get('why',''));
    end;
    for I:=0 to Ext.Count-1 do begin
      Rows:=Model.Objects['extensions'].Objects[Ext.Names[I]].Arrays['requiredRows'];
      for J:=0 to Rows.Count-1 do if Active.IndexOf(Rows.Strings[J])<0 then
        raise Exception.CreateFmt('扩展 %s 需要规则 %s',[Ext.Names[I],Rows.Strings[J]]);
    end;
    Result:=Lines.Text;
  finally Active.Free; Lines.Free end;
end;

procedure RuleIndex(const Text:string; Index:TStrings);
var Lines,Parts:TStringList; L,Key:string;
begin
  Lines:=TStringList.Create; Parts:=TStringList.Create;
  try
    Lines.Text:=Text; Parts.StrictDelimiter:=True; Parts.Delimiter:='|'; Parts.QuoteChar:=#0;
    for L in Lines do begin
      if (Trim(L)='') or (TrimLeft(L)[1]='#') then Continue;
      Parts.DelimitedText:=L;
      if Parts.Count<3 then raise Exception.Create('无法读取行为规则表。');
      Key:=UpperCase(Trim(Parts[0]));
      if Index.IndexOfName(Key)>=0 then raise Exception.Create('行为规则表含重复行。');
      Index.Values[Key]:=UpperCase(Trim(Parts[1])+' | '+Trim(Parts[2]));
    end;
  finally Parts.Free; Lines.Free end;
end;

function RuleDiff(const Before,After:string):string;
var A,B,L:TStringList; I:Integer; K:string;
begin
  A:=TStringList.Create; B:=TStringList.Create; L:=TStringList.Create;
  try
    RuleIndex(Before,A); RuleIndex(After,B);
    for I:=0 to A.Count-1 do begin
      K:=A.Names[I];
      if B.IndexOfName(K)<0 then L.Add('移除 '+K)
      else if B.Values[K]<>A.Values[K] then L.Add('修改 '+K);
    end;
    for I:=0 to B.Count-1 do if A.IndexOfName(B.Names[I])<0 then L.Add('新增 '+B.Names[I]);
    Result:=L.Text;
  finally L.Free; B.Free; A.Free end;
end;

function DecodeExternalBehavior(Model:TJSONObject; const Text:string; Docs:TSettingsFiles):TJSONObject;
var Index,Lines:TStringList; Config,Mods,Ext,Row,Opt,Op,Distances,Dormant,Fields:TJSONObject;
  Rows:TJSONArray; I,J,N,Offset:Integer; Bits:LongWord; F:Single; Num:Double;
  M,K,B,L,V:string; FS:TFormatSettings; Ini:RawByteString;
  procedure FromIni(const Module,Field,Section,Key:string);
  var Value:RawByteString;
  begin
    if FindValue(Ini,Section,Key,Value) then Mods.Objects[Module].Strings[Field]:=Value;
  end;
begin
  Config:=Model.Objects['builtins'].Objects['v34_default'].Clone as TJSONObject;
  Index:=TStringList.Create; Lines:=TStringList.Create;
  try
    RuleIndex(Text,Index); Mods:=Config.Objects['modules']; Ext:=Config.Objects['weapon_extensions'];
    Ext.Clear;
    for I:=0 to Mods.Count-1 do Mods.Objects[Mods.Names[I]].Booleans['enabled']:=False;
    Rows:=Model.Arrays['rows']; FS:=DefaultFormatSettings; FS.DecimalSeparator:='.';
    for I:=0 to Rows.Count-1 do begin
      Row:=Rows.Objects[I]; M:=Row.Strings['module']; Opt:=Mods.Get(M,TJSONObject(nil));
      B:=Index.Values[Row.Strings['rva']]; N:=Pos(' | ',B);
      if N>0 then Delete(B,1,N+2);
      if Opt=nil then begin
        if B<>'' then Ext.Booleans[M]:=True;
        Continue;
      end;
      K:=Row.Get('when','');
      if K<>'' then begin
        if Row.Find('active').JSONType=jtBoolean then Opt.Booleans[K]:=B<>''
        else if B='' then Opt.Strings[K]:='stock' else Opt.Strings[K]:=Row.Strings['active'];
      end;
      if B='' then Continue;
      Opt.Booleans['enabled']:=True; Distances:=Row.Get('distances',TJSONObject(nil));
      if Distances<>nil then for J:=0 to Distances.Count-1 do
        if SameText(B,Distances.Items[J].AsString) then Opt.Integers['max_distance_m']:=StrToInt(Distances.Names[J]);
      if Row.Find('operands')=nil then Continue;
      for J:=0 to Row.Arrays['operands'].Count-1 do begin
        Op:=Row.Arrays['operands'].Objects[J]; Offset:=Op.Integers['offset']; K:=Op.Strings['key'];
        if Op.Strings['kind']='b' then N:=1 else N:=4;
        V:='';
        while N>0 do begin Dec(N); V:=V+Copy(B,1+3*(Offset+N),2) end;
        Bits:=StrToQWord('$'+V);
        if Op.Strings['kind']='f' then begin
          Move(Bits,F,4); Num:=F;
          if Op.Booleans['squared'] then Num:=Sqrt(Num);
          Opt.Floats[K]:=Num;
        end else Opt.Integers[K]:=Bits;
      end;
    end;
    Lines.Text:=Text;
    for L in Lines do if Pos('# bf1bot-gui dormant parameters: ',L)=1 then begin
      Dormant:=GetJSON(Copy(L,Length('# bf1bot-gui dormant parameters: ')+1,MaxInt)) as TJSONObject;
      try
        for I:=0 to Dormant.Count-1 do begin
          M:=Dormant.Names[I]; Opt:=Mods.Objects[M]; Fields:=Dormant.Objects[M];
          if Opt.Booleans['enabled'] then Continue;
          for J:=0 to Fields.Count-1 do Opt.Strings[Fields.Names[J]]:=Fields.Items[J].AsString;
        end;
      finally Dormant.Free end;
    end;
    Ini:=Docs.Text(sfTweaks);
    FromIni('fixed_weapons','use_frequency_pct','fixed_weapons','use_frequency_pct');
    FromIni('mortar_nerf','aim_accuracy_pct','mortar','aim_accuracy_pct');
    Result:=NormalizeBehavior(Model,Config);
    try
      if RuleDiff(Text,CompileBehavior(Model,Result))<>'' then
        raise Exception.Create('行为规则不属于受支持的 v0.5.21 组合。');
    except Result.Free; raise end;
  finally Lines.Free; Index.Free; Config.Free end;
end;

function ReadRuleSettings(const Root:string; Model:TJSONObject; Docs:TSettingsFiles):TJSONObject;
var I:Integer; K,Text,Line:string; Builtins,Raw:TJSONObject; Lines:TStringList;
begin
  Text:=Docs.Text(sfTable); Builtins:=Model.Objects['builtins'];
  if Trim(Text)='' then Exit(Builtins.Objects['v34_default'].Clone as TJSONObject);
  Lines:=TStringList.Create;
  try
    Lines.Text:=Text;
    for Line in Lines do if Pos('# BF1BOT settings ',Line)=1 then begin
      Raw:=GetJSON(Copy(Line,19,MaxInt)) as TJSONObject;
      try Result:=NormalizeBehavior(Model,Raw) finally Raw.Free end;
      if RuleDiff(Text,CompileBehavior(Model,Result))='' then Exit;
      Result.Free; raise Exception.Create('已部署的行为表与设置记录不一致。');
    end;
  finally Lines.Free end;
  if Pos('# bf1bot-gui dormant parameters: ',Text)>0 then Exit(DecodeExternalBehavior(Model,Text,Docs));
  for I:=0 to Builtins.Count-1 do begin
    K:=Builtins.Names[I];
    if RuleDiff(Text,ReadBytes(Root+'/assets/profiles/'+K+'.txt'))='' then
      Exit(Builtins.Objects[K].Clone as TJSONObject);
  end;
  Result:=DecodeExternalBehavior(Model,Text,Docs);
end;

function ReadBehavior(const Root:string; Model:TJSONObject; Docs:TSettingsFiles):TJSONObject;
var Raw:TJSONObject; Ini:RawByteString;
  procedure Overlay(const Module,Section,Key:string);
  var V:RawByteString;
  begin
    if FindValue(Ini,Section,Key,V) then Raw.Objects['modules'].Objects[Module].Strings[Key]:=V;
  end;
begin
  Raw:=ReadRuleSettings(Root,Model,Docs);
  try
    Ini:=Docs.Text(sfTweaks);
    Overlay('fixed_weapons','fixed_weapons','use_frequency_pct');
    Overlay('mortar_nerf','mortar','aim_accuracy_pct');
    Result:=NormalizeBehavior(Model,Raw);
  finally Raw.Free end;
end;

procedure StageBehavior(Model,Config:TJSONObject; Docs:TSettingsFiles);
var Mods:TJSONObject; Text:RawByteString;
  procedure Sync(const M,K,Section,Key:string);
  begin SetValue(Text,Section,Key,Mods.Objects[M].Strings[K]) end;
begin
  Docs.SetText(sfTable,CompileBehavior(Model,Config));
  Mods:=Config.Objects['modules']; Text:=Docs.Text(sfTweaks);
  Sync('support','search_radius_m','support','radius_m');
  Sync('support','ammo_reserve_threshold','support','ammo_threshold');
  Sync('mortar_nerf','post_shot_ticks','mortar','post_shot_ticks');
  Sync('mortar_nerf','aim_accuracy_pct','mortar','aim_accuracy_pct');
  Sync('fixed_weapons','use_frequency_pct','fixed_weapons','use_frequency_pct');
  Docs.SetText(sfTweaks,Text);
end;
end.
