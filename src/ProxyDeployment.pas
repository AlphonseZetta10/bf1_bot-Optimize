unit ProxyDeployment;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils, ProxyFiles, ProxyStorage;
type
  TOperation=(opNone,opInstall,opUpdate,opRestore,opPrevious,opRepair,opRecover);
  TProxyState=record
    Root,Dir,Key,GameId,OfflineId,Summary,Reason,PackageError,BackupId:string;
    Files:TPair;
    Package:TDll;
    Primary:TOperation;
    CanRestore,Pending,Ready,NeedZip,Current:Boolean;
  end;
  TProxyPlan=record
    Operation:TOperation;
    Root,Dir,Key,Archive,Id,Proof,Summary,Warning,Source,Stamp:string;
    Prior,Target:TPair;
  end;
const ActionTitles:array[TOperation] of string=('安装补丁','安装补丁','更新补丁','恢复原版 MSK',
    '回到所选代理','修复原件','恢复操作');
function InspectProxy(const Root,Dir:string):TProxyState;
function ProxyDetails(const State:TProxyState):string;
function PlanProxy(const Root,Dir:string; Op:TOperation; const Id,Archive:string):TProxyPlan;
function ExecuteProxy(const Plan:TProxyPlan):string;
implementation
uses Windows, LocalFiles, InstallationReport, GameGuard, RegExpr;

function Describe(const D:TDll):string;
begin
  Result:=D.Description;
  if D.Kind=dkMissing then Exit;
  Result:=Result+'  ·  '+IntToStr(Length(D.Bytes))+' 字节';
  if D.InternalName<>'' then Result:=Result+'  ·  '+D.InternalName;
  Result:=Result+LineEnding+'SHA-256  '+D.Hash;
end;

function ProxyDetails(const State:TProxyState):string;
var Log:TStringList; K:TSlot;
begin
  Result:=State.Dir+LineEnding+State.Summary+LineEnding+State.Reason+LineEnding;
  if State.Key='' then Exit;
  Result:=Result+LineEnding+'bf1.exe  '+ComponentStatus(State.Dir,'bf1.exe')+LineEnding+
    'BF1OFFLINE.exe  '+ComponentStatus(State.Dir,'BF1OFFLINE.exe')+LineEnding+
    'navigation.bf1pack  '+ComponentStatus(State.Dir,'navigation.bf1pack')+LineEnding;
  for K in TSlot do Result:=Result+LineEnding+Names[K]+'  '+Describe(State.Files[K])+LineEnding;
  Result:=Result+LineEnding+'随包代理  '+State.PackageError;
  if State.PackageError='' then Result:=Result+Describe(State.Package);
  Result:=Result+LineEnding+LineEnding+'代理备份  '+State.Dir+BackupDir+LineEnding+
    LineEnding+'最近日志（可能来自此前安装，不能证明当前文件已生效）'+LineEnding;
  Log:=TStringList.Create;
  try
    try DescribePatch(State.Dir,Log); Result:=Result+Log.Text
    except on E:Exception do Result:=Result+'暂时无法读取日志。' end;
  finally Log.Free end;
end;

function RulesStatus(const Dir:string):string;
var Data:string;
begin
  Result:='规则待配置，请保存玩法预设';
  try
    Data:=ReadBytes(Dir+'bf1bot_patches.txt');
    if ExecRegExpr('(?mi)^\s*0x[0-9a-f]+\s*\|\s*([0-9a-f]{2}\s*)+\|\s*([0-9a-f]{2}\s*)+\|',Data) then
      Result:='已检测到规则，运行结果请查看「诊断」';
  except on E:Exception do Exit end;
end;

function FindOriginal(const Dir:string):string;
var Id:string; List:TStringList; B:TSnapshot;
begin
  Result:='';
  List:=TStringList.Create;
  try
    ListSnapshots(Dir,List);
    for Id in List do begin
      try B:=LoadSnapshot(Dir,Id) except on E:Exception do Continue end;
      if (B.Prior[original].Kind=dkOriginal) or (B.Prior[entry].Kind=dkOriginal) then Exit(Id);
    end;
  finally List.Free end;
end;

function InspectProxy(const Root,Dir:string):TProxyState;
var A,M:TDll; Exe,Offline:string; Candidate:TOperation;
begin
  Result:=Default(TProxyState);
  Result.Root:=Root;
  Result.Summary:='请选择游戏目录';
  if Dir='' then Exit;
  Result.Dir:=IncludeTrailingPathDelimiter(Dir);
  try
    Result.Pending:=HasPendingChange(Dir);
    Result.Dir:=CheckedDirectory(Dir);
    Result.Key:=DirectoryKey(Result.Dir);
    Result.Files:=ReadPair(Result.Dir);
    A:=Result.Files[entry];
    M:=Result.Files[original];
    try Result.Package:=PackageProxy(Root)
    except on E:Exception do Result.PackageError:=E.Message end;
    if Result.Pending or (A.Kind<>dkMissing) or (M.Kind<>dkMissing) then
      try CheckGameStopped(Result.Dir)
      except on E:Exception do begin
        Result.Summary:='暂时无法切换代理';
        Result.Reason:=E.Message;
        Exit;
      end end;
    if Result.Pending then begin
      Result.Summary:='存在未完成的代理操作，请先恢复';
      Result.Primary:=opRecover;
      Exit;
    end;
    Exe:=ComponentStatus(Dir,'bf1.exe');
    Offline:=ComponentStatus(Dir,'BF1OFFLINE.exe');
    if Exe='已找到 · x64' then Result.GameId:=FileIdentity(Result.Dir+'bf1.exe');
    if Offline='已找到 · x64' then Result.OfflineId:=FileIdentity(Result.Dir+'BF1OFFLINE.exe');
    Result.Ready:=(Result.GameId<>'') and (Result.OfflineId<>'');
    if Result.GameId='' then Result.Reason:='bf1.exe '+Exe;
    if Result.OfflineId='' then Result.Reason:='BF1OFFLINE.exe '+Offline;
    if (A.Kind=dkUnknown) or (M.Kind in [dkProxy,dkUnknown]) or
       (IsOriginal(A) and IsOriginal(M) and (A.Hash<>M.Hash)) then begin
      Result.Summary:='DLL 未识别或角色冲突，已停止自动操作';
      Exit;
    end;
    if (A.Kind=dkMissing) and (M.Kind=dkMissing) then begin
      Result.Summary:='未找到 MSK 原件，请先安装离线模组';
      Exit;
    end;
    Result.NeedZip:=(A.Kind=dkCompare) or (M.Kind=dkCompare);
    if (A.Kind=dkProxy) and (M.Kind=dkMissing) then begin
      Result.Summary:='代理缺少 MSK 原件';
      Result.BackupId:=FindOriginal(Result.Dir);
      Result.NeedZip:=Result.BackupId='';
      if Result.Ready then Result.Primary:=opRepair;
      Exit;
    end;
    Result.CanRestore:=(A.Kind in [dkMissing,dkProxy]) and IsOriginal(M);
    if IsOriginal(A) then begin
      Candidate:=opInstall;
      Result.Summary:=A.Description;
    end else if A.Kind=dkMissing then begin
      Candidate:=opInstall;
      Result.Summary:='入口缺失，可恢复原版或安装补丁';
    end else begin
      Candidate:=opUpdate;
      Result.Current:=A.Hash=BundledDigest;
      if Result.Current then Candidate:=opNone;
      if Result.Current then Result.Summary:='当前代理已安装'
      else Result.Summary:=A.Description+' 已安装';
      if Result.Ready then Result.Reason:=RulesStatus(Result.Dir);
    end;
    if not Result.Ready then Exit;
    if (Result.PackageError<>'') and not Result.Current then begin
      Result.Reason:=Result.PackageError;
      Exit;
    end;
    if Result.NeedZip then Result.Reason:='操作前需选择原始 MSK 压缩包对照';
    if (A.Kind=dkSimilar) or (M.Kind=dkSimilar) then Result.Reason:='兼容性未验证，需确认来源';
    Result.Primary:=Candidate;
  except on E:Exception do begin
    Result.Primary:=opNone;
    Result.CanRestore:=False;
    Result.Ready:=False;
    Result.Summary:='代理管理不可用';
    Result.Reason:=E.Message;
  end end;
end;

function ShortHash(const D:TDll):string;
begin
  if D.Kind=dkMissing then Exit('无');
  Result:=D.Description+' ['+Copy(D.Hash,1,12)+']';
end;

function PlanProxy(const Root,Dir:string; Op:TOperation; const Id,Archive:string):TProxyPlan;
var S:TProxyState; B:TSnapshot; M,Z:TDll; K:TSlot; Proof:string; Space:Int64;
begin
  S:=InspectProxy(Root,Dir);
  if (Op=opNone) or ((Op<>S.Primary) and not ((Op=opRestore) and S.CanRestore) and
     not ((Op=opPrevious) and S.Ready and not S.Pending and S.CanRestore and (S.Files[entry].Kind=dkProxy))) then
    raise Exception.Create('当前状态不允许此操作。'+S.Summary+' '+S.Reason);
  Result:=Default(TProxyPlan);
  Result.Dir:=S.Dir;
  Result.Key:=S.Key;
  Result.Root:=Root;
  Result.Operation:=Op;
  Result.Id:=Id;
  Result.Archive:=Archive;
  Result.Prior:=S.Files;
  Result.Target:=S.Files;
  Result.Summary:='游戏目录  '+S.Dir+LineEnding+LineEnding;
  Proof:=S.Key+S.GameId+S.OfflineId+IntToStr(Ord(Op));
  M:=S.Files[original];
  if IsOriginal(S.Files[entry]) then M:=S.Files[entry];
  if S.NeedZip then begin
    Z:=ReadOriginalZip(Archive);
    if (Op<>opRepair) and not SameBytes(Z.Bytes,M.Bytes) then
      raise Exception.Create('原始压缩包中的 DLL 与本地文件不同，已取消。');
    Result.Source:='MSK ZIP '+Z.Hash;
    Result.Summary:=Result.Summary+'原包  '+Archive+LineEnding;
  end;
  case Op of
    opInstall,opUpdate:begin
      Result.Target[entry]:=S.Package;
      Result.Target[original]:=M;
      Proof:=Proof+S.Package.Identity;
      Result.Summary:=Result.Summary+'代理来源  '+Root+'\proxy\dinput8.dll'+LineEnding;
      if Result.Source='' then Result.Source:='package';
    end;
    opRestore:begin
      Result.Target[entry]:=M;
      Result.Source:=OriginalName;
      if OwnsCopy(S.Dir,M) then Result.Target[original]:=Default(TDll);
    end;
    opPrevious:begin
      B:=LoadSnapshot(S.Dir,Id);
      if (B.Prior[entry].Kind<>dkProxy) or (B.Prior[original].Hash<>M.Hash) or
         (B.Prior[entry].Hash=S.Files[entry].Hash) then
        raise Exception.Create('此备份没有与当前 MSK 原件配对的其他已知代理。');
      Result.Target[entry]:=B.Prior[entry];
      Result.Source:=B.Stamp;
      Result.Summary:=Result.Summary+'代理备份  '+B.Id+LineEnding;
    end;
    opRepair:begin
      if S.NeedZip then M:=Z
      else begin
        B:=LoadSnapshot(S.Dir,S.BackupId);
        M:=B.Prior[original];
        if M.Kind<>dkOriginal then M:=B.Prior[entry];
        Result.Source:=B.Stamp;
        Result.Summary:=Result.Summary+'原件来自备份  '+B.Id+LineEnding;
      end;
      Result.Target[original]:=M;
    end;
    opRecover:begin
      B:=PendingSnapshot(S.Dir);
      Result.Stamp:=B.Stamp;
      Result.Source:=B.Stamp;
      Result.Summary:=Result.Summary+'上次操作  '+B.Action+LineEnding;
      if (B.Target[entry]<>S.Files[entry].Hash) or (B.Target[original]<>S.Files[original].Hash) then
        Result.Target:=B.Prior;
    end;
  end;
  if (Op<>opRecover) and (M.Kind in [dkSimilar,dkCompare]) then begin
    Result.Warning:='MSK 内部名称 '+M.InternalName+'，六项导出接口齐全。';
    if M.Kind=dkCompare then Result.Warning:=Result.Warning+'已与所选原包逐字节核对。';
    Result.Warning:=Result.Warning+LineEnding+'文件来源和兼容性未经验证，可能导致游戏崩溃。仅在信任原件时继续。';
  end;
  Space:=0;
  for K in TSlot do begin
    Proof:=Proof+'|'+S.Files[K].Identity+S.Files[K].Hash+'>'+Result.Target[K].Hash;
    Result.Summary:=Result.Summary+LineEnding+Names[K]+'  '+ShortHash(S.Files[K]);
    if S.Files[K].Hash=Result.Target[K].Hash then Result.Summary:=Result.Summary+'（保持不变）'
    else if Result.Target[K].Kind=dkMissing then Result.Summary:=Result.Summary+' → 移入备份'
    else Result.Summary:=Result.Summary+' → '+ShortHash(Result.Target[K]);
    Result.Summary:=Result.Summary+LineEnding;
    Inc(Space,2*(Length(S.Files[K].Bytes)+Length(Result.Target[K].Bytes)));
  end;
  if Op=opRecover then Space:=0;
  Preflight(S.Dir,S.Files,Space);
  Result.Summary:=Result.Summary+LineEnding+'备份位置  '+S.Dir+BackupDir;
  if Op=opRecover then Result.Summary:=Result.Summary+B.Id;
  Result.Proof:=Digest(Proof+Result.Source);
end;

function ExecuteProxy(const Plan:TProxyPlan):string;
var Guard:THandle; P:TProxyPlan;
begin
  Guard:=AcquireGameLock(Plan.Dir,Plan.Operation=opRecover);
  try
    P:=PlanProxy(Plan.Root,Plan.Dir,Plan.Operation,Plan.Id,Plan.Archive);
    if P.Proof<>Plan.Proof then raise Exception.Create('文件或目录已变化，请重新确认。');
    if P.Operation=opRecover then begin
      Recover(P.Dir,P.Stamp);
      Result:='已核对并结束未完成的操作。';
    end else begin
      Result:=ApplyPair(P.Dir,P.Key,ActionTitles[P.Operation],P.Source,P.Prior,P.Target);
      Result:=ActionTitles[P.Operation]+'完成，备份编号 '+Result;
    end;
  finally ReleaseGameLock(Guard) end;
end;
end.
