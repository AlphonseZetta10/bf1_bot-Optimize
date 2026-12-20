unit InstallationReport;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils, LocalFiles;
const
  Components: array[0..3] of string =
    ('bf1.exe',OfflineExe,'dinput8.dll','config.txt');
  ComponentRoles: array[0..3] of string =
    ('游戏本体','离线启动程序','MSK 模组','玩家配置');
type
  TInstallation = record
    Status: array[Low(Components)..High(Components)] of string;
    Issue: string;
  end;
function InspectInstallation(const Dir:string):TInstallation;
implementation
uses RegExpr;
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
  // Export metadata must be readable on disk. MSK 0.5 function RVAs can
  // point into an executable section with no file-backed bytes.
  function ValidEntry(RVA:Int64):Boolean;
  var K,P,Start,Span:Int64;
  begin
    Result:=False;
    if RVA=0 then Exit;
    for K:=0 to Count-1 do begin
      P:=Sections+K*40;
      Start:=U32(P+12);
      if RVA<Start then Continue;
      if RVA-Start<U32(P+16) then Exit(True);
      Span:=U32(P+8);
      if (U32(P+16)=0) and (U32(P+20)=0) and
         ((U32(P+36) and $20000000)<>0) and
         (Start>=Sections+Count*40) and (Start>=U32(PE+84)) and
         (Start+Span<=U32(PE+80)) and (RVA-Start<Span) then Exit(True);
    end;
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
    Require(ValidEntry(U32(Funcs+4*OrdIndex)));
    for J:=0 to High(Required) do if Name=Required[J] then Include(Found,J);
  end;
  Require(Found=[0..5]);
end;

function ComponentStatus(const Dir,Name:string; out Valid:Boolean):string;
var F:TFileStream; Path,Ext:string; Sig,Offset:LongWord; Magic,Machine,Flags:Word;
begin
  Valid:=False;
  if Dir='' then Exit('尚未选择目录');
  Path:=IncludeTrailingPathDelimiter(Dir)+Name;
  if not FileExists(Path) then begin
    if SameText(Name,'config.txt') then Exit('尚未创建');
    Exit('未找到');
  end;
  if SameText(Name,'dinput8.dll') then begin
    try
      if ExecRegExpr('^dinput8_[0-9]+_v[0-9]+\.dll$',LowerCase(ExportIdentity(ReadBytes(Path,64*1024*1024)))) then
      begin
        Valid:=True;
        Exit('符合 MSK 文件特征');
      end;
      Exit('与原版 MSK 不符');
    except
      on E:EInvalidImage do Exit('模组文件格式不符');
      on E:Exception do Exit('无法读取文件');
    end;
  end;
  Ext:=LowerCase(ExtractFileExt(Name));
  try
    F:=TFileStream.Create(Path,fmOpenRead or fmShareDenyNone);
    try
      if F.Size=0 then Exit('文件为空');
      if Ext<>'.exe' then Exit('已找到');
      if F.Size<64 then Exit('文件不完整');
      F.ReadBuffer(Magic,2); F.Position:=$3c; F.ReadBuffer(Offset,4);
      if (Magic<>$5a4d) or (Offset>F.Size-26) then Exit('程序格式无效');
      F.Position:=Offset; F.ReadBuffer(Sig,4); F.ReadBuffer(Machine,2);
      F.Position:=Int64(Offset)+22; F.ReadBuffer(Flags,2); F.ReadBuffer(Magic,2);
      if Sig<>$4550 then Exit('程序格式无效');
      if (Machine<>$8664) or (Magic<>$20b) then Exit('需要 64 位程序');
      if (Flags and $2000)<>0 then Exit('需要可执行文件');
      Valid:=True;
      Result:='已找到（64 位）';
    finally F.Free end;
  except on E:EStreamError do Result:='无法读取文件' end;
end;

function InspectInstallation(const Dir:string):TInstallation;
var I:Integer; Valid:Boolean;
begin
  Result.Issue:='';
  if Dir='' then Result.Issue:='请先选择游戏目录。';
  for I:=Low(Components) to High(Components) do begin
    Result.Status[I]:=ComponentStatus(Dir,Components[I],Valid);
    if Valid or (Result.Issue<>'') then Continue;
    if Components[I]=OfflineExe then
      Result.Issue:='请检查 '+OfflineExe+'，确认后点击「刷新」。'
    else if Components[I]='dinput8.dll' then
      Result.Issue:='请检查原版 MSK 的 dinput8.dll，确认后点击「刷新」。';
  end;
end;
end.
