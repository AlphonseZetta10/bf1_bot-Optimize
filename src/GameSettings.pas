unit GameSettings;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils, fpjson, SettingsDocuments;
function LoadJSON(const Path: string): TJSONData;
function SettingFile(Spec: TJSONObject): TSettingsFile;
function ReadSetting(Docs: TSettingsFiles; Spec: TJSONObject; out Value: string): Boolean;
function DefaultValue(Spec: TJSONObject): string;
function NormalizeValue(Spec: TJSONObject; const Value: string): string;
procedure ApplySetting(Docs: TSettingsFiles; Spec: TJSONObject; const Value: string);
procedure ValidateClasses(Docs: TSettingsFiles);
implementation
uses LocalFiles, jsonparser, Math, RegExpr;
function LoadJSON(const Path: string): TJSONData;
begin Result:=GetJSON(ReadBytes(Path)) end;
function SettingFile(Spec: TJSONObject): TSettingsFile;
var Kind: string;
begin
  Kind:=Spec.Strings['file'];
  if Kind='game' then Exit(sfGame);
  if Kind='map' then Exit(sfMaps);
  if Kind='spot' then Exit(sfSpot);
  if Kind='tweaks' then Exit(sfTweaks);
  raise Exception.Create('未知配置目标。');
end;
function MapMode(var Text: RawByteString; const NewMode: string; WriteMode: Boolean): string;
var P, Start, A, B: Integer; Line,T: RawByteString;
begin
  Result:=''; P:=1;
  while P<=Length(Text) do begin
    Start:=P;
    while (P<=Length(Text)) and not (Text[P] in [#10,#13]) do Inc(P);
    Line:=Copy(Text,Start,P-Start); T:=TrimLeft(Line);
    while (P<=Length(Text)) and (Text[P] in [#10,#13]) do Inc(P);
    if (T='') or (T[1] in ['#',';']) or (Copy(T,1,2)='//') then Continue;
    A:=Pos(';',Line); if A=0 then Continue;
    B:=Pos(';',Line,A+1); if B=0 then Continue;
    Result:=Copy(Line,A+1,B-A-1);
    if not WriteMode then Exit;
    Delete(Text,Start+A,B-A-1);
    Insert(NewMode,Text,Start+A); Inc(P,Length(NewMode)-(B-A-1));
  end;
end;
function ReadSetting(Docs: TSettingsFiles; Spec: TJSONObject; out Value: string): Boolean;
var V: RawByteString;
begin
  if SettingFile(Spec)=sfMaps then begin
    V:=Docs.Text(sfMaps); Value:=MapMode(V,'',False); Exit(Value<>'');
  end;
  Result:=FindValue(Docs.Text(SettingFile(Spec)),Spec.Strings['section'],Spec.Strings['key'],V);
  Value:=V;
end;
function DefaultValue(Spec: TJSONObject): string;
var D: TJSONData;
begin
  D:=Spec.Find('default');
  if (D=nil) or (D.JSONType=jtNull) then Exit('');
  if D.JSONType=jtBoolean then Exit(IntToStr(Ord(D.AsBoolean)));
  Result:=D.AsString;
end;
function NormalizeValue(Spec: TJSONObject; const Value: string): string;
var Kind,V,Id: string; N: Int64; F: Double; FS: TFormatSettings;
  I,Limit: Integer; Parts,Unique: TStringList; Pattern: TRegExpr; Choices: TJSONData;
  procedure Invalid;
  begin raise Exception.CreateFmt('%s 的值无效。%s',[Spec.Strings['key'],Spec.Get('description','')]) end;
begin
  V:=Trim(Value); Kind:=Spec.Strings['type']; FS:=DefaultFormatSettings; FS.DecimalSeparator:='.';
  if Kind='bool' then begin
    if SameText(V,'true') or SameText(V,'on') or SameText(V,'yes') then V:='1';
    if SameText(V,'false') or SameText(V,'off') or SameText(V,'no') then V:='0';
    if (V<>'0') and (V<>'1') then Invalid;
  end else if (Kind='int') or (Kind='float') then begin
    if (Kind='int') and not TryStrToInt64(V,N) then Invalid;
    if not TryStrToFloat(V,F,FS) or IsNan(F) or IsInfinite(F) then Invalid;
    if (Spec.Find('stock')=nil) or (F<>Spec.Floats['stock']) then
      if (F<Spec.Floats['min']) or (F>Spec.Floats['max']) then Invalid;
    if Kind='int' then V:=IntToStr(N) else V:=FloatToStr(F,FS);
  end else if Kind='enum' then begin
    Choices:=Spec.Arrays['choices'];
    for I:=0 to Choices.Count-1 do if Choices.Items[I].AsString=V then Exit(V);
    Invalid;
  end else if (Kind='weapon_ids') or (Kind='gadget_ids') or (Kind='elite_classes') then begin
    if V='' then Exit('');
    Limit:=64; if Kind='weapon_ids' then Limit:=256;
    Parts:=TStringList.Create; Unique:=TStringList.Create; Pattern:=TRegExpr.Create;
    try
      Pattern.Expression:='^[A-Za-z0-9_-]{1,63}$';
      Parts.StrictDelimiter:=True; Parts.Delimiter:=','; Parts.QuoteChar:=#0; Parts.DelimitedText:=V;
      Unique.StrictDelimiter:=True; Unique.Delimiter:=','; Unique.QuoteChar:=#0;
      for I:=0 to Parts.Count-1 do begin
        Id:=Trim(Parts[I]);
        if not Pattern.Exec(Id) then Invalid;
        if (Kind='elite_classes') and (Spec.Objects['choices'].Find(Id)=nil) then Invalid;
        if Unique.IndexOf(Id)<0 then Unique.Add(Id);
      end;
      if Unique.Count>Limit then Invalid;
      V:=Unique.DelimitedText;
    finally Pattern.Free; Unique.Free; Parts.Free end;
  end else Invalid;
  Result:=V;
end;
procedure ApplySetting(Docs: TSettingsFiles; Spec: TJSONObject; const Value: string);
var K: TSettingsFile; Text: RawByteString;
begin
  K:=SettingFile(Spec); Text:=Docs.Text(K);
  if K=sfMaps then begin
    if MapMode(Text,NormalizeValue(Spec,Value),True)='' then raise Exception.Create('地图列表缺少有效条目。');
  end else SetValue(Text,Spec.Strings['section'],Spec.Strings['key'],NormalizeValue(Spec,Value));
  Docs.SetText(K,Text);
end;
procedure ValidateClasses(Docs: TSettingsFiles);
const Classes: array[0..3] of string=('assault','medic','support','scout');
var C: string; B,W: RawByteString;
begin
  for C in Classes do begin
    if not FindValue(Docs.Text(sfTweaks),'rules','ban_'+C,B) then B:='0';
    if not FindValue(Docs.Text(sfTweaks),'rules','class_weight_'+C,W) then W:='25';
    if (B<>'1') and not SameText(B,'true') and (StrToIntDef(W,25)>0) then Exit;
  end;
  raise Exception.Create('至少保留一个权重大于零的可用步兵兵种。');
end;
end.
