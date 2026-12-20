program TestNativeFlow;
{$mode objfpc}{$H+}{$codepage utf8}
uses Interfaces,Windows,Forms,Controls,ExtCtrls,StdCtrls,SysUtils,MainWindow,NicknameEditor,GameplayEditor,
  LocalFiles,Classes,LazUTF8;
type TProbe=class
  Clock:TTimer;
  NicknameStep, GameplayStep: Integer;
  procedure InspectGameplay(Sender: TObject);
  procedure InspectNickname(Sender: TObject);
end;
procedure TProbe.InspectNickname(Sender: TObject);
var Form: TNicknameForm;
begin
  if not (Screen.ActiveCustomForm is TNicknameForm) then Exit;
  Clock.Enabled := False;
  Form := TNicknameForm(Screen.ActiveCustomForm);
  if (Form.FindComponent('EmailEdit')<>nil) or (Form.FindComponent('PasswordEdit')<>nil) then Halt(20);
  case NicknameStep of
    0: begin
      if Form.NameEdit.Text <> 'Original' then Halt(21);
      Form.NameEdit.Text := ' 测试昵称 ';
      Form.SaveButton.Click;
    end;
    1: begin
      if UTF8Decode(Form.NameEdit.Text) <> '测试昵称' then Halt(22);
      Form.NameEdit.Text := 'discard';
      Form.CancelButton.Click;
    end;
  end;
  Inc(NicknameStep);
end;

procedure TProbe.InspectGameplay(Sender: TObject);
var F: TGameplayForm;
begin
  if not (Screen.ActiveCustomForm is TGameplayForm) then Exit;
  Clock.Enabled := False;
  F := TGameplayForm(Screen.ActiveCustomForm);
  case GameplayStep of
    0: begin
      if F.DedicatedCheck.Visible or not F.XPEdit.Visible or
         (F.CountEdit.Text<>'0') or (F.ModeEdit.Text<>'Conquest0') or
         (F.XPEdit.Text<>'10000') or (F.RankEdit.Text<>'100') or
         not F.UnlockCheck.Checked or not F.BayonetCheck.Checked or
         not F.RouteCheck.Checked or F.RateCheck.Checked then Halt(70);
      F.CountEdit.Text := '35';
      F.ModeEdit.Text := 'Rush0';
      F.XPEdit.Text := '2500';
      F.RankEdit.Text := '125';
      F.UnlockCheck.Checked := False;
      F.BayonetCheck.Checked := False;
      F.RouteCheck.Checked := False;
      F.RateCheck.Checked := True;
      F.SaveButton.Click;
    end;
    1: begin
      if (F.CountEdit.Text<>'35') or (F.ModeEdit.Text<>'Rush0') or
         (F.XPEdit.Text<>'2500') or (F.RankEdit.Text<>'125') or
         F.UnlockCheck.Checked or F.BayonetCheck.Checked or
         F.RouteCheck.Checked or not F.RateCheck.Checked then Halt(71);
      F.CountEdit.Text := '100';
      F.RateCheck.Checked := False;
      F.CancelButton.Click;
    end;
    2: begin
      if (F.ModeEdit.Text<>'CustomMode7') or (F.XPEdit.Text<>'') or
         (F.RouteCheck.State<>cbGrayed) then Halt(72);
      F.CountEdit.Text := '255';
      F.SaveButton.Click;
    end;
    3: begin
      if not F.DedicatedCheck.Visible or not F.DedicatedCheck.Checked or
         F.XPEdit.Visible or F.RankEdit.Visible or F.ProgressNote.Visible or
         (F.UnlockCheck.BoundsRect.Right>F.DedicatedCheck.Left) or
         (F.AdvancedGroup.BoundsRect.Bottom>F.SaveButton.Top) or
         (F.SaveButton.BoundsRect.Bottom>F.ClientHeight) then Halt(76);
      F.DedicatedCheck.Checked:=False;
      F.SaveButton.Click;
    end;
    4: begin
      if F.DedicatedCheck.State<>cbUnchecked then Halt(77);
      F.DedicatedCheck.Checked:=True;
      F.CancelButton.Click;
    end;
    5: begin
      if F.DedicatedCheck.State<>cbUnchecked then Halt(78);
      F.DedicatedCheck.Checked:=True;
      F.SaveButton.Click;
    end;
  end;
  Inc(GameplayStep);
end;

function FlatText(const S: string): string;
begin
  Result := StringReplace(Trim(AdjustLineBreaks(S)),LineEnding,' ',[rfReplaceAll]);
end;

const
  Sample='[Player]'+#13#10+'UnlockAll=1'+#13#10+'# nickname'+#13#10+'Name=Original'+#13#10+
         '[Match]'+#13#10+'Mode=Conquest0'+#13#10+'[Bots]'+#13#10+'Count = 0 ; bots'+#13#10+
         'BayonetCharge=1'+#13#10+'ManualGroundRoute=1'+#13#10+'[Progression]'+#13#10+
         'XPPerRank=10000'+#13#10+'MaxRank=100'+#13#10+'[Network]'+#13#10+'Enable60Hz=0'+#13#10+
         'Unknown=preserved';
  Edited='[Player]'+#13#10+'UnlockAll=0'+#13#10+'# nickname'+#13#10+'Name=测试昵称'+#13#10+
         '[Match]'+#13#10+'Mode=Rush0'+#13#10+'[Bots]'+#13#10+'Count = 35 ; bots'+#13#10+
         'BayonetCharge=0'+#13#10+'ManualGroundRoute=0'+#13#10+'[Progression]'+#13#10+
         'XPPerRank=2500'+#13#10+'MaxRank=125'+#13#10+'[Network]'+#13#10+'Enable60Hz=1'+#13#10+
         'Unknown=preserved';
  Partial='[Match]'+#10+'Mode=CustomMode7'+#10+'[Bots]'+#10;
  Dedicated='[Match]'+#10+'Mode=Conquest0'+#10+'UseDedicatedServer = 1 ; server'+#10+
            '[Bots]'+#10+'Count=41'+#10+'[Network]'+#10+'Enable60Hz=0'+#10;
var W:TLauncherWindow; Runner:TProbe; Root,Game:string; I,PPI:Integer;
begin
  try
  Root:=ParamStrUTF8(1); Game:=ParamStrUTF8(2);
  RequireDerivedFormResource:=True;
  Application.Initialize; Application.CreateForm(TLauncherWindow,W);
  W.OpenProject(Root,Game); W.Show; Application.ProcessMessages;
  if (W.Pages.ActivePage<>W.OverviewTab) or (W.Pages.PageCount<>3) or
     (W.Pages.Pages[1]<>W.ServerTab) or (UTF8Decode(W.ServerTab.Caption)<>'服务器') or
     (UTF8Decode(W.OverviewTab.Caption)<>'概览') then Halt(34);
  if W.StartButton.Enabled or not W.NicknameButton.Enabled or (W.FilesView.Items.Count<>4) then Halt(35);
  if (W.FilesView.Items[1].SubItems[0]<>'bf1_no_drm.exe') or
     not W.GameplayButton.Enabled or (W.FindComponent('HistoryButton')<>nil) then Halt(37);
  WriteBytesAtomic(Game+'/config.txt',Sample);
  WriteBytesAtomic(Game+'/bf1_no_drm.exe',ReadBytes(ParamStrUTF8(0)));
  W.RefreshButton.Click;
  if W.StartButton.Enabled or (Pos('dinput8.dll',W.Status.SimpleText)=0) then Halt(36);
  Runner:=TProbe.Create;
  Runner.Clock:=TTimer.Create(W); Runner.Clock.Enabled:=False; Runner.Clock.Interval:=100;
  W.Width := W.Constraints.MinWidth;
  Application.ProcessMessages;
  if (W.NicknameButton.Left < W.RefreshButton.Left + W.RefreshButton.Width) or
     (W.NicknameButton.Left + W.NicknameButton.Width > W.StartButton.Left) or
     (W.NicknameButton.Top <> W.StartButton.Top) then Halt(24);
  Runner.Clock.OnTimer := @Runner.InspectNickname;
  for I := 1 to 2 do begin
    Runner.Clock.Enabled := True;
    W.NicknameButton.Click;
    if Runner.NicknameStep <> I then Halt(25);
    if not SameBytes(ReadBytes(Game+'/config.txt'),StringReplace(Sample,'Original','测试昵称',[])) then Halt(26);
  end;
  if DirectoryExists(Game+'/.bf1bot_lite_backups') then Halt(28);
  Runner.Clock.OnTimer := @Runner.InspectGameplay;
  for I := 1 to 6 do begin
    if I=3 then WriteBytesAtomic(Game+'/config.txt',Partial);
    if I=4 then WriteBytesAtomic(Game+'/config.txt',Dedicated);
    Runner.Clock.Enabled := True;
    W.GameplayButton.Click;
    if Runner.GameplayStep<>I then Halt(73);
    if I<3 then begin
      if not SameBytes(ReadBytes(Game+'/config.txt'),Edited) then Halt(74);
    end else if I=3 then begin
      if not SameBytes(ReadBytes(Game+'/config.txt'),Partial+'Count=255'+#10) then Halt(75);
    end else if I<6 then begin
      if not SameBytes(ReadBytes(Game+'/config.txt'),
        StringReplace(Dedicated,'1 ; server','0 ; server',[])) then Halt(79);
    end else if not SameBytes(ReadBytes(Game+'/config.txt'),Dedicated) then Halt(80);
  end;
  if FileExists(Game+'/MapList.txt') then Halt(29);
  W.Height := W.Constraints.MinHeight;
  W.Pages.ActivePage := W.AboutTab;
  Application.ProcessMessages;
  if (W.ProjectURL.Caption <> 'https://github.com/AlphonseZetta10/bf1_bot-Optimize') or
     (W.ProjectURL.Cursor <> crHandPoint) or not Assigned(W.ProjectURL.OnClick) or
     not Assigned(W.OpenProjectButton.OnClick) or (W.ProjectURL.PopupMenu <> W.ProjectMenu) or
     not Assigned(W.CopyProjectItem.OnClick) then Halt(30);
  if not W.LicenseText.ReadOnly or (FlatText(W.LicenseText.Text) <>
     FlatText(ReadBytes(Root+'/LICENSE'))) then Halt(31);
  if (W.CreditsText.Lines.Count <> 3) or (Pos('Misaka_Mikoto_01',W.CreditsText.Text)=0) or
     (Pos('社区贡献者与测试玩家',W.CreditsText.Text)=0) then Halt(32);
  if (W.ProjectURL.Left + W.ProjectURL.Width > W.OpenProjectButton.Left) or
     (W.LicenseGroup.Left + W.LicenseGroup.Width > W.CreditsGroup.Left) or
     (W.LicenseText.ClientHeight < 60) then Halt(33);
  W.Pages.ActivePage:=W.OverviewTab;
  for PPI in [96,120,144] do begin
    W.AutoAdjustLayout(lapAutoAdjustForDPI,W.PixelsPerInch,PPI,W.Width,MulDiv(W.Width,PPI,W.PixelsPerInch));
    W.Width:=W.Constraints.MinWidth;
    W.Height:=W.Constraints.MinHeight;
    Application.ProcessMessages;
    if (W.DirectoryEdit.BoundsRect.Right>W.DetectButton.Left) or
       (W.DetectButton.BoundsRect.Right>W.BrowseButton.Left) or
       (W.BrowseButton.BoundsRect.Right>W.DirectoryBox.ClientWidth) then Halt(39);
    if (W.FilesView.BoundsRect.Bottom>W.HelpLabel.Top) or
       (W.RefreshButton.BoundsRect.Right>W.GameplayButton.Left) or
       (W.GameplayButton.BoundsRect.Right>W.NicknameButton.Left) or
       (W.NicknameButton.BoundsRect.Right>W.StartButton.Left) then Halt(62);
    W.Pages.ActivePage:=W.ServerTab;
    W.PageChanged(W.Pages);
    Application.ProcessMessages;
    if (W.AddressEdit.Text<>'127.0.0.1:25200') or W.StartButton.Default or
       W.HostButton.Enabled or W.JoinButton.Enabled or W.PanelButton.Enabled or
       not Assigned(W.HostButton.OnClick) or not Assigned(W.JoinButton.OnClick) or
       not Assigned(W.AddressEdit.OnKeyDown) then Halt(81);
    if (W.HostGroup.BoundsRect.Bottom>W.JoinGroup.Top) or
       (W.JoinGroup.BoundsRect.Bottom>W.ServerTab.ClientHeight) then Halt(82);
    if (W.ServerState.BoundsRect.Right>W.PanelButton.Left) or
       (W.PanelButton.BoundsRect.Right>W.HostButton.Left) or
       (W.HostButton.BoundsRect.Right>W.HostGroup.ClientWidth) or
       (W.HostNote.BoundsRect.Right>W.HostGroup.ClientWidth) then Halt(83);
    if (W.AddressLabel.BoundsRect.Right>W.AddressEdit.Left) or
       (W.AddressEdit.BoundsRect.Right>W.JoinButton.Left) or
       (W.JoinButton.BoundsRect.Right>W.JoinGroup.ClientWidth) or
       (W.JoinNote.BoundsRect.Right>W.JoinGroup.ClientWidth) then Halt(84);
    W.Pages.ActivePage:=W.OverviewTab;
    W.PageChanged(W.Pages);
  end;
  Runner.Clock.Free; Runner.Free;
  except on E:Exception do begin WriteBytesAtomic(Root+'/gui-error.txt',E.ClassName+': '+E.Message); Halt(45) end end;
end.
