unit GameplayEditor;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils, Forms, Controls, StdCtrls, ComCtrls, Dialogs, fpjson,
  ExtCtrls, CheckLst, SettingsDocuments, ScenarioStore;
type
  TGameplayForm = class(TForm)
    Actions: TPanel;
    SaveDraftButton, BehaviorButton:TButton;
    Fields: TListView;
    Help: TLabel;
    SyncConfig:TCheckBox;
    Filter: TEdit;
    EditButton, SaveButton, CancelButton: TButton;
    procedure BehaviorClick(Sender:TObject);
    procedure FilterChange(Sender: TObject);
    procedure FieldSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure EditClick(Sender: TObject);
    procedure SaveDraftClick(Sender:TObject);
    procedure SaveClick(Sender: TObject);
  private
    RootDir:string;
    Schema: TJSONArray;
    Docs: TSettingsFiles;
    procedure Populate;
  public
    destructor Destroy; override;
  end;
procedure EditGameplay(const Root, Dir: string; Owner: TComponent; Scenario: PPresetInfo=nil);
implementation
uses BehaviorEditor, GameSettings, DiagnosticExport, LazUTF8;
{$R *.lfm}
procedure TGameplayForm.Populate;
var I: Integer; S: TJSONObject; R: TListItem; V,LabelText: string;
begin
  Fields.Items.BeginUpdate;
  try
    Fields.Clear;
    for I:=0 to Schema.Count-1 do begin
      S:=Schema.Objects[I];
      LabelText:=S.Get('label',S.Strings['key']);
      if (Filter.Text<>'') and (Pos(UTF8LowerCase(Filter.Text),UTF8LowerCase(LabelText+' '+S.Strings['id']+' '+S.Strings['description']))=0) then Continue;
      R:=Fields.Items.Add; R.Caption:=S.Strings['section']; R.Data:=S;
      R.SubItems.Add(LabelText);
      if not ReadSetting(Docs,S,V) then V:='默认 '+DefaultValue(S);
      R.SubItems.Add(V);
    end;
  finally Fields.Items.EndUpdate end;
  EditButton.Enabled:=False;
end;
procedure TGameplayForm.FilterChange(Sender: TObject);
begin if Schema<>nil then Populate end;
procedure TGameplayForm.FieldSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
begin
  EditButton.Enabled:=Selected;
  if Selected then Help.Caption:=TJSONObject(Item.Data).Strings['description'];
end;
function PickCatalog(Owner: TComponent; Catalog: TJSONObject; var Value: string): Boolean;
var D: TForm; List: TCheckListBox; B: TButton; Extra:TEdit; LabelExtra:TLabel; IDs: TStringList; I,J: Integer;
begin
  D:=TForm.CreateNew(Owner); IDs:=TStringList.Create;
  try
    D.Caption:='勾选要禁用的装备'; D.Position:=poOwnerFormCenter; D.SetBounds(100,100,530,470);
    B:=TButton.Create(D); B.Parent:=D; B.Align:=alBottom; B.Caption:='确定'; B.ModalResult:=mrOK;
    List:=TCheckListBox.Create(D); List.Parent:=D; List.Align:=alClient;
    IDs.StrictDelimiter:=True; IDs.Delimiter:=','; IDs.QuoteChar:=#0; IDs.DelimitedText:=Value;
    for I:=0 to Catalog.Count-1 do begin
      List.Items.Add(Catalog.Items[I].AsString+'   '+Catalog.Names[I]);
      List.Checked[I]:=IDs.IndexOf(Catalog.Names[I])>=0;
    end;
    Extra:=TEdit.Create(D); Extra.Parent:=D; Extra.Align:=alBottom;
    Extra.TextHint:='其他资源 ID，以英文逗号分隔';
    LabelExtra:=TLabel.Create(D); LabelExtra.Parent:=D; LabelExtra.Align:=alBottom;
    LabelExtra.Caption:='自定义型号或目录 ID';
    for I:=IDs.Count-1 downto 0 do if Catalog.Find(IDs[I])<>nil then IDs.Delete(I);
    Extra.Text:=IDs.DelimitedText;
    Result:=D.ShowModal=mrOK;
    if Result then begin
      IDs.DelimitedText:=Extra.Text;
      for I:=0 to Catalog.Count-1 do begin
        J:=IDs.IndexOf(Catalog.Names[I]);
        if List.Checked[I] and (J<0) then IDs.Add(Catalog.Names[I])
        else if not List.Checked[I] and (J>=0) then IDs.Delete(J);
      end;
      Value:=IDs.DelimitedText;
    end;
  finally IDs.Free; D.Free end;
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
      Values.Add(Spec.Arrays['choices'].Strings[I]); List.Items.Add(Values[I]);
    end;
    List.ItemIndex:=Values.IndexOf(Value);
    Result:=(D.ShowModal=mrOK) and (List.ItemIndex>=0);
    if Result then Value:=Values[List.ItemIndex];
  finally Values.Free; D.Free end;
end;
procedure TGameplayForm.EditClick(Sender: TObject);
var S: TJSONObject; V,Prompt: string; Choices: TJSONData;
begin
  if Fields.Selected=nil then Exit;
  S:=TJSONObject(Fields.Selected.Data);
  if not ReadSetting(Docs,S,V) then V:=DefaultValue(S);
  Prompt:=S.Strings['description'];
  Choices:=S.Find('choices');
  if Choices<>nil then Prompt:=Prompt+LineEnding+Choices.AsJSON;
  if S.Strings['type']='bool' then Prompt:=Prompt+LineEnding+'1 = 开启，0 = 关闭';
  if S.Find('catalog')<>nil then begin
    if not PickCatalog(Self,S.Objects['catalog'],V) then Exit;
  end else if (S.Strings['type']='enum') or (S.Strings['type']='bool') then begin
    if not PickChoice(Self,S,V) then Exit;
  end else if not InputQuery(S.Strings['key'],Prompt,V) then Exit;
  try
    ApplySetting(Docs,S,V);
    Fields.Selected.SubItems[1]:=NormalizeValue(S,V);
  except on E: Exception do MessageDlg('参数无效',E.Message,mtError,[mbOK],0) end;
end;
procedure TGameplayForm.BehaviorClick(Sender:TObject);
begin
  try EditBehavior(RootDir,Docs,Self); Populate
  except on E:Exception do MessageDlg(E.Message,mtError,[mbOK],0) end;
end;
procedure TGameplayForm.SaveDraftClick(Sender:TObject);
var Title:string;
begin
  Title:='';
  if not InputQuery('保存当前草稿','个人预设名称',Title) then Exit;
  try
    SavePersonalDraft(RootDir,Title,Schema,Docs);
    Help.Caption:='草稿已保存为个人预设。';
  except on E:Exception do MessageDlg('保存预设',E.Message,mtError,[mbOK],0) end;
end;
procedure TGameplayForm.SaveClick(Sender: TObject);
begin
  try ValidateClasses(Docs); Docs.Commit(SyncConfig.Checked); ModalResult:=mrOK
  except on E: Exception do MessageDlg('保存配置',E.Message,mtError,[mbOK],0) end;
end;
destructor TGameplayForm.Destroy;
begin
  if Fields<>nil then Fields.Clear;
  Docs.Free; Schema.Free;
  inherited Destroy;
end;
procedure EditGameplay(const Root, Dir: string; Owner: TComponent; Scenario: PPresetInfo);
var F: TGameplayForm;
begin
  F:=TGameplayForm.Create(Owner);
  try
    F.RootDir:=Root;
    F.Schema:=LoadJSON(Root+'/assets/settings.json') as TJSONArray;
    F.Docs:=TSettingsFiles.Create(Dir);
    PrepareOriginal(F.Schema,F.Docs);
    if Scenario<>nil then begin
      LoadScenario(Root,Scenario^,F.Schema,F.Docs);
      F.Caption:='预设预览 · '+Scenario^.Title;
    end;
    F.Populate;
    if F.ShowModal=mrOK then begin
      if Scenario=nil then RecordEvent(Root,leSettings) else RecordEvent(Root,lePreset);
    end;
  finally F.Free end;
end;
end.
