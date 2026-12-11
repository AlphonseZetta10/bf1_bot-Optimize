unit BotNames;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils;
procedure NormalizeNames(Source, Dest: TStrings);
procedure ImportNames(const Path: string; Dest: TStrings);
procedure SaveNames(const Dir: string; Source: TStrings);
implementation
uses LocalFiles, LazUTF8, Character, Windows;
procedure NormalizeNames(Source, Dest: TStrings);
var Unique, Keys: TStringList; I: Integer; Name, Key: string; Ch: WideChar;
begin
  Unique := TStringList.Create;
  Keys := TStringList.Create;
  try
    for I := 0 to Source.Count-1 do begin
      Name := Source[I].Trim([' ',#9,#13]);
      if Name='' then Continue;
      if Length(Name)>23 then raise Exception.CreateFmt('第 %d 行超过 23 个 UTF-8 字节。',[I+1]);
      for Ch in UTF8Decode(Name) do
        if TCharacter.IsControl(Ch) or (TCharacter.IsWhiteSpace(Ch) and (Ch<>' ')) or
          (TCharacter.GetUnicodeCategory(Ch)=TUnicodeCategory.ucFormat) then
          raise Exception.CreateFmt('第 %d 行含有不可打印字符。',[I+1]);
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
begin
  if Pos('config.txt',LowerCase(ExtractFileName(Path)))=1 then
    raise Exception.Create('请选择名称文本文件。');
  Data := ReadBytes(Path, 1024*1024);
  if Copy(Data,1,3)=#$EF#$BB#$BF then Delete(Data,1,3);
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
var Names: TStringList;
begin
  Names := TStringList.Create;
  try
    NormalizeNames(Source,Names);
    Names.LineBreak := #10;
    WriteBytesAtomic(GameFile(Dir,'bf1bot_names.txt'),Names.Text);
  finally Names.Free end;
end;
end.
