unit InstallationReport;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils;
function ComponentStatus(const Dir,Name:string):string;
procedure DescribePatch(const Dir: string; Report: TStrings; const PID:string='');
implementation
uses RegExpr,StreamEx;
function ComponentStatus(const Dir,Name:string):string;
var F:TFileStream; Path,Ext:string; Sig,Offset:LongWord; Magic,Machine,Flags:Word;
begin
  if Dir='' then Exit('待选目录');
  Path:=IncludeTrailingPathDelimiter(Dir)+Name;
  if not FileExists(Path) then Exit('缺少文件');
  Ext:=LowerCase(ExtractFileExt(Name));
  try
    F:=TFileStream.Create(Path,fmOpenRead or fmShareDenyNone);
    try
      if F.Size=0 then Exit('空文件');
      if (Ext<>'.exe') and (Ext<>'.dll') then Exit('已找到');
      if F.Size<64 then Exit('映像不完整');
      F.ReadBuffer(Magic,2); F.Position:=$3c; F.ReadBuffer(Offset,4);
      if (Magic<>$5a4d) or (Offset>F.Size-26) then Exit('映像头无效');
      F.Position:=Offset; F.ReadBuffer(Sig,4); F.ReadBuffer(Machine,2);
      F.Position:=Int64(Offset)+22; F.ReadBuffer(Flags,2); F.ReadBuffer(Magic,2);
      if Sig<>$4550 then Exit('映像头无效');
      if (Machine<>$8664) or (Magic<>$20b) then Exit('架构不符');
      if ((Flags and $2000)<>0)<>(Ext='.dll') then Exit('组件类型不符');
      Result:='已找到 · x64';
    finally F.Free end;
  except on E:EStreamError do Result:='暂时无法读取' end;
end;
procedure DescribePatch(const Dir: string; Report: TStrings; const PID:string);
var
  F: TFileStream;
  Reader:TStreamReader;
  Header, Counts, Watch, VersionField: TRegExpr;
  Path, Line, Body, Session, Summary, Watchdog, VersionText: string;
  N, Reverted: Integer;
  Data: RawByteString;
begin
  Report.Clear;
  Path := IncludeTrailingPathDelimiter(Dir)+'bf1bot_patch.log';
  if (Dir='') or not FileExists(Path) then begin
    Report.Add('尚无补丁运行日志。');
    Exit;
  end;
  Reader:=nil;
  VersionField:=TRegExpr.Create;
  Header := TRegExpr.Create;
  Counts := TRegExpr.Create;
  Watch := TRegExpr.Create;
  try
    F := TFileStream.Create(Path,fmOpenRead or fmShareDenyNone);
    if (PID='') and (F.Size>2*1024*1024) then F.Seek(-2*1024*1024,soEnd);
    Reader:=TStreamReader.Create(F,65536,True);
    Header.Expression := '^\[\d\d:\d\d:\d\d\.\d+ pid=(\d+)\]\s*(.*)$';
    Counts.Expression := '^patch summary:\s*ok=(\d+)\s+fail=(\d+)\s+skipped=(\d+)';
    Watch.Expression := '^watchdog end:\s*applied=(\d+)\s+failed=(\d+)\s+total=(\d+)';
    VersionField.Expression:='(?:^| )version=(v?[0-9]+\.[0-9]+(?:\.[0-9]+)?)(?: |$)';
    Session := '';
    Summary := '';
    Watchdog := '';
    Reverted := 0;
    while not Reader.EOF do begin
      Reader.ReadLine(Line);
      if not Header.Exec(Line) then Continue;
      if (PID<>'') and (Header.Match[1]<>PID) then Continue;
      Body := Header.Match[2];
      if Pos('=== dinput8 proxy attach',Body)=1 then begin
        VersionText:=''; if VersionField.Exec(Body) then VersionText:=' · '+VersionField.Match[1];
        Session := Header.Match[1]; Summary := ''; Watchdog := ''; Reverted := 0;
      end;
      if (Session='') or (Header.Match[1]<>Session) then Continue;
      if Counts.Exec(Body) then
        Summary := Format('应用 %s，失败 %s，跳过 %s',[Counts.Match[1],Counts.Match[2],Counts.Match[3]]);
      if Watch.Exec(Body) then
        Watchdog := Format('监测通过 %s，失败 %s，共 %s',[Watch.Match[1],Watch.Match[2],Watch.Match[3]]);
      if Pos('REVERTED',Body)>0 then Inc(Reverted);
    end;
    if Session='' then begin Report.Add('未找到匹配的代理启动记录。'); Exit end;
    Report.Add('最近记录的代理会话 PID '+Session+VersionText);
    if Summary='' then Summary := '尚无补丁应用汇总';
    Report.Add(Summary);
    if Watchdog<>'' then Report.Add(Watchdog);
    if Reverted>0 then Report.Add(Format('检测到 %d 次补丁被还原。',[Reverted]));
  finally VersionField.Free; Watch.Free; Counts.Free; Header.Free; Reader.Free end;
end;
end.
