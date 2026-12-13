program TestProxyDeployment;
{$mode objfpc}{$H+}{$codepage utf8}
uses Classes, SysUtils, Windows, zipper, fpjson, jsonparser, LocalFiles, GameGuard, ProxyFiles, ProxyStorage, ProxyDeployment;
var Root,Dir,ZipPath,Mode:string; MSK,Proxy,Other,Legacy:RawByteString; P:TProxyPlan;
  List:TStringList; Failed:Boolean; Lock:THandle; B:TSnapshot;

procedure Check(Ok:Boolean; const Msg:string);
begin if not Ok then raise Exception.Create(Msg) end;

// Minimal raw PE fixture for parser tests only. No executable code.
function Fixture(const Name:string):RawByteString;
const ExportNames:array[0..5] of string=('DirectInput8Create','DllCanUnloadNow','DllGetClassObject',
    'DllRegisterServer','DllUnregisterServer','GetdfDIJoystick');
var Data:RawByteString; I,N:Integer;
  procedure Put(P:Integer; V:LongWord);
  begin Move(V,Data[P+1],4) end;
  procedure PutName(P:Integer; const S:string);
  begin Move(S[1],Data[P+1],Length(S)) end;
begin
  Data:=StringOfChar(#0,2048);
  Put(0,$5a4d); Put($3c,64); Put(64,$4550); Put(68,$18664);
  Put(84,$200200f0); Put(88,$20b); Put(196,16);
  Put(200,512); Put(204,800); Put(340,512); Put(344,1536); Put(348,512);
  Put(524,660); Put(532,6); Put(536,6); Put(540,560); Put(544,600); Put(548,640);
  PutName(660,Name);
  N:=710;
  for I:=0 to 5 do begin
    Put(560+4*I,1450+I); Put(600+4*I,N); Put(640+2*I,I);
    PutName(N,ExportNames[I]); Inc(N,Length(ExportNames[I])+1);
  end;
  Result:=Data;
end;

procedure SaveZip(const Bytes:RawByteString);
var Z:TZipper; S:TStringStream;
begin
  Z:=TZipper.Create; S:=TStringStream.Create(Bytes);
  try
    Z.Entries.AddFileEntry(S,EntryName);
    Z.SaveToFile(ZipPath);
  finally Z.Free; S.Free end;
end;

function Plan(Op:TOperation; const Id:string=''):TProxyPlan;
begin Result:=PlanProxy(Root,Dir,Op,Id,ZipPath) end;

procedure ExpectRefusal(const APlan:TProxyPlan);
begin
  Failed:=False;
  try ExecuteProxy(APlan) except on E:Exception do Failed:=True end;
  Check(Failed,'unexpected write');
end;

procedure Verify(const A,M:RawByteString);
begin
  Check(not HasPendingChange(Dir),'unexpected pending');
  Check(FileExists(Dir+EntryName)=(A<>''),'entry existence');
  Check(FileExists(Dir+OriginalName)=(M<>''),'original existence');
  if A<>'' then Check(SameBytes(ReadBytes(Dir+EntryName,MaxDllSize),A),'entry content');
  if M<>'' then Check(SameBytes(ReadBytes(Dir+OriginalName,MaxDllSize),M),'original content');
  Check(ReadBytes(Dir+'config.txt')='untouched','config changed');
end;

procedure CheckSnapshots;
const OldId='20230101_000000_000_AABBCCDD';
var Id,Path,OldPath,Raw:string; J:TJSONObject; K:TSlot; HavePair:Boolean;
begin
  List:=TStringList.Create;
  try
    ListSnapshots(Dir,List);
    HavePair:=False;
    for Id in List do begin
      Path:=Dir+BackupDir+Id+'\';
      B:=LoadSnapshot(Dir,Id);
      Check((B.ZipHash<>'') and FileExists(Path+BackupName),'missing backup ZIP');
      for K in TSlot do begin
        Check(not FileExists(Path+Names[K]),'loose backup DLL');
        Check(not FileExists(Path+Names[K]+'.saved'),'duplicate saved DLL');
      end;
      if (B.Prior[entry].Kind=dkProxy) and IsOriginal(B.Prior[original]) then begin
        Check(SameBytes(Proxy,B.Prior[entry].Bytes) and SameBytes(MSK,B.Prior[original].Bytes),'ZIP contents');
        HavePair:=True;
      end;
    end;
    Check(HavePair,'missing two-file archive');

    // Recreate a pre-ZIP snapshot alongside the compressed history.
    Id:=List[0];
    Path:=Dir+BackupDir+Id+'\';
    B:=LoadSnapshot(Dir,Id);
    OldPath:=Dir+BackupDir+OldId+'\';
    Check(CreateDir(OldPath),'legacy folder');
    J:=GetJSON(ReadBytes(Path+'manifest.json')) as TJSONObject;
    try
      J.Delete('zip_sha256');
      J.Strings['id']:=OldId;
      Raw:=J.AsJSON;
    finally J.Free end;
    WriteBytesAtomic(OldPath+'manifest.json',Raw);
    WriteBytesAtomic(OldPath+'completed',OldId+' '+Digest(Raw));
    for K in TSlot do if B.Prior[K].Kind<>dkMissing then
      WriteBytesAtomic(OldPath+Names[K],B.Prior[K].Bytes);
    Check(LoadSnapshot(Dir,OldId).Prior[entry].Hash=B.Prior[entry].Hash,'legacy backup read');
    WriteBytesAtomic(OldPath+EntryName,'tampered');
    Failed:=False;
    try LoadSnapshot(Dir,OldId) except on E:Exception do Failed:=True end;
    Check(Failed,'tampered legacy snapshot');

    WriteBytesAtomic(Path+BackupName,'tampered');
    Failed:=False;
    try LoadSnapshot(Dir,Id) except on E:Exception do Failed:=True end;
    Check(Failed,'tampered ZIP');
    Verify(Proxy,MSK);
    Writeln('PASS: ZIP contents, duplicate cleanup, legacy backups and tamper checks');
  finally List.Free end;
end;

procedure Setup;
var Exe:RawByteString;
begin
  Check(CreateDir(Dir),'test directory already exists');
  Check(CheckedDirectory(Dir)=Dir,'normalized game path');
  Exe:=ReadBytes(ParamStr(0));
  WriteBytesAtomic(Dir+'bf1.exe',Exe);
  WriteBytesAtomic(Dir+'BF1OFFLINE.exe',Exe+'different digest');
  WriteBytesAtomic(Dir+'config.txt','untouched');
  WriteBytesAtomic(Dir+EntryName,MSK);
end;

begin
  SetMultiByteConversionCodePage(CP_UTF8);
  SetMultiByteRTLFileSystemCodePage(CP_UTF8);
  Mode:=ParamStr(1);
  Root:=ExtractFilePath(ExpandFileName(ParamStr(0)));
  Dir:=Root+'离线 测试\';
  ZipPath:=Root+'msk.zip';
  Proxy:=Fixture(EntryName);
  MSK:=Fixture('dinput8_3779779_v381.dll');
  Other:=Fixture('dinput8_1234_v382.dll');
  if Mode='fixture' then begin
    Check(CreateDir(Root+'proxy'),'fixture exists');
    WriteBytesAtomic(Root+'proxy\dinput8.dll',Proxy);
    WriteBytesAtomic(Root+'VERSION','1.0.0');
    WriteBytesAtomic(Root+'manifest.json','{"product":"BF1BotSrvLauncher","version":"1.0.0","files":{"proxy/dinput8.dll":"'+Digest(Proxy)+'"}}');
    Halt(0);
  end;
  if Mode='real' then begin
    MSK:=ReadOriginalZip(ParamStr(2)).Bytes;
    Legacy:=ReadDll(ParamStr(3)).Bytes;
    Root:=ParamStr(4);
    Proxy:=PackageProxy(Root).Bytes;
    Check(Identify(MSK).Kind=dkOriginal,'MSK sample');
    Setup;
    ExecuteProxy(Plan(opInstall)); Verify(Proxy,MSK);
    ExecuteProxy(Plan(opRestore)); Verify(MSK,'');
    WriteBytesAtomic(Dir+OriginalName,MSK);
    WriteBytesAtomic(Dir+EntryName,Legacy);
    ExecuteProxy(Plan(opUpdate)); Verify(Proxy,MSK);
    List:=TStringList.Create;
    try
      ListSnapshots(Dir,List);
      ExecuteProxy(Plan(opPrevious,List[0])); Verify(Legacy,MSK);
    finally List.Free end;
    ExecuteProxy(Plan(opRestore)); Verify(MSK,MSK);
    Writeln('PASS: real MSK archive, packaged proxy, legacy update, rollback and manual copy preservation');
    Halt(0);
  end;
  if Mode='recover' then begin
    Check(HasPendingChange(Dir),'missing journal');
    Failed:=False;
    try Lock:=AcquireGameLock(Dir); ReleaseGameLock(Lock) except on E:Exception do Failed:=True end;
    Check(Failed,'pending lock');
    if ParamStr(2)='partial' then begin
      P:=Plan(opRecover);
      WriteBytesAtomic(Dir+EntryName,'external');
      ExpectRefusal(P);
      Check(HasPendingChange(Dir) and (ReadBytes(Dir+EntryName)='external'),'external change overwritten');
      WriteBytesAtomic(Dir+EntryName,MSK);
    end;
    ExecuteProxy(Plan(opRecover));
    if ParamStr(2)='partial' then Verify(MSK,'') else Verify(Proxy,MSK);
    Writeln('PASS: crash recovery ',ParamStr(2)); Halt(0);
  end;
  Setup;
  if Mode='stop' then begin
    TestFailure:='stop-'+ParamStr(2);
    ExecuteProxy(Plan(opInstall)); Halt(1);
  end;
  Check(Mode='test','unknown mode');
  Check(Digest('abc')='BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD','sha256');
  Check(Identify(Copy(MSK,1,775)).Kind=dkUnknown,'truncated DLL');
  Check(Identify(Fixture('thirdparty.dll')).Kind=dkUnknown,'foreign DLL');
  Check(Identify(Other).Kind=dkCompare,'new name');
  P:=Plan(opInstall);
  Check(P.Warning<>'','risk confirmation');
  Lock:=CreateFileW(PWideChar(UTF8Decode(Dir+EntryName)),GENERIC_READ,FILE_SHARE_READ,nil,
    OPEN_EXISTING,0,0);
  Check(Lock<>INVALID_HANDLE_VALUE,'lock fixture');
  try ExpectRefusal(P) finally CloseHandle(Lock) end;
  Verify(MSK,'');
  WriteBytesAtomic(Root+'proxy\dinput8.dll',Other);
  ExpectRefusal(P); Verify(MSK,'');
  WriteBytesAtomic(Root+'proxy\dinput8.dll',Proxy);
  P:=Plan(opInstall);
  WriteBytesAtomic(Dir+'BF1OFFLINE.exe',ReadBytes(ParamStr(0)));
  ExpectRefusal(P); Verify(MSK,'');
  P:=Plan(opInstall);
  WriteBytesAtomic(Dir+EntryName,'foreign');
  ExpectRefusal(P); Verify('foreign','');
  WriteBytesAtomic(Dir+EntryName,Other);
  SaveZip(MSK);
  Failed:=False;
  try P:=Plan(opInstall) except on E:Exception do Failed:=True end;
  Check(Failed,'ZIP mismatch');
  SaveZip(Other);
  P:=Plan(opInstall);
  Check(P.Warning<>'','ZIP risk confirmation');
  WriteBytesAtomic(Dir+EntryName,MSK);
  WriteBytesAtomic(Dir+OriginalName,Other);
  Check(InspectProxy(Root,Dir).Primary=opNone,'mixed originals');
  SysUtils.DeleteFile(Dir+OriginalName);
  P:=Plan(opInstall);
  TestFailure:='backup'; ExpectRefusal(P); Verify(MSK,'');
  TestFailure:=OriginalName; ExpectRefusal(P); Verify(MSK,'');
  TestFailure:='';
  ExecuteProxy(Plan(opInstall)); Verify(Proxy,MSK);
  Check(InspectProxy(Root,Dir).Primary=opNone,'duplicate install');
  SysUtils.DeleteFile(Root+'manifest.json');
  ExecuteProxy(Plan(opRestore)); Verify(MSK,'');
  Check(InspectProxy(Root,Dir).Primary=opNone,'missing manifest');
  Check(RenameFile(Dir+EntryName,Dir+OriginalName),'manual rename');
  ExecuteProxy(Plan(opRestore)); Verify(MSK,MSK);
  WriteBytesAtomic(Dir+EntryName,Proxy);
  SysUtils.DeleteFile(Dir+OriginalName);
  SaveZip(MSK);
  ExecuteProxy(Plan(opRepair)); Verify(Proxy,MSK);
  CheckSnapshots;
  Writeln('PASS: proxy identity, risk, ZIP, conflicts, stale confirmation, rollback, install, restore, repair and backup tamper');
end.
