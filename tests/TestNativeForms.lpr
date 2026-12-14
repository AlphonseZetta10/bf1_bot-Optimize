program TestNativeFlow;
{$mode objfpc}{$H+}{$codepage utf8}
uses Interfaces,Windows,Forms,Controls,ExtCtrls,StdCtrls,SysUtils,MainWindow,GameplayEditor,AccountEditor,
  LocalFiles,Classes,LazUTF8;
type TProbe=class
  Clock:TTimer;
  Seen:Boolean;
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
      if (Form.EmailEdit.Text <> 'test+bot@example.invalid') or (UTF8Decode(Form.NameEdit.Text) <> '测试昵称') then Halt(23);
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
var F:TGameplayForm;
begin
  if not (Screen.ActiveCustomForm is TGameplayForm) then Exit;
  Clock.Enabled:=False;
  F:=TGameplayForm(Screen.ActiveCustomForm);
  if F.Fields.Items.Count<>32 then Halt(11);
  F.Filter.Text:='地图轮换';
  if (F.Fields.Items.Count<>1) or (UTF8Decode(F.Fields.Items[0].Caption)<>'地图轮换') or
     (UTF8Decode(F.Fields.Items[0].SubItems[1])<>'征服') then Halt(14);
  F.Filter.Text:='行动模式';
  if (F.Fields.Items.Count<>6) or (UTF8Decode(F.Fields.Items[0].SubItems[1])<>'原版默认值') then Halt(15);
  F.Filter.Text:='not-a-matching-key';
  if (F.Fields.Items.Count<>0) or (Pos('没有匹配',F.Help.Caption)=0) then Halt(16);
  F.Filter.Text:='game.Bots.Count';
  if (F.Fields.Items.Count<>1) or (UTF8Decode(F.Fields.Items[0].SubItems[0])<>'初始人机数量') then Halt(12);
  Seen:=True;
  F.CancelButton.Click;
end;

function FlatText(const S: string): string;
begin
  Result := StringReplace(Trim(AdjustLineBreaks(S)),LineEnding,' ',[rfReplaceAll]);
end;

var W:TLauncherWindow; Runner:TProbe; Root,Game:string; I,PPI:Integer;
begin
  try
  Root:=ParamStrUTF8(1); Game:=ParamStrUTF8(2);
  RequireDerivedFormResource:=True;
  Application.Initialize; Application.CreateForm(TLauncherWindow,W);
  W.OpenProject(Root,Game); W.Show; Application.ProcessMessages;
  if (W.Pages.ActivePage<>W.OverviewTab) or (W.Pages.PageCount<>2) or
     (UTF8Decode(W.OverviewTab.Caption)<>'概览') then Halt(34);
  if W.StartButton.Enabled or not W.AccountButton.Enabled or (W.FilesView.Items.Count<>5) then Halt(35);
  if UTF8Decode(W.FilesView.Items[4].SubItems[1])<>'未找到（可选）' then Halt(37);
  WriteBytesAtomic(Game+'/BF1OFFLINE.exe',ReadBytes(ParamStrUTF8(0)));
  W.RefreshButton.Click;
  if W.StartButton.Enabled or (Pos('dinput8.dll',W.Status.SimpleText)=0) then Halt(36);
  Runner:=TProbe.Create;
  Runner.Clock:=TTimer.Create(W); Runner.Clock.Enabled:=False; Runner.Clock.Interval:=100;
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
  if DirectoryExists(Game+'/.bf1bot_lite_backups') then Halt(28);
  WriteBytesAtomic(Game+'/MapList.txt','A;Conquest0;1'+#10);
  WriteBytesAtomic(Game+'/config.txt',ReadBytes(Game+'/config.txt')+#10+'[Operations]'+#10+'InitialTickets=-1'+#10);
  Runner.Clock.OnTimer:=@Runner.Inspect;
  Runner.Clock.Enabled:=True;
  W.GameplayButton.Click;
  if not Runner.Seen or DirectoryExists(Game+'/.bf1bot_lite_backups') then Halt(13);
  if ReadBytes(Game+'/MapList.txt')<>'A;Conquest0;1'+#10 then Halt(17);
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
       (W.HistoryButton.BoundsRect.Right>W.AccountButton.Left) or
       (W.AccountButton.BoundsRect.Right>W.StartButton.Left) then Halt(62);
  end;
  Runner.Clock.Free; Runner.Free;
  except on E:Exception do begin WriteBytesAtomic(Root+'/gui-error.txt',E.ClassName+': '+E.Message); Halt(45) end end;
end.
