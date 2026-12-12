unit RuntimeAnalysis;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes,SysUtils;
function RuntimePID(const Path:string):string;
procedure AnalyzeRuntime(const Path:string; Report:TStrings);
implementation
uses RegExpr,Math,FGL,StreamEx,MatchTelemetry,MortarTelemetry;
type TSamples=specialize TFPGList<Double>;
const Events='alpha_infantry_spawn_actual ammo bots_level bots_spawn_requested bots_spawn_wait '+
  'commorose corridor_path_suspended enemy_spotted fixed_native_discharge flare '+
  'frontline_task_invalidated grenade_native_throw_input grenade_prepare heal infantry_obstruction_probe '+
  'mark_target mortar_deploy_begin mortar_native_shot mortar_replenished mortar_seat_exit '+
  'mounted_native_discharge mounted_weapon native_round_phase native_vehicle_census navigation_goal '+
  'navigation_stuck operations_defender_spawn_choice operations_defender_squad_spawn operations_retreat_phase_begin operations_retreat_phase_end '+
  'revive route_local_recovery_begin route_local_recovery_result setbot_command spot '+
  'spot_native_input spotting support_begin vault_candidate vault_native_accepted '+
  'vault_result vehicle_approach_selected vehicle_crew_autoboard vehicle_crew_delivery vehicle_crew_plan '+
  'vehicle_crew_release vehicle_crew_request vehicle_native_enter vehicle_occupancy_confirmed';
function CompareNumber(const A,B:Double):Integer;
begin Result:=Ord(A>B)-Ord(A<B) end;
procedure DescribeSamples(const LabelText:string; Values:TSamples; Report:TStrings);
var Middle,I:Integer; Median,Sum:Double;
begin
  if Values.Count=0 then begin Report.Add(LabelText+'：无样本'); Exit end;
  Values.Sort(@CompareNumber); Middle:=Values.Count div 2; Median:=Values[Middle];
  if not Odd(Values.Count) then Median:=(Median+Values[Middle-1])/2;
  Sum:=0; for I:=0 to Values.Count-1 do Sum:=Sum+Values[I];
  Report.Add(Format('%s：样本 %d，最小 %.3f，中位 %.3f，平均 %.3f，最大 %.3f',
    [LabelText,Values.Count,Values[0],Median,Sum/Values.Count,Values[Values.Count-1]]));
end;
function RuntimePID(const Path:string):string;
var R:TRegExpr;
begin
  R:=TRegExpr.Create;
  try
    R.Expression:='^runtime_([0-9]+)\.log$'; R.ModifierI:=True;
    if not R.Exec(ExtractFileName(Path)) then raise Exception.Create('请选择 runtime_<PID>.log。');
    Result:=R.Match[1];
  finally R.Free end;
end;
procedure AnalyzeRuntime(const Path:string; Report:TStrings);
var Reader:TStreamReader; Header:TRegExpr; Stream:TFileStream;
  Detail:TMatchTelemetry; Mortar:TMortarTelemetry;
  Names,Stuck,Candidate,Repeated,Objectives,Points:TStringList;
  Stalls,FromStuck,FromCandidate,Distances:TSamples; Counts:array of Int64;
  FS:TFormatSettings; Key,Index,Event,L,Goal:string;
  I,Match,RepeatCount,Crossed,Recovered:Integer; Total,Ms,Last:Int64; X:Double;
  procedure Pair(Pending:TStrings; Window:Integer; Samples:TSamples);
  var T:Int64;
  begin
    if TryStrToInt64(Pending.Values[Index],T) and (Ms>=T) and (Ms-T<=Window) then
      Samples.Add((Ms-T)/1000);
    Pending.Values[Index]:='';
  end;
  procedure Collect(const Key:string; Samples:TSamples);
  begin
    if TryStrToFloat(Field(L,Key),X,FS) and not IsNan(X) and not IsInfinite(X) then Samples.Add(X);
  end;
begin
  Report.Add('对局遥测 PID '+RuntimePID(Path));
  Detail:=TMatchTelemetry.Create; Mortar:=TMortarTelemetry.Create;
  Header:=TRegExpr.Create; Names:=TStringList.Create; Stuck:=TStringList.Create;
  Candidate:=TStringList.Create; Repeated:=TStringList.Create; Objectives:=TStringList.Create; Points:=TStringList.Create;
  Stalls:=TSamples.Create; FromStuck:=TSamples.Create; FromCandidate:=TSamples.Create; Distances:=TSamples.Create;
  try
    Names.Delimiter:=' '; Names.DelimitedText:=Events; Names.Sorted:=True; SetLength(Counts,Names.Count);
    FS:=DefaultFormatSettings; FS.DecimalSeparator:='.';
    Objectives.Sorted:=True; Objectives.Duplicates:=dupIgnore; Points.Sorted:=True; Points.Duplicates:=dupIgnore;
    Header.Expression:='^ms=([0-9]+) thread=[0-9]+ ([a-z0-9_]+)( |$)';
    Total:=0; Match:=1; RepeatCount:=0; Crossed:=0; Recovered:=0;
    Stream:=TFileStream.Create(Path,fmOpenRead or fmShareDenyNone);
    Reader:=TStreamReader.Create(Stream,65536,True);
    try
      while not Reader.EOF do begin
        Reader.ReadLine(L); if not Header.Exec(L) then Continue;
        if not TryStrToInt64(Header.Match[1],Ms) then Continue;
        Event:=Header.Match[2]; Inc(Total);
        Detail.Observe(Ms,Event,L); Mortar.Observe(Ms,Event,L);
        I:=Names.IndexOf(Event); if I>=0 then Inc(Counts[I]);
        if Event='sparta_level_unload_cleanup' then begin
          Stuck.Clear; Candidate.Clear; Repeated.Clear; Inc(Match); Continue;
        end;
        if Event='operations_defender_spawn_choice' then begin
          Collect('front_distance',Distances); Key:=Field(L,'objective');
          if Key<>'' then Objectives.Add(IntToStr(Match)+'/'+Key);
          Key:=Field(L,'point'); if Key<>'' then Points.Add(IntToStr(Match)+'/'+Key);
        end;
        if Event='vault_result' then Inc(Crossed,Ord(Field(L,'crossed')='1'));
        if Event='route_local_recovery_result' then Inc(Recovered,Ord(Field(L,'moved')='1'));
        if (Event<>'navigation_stuck') and (Event<>'vault_candidate') and
          (Event<>'vault_native_accepted') and (Event<>'alpha_infantry_spawn_actual') then Continue;
        Index:=Field(L,'index');
        if Event='navigation_stuck' then Collect('measured_seconds',Stalls);
        if Index='' then Continue;
        if Event='alpha_infantry_spawn_actual' then begin Stuck.Values[Index]:=''; Candidate.Values[Index]:='' end
        else if Event='vault_candidate' then Candidate.Values[Index]:=IntToStr(Ms)
        else if Event='navigation_stuck' then begin
          Stuck.Values[Index]:=IntToStr(Ms); Goal:=Index+'/'+Field(L,'goal');
          if TryStrToInt64(Repeated.Values[Goal],Last) and (Ms>=Last) and (Ms-Last<=10000) then Inc(RepeatCount);
          Repeated.Values[Goal]:=IntToStr(Ms);
        end else begin Pair(Stuck,5000,FromStuck); Pair(Candidate,1500,FromCandidate) end;
      end;
    finally Reader.Free end;
    Report.Add(Format('识别到 %d 条事件。',[Total]));
    for I:=0 to Names.Count-1 do if Counts[I]>0 then Report.Add(Format('%s = %d',[Names[I],Counts[I]]));
    Report.Add(Format('重复停滞 %d，成功越障 %d，绕行后移动 %d',[RepeatCount,Crossed,Recovered]));
    DescribeSamples('停滞时长（秒）',Stalls,Report);
    DescribeSamples('停滞至翻越（秒）',FromStuck,Report);
    DescribeSamples('候选至翻越（秒）',FromCandidate,Report);
    Report.Add(Format('部署目标 %d，部署点 %d',[Objectives.Count,Points.Count]));
    DescribeSamples('部署距前线（米）',Distances,Report);
    Detail.Finish(Report); Mortar.WriteReport(Report);
  finally
    Mortar.Free; Detail.Free; Distances.Free; FromCandidate.Free; FromStuck.Free; Stalls.Free; Points.Free; Objectives.Free;
    Repeated.Free; Candidate.Free; Stuck.Free; Names.Free; Header.Free;
  end;
end;
end.
