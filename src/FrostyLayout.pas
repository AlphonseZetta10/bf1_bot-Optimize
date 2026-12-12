unit FrostyLayout;
{$mode objfpc}{$H+}
interface
uses Classes,SysUtils;
function PatchHead(const Path:string; out Head:LongInt):Boolean;
function HasPostSpawnGraph(const Patch:string):Boolean;
implementation
uses SHA1;
function PatchHead(const Path:string; out Head:LongInt):Boolean;
var S:TFileStream; Limit,Size:Int64; Magic:LongWord; Tag,Kind:Byte; I:Integer; Found:Boolean; Key:string;
  function Next:Byte;
  begin
    if S.Position>=Limit then raise EReadError.Create('layout');
    S.ReadBuffer(Result,1);
  end;
  function VarSize:Int64;
  var J:Integer; B:Byte;
  begin
    Result:=0;
    for J:=0 to 8 do begin
      B:=Next; Result:=Result or (Int64(B and 127) shl (7*J)); if B<128 then Exit;
    end;
    raise EReadError.Create('size');
  end;
  function FieldName:string;
  var B:Byte;
  begin
    Result:='';
    if Tag and 128<>0 then Exit;
    while Length(Result)<256 do begin B:=Next; if B=0 then Exit; Result:=Result+Chr(B) end;
    raise EReadError.Create('field');
  end;
begin
  Result:=False; Head:=0;
  if not FileExists(Path) then Exit;
  S:=TFileStream.Create(Path,fmOpenRead or fmShareDenyNone);
  try
    try
      Limit:=S.Size; S.ReadBuffer(Magic,4);
      if (Magic=$01CED100) or (Magic=$03CED100) then S.Position:=$22c else S.Position:=0;
      Tag:=Next; if Tag and 127<>2 then Exit; FieldName; Size:=VarSize;
      if Size>Limit-S.Position then Exit;
      Limit:=S.Position+Size; Found:=False;
      for I:=1 to 4096 do begin
        Tag:=Next; if Tag=0 then Exit(Found and (S.Position=Limit));
        Key:=FieldName; Kind:=Tag and 127;
        case Kind of
          1,2,7,19:Size:=VarSize;
          6:Size:=1; 8,11:Size:=4; 9,12:Size:=8; 15:Size:=16; 16:Size:=20;
          else Exit;
        end;
        if Size>Limit-S.Position then Exit;
        if SameText(Key,'head') then begin
          if Found or (Kind<>8) then Exit;
          S.ReadBuffer(Head,4); Found:=True;
        end else S.Seek(Size,soCurrent);
      end;
    except on EReadError do Result:=False end;
  finally S.Free end;
end;

function CatalogHasGraph(const Path:string):Boolean;
const Digest='2807e7257648808e8111b81596929ecb0f3e6642';
var S,Cas:TFileStream; Mark:array[0..15] of AnsiChar; Count,I,Offset,Size,Unused,Archive:LongWord;
  Hash:TSHA1Digest; Bytes:array[0..2631] of Byte; CasPath:string;
begin
  Result:=False; S:=TFileStream.Create(Path,fmOpenRead or fmShareDenyNone);
  try
    try
      S.ReadBuffer(Mark,16);
      if Copy(Mark,1,16)<>'NyanNyanNyanNyan' then begin S.Position:=$22c; S.ReadBuffer(Mark,16) end;
      if Copy(Mark,1,16)<>'NyanNyanNyanNyan' then Exit;
      S.ReadBuffer(Count,4); S.ReadBuffer(Unused,4);
      if Int64(Count)*36>S.Size-S.Position then Exit;
      for I:=1 to Count do begin
        S.ReadBuffer(Hash,20); S.ReadBuffer(Offset,4); S.ReadBuffer(Size,4);
        S.ReadBuffer(Unused,4); S.ReadBuffer(Archive,4);
        if (Size<>Length(Bytes)) or not SameText(SHA1Print(Hash),Digest) then Continue;
        CasPath:=ExtractFilePath(Path)+Format('cas_%.2d.cas',[Archive and 255]);
        if not FileExists(CasPath) then Continue;
        Cas:=TFileStream.Create(CasPath,fmOpenRead or fmShareDenyNone);
        try Cas.Position:=Offset; Cas.ReadBuffer(Bytes,Size); Result:=SameText(SHA1Print(SHA1Buffer(Bytes,Size)),Digest)
        finally Cas.Free end;
        if Result then Exit;
      end;
    except on EReadError do Result:=False end;
  finally S.Free end;
end;

function HasPostSpawnGraph(const Patch:string):Boolean;
var Entry:TSearchRec; Path:string;
begin
  Result:=False;
  if FindFirst(Patch+'/*',faAnyFile,Entry)<>0 then Exit;
  try
    repeat
      if (Entry.Name='.') or (Entry.Name='..') then Continue;
      Path:=Patch+'/'+Entry.Name;
      if Entry.Attr and faDirectory<>0 then begin
        if (Entry.Attr and faSymLink=0) and HasPostSpawnGraph(Path) then Exit(True)
      end else if SameText(Entry.Name,'cas.cat') and CatalogHasGraph(Path) then Exit(True);
    until FindNext(Entry)<>0;
  finally SysUtils.FindClose(Entry) end;
end;
end.
