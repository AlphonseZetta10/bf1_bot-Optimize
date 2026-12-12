program TestDiagnosticExport;
{$mode objfpc}{$H+}{$codepage utf8}
uses SysUtils,Classes,LocalFiles,DiagnosticExport;
var Dir:string; R:TStringList; Id:TGUID;
begin
  CreateGUID(Id); Dir:=GetTempDir+GUIDToString(Id); ForceDirectories(Dir+'/reports');
  R:=TStringList.Create;
  try
    WriteBytesAtomic(Dir+'/reports/runtime_42.log','ms=30 thread=1 navigation_stuck account=secret'+#10+'ms=40 thread=1 SECRET_FIELD');
    WriteBytesAtomic(Dir+'/.bf1bot-events.log','private raw data'+#10);
    RecordEvent(Dir,leSettings);
    BuildReport(Dir,Dir,R);
    if (Pos('navigation_stuck = 1',R.Text)=0) or (Pos('settings',R.Text)=0) or
       (Pos('private',R.Text)>0) or (Pos('secret',LowerCase(R.Text))>0) then Halt(1);
    WriteBytesAtomic(Dir+'/reports/runtime_7.log',
      'ms=100 thread=1 navigation_stuck index=1 goal=x measured_seconds=2.5'+#10+
      'ms=200 thread=1 vault_candidate index=1'+#10+'ms=500 thread=1 vault_native_accepted index=1'+#10+
      'ms=600 thread=1 operations_defender_spawn_choice objective=A point=B front_distance=45.5'+#10+
      'ms=900 thread=1 navigation_goal team=1 index=2 goal=alpha'+#10+
      'ms=1000 thread=1 operations_retreat_phase_begin serial=1'+#10+
      'ms=1210 thread=1 navigation_goal team=1 index=2 goal=beta'+#10+
      'ms=1250 thread=1 navigation_resource map=secret mode=AirAssault0 loaded=0'+#10+
      'ms=1260 thread=1 vehicle_deployment_census points=12'+#10+
      'ms=1300 thread=1 vehicle_crew_plan entity=1 index=2 seat=1 driver_local=1'+#10+
      'ms=1310 thread=1 vehicle_crew_request entity=1 index=2 seat=1 result=0'+#10+
      'ms=1315 thread=1 vehicle_occupancy_confirmed entity=1 index=2 seat=1 player=ab occupant=ab'+#10+
      'ms=1330 thread=1 mortar_seat_entered index=2 entity=F1 seat=0 model=gameplay/gadgets/support/mortar/mortar_deployed_he'+#10+
      'ms=1400 thread=1 mortar_native_shot index=2 kind=0 ammo_before=5 ammo_after=4 target=a1 rounds=8'+#10+
      'ms=1401 thread=1 mortar_impact_assets index=2 entity=f1 target=a1 rounds=8 target_role=local_soldier shell=stock'+#10+
      'ms=1402 thread=1 native_damage shooter=2 shooter_vehicle=f1 victim_body=a1 flags=4 before=25 after=15'+#10+
      'ms=19000 thread=1 native_damage shooter=2 shooter_vehicle=f1 victim_body=a1 flags=4 before=15 after=5'+#10);
    WriteBytesAtomic(Dir+'/bf1bot_patch.log',
      '[00:00:00.001 pid=7] === dinput8 proxy attach'+#10+'[00:00:00.002 pid=7] patch summary: ok=17 fail=0 skipped=0'+#10+
      '[00:01:00.001 pid=42] === dinput8 proxy attach'+#10);
    BuildReport(Dir,Dir,R,Dir+'/reports/runtime_7.log');
    if (Pos('应用 17',R.Text)=0) or (Pos('0.300',R.Text)=0) or (Pos('0.400',R.Text)=0) or
       (Pos('45.500',R.Text)=0) or (Pos('2.500',R.Text)=0) then Halt(3);
    if (Pos('0.210 秒',R.Text)=0) or (Pos('部署点峰值 12',R.Text)=0) or
       (Pos('补位同座占用确认=1',R.Text)=0) or (Pos('本地玩家掉血=1',R.Text)=0) or
       (Pos('secret',R.Text)>0) then Halt(4);
    ExportReport(Dir,Dir,Dir+'/test.zip',Dir+'/reports/runtime_7.log');
    if Copy(ReadBytes(Dir+'/test.zip'),1,2)<>'PK' then Halt(2);
  finally
    R.Free; DeleteFile(Dir+'/reports/runtime_42.log'); DeleteFile(Dir+'/.bf1bot-events.log');
    DeleteFile(Dir+'/reports/runtime_7.log'); DeleteFile(Dir+'/bf1bot_patch.log');
    DeleteFile(Dir+'/test.zip'); RemoveDir(Dir+'/reports'); RemoveDir(Dir);
  end;
  Writeln('PASS: telemetry counts, redaction, launcher history, ZIP export');
end.
