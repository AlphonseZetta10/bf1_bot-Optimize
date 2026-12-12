unit MatchTelemetry;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes,SysUtils;
function Field(const Line,Key:string):string;
type
  TMatchTelemetry=class
  private
    FGoals,FTimes,FPrior,FRevisited,FDelays,FModels,FModelTimes,FSeats,FRequests,
      FEntities,FPlanTimes,FPlanRows,FPlanDetails,FCounters,FSections:TStringList;
    FPhase,FAir,FAirMissing:Boolean;
    FSerial,FAirMap:string;
    FBeginMs,FEndMs,FActiveMs,FStartMs,FLastMs:Int64;
    FPeak,FWait:Integer;
    procedure FlushPhase;
    procedure FlushAir;
    procedure Count(const Key:string);
    procedure ObserveVehicle(Ms:Int64;const Event,L:string);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Observe(Ms:Int64;const Event,L:string);
    procedure Finish(Report:TStrings);
  end;
implementation
uses Math,LazUTF8;
function Field(const Line,Key:string):string;
var P,Q:SizeInt;
begin
  P:=Pos(' '+Key+'=',Line); if P=0 then Exit('');
  Inc(P,Length(Key)+2); Q:=P;
  while (Q<=Length(Line)) and (Line[Q]>' ') do Inc(Q);
  Result:=Copy(Line,P,Q-P);
end;

constructor TMatchTelemetry.Create;
begin
  inherited Create;
  FGoals:=TStringList.Create; FTimes:=TStringList.Create; FPrior:=TStringList.Create;
  FRevisited:=TStringList.Create; FDelays:=TStringList.Create; FModels:=TStringList.Create;
  FModelTimes:=TStringList.Create; FSeats:=TStringList.Create; FRequests:=TStringList.Create;
  FEntities:=TStringList.Create; FPlanTimes:=TStringList.Create; FCounters:=TStringList.Create;
  FPlanRows:=TStringList.Create; FPlanDetails:=TStringList.Create;
  FSections:=TStringList.Create; FStartMs:=-1;
end;
destructor TMatchTelemetry.Destroy;
begin
  FPlanRows.Free; FPlanDetails.Free; FSections.Free; FCounters.Free; FPlanTimes.Free; FEntities.Free; FRequests.Free; FSeats.Free;
  FModelTimes.Free; FModels.Free; FDelays.Free; FRevisited.Free; FPrior.Free; FTimes.Free; FGoals.Free;
  inherited Destroy;
end;
procedure TMatchTelemetry.Count(const Key:string);
begin FCounters.Values[Key]:=IntToStr(StrToInt64Def(FCounters.Values[Key],0)+1) end;

type TDelayArray=array of Int64;
procedure TMatchTelemetry.FlushPhase;
var I,J,N,Stale:Integer; D,V:Int64; Delays:TDelayArray; Median:Double; Text:string;
begin
  if not FPhase then Exit;
  N:=FDelays.Count; SetLength(Delays,N);
  for I:=0 to N-1 do begin
    D:=StrToInt64(FDelays.ValueFromIndex[I]); J:=I;
    while (J>0) and (Delays[J-1]>D) do begin Delays[J]:=Delays[J-1]; Dec(J) end;
    Delays[J]:=D;
  end;
  Stale:=0;
  for I:=0 to FRevisited.Count-1 do if FDelays.IndexOfName(FRevisited[I])<0 then Inc(Stale);
  Text:=Format('战区切换 %s（%d ms）：已换目标 %d，仍报告旧目标 %d，无后续样本 %d',
    [FSerial,FBeginMs,N,Stale,FPrior.Count-N-Stale]);
  if FEndMs>=0 then Text:=Text+Format('，结束于 %d ms',[FEndMs]);
  if N>0 then begin
    V:=Delays[N div 2]+Delays[(N-1) div 2]; Median:=V/2000;
    Text:=Text+Format('，换目标中位 %.3f 秒，最大 %.3f 秒',[Median,Delays[N-1]/1000]);
  end;
  FSections.Add(Text); FPhase:=False;
end;
procedure TMatchTelemetry.FlushAir;
var Peak:string;
begin
  if not FAir then Exit;
  if FPeak<0 then Peak:='无样本' else Peak:=IntToStr(FPeak);
  FSections.Add(Format('空中突击：导航缺失 %s，部署点峰值 %s，等待出生点 %d',
    [BoolToStr(FAirMissing,True),Peak,FWait])); FAir:=False;
end;

function Family(const Model:string):string;
const Names:array[0..4] of string=('vickershmg heavy_machine_gun dummydualmgs stationarymg maxim_hmg',
  'qf1 stationaryaa','fieldgun fk_96 howitzer fortressturret',
  'scoutplane 2seater bomber halberstadt caproni bristol albatros gothagiv spad_s rumpler salmson fokker sopwith plane hansa_ airco_ ilya',
  'armoredtrain armouredtrain ironduke char2c char_2c');
  Kinds:array[0..4] of string=('MG','AA','野战炮','飞机','巨兽');
var I:Integer; M,Token:string;
begin
  M:=LowerCase(Model); if (M='') or (M='unknown') then Exit('未知');
  if M='xpack1/gameplay/vehicles/gbr_bl9/gbr_bl9' then Exit('BL 9.2');
  for I:=0 to High(Names) do for Token in Names[I].Split(' ') do if Pos(Token,M)>0 then Exit(Kinds[I]);
  if ((Pos('zeppelin',M)>0) or (Pos('airship',M)>0)) and (Pos('astratorres',M)=0) and (Pos('coastalairship',M)=0) then Exit('巨兽');
  Result:='其他';
end;
function NonzeroEntity(const S:string):Boolean;
var V:QWord;
begin Result:=TryStrToQWord('$'+S,V) and (V<>0) end;

procedure TMatchTelemetry.ObserveVehicle(Ms:Int64;const Event,L:string);
var Index,Entity,Seat,Model,Target,Kind,LabelText:string; T:Int64; Row:Integer;
begin
  Entity:=Field(L,'entity'); Model:=Field(L,'model'); Index:=Field(L,'index'); Seat:=Field(L,'seat');
  if Event='native_vehicle_census' then begin
    if Entity<>'' then begin FModels.Values[Entity]:=Model; FModelTimes.Values[Entity]:=IntToStr(Ms) end;
    if Family(Model)='BL 9.2' then Count('BL 9.2 观测'); Exit;
  end;
  if Event='vehicle_crew_plan' then begin
    if Index='' then Exit;
    FEntities.Values[Index]:=Entity; FSeats.Values[Index]:=Seat; FRequests.Values[Index]:=''; FPlanTimes.Values[Index]:=IntToStr(Ms);
    if (Model='') and TryStrToInt64(FModelTimes.Values[Entity],T) and (Ms>=T) and (Ms-T<=5000) then Model:=FModels.Values[Entity];
    Kind:=Family(Model);
    FPlanRows.Values[Index]:=''; if (Kind<>'巨兽') or (Field(L,'driver_local')='1') then begin
      Row:=FPlanDetails.Add(Format('补位：%d ms，人机槽 %d，座位 %d，型号类别 %s，本地玩家驾驶 %s',
        [Ms,StrToIntDef(Index,-1),StrToIntDef(Seat,-1),Kind,BoolToStr(Field(L,'driver_local')='1',True)]));
      FPlanRows.Values[Index]:=IntToStr(Row);
    end;
    Count('补位计划 · '+Kind);
    if Field(L,'driver_local')='1' then Count('本地玩家驾驶时补位计划');
    Exit;
  end;
  if (Event='vehicle_crew_request') or (Event='vehicle_occupancy_confirmed') or
    (Event='vehicle_crew_release') or (Event='vehicle_crew_delivery') then begin
    if (Entity='') or (FEntities.Values[Index]<>Entity) or not TryStrToInt64(FPlanTimes.Values[Index],T) or (Ms<T) then Exit;
    if (Event='vehicle_crew_release') or (Event='vehicle_crew_delivery') then FEntities.Values[Index]:=''
    else if Seat=FSeats.Values[Index] then begin
      Row:=StrToIntDef(FPlanRows.Values[Index],-1);
      if Event='vehicle_crew_request' then begin
        FRequests.Values[Index]:=Field(L,'result');
        if Row>=0 then FPlanDetails[Row]:=FPlanDetails[Row]+Format('，请求结果 %d',[StrToIntDef(FRequests.Values[Index],-1)]);
      end
      else if (FRequests.Values[Index]='0') and NonzeroEntity(Field(L,'player')) and
        (Field(L,'player')=Field(L,'occupant')) then begin if Row>=0 then FPlanDetails[Row]:=FPlanDetails[Row]+'，同座占用已确认'; Count('补位同座占用确认'); FRequests.Values[Index]:='confirmed' end;
    end;
    Exit;
  end;
  if Model='' then Model:=FModels.Values[Entity]; Kind:=Family(Model);
  if Event='fixed_native_discharge' then begin if Kind='BL 9.2' then Count('BL 9.2 出弹'); Exit end;
  if ((Event='vehicle_native_enter') or (Event='vehicle_approach_selected')) and (Field(L,'fixed')='1') then begin
    if Event='vehicle_approach_selected' then LabelText:='接近'
    else if Field(L,'confirmed')='1' then LabelText:='上座成功' else LabelText:='上座失败';
    Count('固定武器'+LabelText+' · '+Kind); Exit;
  end;
  if (Event='mounted_weapon') or (Event='mounted_native_discharge') then begin
    Target:=Field(L,'target'); if (StrToIntDef(Seat,0)<=0) or not NonzeroEntity(Target) then Exit;
    if Kind='飞机' then Count('飞机非驾驶席 '+Event+' · '+Family(FModels.Values[Target]))
    else if Kind='未知' then Count('非驾驶席来源未知');
  end;
end;

procedure TMatchTelemetry.Observe(Ms:Int64;const Event,L:string);
var Key,Goal,Team,Mode,Map,Kind:string; T:Int64; I,N:Integer;
begin
  FLastMs:=Max(FLastMs,Ms);
  if Event='sparta_level_unload_cleanup' then begin
    if FStartMs>=0 then Inc(FActiveMs,Max(Int64(0),Ms-FStartMs)); FStartMs:=-1;
    FlushPhase; FlushAir; FTimes.Clear; FGoals.Clear; FModels.Clear; FModelTimes.Clear; FEntities.Clear; Exit;
  end;
  Kind:=Event; if Event='support_begin' then Kind:=Field(L,'kind');
  case Kind of
    'grenade_prepare','grenade_native_throw_input','heal','ammo','flare','revive','vehicle_crew_plan':begin
      Count('基线 '+Kind); if FStartMs<0 then FStartMs:=Ms;
    end;
    'alpha_infantry_spawn_actual':if FStartMs<0 then FStartMs:=Ms;
    'bots_spawn_requested':if (FStartMs<0) and (Field(L,'result')='0') then FStartMs:=Ms;
  end;
  case Event of
    'native_vehicle_census','vehicle_crew_plan','vehicle_crew_request','vehicle_occupancy_confirmed',
    'vehicle_crew_release','vehicle_crew_delivery','vehicle_native_enter','vehicle_approach_selected',
    'mounted_weapon','mounted_native_discharge','fixed_native_discharge':ObserveVehicle(Ms,Event,L);
    'operations_retreat_phase_begin':begin
      FlushPhase; FPhase:=True; FBeginMs:=Ms; FEndMs:=-1; FSerial:=IntToStr(StrToIntDef(Field(L,'serial'),0));
      FPrior.Clear; FRevisited.Clear; FDelays.Clear;
      for I:=0 to FTimes.Count-1 do begin
        T:=StrToInt64(FTimes.ValueFromIndex[I]);
        if (Ms>=T) and (Ms-T<=30000) then begin Key:=FTimes.Names[I]; FPrior.Values[Key]:=FGoals.Values[Key] end;
      end;
    end;
    'operations_retreat_phase_end':if FPhase and (Field(L,'serial')=FSerial) then FEndMs:=Ms;
    'navigation_goal':begin
      Team:=Field(L,'team'); Key:=Team+'/'+Field(L,'index'); Goal:=Field(L,'goal'); if Goal='' then Exit;
      FTimes.Values[Key]:=IntToStr(Ms); FGoals.Values[Key]:=Goal;
      if FPhase and (Ms>=FBeginMs) and (Ms-FBeginMs<=30000) and (FPrior.IndexOfName(Key)>=0)
        and (FDelays.IndexOfName(Key)<0) then begin
        if FPrior.Values[Key]<>Goal then FDelays.Values[Key]:=IntToStr(Ms-FBeginMs)
        else if FRevisited.IndexOf(Key)<0 then FRevisited.Add(Key);
      end;
    end;
    'navigation_resource','navigation_resource_unavailable':begin
      FlushAir; FAirMap:=Field(L,'map'); FAir:=(Field(L,'mode')='AirAssault0') and (FAirMap<>'');
      FAirMissing:=(Event='navigation_resource_unavailable') or (Field(L,'loaded')='0'); FWait:=0; FPeak:=-1;
    end;
    'vehicle_deployment_census':if FAir and TryStrToInt(Field(L,'points'),N) and (N>=0) then FPeak:=Max(FPeak,N);
    'bots_spawn_wait':if FAir and (Field(L,'reason')='no_enabled_team_spawn') then Inc(FWait);
    'vehicle_navigation_resource':if FAir then begin
      Mode:=Field(L,'mode'); Map:=Field(L,'map');
      if ((Mode<>'') and (Mode<>'AirAssault0')) or ((Map<>'') and (Map<>FAirMap)) then FlushAir;
    end;
  end;
end;
procedure TMatchTelemetry.Finish(Report:TStrings);
const Keys:array[0..6] of string=('grenade_prepare','grenade_native_throw_input','heal','ammo','flare','revive','vehicle_crew_plan');
  Baseline:array[0..6] of Integer=(53,43,159,16,83,2305,10);
var I,N:Integer; Minutes:Double;
begin
  FlushPhase; FlushAir; Report.AddStrings(FSections); Report.AddStrings(FPlanDetails);
  Minutes:=FActiveMs/60000;
  if FStartMs>=0 then Minutes:=Minutes+(FLastMs-FStartMs)/60000;
  Report.Add(Format('人机活动时间 %.3f 分钟',[Minutes]));
  for I:=0 to High(Keys) do begin
    N:=StrToIntDef(FCounters.Values['基线 '+Keys[I]],0);
    if Minutes>0 then Report.Add(Format('%s：%d 次，本局 %.2f 次/分，指定基线 %.2f 次/分，历史实录 %.2f 次/分',
      [Keys[I],N,N/Minutes,Baseline[I]/30,Baseline[I]/(798203/60000)]));
  end;
  for I:=0 to FCounters.Count-1 do if Pos('基线 ',FCounters.Names[I])<>1 then Report.Add(FCounters[I]);
end;
end.
