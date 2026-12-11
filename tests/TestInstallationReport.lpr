program TestInstallationReport;
{$mode objfpc}{$H+}{$codepage utf8}
uses LazUTF8,Classes, SysUtils, LocalFiles, InstallationReport;
var Dir: string; Id: TGUID; Rows: TStringList;
begin
  CreateGUID(Id); Dir := GetTempDir+GUIDToString(Id); CreateDir(Dir);
  Rows := TStringList.Create;
  try
    if ComponentStatus(ExtractFileDir(ParamStr(0)),ExtractFileName(ParamStr(0)))<>'已找到 · x64' then Halt(3);
    WriteBytesAtomic(Dir+'/dinput8.dll','invalid');
    if ComponentStatus(Dir,'dinput8.dll')<>'映像不完整' then Halt(4);
    DeleteFile(Dir+'/dinput8.dll');
    DescribePatch(Dir,Rows);
    if Rows.Count<>1 then Halt(1);
    WriteBytesAtomic(Dir+'/bf1bot_patch.log',
      '[00:00:00.000 pid=1] === dinput8 proxy attach'+#10+
      '[00:00:01.000 pid=2] === dinput8 proxy attach'+#10+
      '[00:00:02.000 pid=1] patch summary: ok=90 fail=0 skipped=0'+#10+
      '[00:00:03.000 pid=2] patch summary: ok=50 fail=2 skipped=3'+#10+
      '[00:00:04.000 pid=2] row REVERTED');
    DescribePatch(Dir,Rows);
    if (Pos('PID 2',Rows.Text)=0) or (Pos('50',Rows.Text)=0) or (Pos('90',Rows.Text)>0) or
       (Rows.Count<>3) then Halt(2);
  finally Rows.Free; DeleteFile(Dir+'/bf1bot_patch.log'); RemoveDir(Dir) end;
  Writeln('PASS: missing log, PID isolation, failure and reversion');
end.
