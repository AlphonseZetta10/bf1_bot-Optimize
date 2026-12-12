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
      'ms=600 thread=1 operations_defender_spawn_choice objective=A point=B front_distance=45.5'+#10);
    WriteBytesAtomic(Dir+'/bf1bot_patch.log',
      '[00:00:00.001 pid=7] === dinput8 proxy attach'+#10+'[00:00:00.002 pid=7] patch summary: ok=17 fail=0 skipped=0'+#10+
      '[00:01:00.001 pid=42] === dinput8 proxy attach'+#10);
    BuildReport(Dir,Dir,R,Dir+'/reports/runtime_7.log');
    if (Pos('应用 17',R.Text)=0) or (Pos('0.300',R.Text)=0) or (Pos('0.400',R.Text)=0) or
       (Pos('45.500',R.Text)=0) or (Pos('2.500',R.Text)=0) then Halt(3);
    ExportReport(Dir,Dir,Dir+'/test.zip',Dir+'/reports/runtime_7.log');
    if Copy(ReadBytes(Dir+'/test.zip'),1,2)<>'PK' then Halt(2);
  finally
    R.Free; DeleteFile(Dir+'/reports/runtime_42.log'); DeleteFile(Dir+'/.bf1bot-events.log');
    DeleteFile(Dir+'/reports/runtime_7.log'); DeleteFile(Dir+'/bf1bot_patch.log');
    DeleteFile(Dir+'/test.zip'); RemoveDir(Dir+'/reports'); RemoveDir(Dir);
  end;
  Writeln('PASS: telemetry counts, redaction, launcher history, ZIP export');
end.
