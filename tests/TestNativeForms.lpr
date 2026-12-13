program TestNativeFlow;
{$mode objfpc}{$H+}{$codepage utf8}
uses Interfaces,Windows,Forms,Controls,ExtCtrls,StdCtrls,SysUtils,MainWindow,GameplayEditor,AccountEditor,
  LocalFiles,FrostyPacks,Classes,LazUTF8;
type TProbe=class
  Clock:TTimer;
  Seen,Failed:Boolean;
  AccountStep: Integer;
  CancelTarget: Boolean;
  procedure InspectTarget(Sender: TObject);
  procedure InspectAccount(Sender: TObject);
  procedure Inspect(Sender:TObject);
end;
procedure TProbe.InspectTarget(Sender: TObject);
var D:TCustomForm; I:Integer;
begin
  D:=Screen.ActiveCustomForm;
  if (D=nil) or (D.Caption<>'Frosty 征服胜分') then Exit;
  Clock.Enabled:=False;
  for I:=0 to D.ComponentCount-1 do
    if D.Components[I] is TEdit then begin
      TEdit(D.Components[I]).Text:='2500';
      if CancelTarget then D.ModalResult:=mrCancel else D.ModalResult:=mrOK;
      Exit;
    end;
  Halt(46);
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

procedure CheckResourceLayout(W:TLauncherWindow);
begin
  Application.ProcessMessages;
  if (W.DirectoryBox.BoundsRect.Bottom>W.Pages.Top) or
     (W.PackLabel.BoundsRect.Right>W.PackList.Left) or
     (W.TargetLabel.BoundsRect.Right>W.TargetText.Left) or
     (W.FrostyGroup.BoundsRect.Bottom>W.ConquestGroup.Top) or
     (W.PackList.BoundsRect.Right>W.RefreshResourcesButton.Left) or
     (W.RefreshResourcesButton.BoundsRect.Right>W.FrostyGroup.ClientWidth) or
     (W.PackList.BoundsRect.Bottom>W.ResolvedPackText.Top) or
     (W.ResolvedPackText.BoundsRect.Bottom>W.PackStatusText.Top) or
     (W.PackStatusText.BoundsRect.Bottom>W.PackHelp.Top) or
     (W.PackHelp.BoundsRect.Bottom>W.FrostyGroup.ClientHeight) or
     (W.ConquestButton.BoundsRect.Right>W.ConquestGroup.ClientWidth) or
     (W.TargetText.BoundsRect.Right>W.ConquestButton.Left) or
     (W.ConquestButton.BoundsRect.Bottom>W.ConquestHelp.Top) or
     (W.ConquestHelp.BoundsRect.Right>W.ConquestGroup.ClientWidth) or
     (W.ConquestHelp.BoundsRect.Bottom>W.ConquestGroup.ClientHeight) then
    raise Exception.CreateFmt('Resource layout overlaps at %d PPI, %dx%d',[W.PixelsPerInch,W.Width,W.Height]);
end;

var W:TLauncherWindow; Runner:TProbe; Root,Game,TargetPath,SecondGame,LongPack:string; I,PPI:Integer;
begin
  try
  Root:=ParamStrUTF8(1); Game:=ParamStrUTF8(2);
  if not SetEnvironmentVariableW('LOCALAPPDATA',PWideChar(UTF8Decode(Root))) then RaiseLastOSError;
  TargetPath:=Root+'/BF1BotPatch/conquest-target.txt';
  RequireDerivedFormResource:=True;
  Application.Initialize; Application.CreateForm(TLauncherWindow,W);
  W.OpenProject(Root,Game); W.Show; Application.ProcessMessages;
  if (W.Pages.ActivePage <> W.OverviewTab) or
     (W.ResourcesTab.PageIndex <> W.PresetsTab.PageIndex + 1) or
     (W.NamesTab.PageIndex <> W.ResourcesTab.PageIndex + 1) or
     (W.DiagnosticTab.PageIndex <> W.NamesTab.PageIndex + 1) or
     (W.AboutTab.PageIndex <> W.DiagnosticTab.PageIndex + 1) then Halt(34);
  if (W.PackList.Parent<>W.FrostyGroup) or (W.ConquestButton.Parent<>W.ConquestGroup) or
     (W.FrostyGroup.Parent<>W.ResourcesTab) or (W.ConquestGroup.Parent<>W.ResourcesTab) then Halt(35);
  if (W.ProxyGroup.Parent<>W.OverviewTab) or W.ProxyButton.Enabled or W.RestoreProxyButton.Enabled or
     not Assigned(W.ProxyButton.OnClick) or not Assigned(W.RestoreProxyButton.OnClick) or
     not Assigned(W.ProxyInfoButton.OnClick) or not Assigned(W.ProxyHistoryButton.OnClick) then Halt(60);
  W.Pages.ActivePage:=W.ResourcesTab;
  CheckResourceLayout(W);
  if W.StartButton.Enabled or (W.TargetText.Caption<>'1000（默认）') or FileExists(TargetPath) then Halt(36);
  WriteBytesAtomic(Game+'/BF1OFFLINE.exe','fixture');
  W.RefreshButton.Click;
  if not W.StartButton.Enabled or (W.ResolvedPackText.Caption<>'原版资源') then Halt(37);
  WriteBytesAtomic(Game+'/.bf1bot_proxy_pending.json','invalid');
  W.RefreshButton.Click;
  if W.StartButton.Enabled or (W.ProxyButton.Caption<>'恢复操作') then Halt(61);
  DeleteFile(Game+'/.bf1bot_proxy_pending.json');
  W.RefreshButton.Click;
  ForceDirectories(Game+'/ModData/GUI Pack/Data');
  ForceDirectories(Game+'/ModData/GUI Pack/Patch');
  WriteBytesAtomic(Game+'/ModData/GUI Pack/Patch/layout.toc','layout');
  WriteBytesAtomic(Game+'/ModData/GUI Pack/Patch/mods.json','[]');
  W.PresetsList.ItemIndex:=3;
  W.RefreshResourcesButton.Click;
  if (W.PresetsList.ItemIndex<>3) or FileExists(Root+'/.lcl-frosty.json') then Halt(38);
  if (W.PackList.Items.Count<>3) or (W.PackList.ItemIndex<>1) then Halt(14);
  W.PackList.ItemIndex:=W.PackList.Items.IndexOf('GUI Pack');
  W.PackChanged(W.PackList);
  if not W.StartButton.Enabled or (Pos('GUI Pack',W.Status.SimpleText)=0) or
    (W.ResolvedPackText.Caption<>'GUI Pack') then Halt(15);
  if RememberedPack(Root,Game)<>'GUI Pack' then Halt(18);
  WriteBytesAtomic(Game+'/ModData/GUI Pack/Patch/layout.toc','');
  W.RefreshButton.Click;
  if W.StartButton.Enabled or (W.PackList.ItemIndex<>2) or (Pos('layout.toc',W.Status.SimpleText)=0) then Halt(16);
  if (W.ResolvedPackText.Caption<>'暂不可用') or (W.PackStatusText.Hint<>W.Status.SimpleText) then Halt(39);
  WriteBytesAtomic(Game+'/ModData/GUI Pack/Patch/layout.toc','layout');
  W.Pages.ActivePage:=W.OverviewTab;
  W.Pages.ActivePage:=W.ResourcesTab;
  if W.StartButton.Enabled then Halt(40);
  W.RefreshResourcesButton.Click;
  if not W.StartButton.Enabled or (W.ResolvedPackText.Caption<>'GUI Pack') then Halt(41);
  if not RenameFile(Game+'/ModData/GUI Pack',Game+'/removed pack') then Halt(50);
  W.RefreshResourcesButton.Click;
  if W.StartButton.Enabled or (W.PackList.Text<>'GUI Pack') or
     (Pos('找不到',W.PackStatusText.Caption)=0) then Halt(51);
  if not RenameFile(Game+'/removed pack',Game+'/ModData/GUI Pack') then Halt(52);
  SecondGame:=Root+'/second';
  ForceDirectories(SecondGame);
  WriteBytesAtomic(SecondGame+'/BF1OFFLINE.exe','fixture');
  W.DirectoryEdit.Text:=SecondGame;
  W.RefreshButton.Click;
  if (W.PackList.ItemIndex<>1) or (W.ResolvedPackText.Caption<>'原版资源') then Halt(42);
  LongPack:='Frosty & '+StringOfChar('M',70);
  ForceDirectories(SecondGame+'/ModData/'+LongPack+'/Data');
  ForceDirectories(SecondGame+'/ModData/'+LongPack+'/Patch');
  WriteBytesAtomic(SecondGame+'/ModData/'+LongPack+'/Patch/layout.toc','layout');
  WriteBytesAtomic(SecondGame+'/ModData/'+LongPack+'/Patch/mods.json',
    '[{"Name":"BF1 Bot Elite Deployment","Category":"Gameplay","Version":"1.1"}]');
  WriteBytesAtomic(SecondGame+'/bf1bot_tweaks.ini','[elite_kits]'#10'enabled=1'#10'classes=Runner');
  W.RefreshResourcesButton.Click;
  if not W.StartButton.Enabled or (W.ResolvedPackText.Hint<>LongPack) or
    (W.ResolvedPackText.Caption<>LongPack) or (W.PackList.ItemIndex<>1) then Halt(54);
  W.DirectoryEdit.Text:='';
  W.RefreshButton.Click;
  if W.StartButton.Enabled or (W.ResolvedPackText.Caption<>'未检测') then Halt(55);
  W.DirectoryEdit.Text:=Game;
  W.RefreshButton.Click;
  if W.ResolvedPackText.Caption<>'GUI Pack' then Halt(43);
  W.PackList.ItemIndex:=0;
  W.PackChanged(W.PackList);
  if not W.StartButton.Enabled or (RememberedPack(Root,Game)<>'') then Halt(17);
  ForceDirectories(TargetPath);
  W.RefreshButton.Click;
  if (Pos('无法读取',W.TargetText.Caption)=0) or not W.StartButton.Enabled then Halt(56);
  if not RemoveDir(TargetPath) then Halt(57);
  WriteBytesAtomic(TargetPath,'bad score');
  W.RefreshResourcesButton.Click;
  if Pos('无法读取',W.TargetText.Caption)=0 then Halt(44);
  W.RefreshButton.Click;
  if (Pos('配置无效',W.TargetText.Caption)=0) or not W.StartButton.Enabled then Halt(47);
  Runner:=TProbe.Create;
  Runner.Clock:=TTimer.Create(W); Runner.Clock.Interval:=100;
  Runner.Clock.OnTimer:=@Runner.InspectTarget;
  Runner.CancelTarget:=True; Runner.Clock.Enabled:=True;
  W.ConquestButton.Click;
  if ReadBytes(TargetPath)<>'bad score' then Halt(48);
  Runner.CancelTarget:=False; Runner.Clock.Enabled:=True;
  W.ConquestButton.Click;
  if (W.TargetText.Caption<>'2500') or (ConquestTarget<>2500) then Halt(49);
  W.Pages.ActivePage:=W.PresetsTab;
  if W.PresetsList.Count<>6 then Halt(10);
  for I:=0 to W.PresetsList.Count-1 do
    if W.PresetsList.Items[I]='靶场训练' then W.PresetsList.ItemIndex:=I;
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
  W.Pages.ActivePage:=W.ResourcesTab;
  for PPI in [96,120,144] do begin
    W.AutoAdjustLayout(lapAutoAdjustForDPI,W.PixelsPerInch,PPI,W.Width,MulDiv(W.Width,PPI,W.PixelsPerInch));
    if W.PixelsPerInch<>PPI then Halt(53);
    W.Width:=W.Constraints.MinWidth;
    W.Height:=W.Constraints.MinHeight;
    CheckResourceLayout(W);
    W.Pages.ActivePage:=W.OverviewTab;
    Application.ProcessMessages;
    if (W.FilesView.BoundsRect.Bottom>W.ProxyGroup.Top) or
       (W.ProxyStatus.BoundsRect.Bottom>W.ProxyButton.Top) or
       (W.ProxyInfoButton.BoundsRect.Right>W.ProxyGroup.ClientWidth) or
       (W.ProxyButton.BoundsRect.Bottom>W.ProxyGroup.ClientHeight) then Halt(62);
    W.Pages.ActivePage:=W.ResourcesTab;
    W.Width:=W.Width+200;
    W.Height:=W.Height+150;
    CheckResourceLayout(W);
  end;
  Runner.Clock.Free; Runner.Free;
  except on E:Exception do begin WriteBytesAtomic(Root+'/gui-error.txt',E.ClassName+': '+E.Message); Halt(45) end end;
end.
