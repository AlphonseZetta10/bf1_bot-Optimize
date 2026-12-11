unit DiagnosticExport;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes,SysUtils;
type TLauncherEvent=(leLaunch,leSettings,lePreset,leNames,leError);
procedure RecordEvent(const Root:string; Event:TLauncherEvent);
procedure BuildReport(const Root,Dir:string; Output:TStrings);
procedure ExportReport(const Root,Dir,Dest:string);
implementation
uses Windows,RegExpr,Zipper,LocalFiles,InstallationReport;
const Events:array[TLauncherEvent] of string=('launch','settings','preset','names','error');
  MaxTail=2*1024*1024;
function Tail(const Path:string; Limit:Integer):RawByteString;
var S:TFileStream; Size:Int64; P:Integer;
begin
  S:=TFileStream.Create(Path,fmOpenRead or fmShareDenyNone);
  try
    Size:=S.Size;
    if Size>Limit then S.Seek(-Limit,soEnd) else Limit:=Size;
    SetLength(Result,Limit); if Limit>0 then S.ReadBuffer(Result[1],Limit);
    if Size>Limit then begin P:=Pos(#10,Result); if P=0 then Result:='' else Delete(Result,1,P) end;
  finally S.Free end;
end;
procedure RecordEvent(const Root:string; Event:TLauncherEvent);
var Path:string; Data:RawByteString; Guard:THandle;
begin
  if Root='' then Exit;
  Guard:=CreateMutexW(nil,False,'Local\BF1BotSrvLauncher.Events');
  if Guard=0 then Exit;
  try
    if not (WaitForSingleObject(Guard,100) in [WAIT_OBJECT_0,WAIT_ABANDONED]) then Exit;
    try
      try
        Path:=Root+'/.bf1bot-events.log';
        if FileExists(Path) then Data:=Tail(Path,64000) else Data:='';
        Data:=Data+FormatDateTime('yyyy-mm-dd hh:nn:ss',Now)+' '+Events[Event]+#10;
        WriteBytesAtomic(Path,Data);
      except on E:EInOutError do Exit; on E:EStreamError do Exit; on E:EOSError do Exit end;
    finally ReleaseMutex(Guard) end;
  finally CloseHandle(Guard) end;
end;
procedure AddRuntime(const Dir:string; Output:TStrings);
const Known:array[0..14] of string=('bots_level','alpha_infantry_spawn_actual','bots_spawn_wait',
  'navigation_goal','navigation_stuck','vault_result','route_local_recovery_result','vehicle_crew_request',
  'vehicle_occupancy_confirmed','mortar_native_shot','operations_retreat_phase_begin','support_begin',
  'native_round_phase','native_vehicle_census','setbot_command');
var S:TSearchRec; Path,Newest,Line:string; Stamp,NewestStamp:Int64;
  Lines:TStringList; Match:TRegExpr; Counts:array[0..14] of Integer; I,Total:Integer;
begin
  Output.Add('对局遥测（最近日志，最多 2 MiB）');
  Newest:=''; NewestStamp:=-1;
  Match:=TRegExpr.Create; Lines:=TStringList.Create;
  try
    Match.Expression:='^runtime_[0-9]+\.log$';
    Path:=IncludeTrailingPathDelimiter(Dir)+'reports/';
    if (Dir<>'') and (FindFirst(Path+'runtime_*.log',faAnyFile,S)=0) then try
      repeat
        if ((S.Attr and faDirectory)<>0) or not Match.Exec(S.Name) then Continue;
        Stamp:=S.Time;
        if (Stamp>NewestStamp) or ((Stamp=NewestStamp) and (S.Name>Newest)) then begin NewestStamp:=Stamp; Newest:=S.Name end;
      until FindNext(S)<>0;
    finally SysUtils.FindClose(S) end;
    if Newest='' then begin Output.Add('尚无对局遥测日志。'); Exit end;
    Lines.Text:=Tail(Path+Newest,MaxTail);
    Match.Expression:='^ms=[0-9]+ thread=[0-9]+ ([a-z0-9_]+)( |$)';
    FillChar(Counts,SizeOf(Counts),0); Total:=0;
    for Line in Lines do if Match.Exec(Line) then begin
      Inc(Total);
      for I:=Low(Known) to High(Known) do if Match.Match[1]=Known[I] then begin Inc(Counts[I]); Break end;
    end;
    Output.Add(Format('%s：识别到 %d 条事件。',[Newest,Total]));
    for I:=Low(Known) to High(Known) do if Counts[I]>0 then Output.Add(Format('%s = %d',[Known[I],Counts[I]]));
  finally Lines.Free; Match.Free end;
end;
procedure AddInstallLogs(const Dir:string; Output:TStrings);
var S:TSearchRec; Path,Line:string; M,Level:TRegExpr; L:TStringList; N,Warnings,Errors:Integer;
begin
  N:=0; Warnings:=0; Errors:=0;
  M:=TRegExpr.Create; Level:=TRegExpr.Create; L:=TStringList.Create;
  try
    M.Expression:='^operation-(install|uninstall|update_online|update_local)-[0-9a-fA-F]{32}\.jsonl$';
    Level.Expression:='"level"\s*:\s*"(error|warning|warn|critical)"'; Level.ModifierI:=True;
    Path:=IncludeTrailingPathDelimiter(Dir)+'bf1bot_logs/';
    if (Dir<>'') and (FindFirst(Path+'operation-*.jsonl',faAnyFile,S)=0) then try
      repeat
        if not M.Exec(S.Name) or ((S.Attr and faDirectory)<>0) then Continue;
        Inc(N); L.Text:=Tail(Path+S.Name,65536);
        for Line in L do if Level.Exec(Line) then
          if Pos('warn',LowerCase(Level.Match[1]))=1 then Inc(Warnings) else Inc(Errors);
      until (N>=32) or (FindNext(S)<>0);
    finally SysUtils.FindClose(S) end;
    Output.Add(Format('安装与更新日志：抽样 %d 个文件，警告 %d，错误 %d。',[N,Warnings,Errors]));
  finally L.Free; Level.Free; M.Free end;
end;
procedure BuildReport(const Root,Dir:string; Output:TStrings);
var L:TStringList; M:TRegExpr; Line,Path:string;
begin
  L:=TStringList.Create; M:=TRegExpr.Create;
  try
    DescribePatch(Dir,Output); Output.Add('');
    AddRuntime(Dir,Output); Output.Add('');
    AddInstallLogs(Root,Output); if not SameText(Root,Dir) then AddInstallLogs(Dir,Output);
    Output.Add('启动器操作记录');
    Path:=Root+'/.bf1bot-events.log';
    if FileExists(Path) then begin
      M.Expression:='^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d (launch|settings|preset|names|error)$';
      L.Text:=Tail(Path,64000);
      for Line in L do if M.Exec(Line) then Output.Add(Line);
    end;
  finally M.Free; L.Free end;
end;
procedure ExportReport(const Root,Dir,Dest:string);
var L:TStringList; Z:TZipper; Contents,Archive:TMemoryStream; B:RawByteString;
begin
  L:=TStringList.Create; Z:=TZipper.Create; Contents:=TMemoryStream.Create; Archive:=TMemoryStream.Create;
  try
    BuildReport(Root,Dir,L); B:=L.Text;
    if Length(B)>0 then Contents.WriteBuffer(B[1],Length(B));
    Contents.Position:=0; Z.Entries.AddFileEntry(Contents,'diagnostics.txt');
    Z.SaveToStream(Archive); SetLength(B,Archive.Size);
    Archive.Position:=0; Archive.ReadBuffer(B[1],Length(B));
    WriteBytesAtomic(Dest,B);
  finally Z.Free; Archive.Free; Contents.Free; L.Free end;
end;
end.
