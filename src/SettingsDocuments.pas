unit SettingsDocuments;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils;
type
  TSettingsFile = (sfTweaks,sfSpot,sfGame,sfTable,sfOriginal,sfMaps,sfNames);
  TSettingsFiles = class
  private
    FDir: string;
    FOriginal, FText: array[TSettingsFile] of RawByteString;
    FExists, FLoaded: array[TSettingsFile] of Boolean;
    FCodec: array[TSettingsFile] of Byte;
    function FilePath(K: TSettingsFile): string;
    procedure Load(K: TSettingsFile);
  public
    property Directory:string read FDir;
    constructor Create(const Dir: string);
    function Loaded(K: TSettingsFile): Boolean;
    function Text(K: TSettingsFile): RawByteString;
    procedure SetText(K: TSettingsFile; const Value: RawByteString);
    procedure Commit;
  end;
function ReadSettingsText(const Path:string):RawByteString;
function FindValue(const Text, Section, Key: RawByteString; out Value: RawByteString): Boolean;
procedure SetValue(var Text: RawByteString; const Section, Key, Value: RawByteString; Remove: Boolean=False);
implementation
uses Windows, LocalFiles;
const Names: array[TSettingsFile] of string =
  ('bf1bot_tweaks.ini','bf1bot_spot.ini','config.txt','bf1bot_patches.txt','.bf1bot-original-settings.json','MapList.txt','bf1bot_names.txt');

function WideBytes(const W: UnicodeString; Big: Boolean): RawByteString;
var I,N: Integer;
begin
  SetLength(Result,Length(W)*2);
  for I:=1 to Length(W) do begin
    N:=Ord(W[I]);
    Result[2*I-1+Ord(Big)]:=AnsiChar(N and 255);
    Result[2*I-Ord(Big)]:=AnsiChar(N shr 8);
  end;
end;
function Decode(var Data: RawByteString): Byte;
var W: UnicodeString; I: Integer; Big: Boolean;
begin
  Result:=0;
  if (Length(Data)>=3) and (Byte(Data[1])=$EF) and (Byte(Data[2])=$BB) and (Byte(Data[3])=$BF) then begin Delete(Data,1,3); Exit(1) end;
  if Length(Data)<2 then Exit;
  Big:=(Byte(Data[1])=$FE) and (Byte(Data[2])=$FF);
  if not Big and not ((Byte(Data[1])=$FF) and (Byte(Data[2])=$FE)) then Exit;
  Delete(Data,1,2);
  if Odd(Length(Data)) then raise Exception.Create('UTF-16 配置不完整。');
  SetLength(W,Length(Data) div 2);
  for I:=1 to Length(W) do
    W[I]:=WideChar(Ord(Data[2*I-1+Ord(Big)]) or (Ord(Data[2*I-Ord(Big)]) shl 8));
  Data:=UTF8Encode(W);
  if UTF8Decode(Data)<>W then raise Exception.Create('UTF-16 配置无法无损转换。');
  Result:=2+Ord(Big);
end;
function ReadSettingsText(const Path:string):RawByteString;
begin Result:=ReadBytes(Path); Decode(Result) end;
function Encode(const Text: RawByteString; Codec: Byte): RawByteString;
begin
  case Codec of
    1: begin Result:='   '+Text; Result[1]:=AnsiChar($EF); Result[2]:=AnsiChar($BB); Result[3]:=AnsiChar($BF) end;
    2,3: begin
      Result:='  '+WideBytes(UTF8Decode(Text),Codec=3);
      Result[1+Ord(Codec=3)]:=AnsiChar($FF);
      Result[2-Ord(Codec=3)]:=AnsiChar($FE);
    end;
    else Result:=Text;
  end;
end;
constructor TSettingsFiles.Create(const Dir: string);
begin
  inherited Create;
  FDir:=Dir;
end;
function TSettingsFiles.FilePath(K: TSettingsFile): string;
begin Result:=GameFile(FDir,Names[K]) end;
procedure TSettingsFiles.Load(K: TSettingsFile);
var P: string;
begin
  if FLoaded[K] then Exit;
  P:=FilePath(K);
  FExists[K]:=FileExists(P);
  if FExists[K] then FOriginal[K]:=ReadBytes(P);
  FText[K]:=FOriginal[K]; FCodec[K]:=Decode(FText[K]); FLoaded[K]:=True;
end;
function TSettingsFiles.Loaded(K:TSettingsFile):Boolean;
begin Result:=FLoaded[K] end;
function TSettingsFiles.Text(K: TSettingsFile): RawByteString;
begin Load(K); Result:=FText[K] end;
procedure TSettingsFiles.SetText(K: TSettingsFile; const Value: RawByteString);
begin Load(K); FText[K]:=Value end;
procedure TSettingsFiles.Commit;
var K: TSettingsFile; Done: set of TSettingsFile; Path: string; Bytes: RawByteString; Guard: THandle;
begin
  Guard:=CreateMutexW(nil,False,'Local\BF1BotSrvLauncher.Settings');
  if Guard=0 then RaiseLastOSError;
  try
    if not (WaitForSingleObject(Guard,5000) in [WAIT_OBJECT_0,WAIT_ABANDONED]) then
      raise Exception.Create('配置正在由其他窗口保存。');
    try
      for K in TSettingsFile do if FLoaded[K] then begin
        Path:=FilePath(K);
        if (FileExists(Path)<>FExists[K]) or (FExists[K] and not SameBytes(ReadBytes(Path),FOriginal[K])) then
          raise Exception.Create('配置已变化，请重新读取。');
      end;
      Done:=[];
      try
        for K in TSettingsFile do if FLoaded[K] then begin
          Bytes:=Encode(FText[K],FCodec[K]);
          if SameBytes(Bytes,FOriginal[K]) then Continue;
          WriteBytesAtomic(FilePath(K),Bytes); Include(Done,K);
        end;
      except
        for K in TSettingsFile do if K in Done then begin
          if FExists[K] then WriteBytesAtomic(FilePath(K),FOriginal[K])
          else if not SysUtils.DeleteFile(FilePath(K)) then RaiseLastOSError;
        end;
        raise;
      end;
      for K in TSettingsFile do FLoaded[K]:=False;
    finally ReleaseMutex(Guard) end;
  finally CloseHandle(Guard) end;
end;

function Field(var Text: RawByteString; const Section,Key: RawByteString;
  var Value: RawByteString; WriteValue,Remove: Boolean): Boolean;
var P,Start,Last,Eq,Left,Right,Close,InsertAt: Integer;
  Line,Trimmed,Newline,Prefix,Replacement: RawByteString; InSection,Seen: Boolean;
begin
  Result:=False; InSection:=False; Seen:=False; InsertAt:=0;
  Newline:=#13#10;
  if (Pos(#10,Text)>0) and (Pos(#13#10,Text)=0) then Newline:=#10;
  P:=1;
  while P<=Length(Text) do begin
    Start:=P;
    while (P<=Length(Text)) and not (Text[P] in [#13,#10]) do Inc(P);
    Last:=P;
    if (P<=Length(Text)) and (Text[P]=#13) then Inc(P);
    if (P<=Length(Text)) and (Text[P]=#10) then Inc(P);
    Line:=Copy(Text,Start,Last-Start); Trimmed:=Trim(Line);
    if (Trimmed<>'') and (Trimmed[1]='[') then begin
      Close:=Pos(']',Trimmed);
      InSection:=SameText(Trim(Copy(Trimmed,2,Close-2)),Section);
      if InSection then begin Seen:=True; InsertAt:=P end;
      Continue;
    end;
    if not InSection then Continue;
    InsertAt:=P;
    Eq:=Pos('=',Line);
    if (Eq=0) or not SameText(Trim(Copy(Line,1,Eq-1)),Key) then Continue;
    Left:=Eq+1;
    while (Left<=Length(Line)) and (Line[Left] in [' ',#9]) do Inc(Left);
    Right:=Left;
    while (Right<=Length(Line)) and not (Line[Right] in [';','#']) do Inc(Right);
    while (Right>Left) and (Line[Right-1] in [' ',#9]) do Dec(Right);
    Result:=True;
    if not WriteValue then Value:=Trim(Copy(Line,Left,Right-Left)).DeQuotedString('"')
    else if Remove then begin
      Delete(Text,Start,P-Start);
      P:=Start;
      Continue;
    end else begin
      Delete(Text,Start+Left-1,Right-Left); Insert(Value,Text,Start+Left-1);
    end;
    Exit;
  end;
  if not WriteValue or Remove then Exit;
  Prefix:='';
  if not Seen then begin InsertAt:=Length(Text)+1; Prefix:='['+Section+']'+Newline end;
  if (InsertAt>1) and not (Text[InsertAt-1] in [#10,#13]) then Prefix:=Newline+Prefix;
  Replacement:=Prefix+Key+'='+Value+Newline;
  Insert(Replacement,Text,InsertAt);
end;
function FindValue(const Text,Section,Key: RawByteString; out Value: RawByteString): Boolean;
var Buffer: RawByteString;
begin Buffer:=Text; Result:=Field(Buffer,Section,Key,Value,False,False) end;
procedure SetValue(var Text: RawByteString; const Section,Key,Value: RawByteString; Remove: Boolean);
var V: RawByteString;
begin V:=Value; Field(Text,Section,Key,V,True,Remove) end;
end.
