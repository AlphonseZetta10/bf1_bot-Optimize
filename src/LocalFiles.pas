unit LocalFiles;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils;
const OfflineExe = 'bf1_no_drm.exe';
function SameBytes(const A,B: RawByteString): Boolean;
function ReadBytes(const Path: string; Limit: Int64 = 8388608): RawByteString;
procedure WriteBytesAtomic(const Path: string; const Data: RawByteString);
function GameFile(const Dir, Name: string): string;
implementation
uses Windows;
function SameBytes(const A,B: RawByteString): Boolean;
begin Result:=(Length(A)=Length(B)) and ((Length(A)=0) or CompareMem(@A[1],@B[1],Length(A))) end;
function ReadBytes(const Path: string; Limit: Int64): RawByteString;
var S: TFileStream;
begin
  Result := '';
  S := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
  try
    if S.Size > Limit then raise Exception.CreateFmt('文件过大（%s）',[ExtractFileName(Path)]);
    SetLength(Result, S.Size);
    if Length(Result)>0 then S.ReadBuffer(Result[1], Length(Result));
  finally S.Free end;
end;
procedure WriteBytesAtomic(const Path: string; const Data: RawByteString);
var Id: TGUID; Temp: string; S: TFileStream;
begin
  CreateGUID(Id);
  Temp := Path + GUIDToString(Id) + '.tmp';
  try
    S := TFileStream.Create(Temp, fmCreate);
    try
      if Data<>'' then S.WriteBuffer(Data[1], Length(Data));
      if not FlushFileBuffers(S.Handle) then RaiseLastOSError;
    finally S.Free end;
    if not MoveFileExW(PWideChar(UTF8Decode(Temp)), PWideChar(UTF8Decode(Path)),
      MOVEFILE_REPLACE_EXISTING) then RaiseLastOSError;
  finally SysUtils.DeleteFile(Temp) end;
end;
function GameFile(const Dir, Name: string): string;
begin
  if (Dir='') or not DirectoryExists(Dir) or
     not (FileExists(IncludeTrailingPathDelimiter(Dir)+'bf1.exe') or
          FileExists(IncludeTrailingPathDelimiter(Dir)+OfflineExe)) then
    raise Exception.Create('请先选择有效的游戏目录。');
  Result := IncludeTrailingPathDelimiter(Dir) + Name;
end;
end.
