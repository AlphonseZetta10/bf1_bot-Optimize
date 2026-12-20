program TestInstallationReport;
{$mode objfpc}{$H+}{$codepage utf8}
uses SysUtils, LocalFiles, InstallationReport;

// Minimal raw PE fixture for parser tests only. No executable code.
function Fixture(const Name:string; VirtualEntry:LongWord=0;
  Executable:Boolean=True; ImageSize:LongWord=8192):RawByteString;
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
  if VirtualEntry<>0 then begin
    // Second section has no raw bytes. The export table stays in the first.
    Put(68,$28664); Put(144,ImageSize); Put(148,512);
    Put(376,512); Put(380,4096);
    if Executable then Put(404,$60000020);
    for I:=0 to 5 do Put(560+4*I,VirtualEntry+I);
  end;
  Result:=Data;
end;


const NewDll='dinput8_261207_v255.dll';
var Dir,Path:string; Id:TGUID; Data:RawByteString;
begin
  if ParamStr(1)='--fixture' then begin
    WriteBytesAtomic(ExtractFilePath(ParamStr(0))+'sample.bin',Fixture('dinput8_3779779_v381.dll'));
    Halt(0);
  end;
  CreateGUID(Id);
  Dir:=GetTempDir+GUIDToString(Id);
  CreateDir(Dir);
  Path:=Dir+'/dinput8.dll';
  try
    if InspectInstallation(Dir).Issue='' then Halt(1);
    WriteBytesAtomic(Dir+'/BF1OFFLINE.exe',ReadBytes(ParamStr(0)));
    WriteBytesAtomic(Path,Fixture('dinput8_5161504_v400.dll'));
    if Pos('bf1_no_drm.exe',InspectInstallation(Dir).Issue)=0 then Halt(6);
    DeleteFile(Path);
    WriteBytesAtomic(Dir+'/bf1_no_drm.exe',ReadBytes(ParamStr(0)));
    if InspectInstallation(Dir).Issue='' then Halt(2);
    WriteBytesAtomic(Path,'invalid');
    if InspectInstallation(Dir).Issue='' then Halt(3);
    WriteBytesAtomic(Path,Fixture('dinput8.dll'));
    if InspectInstallation(Dir).Issue='' then Halt(4);
    WriteBytesAtomic(Path,Fixture('dinput8_3779779_v381.dll'));
    if InspectInstallation(Dir).Issue<>'' then Halt(5);
    WriteBytesAtomic(Path,Fixture(NewDll,4096));
    if InspectInstallation(Dir).Issue<>'' then Halt(7);
    WriteBytesAtomic(Path,Fixture(NewDll,4096,False));
    if InspectInstallation(Dir).Issue='' then Halt(8);
    WriteBytesAtomic(Path,Fixture(NewDll,4603));
    if InspectInstallation(Dir).Issue='' then Halt(9);
    WriteBytesAtomic(Path,Fixture(NewDll,4096,True,4096));
    if InspectInstallation(Dir).Issue='' then Halt(10);
    Data:=Fixture(NewDll,4096);
    Data[545]:=#0; Data[546]:=#$10; // name table cannot be virtual-only
    WriteBytesAtomic(Path,Data);
    if InspectInstallation(Dir).Issue='' then Halt(11);
    Data:=Fixture(NewDll,4096);
    FillChar(Data[561],4,0);
    WriteBytesAtomic(Path,Data);
    if InspectInstallation(Dir).Issue='' then Halt(12);
  finally
    DeleteFile(Path);
    DeleteFile(Dir+'/bf1_no_drm.exe');
    DeleteFile(Dir+'/BF1OFFLINE.exe');
    RemoveDir(Dir);
  end;
  Writeln('PASS: offline executable and stock MSK component checks');
end.
