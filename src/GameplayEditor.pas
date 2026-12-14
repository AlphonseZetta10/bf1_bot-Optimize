unit GameplayEditor;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils, Forms, Controls, StdCtrls, ComCtrls, Dialogs, fpjson,
  ExtCtrls, SettingsDocuments;
type
  TGameplayForm = class(TForm)
    Actions: TPanel;
    Fields: TListView;
    Help: TLabel;
    Filter: TEdit;
    EditButton, SaveButton, CancelButton: TButton;
    procedure FilterChange(Sender: TObject);
    procedure FieldSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure EditClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
  private
    Schema: TJSONArray;
    Docs: TSettingsFiles;
    DefaultHelp: string;
    procedure Populate;
  public
    destructor Destroy; override;
  end;
procedure EditGameplay(const Root, Dir: string; Owner: TComponent);
implementation
uses GameSettings, LazUTF8;
{$R *.lfm}
function CategoryName(const Section:string):string;
begin
  case Section of
    'maps': Result:='地图轮换';
    'Operations': Result:='行动模式';
    'Bots': Result:='人机';
    'Player': Result:='玩家';
    else Result:=Section;
  end;
end;

function DisplayValue(Spec:TJSONObject; const Value:string):string;
begin
  Result:=Value;
  if (Spec.Find('stock')<>nil) and (Value=Spec.Find('stock').AsString) then
    Exit('原版默认值');
  if Spec.Find('choiceLabels')<>nil then
    Exit(Spec.Objects['choiceLabels'].Get(Value,Value));
  if Spec.Strings['type']='bool' then begin
    case LowerCase(Value) of
      '1','true','yes','on': Result:='开启';
      '0','false','no','off': Result:='关闭';
    end;
  end;
end;

procedure TGameplayForm.Populate;
var I: Integer; S: TJSONObject; R: TListItem; V,LabelText,Category: string;
begin
  Fields.Items.BeginUpdate;
  try
    Fields.Clear;
    for I:=0 to Schema.Count-1 do begin
      S:=Schema.Objects[I];
      LabelText:=S.Get('label',S.Strings['key']);
      Category:=CategoryName(S.Strings['section']);
      if (Filter.Text<>'') and (Pos(UTF8LowerCase(Filter.Text),UTF8LowerCase(
        Category+' '+LabelText+' '+S.Strings['id']+' '+S.Strings['description']))=0) then Continue;
      R:=Fields.Items.Add; R.Caption:=Category; R.Data:=S;
      R.SubItems.Add(LabelText);
      if not ReadSetting(Docs,S,V) then V:='未设置'
      else V:=DisplayValue(S,V);
      R.SubItems.Add(V);
    end;
  finally Fields.Items.EndUpdate end;
  EditButton.Enabled:=False;
  if Fields.Items.Count=0 then Help.Caption:='没有匹配的设置项，请换个关键词或清空搜索框。'
  else Help.Caption:=DefaultHelp;
end;
procedure TGameplayForm.FilterChange(Sender: TObject);
begin if Schema<>nil then Populate end;
procedure TGameplayForm.FieldSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
begin
  EditButton.Enabled:=Selected;
  if Selected then Help.Caption:=TJSONObject(Item.Data).Strings['description']
  else Help.Caption:=DefaultHelp;
end;
function PickChoice(Owner:TComponent; Spec:TJSONObject; var Value:string):Boolean;
var D:TForm; List:TListBox; B:TButton; Values:TStringList; I:Integer;
begin
  D:=TForm.CreateNew(Owner); Values:=TStringList.Create;
  try
    D.Caption:=Spec.Get('label',Spec.Strings['key']); D.Position:=poOwnerFormCenter;
    D.SetBounds(100,100,360,260);
    B:=TButton.Create(D); B.Parent:=D; B.Align:=alBottom; B.Caption:='确定'; B.ModalResult:=mrOK;
    List:=TListBox.Create(D); List.Parent:=D; List.Align:=alClient;
    if Spec.Strings['type']='bool' then begin
      Values.Add('0'); Values.Add('1'); List.Items.Add('关闭'); List.Items.Add('开启');
    end else for I:=0 to Spec.Arrays['choices'].Count-1 do begin
      Values.Add(Spec.Arrays['choices'].Strings[I]);
      List.Items.Add(DisplayValue(Spec,Values[I]));
    end;
    List.ItemIndex:=Values.IndexOf(Value);
    Result:=(D.ShowModal=mrOK) and (List.ItemIndex>=0);
    if Result then Value:=Values[List.ItemIndex];
  finally Values.Free; D.Free end;
end;
procedure TGameplayForm.EditClick(Sender: TObject);
var S: TJSONObject; V,Prompt: string;
begin
  if Fields.Selected=nil then Exit;
  S:=TJSONObject(Fields.Selected.Data);
  if not ReadSetting(Docs,S,V) then V:=DefaultValue(S);
  Prompt:=S.Strings['description'];
  if (S.Strings['type']='enum') or (S.Strings['type']='bool') then begin
    if not PickChoice(Self,S,V) then Exit;
  end else if not InputQuery(S.Get('label',S.Strings['key']),Prompt,V) then Exit;
  try
    ApplySetting(Docs,S,V);
    Fields.Selected.SubItems[1]:=DisplayValue(S,NormalizeValue(S,V));
  except on E: Exception do MessageDlg('无法修改设置',E.Message,mtError,[mbOK],0) end;
end;
procedure TGameplayForm.SaveClick(Sender: TObject);
begin
  try Docs.Commit; ModalResult:=mrOK
  except on E: Exception do MessageDlg('无法保存玩法设置',E.Message,mtError,[mbOK],0) end;
end;
destructor TGameplayForm.Destroy;
begin
  if Fields<>nil then Fields.Clear;
  Docs.Free; Schema.Free;
  inherited Destroy;
end;
procedure EditGameplay(const Root, Dir: string; Owner: TComponent);
var F: TGameplayForm;
begin
  F:=TGameplayForm.Create(Owner);
  try
    F.DefaultHelp:=F.Help.Caption;
    F.Schema:=LoadJSON(Root+'/assets/settings.json') as TJSONArray;
    F.Docs:=TSettingsFiles.Create(Dir);
    F.Populate;
    F.ShowModal;
  finally F.Free end;
end;
end.
