unit InstallationReport;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils;
procedure DescribePatch(const Dir: string; Report: TStrings);
implementation
uses RegExpr;
procedure DescribePatch(const Dir: string; Report: TStrings);
var
  F: TFileStream;
  Lines: TStringList;
  Header, Counts, Watch: TRegExpr;
  Path, Line, Body, Session, Summary, Watchdog: string;
  N, Reverted: Integer;
  Data: RawByteString;
begin
  Report.Clear;
  Path := IncludeTrailingPathDelimiter(Dir)+'bf1bot_patch.log';
  if (Dir='') or not FileExists(Path) then begin
    Report.Add('尚无补丁运行日志。');
    Exit;
  end;
  Lines := TStringList.Create;
  Header := TRegExpr.Create;
  Counts := TRegExpr.Create;
  Watch := TRegExpr.Create;
  try
    F := TFileStream.Create(Path,fmOpenRead or fmShareDenyNone);
    try
      N := 2*1024*1024;
      if F.Size<N then N := F.Size;
      F.Seek(-N,soEnd);
      SetLength(Data,N);
      if N>0 then F.ReadBuffer(Data[1],N);
    finally F.Free end;
    Header.Expression := '^\[\d\d:\d\d:\d\d\.\d+ pid=(\d+)\]\s*(.*)$';
    Counts.Expression := '^patch summary:\s*ok=(\d+)\s+fail=(\d+)\s+skipped=(\d+)';
    Watch.Expression := '^watchdog end:\s*applied=(\d+)\s+failed=(\d+)\s+total=(\d+)';
    Lines.Text := Data;
    Session := '';
    Summary := '';
    Watchdog := '';
    Reverted := 0;
    for Line in Lines do begin
      if not Header.Exec(Line) then Continue;
      Body := Header.Match[2];
      if Pos('=== dinput8 proxy attach',Body)=1 then begin
        Session := Header.Match[1]; Summary := ''; Watchdog := ''; Reverted := 0;
      end;
      if (Session='') or (Header.Match[1]<>Session) then Continue;
      if Counts.Exec(Body) then
        Summary := Format('应用 %s，失败 %s，跳过 %s',[Counts.Match[1],Counts.Match[2],Counts.Match[3]]);
      if Watch.Exec(Body) then
        Watchdog := Format('监测通过 %s，失败 %s，共 %s',[Watch.Match[1],Watch.Match[2],Watch.Match[3]]);
      if Pos('REVERTED',Body)>0 then Inc(Reverted);
    end;
    if Session='' then begin Report.Add('日志末尾未找到可识别的代理启动记录。'); Exit end;
    Report.Add('最近记录的代理会话 PID '+Session);
    if Summary='' then Summary := '尚无补丁应用汇总';
    Report.Add(Summary);
    if Watchdog<>'' then Report.Add(Watchdog);
    if Reverted>0 then Report.Add(Format('检测到 %d 次补丁被还原。',[Reverted]));
  finally Watch.Free; Counts.Free; Header.Free; Lines.Free end;
end;
end.
