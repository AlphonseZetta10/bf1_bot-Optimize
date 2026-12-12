unit MortarTelemetry;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes,SysUtils;
type
  TSeatSample=record
    Entity,Target:QWord;
    EnterMs,ShotMs:Int64;
    Kind,Rounds:string;
    LocalRole:Integer;
  end;
  TSeatSamples=array[0..999] of TSeatSample;
  TMortarTelemetry=class
  private
    FSeats:TSeatSamples;
    FCounts:TStringList;
    FPhase,FGeneration:string;
    procedure Count(const Key:string);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Observe(Ms:Int64;const Event,L:string);
    procedure WriteReport(Report:TStrings);
  end;
implementation
uses Math,MatchTelemetry;
constructor TMortarTelemetry.Create;
begin inherited Create; FCounts:=TStringList.Create end;
destructor TMortarTelemetry.Destroy;
begin FCounts.Free; inherited Destroy end;
procedure TMortarTelemetry.Count(const Key:string);
begin FCounts.Values[Key]:=IntToStr(StrToInt64Def(FCounts.Values[Key],0)+1) end;
function Digits(const S:string; Limit:Integer):Boolean;
var C:Char;
begin
  if (S='') or (Length(S)>Limit) then Exit(False);
  for C in S do if not (C in ['0'..'9']) then Exit(False);
  Result:=True;
end;
function EntityId(S:string):QWord;
var C:Char;
begin
  if SameText(Copy(S,1,2),'0x') then Delete(S,1,2);
  if (S='') or (Length(S)>16) then Exit(0);
  for C in S do if not (C in ['0'..'9','a'..'f','A'..'F']) then Exit(0);
  if not TryStrToQWord('$'+S,Result) or (Result=High(QWord)) then Result:=0;
end;
procedure TMortarTelemetry.Observe(Ms:Int64;const Event,L:string);
const HE='gameplay/gadgets/support/mortar/mortar_deployed_he';
var S:^TSeatSample; Index:Integer; K,Phase,Generation,Key,Status,A,B,Role:string; Target:QWord;
  Vehicle:Boolean; Flags:Int64; Before,After:Double; FS:TFormatSettings;
begin
  case Event of
    'sparta_level_unload_cleanup','bots_level','sparta_level_loaded_ready','native_round_phase':begin
      Phase:=''; Generation:='';
      if Event='native_round_phase' then begin
        Generation:=Field(L,'generation'); Phase:=Field(L,'entity')+'/'+Generation+'/'+Field(L,'phase');
        if Phase=FPhase then Exit;
      end;
      FSeats:=Default(TSeatSamples); FPhase:=Phase; FGeneration:=Generation; Exit;
    end;
    'mortar_impact_assets':Count('资源记录');
    'mortar_seat_entered','mortar_seat_exit','mortar_deploy_begin','mortar_native_shot','native_damage',
    'native_vehicle_damage','alpha_infantry_spawn_actual','vehicle_native_enter': ;
    else Exit;
  end;
  K:=Field(L,'index'); if K='' then K:=Field(L,'shooter');
  if Event='mortar_deploy_begin' then begin
    A:=Field(L,'team_limit'); if Digits(A,3) then Count('部署队伍上限 '+A);
  end;
  if not Digits(K,3) then Exit;
  Index:=StrToInt(K); S:=@FSeats[Index];
  case Event of
    'mortar_seat_entered','mortar_seat_exit','mortar_deploy_begin','alpha_infantry_spawn_actual':begin
      S^:=Default(TSeatSample);
      if (Event='mortar_seat_entered') and (Field(L,'seat')='0') and SameText(Field(L,'model'),HE) then begin
        S^.Entity:=EntityId(Field(L,'entity')); S^.EnterMs:=Ms;
      end;
      Exit;
    end;
  end;
  if (S^.Entity=0) or (Ms<S^.EnterMs) then Exit;
  if Event='vehicle_native_enter' then begin
    if (Field(L,'confirmed')='1') and (EntityId(Field(L,'entity'))<>S^.Entity) then S^:=Default(TSeatSample);
    Exit;
  end;
  if Event='mortar_native_shot' then begin
    S^.Target:=0; A:=Field(L,'ammo_before'); B:=Field(L,'ammo_after'); K:=Field(L,'kind');
    if ((K='1') or (K='0')) and Digits(A,10) and Digits(B,10) and (StrToInt64(A)>StrToInt64(B)) then begin
      S^.Target:=EntityId(Field(L,'target')); S^.ShotMs:=Ms; S^.Kind:=K; S^.Rounds:=Field(L,'rounds'); S^.LocalRole:=-1;
    end;
    Exit;
  end;
  if Event='mortar_impact_assets' then begin
    if EntityId(Field(L,'entity'))<>S^.Entity then Exit;
    Count('已核对炮位资源记录');
    for Key in ['shell','impact','dud'] do begin
      Status:=Field(L,Key);
      case Status of
        'stock','other_shell','no_blueprint','data_mismatch','no_explosion','disabled','no_effect','other_effect','unchecked': ;
        else Status:='unreadable';
      end;
      Count(Key+' '+Status);
    end;
    Role:=Field(L,'target_role');
    if (S^.Target<>0) and (S^.LocalRole<0) and (S^.Kind='0') and (Ms>=S^.ShotMs) and (Ms-S^.ShotMs<=15000)
      and (S^.Rounds<>'') and (Field(L,'rounds')=S^.Rounds) and (EntityId(Field(L,'target'))=S^.Target)
      and ((Role='local_soldier') or (Role='other_soldier')) then begin
      S^.LocalRole:=Ord(Role='local_soldier'); Count('已核对目标身份'); if S^.LocalRole=1 then Count('本地玩家目标');
    end;
    Exit;
  end;
  if (S^.Target=0) or (Ms<S^.ShotMs) or (Ms-S^.ShotMs>15000) then Exit;
  Generation:=Field(L,'generation'); if (FGeneration<>'') and (Generation<>'') and (Generation<>FGeneration) then Exit;
  Vehicle:=Event='native_vehicle_damage';
  if Vehicle then begin Target:=EntityId(Field(L,'target')); Key:='attacker_vehicle' end
  else begin Target:=EntityId(Field(L,'victim_body')); Key:='shooter_vehicle' end;
  if (S^.Kind<>IntToStr(Ord(Vehicle))) or (Target<>S^.Target) or (EntityId(Field(L,Key))<>S^.Entity) then Exit;
  K:=Field(L,'flags'); if SameText(Copy(K,1,2),'0x') then K:='$'+Copy(K,3,MaxInt);
  FS:=DefaultFormatSettings; FS.DecimalSeparator:='.';
  if not TryStrToInt64(K,Flags) or (Flags<0) or (Flags and 4=0) then Exit;
  if not TryStrToFloat(Field(L,'before'),Before,FS) or not TryStrToFloat(Field(L,'after'),After,FS)
    or IsNan(Before) or IsInfinite(Before) or IsNan(After) or IsInfinite(After) or (Before<=0) or (After>=Before) then Exit;
  if Vehicle then Count('载具目标掉血') else Count('步兵目标掉血');
  if S^.LocalRole=1 then Count('本地玩家掉血');
end;
procedure TMortarTelemetry.WriteReport(Report:TStrings);
var I:Integer;
begin for I:=0 to FCounts.Count-1 do Report.Add('游戏迫击炮 · '+FCounts[I]) end;
end.
