program TestNativeFlow;
{$mode objfpc}{$H+}{$codepage utf8}
uses Interfaces,Forms,Controls,ExtCtrls,SysUtils,MainWindow,GameplayEditor,AccountEditor,
  LocalFiles,FrostyPacks,Classes,LazUTF8;
type TProbe=class
  Clock:TTimer;
  Seen,Failed:Boolean;
  AccountStep: Integer;
  procedure InspectAccount(Sender: TObject);
  procedure Inspect(Sender:TObject);
end;
procedure TProbe.InspectAccount(Sender: TObject);
var Form: TAccountForm;
begin
  if not (Screen.ActiveCustomForm is TAccountForm) then Exit;
  Clock.Enabled := False;
  Form := TAccountForm(Screen.ActiveCustomForm);
  if (Form.PasswordEdit.Text <> '') or (Form.PasswordEdit.PasswordChar = #0) then Halt(20);
  case AccountStep of
    0: begin
      Form.EmailEdit.Text := 'test+bot@example.invalid';
      Form.PasswordEdit.Text := 'abc#12;3=4';
      Form.ShowPassword.Checked := True;
      if Form.PasswordEdit.PasswordChar <> #0 then Halt(21);
      Form.ShowPassword.Checked := False;
      if Form.PasswordEdit.PasswordChar = #0 then Halt(22);
      Form.NameEdit.Text := '测试昵称';
      Form.SaveButton.Click;
    end;
    1: begin
      if (Form.EmailEdit.Text <> 'test+bot@example.invalid') or (Form.NameEdit.Text <> '测试昵称') then Halt(23);
      Form.PasswordEdit.Text := 'discard';
      Form.CancelButton.Click;
    end;
    2: begin
      Form.NameEdit.Text := '改名';
      Form.SaveButton.Click;
    end;
  end;
  Inc(AccountStep);
end;

procedure TProbe.Inspect(Sender:TObject);
var F:TGameplayForm; I:Integer; Found:Boolean;
begin
  Found:=False;
  for I:=0 to Screen.CustomFormCount-1 do
    if Screen.CustomForms[I] is TGameplayForm then begin
      F:=TGameplayForm(Screen.CustomForms[I]); Found:=True; Break;
    end;
  if not Found then Exit;
  Clock.Enabled:=False;

  Seen:=True;
  Failed:=F.Fields.Items.Count<100;
  if Failed then F.ModalResult:=mrCancel else F.SaveButton.Click;
end;
function FlatText(const S: string): string;
begin
  Result := StringReplace(Trim(AdjustLineBreaks(S)),LineEnding,' ',[rfReplaceAll]);
end;

var W:TLauncherWindow; Runner:TProbe; Root,Game:string; I:Integer;
begin
  try
  Root:=ParamStrUTF8(1); Game:=ParamStrUTF8(2);
  RequireDerivedFormResource:=True;
  Application.Initialize; Application.CreateForm(TLauncherWindow,W);
  W.OpenProject(Root,Game); W.Show; Application.ProcessMessages;
  if (W.Pages.ActivePage <> W.OverviewTab) or
     (W.DiagnosticTab.PageIndex <> W.NamesTab.PageIndex + 1) or
     (W.AboutTab.PageIndex <> W.DiagnosticTab.PageIndex + 1) then Halt(34);
  WriteBytesAtomic(Game+'/BF1OFFLINE.exe','fixture');
  ForceDirectories(Game+'/ModData/GUI Pack/Data');
  ForceDirectories(Game+'/ModData/GUI Pack/Patch');
  WriteBytesAtomic(Game+'/ModData/GUI Pack/Patch/layout.toc','layout');
  WriteBytesAtomic(Game+'/ModData/GUI Pack/Patch/mods.json','[]');
  W.RefreshButton.Click;
  if (W.PackList.Items.Count<>3) or (W.PackList.ItemIndex<>1) then Halt(14);
  W.PackList.ItemIndex:=W.PackList.Items.IndexOf('GUI Pack');
  W.PackChanged(W.PackList);
  if not W.StartButton.Enabled or (Pos('GUI Pack',W.Status.SimpleText)=0) then Halt(15);
  if RememberedPack(Root,Game)<>'GUI Pack' then Halt(18);
  WriteBytesAtomic(Game+'/ModData/GUI Pack/Patch/layout.toc','');
  W.RefreshButton.Click;
  if W.StartButton.Enabled or (W.PackList.ItemIndex<>2) or (Pos('layout.toc',W.Status.SimpleText)=0) then Halt(16);
  W.PackList.ItemIndex:=0;
  W.PackChanged(W.PackList);
  if not W.StartButton.Enabled or (RememberedPack(Root,Game)<>'') then Halt(17);
  W.Pages.ActivePage:=W.PresetsTab;
  if W.PresetsList.Count<>6 then Halt(10);
  for I:=0 to W.PresetsList.Count-1 do
    if W.PresetsList.Items[I]='靶场训练' then W.PresetsList.ItemIndex:=I;
  Runner:=TProbe.Create;
  Runner.Clock:=TTimer.Create(W); Runner.Clock.Interval:=100;
  W.Width := W.Constraints.MinWidth;
  Application.ProcessMessages;
  if (W.AccountButton.Left < W.HistoryButton.Left + W.HistoryButton.Width) or
     (W.AccountButton.Left + W.AccountButton.Width > W.StartButton.Left) or
     (W.AccountButton.Top <> W.StartButton.Top) then Halt(24);
  Runner.Clock.OnTimer := @Runner.InspectAccount;
  for I := 1 to 3 do begin
    Runner.Clock.Enabled := True;
    W.AccountButton.Click;
    if Runner.AccountStep <> I then Halt(25);
    if Pos('EA_password=abc#12;3=4', ReadBytes(Game+'/config.txt'))=0 then Halt(26);
  end;
  if Pos('Name=改名', ReadBytes(Game+'/config.txt'))=0 then Halt(27);
  if DirectoryExists(Game+'/.bf1bot_gui_backups') then Halt(28);
  Runner.Clock.OnTimer:=@Runner.Inspect;
  Runner.Clock.Enabled:=True;
  W.LoadPresetButton.Click;
  if not Runner.Seen or Runner.Failed then Halt(11);
  if Pos('player_damage_taken_percent=25',ReadBytes(Game+'/bf1bot_tweaks.ini'))=0 then Halt(12);
  W.Pages.ActivePage:=W.DiagnosticTab; W.AnalyzeButton.Click;
  if Pos('preset',W.DiagnosticText.Text)=0 then Halt(13);
  if (Pos('example.invalid', W.DiagnosticText.Text)>0) or (Pos('abc#12', W.DiagnosticText.Text)>0) then Halt(29);
  W.Height := W.Constraints.MinHeight;
  W.Pages.ActivePage := W.AboutTab;
  Application.ProcessMessages;
  if (W.ProjectURL.Caption <> 'https://github.com/AlphonseZetta10/bf1_bot-Optimize') or
     (W.ProjectURL.Cursor <> crHandPoint) or not Assigned(W.ProjectURL.OnClick) or
     not Assigned(W.OpenProjectButton.OnClick) or (W.ProjectURL.PopupMenu <> W.ProjectMenu) or
     not Assigned(W.CopyProjectItem.OnClick) then Halt(30);
  if not W.LicenseText.ReadOnly or (FlatText(W.LicenseText.Text) <>
     FlatText(ReadBytes(Root+'/LICENSE'))) then Halt(31);
  if (W.CreditsText.Lines.Count <> 8) or (Pos('Misaka_Mikoto_01',W.CreditsText.Text)=0) or
     (Pos('社区贡献者与测试玩家',W.CreditsText.Text)=0) then Halt(32);
  if (W.ProjectURL.Left + W.ProjectURL.Width > W.OpenProjectButton.Left) or
     (W.LicenseGroup.Left + W.LicenseGroup.Width > W.CreditsGroup.Left) or
     (W.LicenseText.ClientHeight < 60) then Halt(33);
  Runner.Clock.Free; Runner.Free;
  except on E:Exception do begin WriteBytesAtomic(Root+'/gui-error.txt',E.ClassName+': '+E.Message); Halt(45) end end;
end.
