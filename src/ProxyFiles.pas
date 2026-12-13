unit ProxyFiles;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils;
const
  EntryName='dinput8.dll';
  OriginalName='bf1bot.dll';
  MaxDllSize=64*1024*1024;
  MaxBackupSize=2*MaxDllSize+1024*1024;
  BundledDigest={$I %BF1BOT_PROXY_SHA256%};
type
  TDllKind=(dkMissing,dkOriginal,dkSimilar,dkCompare,dkProxy,dkUnknown);
  TDll=record
    Kind:TDllKind;
    Hash,InternalName,Description,Identity:string;
    Bytes:RawByteString;
  end;
function Digest(const Data:RawByteString):string;
function Identify(const Data:RawByteString):TDll;
function ReadDll(const Path:string):TDll;
function FileIdentity(const Path:string; Exclusive:Boolean=False):string;
function ReadOriginalZip(const Path:string):TDll;
function BackupZip(const A,M:TDll):RawByteString;
procedure ReadBackupZip(const Path,Hash:string; out A,M:TDll);
function PackageProxy(const Root:string):TDll;
function IsOriginal(const D:TDll):Boolean;
implementation
uses Windows, RegExpr, fpjson, jsonparser, zipper, LocalFiles, GameGuard;
const
  FILE_FLAG_OPEN_REPARSE_POINT=$00200000;
  Sample='4516018D57128B9F563F332DD0148BAFB064581558170DB6907C097C8C10285E';
  Legacy='ED4123B7558D142145DBCC270542092101DE53EDE180B97A1043061709B53210';
  Release1='2AB0733C1CD80DF925E4E9094B2D5A80A375CF91099C0BD0C1DC442C24902BF5';
  Reissue1='BF8169A5F1089CAF86D4621BF98AB69CE00C6A0990D37E848933E2810CC41D6A';
  Release43c9853='89526A1325A358E581E2DCAFE476E14245EDC52D8B64B3C8AEEE28827300C40C';

function CryptAcquireContextW(out C:PtrUInt; Container,Provider:PWideChar; Typ,Flags:DWORD):BOOL; stdcall; external 'advapi32.dll';
function CryptCreateHash(C:PtrUInt; Alg:DWORD; Key:PtrUInt; Flags:DWORD; out H:PtrUInt):BOOL; stdcall; external 'advapi32.dll';
function CryptHashData(H:PtrUInt; Data:Pointer; Size,Flags:DWORD):BOOL; stdcall; external 'advapi32.dll';
function CryptGetHashParam(H:PtrUInt; Param:DWORD; Data:Pointer; var Size:DWORD; Flags:DWORD):BOOL; stdcall; external 'advapi32.dll';
function CryptDestroyHash(H:PtrUInt):BOOL; stdcall; external 'advapi32.dll';
function CryptReleaseContext(C:PtrUInt; Flags:DWORD):BOOL; stdcall; external 'advapi32.dll';

function Digest(const Data:RawByteString):string;
var C,H:PtrUInt; Bytes:array[0..31] of Byte; Size:DWORD; B:Byte;
begin
  Result:='';
  if not CryptAcquireContextW(C,nil,nil,24,$F0000000) then RaiseLastOSError;
  try
    if not CryptCreateHash(C,$800c,0,0,H) then RaiseLastOSError;
    try
      Size:=SizeOf(Bytes);
      if not CryptHashData(H,Pointer(Data),Length(Data),0) or
         not CryptGetHashParam(H,2,@Bytes,Size,0) then RaiseLastOSError;
      if Size<>SizeOf(Bytes) then raise Exception.Create('SHA-256 校验失败。');
      for B in Bytes do Result:=Result+IntToHex(B,2);
    finally CryptDestroyHash(H) end;
  finally CryptReleaseContext(C,0) end;
end;

function FileIdentity(const Path:string; Exclusive:Boolean):string;
var H:THandle; Info:BY_HANDLE_FILE_INFORMATION; Share:DWORD;
begin
  Share:=FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE;
  if Exclusive then Share:=0;
  H:=CreateFileW(PWideChar(UTF8Decode(Path)),GENERIC_READ,Share,nil,OPEN_EXISTING,
    FILE_FLAG_OPEN_REPARSE_POINT,0);
  if H=INVALID_HANDLE_VALUE then RaiseLastOSError;
  try
    if not GetFileInformationByHandle(H,Info) then RaiseLastOSError;
    if (Info.nNumberOfLinks<>1) or
       ((Info.dwFileAttributes and (FILE_ATTRIBUTE_DIRECTORY or FILE_ATTRIBUTE_REPARSE_POINT))<>0) then
      raise Exception.Create('不支持链接或特殊文件：'+Path);
    if Exclusive and ((Info.dwFileAttributes and FILE_ATTRIBUTE_READONLY)<>0) then
      raise Exception.Create('文件为只读：'+Path);
    Result:=IntToHex(Info.dwVolumeSerialNumber,8)+IntToHex(Info.nFileIndexHigh,8)+
      IntToHex(Info.nFileIndexLow,8)+IntToHex(Info.ftLastWriteTime.dwHighDateTime,8)+
      IntToHex(Info.ftLastWriteTime.dwLowDateTime,8)+IntToHex(Info.nFileSizeLow,8);
  finally CloseHandle(H) end;
end;

type EInvalidImage=class(Exception);
// Parse raw PE data without mapping code into the launcher. Offsets here are zero-based.
function ExportIdentity(const Data:RawByteString):string;
const Required:array[0..5] of string=('DirectInput8Create','DllCanUnloadNow',
  'DllGetClassObject','DllRegisterServer','DllUnregisterServer','GetdfDIJoystick');
var PE,Sections,Count,Exp,Names,Ordinals,Funcs,N,F,I,J,OrdIndex,Base,Size:Int64;
  Found:set of 0..5; Name:string;
  procedure Require(Value:Boolean);
  begin
    if not Value then raise EInvalidImage.Create('无效的 x64 DLL 或导出表');
  end;
  function U16(P:Int64):Word;
  begin
    Require((P>=0) and (P+2<=Length(Data)));
    Move(Data[P+1],Result,2);
  end;
  function U32(P:Int64):Int64;
  var V:Cardinal;
  begin
    Require((P>=0) and (P+4<=Length(Data)));
    Move(Data[P+1],V,4);
    Result:=V;
  end;
  function Offset(RVA,Len:Int64):Int64;
  var K,P,Delta:Int64;
  begin
    for K:=0 to Count-1 do begin
      P:=Sections+K*40;
      Delta:=RVA-U32(P+12);
      if (Delta<0) or (Delta+Len>U32(P+16)) then Continue;
      Result:=U32(P+20)+Delta;
      Require((RVA<>0) and (Result+Len<=Length(Data)));
      Exit;
    end;
    raise EInvalidImage.Create('导出目录越界');
  end;
  function ReadName(RVA:Int64):string;
  var P,L:Int64;
  begin
    P:=Offset(RVA,1);
    L:=0;
    while (P+L<Length(Data)) and (Data[P+L+1]<>#0) do begin
      Require((L<255) and (Data[P+L+1] in [#32..#126]));
      Inc(L);
    end;
    Require((L>0) and (Offset(RVA,L+1)=P));
    Result:=Copy(Data,P+1,L);
  end;
begin
  Require(U16(0)=$5A4D);
  PE:=U32($3c);
  Require((PE>=64) and (U32(PE)=$4550) and (U16(PE+4)=$8664) and
    ((U16(PE+22) and $2002)=$2002) and (U16(PE+24)=$20B) and
    (U16(PE+20)>=120) and (U32(PE+132)>0));
  Count:=U16(PE+6);
  Sections:=PE+24+U16(PE+20);
  Require((Count>0) and (Count<=96) and (Sections+40*Count<=Length(Data)));
  for I:=0 to Count-1 do begin
    J:=Sections+I*40;
    Require(U32(J+20)+U32(J+16)<=Length(Data));
  end;
  Base:=U32(PE+136);
  Size:=U32(PE+140);
  Require(Size>=40);
  Exp:=Offset(Base,Size);
  Result:=ReadName(U32(Exp+12));
  F:=U32(Exp+20);
  N:=U32(Exp+24);
  Require((N>=6) and (N<=4096) and (F<=65536) and (F>0));
  Funcs:=Offset(U32(Exp+28),4*F);
  Names:=Offset(U32(Exp+32),4*N);
  Ordinals:=Offset(U32(Exp+36),2*N);
  Found:=[];
  for I:=0 to N-1 do begin
    Name:=ReadName(U32(Names+4*I));
    OrdIndex:=U16(Ordinals+2*I);
    Require(OrdIndex<F);
    Offset(U32(Funcs+4*OrdIndex),1);
    for J:=0 to High(Required) do if Name=Required[J] then Include(Found,J);
  end;
  Require(Found=[0..5]);
end;

function Identify(const Data:RawByteString):TDll;
begin
  Result:=Default(TDll);
  Result.Bytes:=Data;
  Result.Hash:=Digest(Data);
  Result.Kind:=dkUnknown;
  try
    Result.InternalName:=ExportIdentity(Data);
  except on E:EInvalidImage do begin Result.Description:=E.Message; Exit end end;
  if (Result.Hash=Legacy) or (Result.Hash=Release1) or (Result.Hash=Reissue1) or
     (Result.Hash=Release43c9853) or (Result.Hash=BundledDigest) then begin
    Result.Kind:=dkProxy;
    if Result.Hash=Legacy then Result.Description:='项目代理 v0.5.21'
    else if Result.Hash=BundledDigest then Result.Description:='本次构建的代理'
    else Result.Description:='项目代理 v1.0.0';
  end else if Result.Hash=Sample then begin
    Result.Kind:=dkOriginal;
    Result.Description:='MSK 原件已核对';
  end else if SameText(Result.InternalName,'dinput8_3779779_v381.dll') then begin
    Result.Kind:=dkSimilar;
    Result.Description:='符合 MSK 特征，兼容性未验证';
  end else if ExecRegExpr('^dinput8_[0-9]+_v[0-9]+\.dll$',LowerCase(Result.InternalName)) then begin
    Result.Kind:=dkCompare;
    Result.Description:='疑似其他 MSK 版本，需原包对照';
  end else Result.Description:='未知或第三方 DLL，禁止覆盖';
end;

function IsOriginal(const D:TDll):Boolean;
begin Result:=D.Kind in [dkOriginal,dkSimilar,dkCompare] end;

function ReadDll(const Path:string):TDll;
var Id:string;
begin
  if not ExistsChecked(Path) then begin
    Result:=Default(TDll);
    Result.Description:='缺少文件';
    Exit;
  end;
  Id:=FileIdentity(Path);
  Result:=Identify(ReadBytes(Path,MaxDllSize));
  if FileIdentity(Path)<>Id then raise Exception.Create('文件已变化，请刷新。');
  Result.Identity:=Id;
end;

function PackageProxy(const Root:string):TDll;
var Manifest:TJSONData; Path:string;
begin
  if Length(BundledDigest)<>64 then raise Exception.Create('此构建未绑定代理，请使用完整发行包。');
  Path:=IncludeTrailingPathDelimiter(Root);
  Result:=ReadDll(Path+'proxy\dinput8.dll');
  if (Result.Kind<>dkProxy) or (Result.Hash<>BundledDigest) then
    raise Exception.Create('随包代理缺失或与启动器不匹配，请重新解压发行包。');
  Manifest:=GetJSON(ReadBytes(Path+'manifest.json',1048576));
  try
    if (Manifest.JSONType<>jtObject) or (TJSONObject(Manifest).Get('product','')<>'BF1BotSrvLauncher') or
       (TJSONObject(Manifest).Get('version','')<>Trim(ReadBytes(Path+'VERSION',128))) or
       not SameText(TJSONObject(Manifest).Objects['files'].Get('proxy/dinput8.dll',''),Result.Hash) then
      raise Exception.Create('随包代理与发行清单不一致。');
  finally Manifest.Free end;
end;

type
  TDllStream=class(TMemoryStream)
    ExpectedName:string;
    function Write(const Buffer; Count:LongInt):LongInt; override;
    procedure CreateOutput(Sender:TObject; var Output:TStream; Item:TFullZipFileEntry);
    procedure DoneOutput(Sender:TObject; var Output:TStream; Item:TFullZipFileEntry);
  end;

function TDllStream.Write(const Buffer; Count:LongInt):LongInt;
begin
  if (Count<0) or (Position+Count>MaxDllSize) then raise Exception.Create('压缩包中的 DLL 过大。');
  Result:=inherited Write(Buffer,Count);
end;

procedure TDllStream.CreateOutput(Sender:TObject; var Output:TStream; Item:TFullZipFileEntry);
begin
  if (Item.ArchiveFileName<>ExpectedName) or Item.IsDirectory or Item.IsLink or (Size<>0) then
    raise Exception.Create('原包条目异常。');
  Output:=Self;
end;

procedure TDllStream.DoneOutput(Sender:TObject; var Output:TStream; Item:TFullZipFileEntry);
begin Output:=nil end;

function ExtractDll(Z:TUnZipper; const Name:string; Expected:Int64):TDll;
var S:TDllStream; Data:RawByteString;
begin
  if (Expected<=0) or (Expected>MaxDllSize) then raise Exception.Create('压缩包中的 DLL 大小异常。');
  S:=TDllStream.Create;
  try
    S.ExpectedName:=Name;
    Z.OnCreateStream:=@S.CreateOutput;
    Z.OnDoneStream:=@S.DoneOutput;
    Z.UnZipFile(Name);
    if S.Size<>Expected then raise Exception.Create('压缩包中的 DLL 不完整。');
    SetString(Data,PAnsiChar(S.Memory),S.Size);
    Result:=Identify(Data);
  finally
    Z.OnCreateStream:=nil;
    Z.OnDoneStream:=nil;
    S.Free;
  end;
end;

function ReadOriginalZip(const Path:string):TDll;
var Z:TUnZipper; E:TFullZipFileEntry; I:Integer; Name,Entry:string;
  Expected:Int64; Guard:TFileStream;
begin
  Z:=TUnZipper.Create;
  Guard:=nil;
  try
    Guard:=TFileStream.Create(Path,fmOpenRead or fmShareDenyWrite);
    Z.FileName:=Path;
    Z.Examine;
    Entry:='';
    Expected:=0;
    for I:=0 to Z.Entries.Count-1 do begin
      E:=Z.Entries[I];
      Name:=StringReplace(E.ArchiveFileName,'/','\',[rfReplaceAll]);
      if not SameText(ExtractFileName(Name),EntryName) then Continue;
      if (Entry<>'') or not SameText(Name,EntryName) or E.IsDirectory or E.IsLink then
        raise Exception.Create('原包内的 DLL 路径或数量异常。');
      Entry:=Name;
      Expected:=E.Size;
    end;
    if Entry='' then raise Exception.Create('原包根目录缺少 dinput8.dll。');
    Result:=ExtractDll(Z,Entry,Expected);
    if not IsOriginal(Result) then raise Exception.Create('压缩包中的 DLL 不符合 MSK 特征。');
  finally Guard.Free; Z.Free end;
end;

function BackupZip(const A,M:TDll):RawByteString;
var Z:TZipper; Output:TMemoryStream; First,Second:TStringStream;
begin
  Z:=TZipper.Create;
  Output:=TMemoryStream.Create;
  First:=nil; Second:=nil;
  try
    if A.Kind<>dkMissing then begin
      First:=TStringStream.Create(A.Bytes);
      Z.Entries.AddFileEntry(First,EntryName);
    end;
    if M.Kind<>dkMissing then begin
      Second:=TStringStream.Create(M.Bytes);
      Z.Entries.AddFileEntry(Second,OriginalName);
    end;
    Z.SaveToStream(Output);
    if (Output.Size=0) or (Output.Size>MaxBackupSize) then raise Exception.Create('代理备份大小异常。');
    SetString(Result,PAnsiChar(Output.Memory),Output.Size);
  finally Z.Free; First.Free; Second.Free; Output.Free end;
end;

procedure ReadBackupZip(const Path,Hash:string; out A,M:TDll);
var Guard:TFileStream; Z:TUnZipper; E:TFullZipFileEntry; I:Integer; SizeA,SizeM:Int64;
begin
  A:=Default(TDll); M:=Default(TDll);
  A.Description:='缺少文件'; M.Description:='缺少文件';
  FileIdentity(Path);
  Guard:=TFileStream.Create(Path,fmOpenRead or fmShareDenyWrite);
  try
    if Digest(ReadBytes(Path,MaxBackupSize))<>Hash then raise Exception.Create('代理备份 ZIP 摘要不符。');
    Z:=TUnZipper.Create;
    try
      Z.FileName:=Path;
      Z.Examine;
      SizeA:=0; SizeM:=0;
      if not (Z.Entries.Count in [1,2]) then raise Exception.Create('代理备份条目数量异常。');
      for I:=0 to Z.Entries.Count-1 do begin
        E:=Z.Entries[I];
        if E.IsLink or E.IsDirectory or (E.Size<=0) or (E.Size>MaxDllSize) then
          raise Exception.Create('代理备份条目无效。');
        if (E.ArchiveFileName=EntryName) and (SizeA=0) then SizeA:=E.Size
        else if (E.ArchiveFileName=OriginalName) and (SizeM=0) then SizeM:=E.Size
        else raise Exception.Create('代理备份含重复或未知条目。');
      end;
      // UnZipFile refreshes the central directory. Keep only the validated sizes.
      if SizeA>0 then A:=ExtractDll(Z,EntryName,SizeA);
      if SizeM>0 then M:=ExtractDll(Z,OriginalName,SizeM);
    finally Z.Free end;
  finally Guard.Free end;
end;
end.
