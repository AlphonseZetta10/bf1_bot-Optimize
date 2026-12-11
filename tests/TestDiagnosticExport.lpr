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
    ExportReport(Dir,Dir,Dir+'/test.zip');
    if Copy(ReadBytes(Dir+'/test.zip'),1,2)<>'PK' then Halt(2);
  finally
    R.Free; DeleteFile(Dir+'/reports/runtime_42.log'); DeleteFile(Dir+'/.bf1bot-events.log');
    DeleteFile(Dir+'/test.zip'); RemoveDir(Dir+'/reports'); RemoveDir(Dir);
  end;
  Writeln('PASS: telemetry counts, redaction, launcher history, ZIP export');
end.
