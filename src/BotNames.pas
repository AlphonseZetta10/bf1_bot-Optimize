unit BotNames;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils;
procedure NormalizeNames(Source, Dest: TStrings);
procedure ImportNames(const Path: string; Dest: TStrings);
procedure SaveNames(const Dir: string; Source: TStrings);
implementation
uses SettingsDocuments, LazUTF8, Character, Windows;
procedure NormalizeNames(Source, Dest: TStrings);
var Unique, Keys: TStringList; I: Integer; Name, Key: string;
  W: UnicodeString; J: Integer; Category: TUnicodeCategory;
begin
  Unique := TStringList.Create;
  Keys := TStringList.Create;
  try
    for I := 0 to Source.Count-1 do begin
      Name := Source[I].Trim([' ',#9,#13]);
      if Name='' then Continue;
      if Length(Name)>23 then raise Exception.CreateFmt('第 %d 行超过 23 个 UTF-8 字节。',[I+1]);
      W:=UTF8Decode(Name); J:=1;
      while J<=Length(W) do begin
        Category:=TCharacter.GetUnicodeCategory(W,J);
        if ((Category in [TUnicodeCategory.ucControl,TUnicodeCategory.ucFormat,
            TUnicodeCategory.ucPrivateUse,TUnicodeCategory.ucUnassigned,TUnicodeCategory.ucSurrogate,
            TUnicodeCategory.ucSpaceSeparator,TUnicodeCategory.ucLineSeparator,TUnicodeCategory.ucParagraphSeparator])
            and (W[J]<>' ')) then raise Exception.CreateFmt('第 %d 行含有不可打印字符。',[I+1]);
        if TCharacter.IsHighSurrogate(W[J]) then Inc(J);
        Inc(J);
      end;
      Key := UTF8LowerCase(Name);
      if Keys.IndexOf(Key)>=0 then Continue;
      Keys.Add(Key);
      Unique.Add(Name);
    end;
    if Unique.Count>255 then raise Exception.Create('去重后最多支持 255 个呼号。');
    Dest.Assign(Unique);
  finally Keys.Free; Unique.Free end;
end;
procedure ImportNames(const Path: string; Dest: TStrings);
var Data: RawByteString; Lines: TStringList; Wide: UnicodeString; N: Integer;
  S: TFileStream; Info: TByHandleFileInformation; Attr: DWORD;
begin
  if Pos('config.txt',LowerCase(ExtractFileName(Path)))=1 then
    raise Exception.Create('请选择名称文本文件。');
  Attr:=GetFileAttributesW(PWideChar(UTF8Decode(Path)));
  if (Attr=INVALID_FILE_ATTRIBUTES) or ((Attr and FILE_ATTRIBUTE_REPARSE_POINT)<>0) then
    raise Exception.Create('名单须为本地普通文件。');
  S:=TFileStream.Create(Path,fmOpenRead or fmShareDenyWrite);
  try
    if not GetFileInformationByHandle(S.Handle,Info) then RaiseLastOSError;
    if (Info.nNumberOfLinks<>1) or (S.Size>1024*1024) then
      raise Exception.Create('请选择不超过 1 MiB 的独立名单文件。');
    SetLength(Data,S.Size);
    if Data<>'' then S.ReadBuffer(Data[1],Length(Data));
  finally S.Free end;
  if (Length(Data)>=3) and (Byte(Data[1])=$ef) and (Byte(Data[2])=$bb) and
     (Byte(Data[3])=$bf) then Delete(Data,1,3);
  if Pos(#0,Data)>0 then raise Exception.Create('名单包含无效的空字符。');
  if (Data<>'') and (MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,PAnsiChar(Data),Length(Data),nil,0)=0) then begin
    N := MultiByteToWideChar(936,MB_ERR_INVALID_CHARS,PAnsiChar(Data),Length(Data),nil,0);
    if N=0 then raise Exception.Create('名单需要 UTF-8 或 GBK 编码。');
    SetLength(Wide,N);
    MultiByteToWideChar(936,MB_ERR_INVALID_CHARS,PAnsiChar(Data),Length(Data),PWideChar(Wide),N);
    Data := UTF8Encode(Wide);
  end;
  Lines := TStringList.Create;
  try
    Lines.Text := Data;
    NormalizeNames(Lines,Dest);
  finally Lines.Free end;
end;
procedure SaveNames(const Dir: string; Source: TStrings);
var Names: TStringList; Docs:TSettingsFiles;
begin
  Names := TStringList.Create;
  try
    NormalizeNames(Source,Names);
    Names.LineBreak := #10;
    Docs:=TSettingsFiles.Create(Dir);
    try Docs.SetText(sfNames,Names.Text); Docs.Commit finally Docs.Free end;
  finally Names.Free end;
end;
end.
