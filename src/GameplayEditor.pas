unit GameplayEditor;
{$mode objfpc}{$H+}{$codepage utf8}
interface

uses Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs, SettingsDocuments;

type
  TGameplayForm = class(TForm)
    MatchGroup, AdvancedGroup: TGroupBox;
    CountLabel, ModeLabel, CountNote, RouteNote, ProgressNote, XPLabel, RankLabel: TLabel;
    CountEdit, XPEdit, RankEdit: TEdit;
    ModeEdit: TComboBox;
    UnlockCheck, BayonetCheck, RouteCheck, RateCheck, DedicatedCheck: TCheckBox;
    SaveButton, CancelButton: TButton;
    procedure SaveClick(Sender: TObject);
  private
    Docs: TSettingsFiles;
    Original: RawByteString;
    procedure LoadFields;
    function EditedConfig: RawByteString;
  end;

function EditGameplay(const Dir: string; Owner: TComponent): Boolean;

implementation

{$R *.lfm}

procedure TGameplayForm.LoadFields;
var ShowProgression: Boolean; Value: RawByteString; Shrink: Integer;
  function ReadField(const Section, Key: string): string;
  var V: RawByteString;
  begin
    if FindValue(Original, Section, Key, V) then Result := V else Result := '';
  end;
  procedure LoadSwitch(Box: TCheckBox; const Section, Key: string);
  begin
    case LowerCase(ReadField(Section, Key)) of
      '1','true','yes','on': Box.State := cbChecked;
      '0','false','no','off': Box.State := cbUnchecked;
      else Box.State := cbGrayed;
    end;
    Box.Tag := Ord(Box.State);
  end;
begin
  Original := Docs.Text(sfGame);
  CountEdit.Text := ReadField('Bots', 'Count');
  ModeEdit.Text := ReadField('Match', 'Mode');
  XPEdit.Text := ReadField('Progression', 'XPPerRank');
  RankEdit.Text := ReadField('Progression', 'MaxRank');
  LoadSwitch(UnlockCheck, 'Player', 'UnlockAll');
  LoadSwitch(BayonetCheck, 'Bots', 'BayonetCharge');
  LoadSwitch(RouteCheck, 'Bots', 'ManualGroundRoute');
  LoadSwitch(RateCheck, 'Network', 'Enable60Hz');
  LoadSwitch(DedicatedCheck, 'Match', 'UseDedicatedServer');
  ShowProgression := FindValue(Original, 'Progression', 'XPPerRank', Value) or
                     FindValue(Original, 'Progression', 'MaxRank', Value);
  DedicatedCheck.Visible := not ShowProgression or
                            FindValue(Original, 'Match', 'UseDedicatedServer', Value);
  if not ShowProgression then begin
    XPLabel.Hide;
    XPEdit.Hide;
    RankLabel.Hide;
    RankEdit.Hide;
    ProgressNote.Hide;
    // Use scaled control positions so the compact layout also works at high DPI.
    Shrink := ProgressNote.Top - RouteNote.Top;
    AdvancedGroup.Height := AdvancedGroup.Height - Shrink;
    SaveButton.Top := SaveButton.Top - Shrink;
    CancelButton.Top := CancelButton.Top - Shrink;
    ClientHeight := ClientHeight - Shrink;
  end;
end;

function TGameplayForm.EditedConfig: RawByteString;
var Config: RawByteString;
  procedure ChangeSwitch(Box: TCheckBox; const Section, Key: string);
  begin
    if (Box.State <> cbGrayed) and (Ord(Box.State) <> Box.Tag) then
      SetValue(Config, Section, Key, IntToStr(Ord(Box.State=cbChecked)));
  end;
  procedure ChangeField(Edit: TWinControl; const Section, Key, Input, CaptionText: string;
    MaxValue: Integer);
  var Prior: RawByteString; Value: string; C: Char; N: Integer;
    procedure Invalid(const Reason: string);
    begin
      Edit.SetFocus;
      raise Exception.Create(CaptionText + Reason);
    end;
  begin
    Value := Trim(Input);
    Prior := '';
    FindValue(Original, Section, Key, Prior);
    if Value = Prior then Exit;
    if Value = '' then Invalid('不能为空。');
    if MaxValue > 0 then begin
      for C in Value do
        if not (C in ['0'..'9']) then Invalid('须为非负整数。');
      if not TryStrToInt(Value, N) or (N < 0) or (N > MaxValue) then
        Invalid(Format('的范围为 0–%d。', [MaxValue]));
      Value := IntToStr(N);
    end else begin
      for C in Value do
        if (C <= ' ') or (C in ['#',';','=','[',']']) then
          Invalid('代码不能包含空格或配置分隔符。');
    end;
    SetValue(Config, Section, Key, Value);
  end;
begin
  Config := Original;
  ChangeSwitch(UnlockCheck, 'Player', 'UnlockAll');
  ChangeField(ModeEdit, 'Match', 'Mode', ModeEdit.Text, '默认模式', 0);
  if DedicatedCheck.Visible then
    ChangeSwitch(DedicatedCheck, 'Match', 'UseDedicatedServer');
  ChangeField(CountEdit, 'Bots', 'Count', CountEdit.Text, '人机数量', 255);
  ChangeSwitch(BayonetCheck, 'Bots', 'BayonetCharge');
  ChangeSwitch(RouteCheck, 'Bots', 'ManualGroundRoute');
  if XPEdit.Visible then begin
    ChangeField(XPEdit, 'Progression', 'XPPerRank', XPEdit.Text, '每级经验', MaxInt);
    ChangeField(RankEdit, 'Progression', 'MaxRank', RankEdit.Text, '等级上限', MaxInt);
  end;
  ChangeSwitch(RateCheck, 'Network', 'Enable60Hz');
  Result := Config;
end;

procedure TGameplayForm.SaveClick(Sender: TObject);
begin
  try
    Docs.SetText(sfGame, EditedConfig);
    Docs.Commit;
    ModalResult := mrOK;
  except
    on E: Exception do MessageDlg('无法保存玩法设置', E.Message, mtError, [mbOK], 0);
  end;
end;

function EditGameplay(const Dir: string; Owner: TComponent): Boolean;
var Form: TGameplayForm;
begin
  Form := TGameplayForm.Create(Owner);
  try
    Form.Docs := TSettingsFiles.Create(Dir);
    Form.LoadFields;
    Result := Form.ShowModal = mrOK;
  finally
    Form.Docs.Free;
    Form.Free;
  end;
end;
end.
