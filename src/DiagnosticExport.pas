unit DiagnosticExport;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes,SysUtils;
type TLauncherEvent=(leLaunch,leSettings,lePreset,leNames,leError);
procedure RecordEvent(const Root:string; Event:TLauncherEvent);
procedure BuildReport(const Root,Dir:string; Output:TStrings; const RuntimePath:string='');
procedure ExportReport(const Root,Dir,Dest:string; const RuntimePath:string='');
implementation
uses Windows,RegExpr,Zipper,LocalFiles,InstallationReport,RuntimeAnalysis;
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
function LatestRuntime(const Dir:string):string;
var S:TSearchRec; Root:string; Stamp:Int64; R:TRegExpr;
begin
  Result:=''; if Dir='' then Exit;
  Root:=IncludeTrailingPathDelimiter(Dir)+'reports/'; Stamp:=-1;
  R:=TRegExpr.Create;
  try
    R.Expression:='^runtime_[0-9]+\.log$';
    if FindFirst(Root+'runtime_*.log',faAnyFile,S)=0 then try
      repeat
        if ((S.Attr and faDirectory)=0) and R.Exec(S.Name) and
          ((S.Time>Stamp) or ((S.Time=Stamp) and (Root+S.Name>Result))) then begin
          Stamp:=S.Time; Result:=Root+S.Name;
        end;
      until FindNext(S)<>0;
    finally SysUtils.FindClose(S) end;
  finally R.Free end;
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
procedure BuildReport(const Root,Dir:string; Output:TStrings; const RuntimePath:string);
var L:TStringList; M:TRegExpr; Line,Path,ProxyDir:string;
begin
  L:=TStringList.Create; M:=TRegExpr.Create;
  try
    Path:=RuntimePath; if Path='' then Path:=LatestRuntime(Dir);
    if Path='' then begin DescribePatch(Dir,Output); Output.Add('尚无对局遥测日志。') end
    else begin
      ProxyDir:=ExtractFileDir(ExpandFileName(Path));
      if not FileExists(ProxyDir+'/bf1bot_patch.log') and SameText(ExtractFileName(ProxyDir),'reports') then
        ProxyDir:=ExtractFileDir(ProxyDir);
      DescribePatch(ProxyDir,Output,RuntimePID(Path)); Output.Add('');
      AnalyzeRuntime(Path,Output);
    end;
    Output.Add('');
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
procedure ExportReport(const Root,Dir,Dest:string; const RuntimePath:string);
var L:TStringList; Z:TZipper; Contents,Archive:TMemoryStream; B:RawByteString;
begin
  L:=TStringList.Create; Z:=TZipper.Create; Contents:=TMemoryStream.Create; Archive:=TMemoryStream.Create;
  try
    BuildReport(Root,Dir,L,RuntimePath); B:=L.Text;
    if Length(B)>0 then Contents.WriteBuffer(B[1],Length(B));
    Contents.Position:=0; Z.Entries.AddFileEntry(Contents,'diagnostics.txt');
    Z.SaveToStream(Archive); SetLength(B,Archive.Size);
    Archive.Position:=0; Archive.ReadBuffer(B[1],Length(B));
    WriteBytesAtomic(Dest,B);
  finally Z.Free; Archive.Free; Contents.Free; L.Free end;
end;
end.
