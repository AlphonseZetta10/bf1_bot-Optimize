unit MainWindow;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils, Forms, Controls, StdCtrls, ComCtrls, ExtCtrls, Dialogs, Menus,
  LauncherCore;
type
  TLauncherWindow = class(TForm)
    DirectoryBox: TGroupBox;
    DirectoryEdit: TEdit;
    BrowseButton, DetectButton, StartButton, RefreshButton: TButton;
    GameplayButton, NicknameButton: TButton;
    Pages: TPageControl;
    OverviewTab, ServerTab, AboutTab: TTabSheet;
    HostGroup, JoinGroup: TGroupBox;
    HostButton, PanelButton, JoinButton: TButton;
    ServerState, HostNote, JoinNote, AddressLabel: TLabel;
    AddressEdit: TEdit;
    ServerTimer: TTimer;
    FilesView: TListView;
    HelpLabel: TLabel;
    ProjectBar: TPanel;
    ProjectURL: TLabel;
    ProjectMenu, FilesMenu: TPopupMenu;
    CopyProjectItem, RevealFileItem: TMenuItem;
    OpenProjectButton: TButton;
    LicenseGroup, CreditsGroup: TGroupBox;
    LicenseText, CreditsText: TMemo;
    Status: TStatusBar;
    FolderDialog: TSelectDirectoryDialog;
    procedure FilesContextPopup(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
    procedure RevealFileClick(Sender: TObject);
    procedure OpenProjectClick(Sender: TObject);
    procedure CopyProjectClick(Sender: TObject);
    procedure DetectClick(Sender: TObject);
    procedure BrowseClick(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure GameplayClick(Sender: TObject);
    procedure NicknameClick(Sender: TObject);
    procedure StartClick(Sender: TObject);
    procedure PageChanged(Sender: TObject);
    procedure HostClick(Sender: TObject);
    procedure JoinClick(Sender: TObject);
    procedure PanelClick(Sender: TObject);
    procedure AddressKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure ServerTimerTick(Sender: TObject);
  private
    FRoot: string;
    procedure RefreshGame;
    procedure RefreshServer;
    procedure ShowError(const Msg: string);
  public
    procedure OpenProject(const Root, ExplicitGameDir: string);
  end;
var LauncherWindow: TLauncherWindow;
implementation
uses LCLIntf, Clipbrd, NicknameEditor, GameplayEditor,
  InstallationReport, LocalFiles, GameInstallation, GameGuard, Windows, ShlObj, ActiveX;
{$R *.lfm}
function LicenseParagraphs(const FileName: string): string;
var Lines: TStringList; I: Integer;
begin
  Lines := TStringList.Create;
  try
    Lines.Text := ReadBytes(FileName, 65536);
    Result := '';
    for I := 0 to Lines.Count - 1 do begin
      if Lines[I] = '' then Continue;
      if I > 0 then begin
        if Lines[I-1] = '' then Result := Result + LineEnding + LineEnding
        else Result := Result + ' ';
      end;
      Result := Result + Lines[I];
    end;
  finally
    Lines.Free;
  end;
end;

procedure TLauncherWindow.OpenProject(const Root, ExplicitGameDir: string);
begin
  FRoot := Root;
  AddressEdit.Text := '127.0.0.1:' + DefaultServerPort;
  Caption := Application.Title;
  try
    LicenseText.Text := LicenseParagraphs(Root + '/LICENSE');
  except
    on E: Exception do LicenseText.Text := '无法读取 LICENSE 文件，请检查启动器目录。';
  end;
  try
    if ExplicitGameDir <> '' then DirectoryEdit.Text := ExplicitGameDir
    else DirectoryEdit.Text := LoadGameDirectory(Root);
  except on E: Exception do ShowError(E.Message) end;
  RefreshGame;
end;
procedure TLauncherWindow.ShowError(const Msg: string);
begin
  Status.SimpleText := Msg;
  MessageDlg('BF1BOT Lite',Msg,mtError,[mbOK],0);
end;
procedure TLauncherWindow.RefreshGame;
var I: Integer; Item: TListItem; Dir: string; State:TInstallation;
begin
  Dir := DirectoryEdit.Text;
  NicknameButton.Enabled := HasGameFile(Dir,'bf1.exe') or HasGameFile(Dir,OfflineExe);
  GameplayButton.Enabled := NicknameButton.Enabled;
  State := InspectInstallation(Dir);
  FilesView.Items.BeginUpdate;
  try
    FilesView.Clear;
    for I := Low(InstallationReport.Components) to High(InstallationReport.Components) do begin
      Item := FilesView.Items.Add;
      Item.Caption := ComponentRoles[I];
      Item.SubItems.Add(InstallationReport.Components[I]);
      Item.SubItems.Add(State.Status[I]);
    end;
  finally FilesView.Items.EndUpdate end;
  StartButton.Enabled := State.Issue = '';
  if StartButton.Enabled then Status.SimpleText := '可以启动离线游戏。'
  else Status.SimpleText := State.Issue;
  if Pages.ActivePage=ServerTab then RefreshServer;
end;

procedure TLauncherWindow.RefreshServer;
var Roles:TGameRoles;
begin
  HostButton.Enabled:=False;
  JoinButton.Enabled:=False;
  PanelButton.Enabled:=False;
  if not StartButton.Enabled then begin
    ServerState.Caption:='请在「概览」检查游戏文件';
    Status.SimpleText:='请先在「概览」检查游戏目录和 MSK 文件。';
    Exit;
  end;
  try
    Roles:=RunningRoles(UTF8Decode(ExpandFileName(GameFile(DirectoryEdit.Text,OfflineExe))));
    if grUnknown in Roles then raise Exception.Create('无法识别已有游戏进程，请检查权限后重试。');
    PanelButton.Enabled:=grServer in Roles;
    HostButton.Enabled:=not PanelButton.Enabled;
    JoinButton.Enabled:=not (grClient in Roles);
    if PanelButton.Enabled then ServerState.Caption:='服务器进程运行中'
    else ServerState.Caption:='服务器未启动';
    if not JoinButton.Enabled then Status.SimpleText:='游戏客户端正在运行，请先退出客户端再连接。'
    else Status.SimpleText:='服务器状态以当前游戏目录为准。点击「刷新」可重新检测。';
  except
    on E:Exception do begin
      ServerState.Caption:='无法确认运行状态';
      Status.SimpleText:=E.Message;
    end;
  end;
end;

procedure TLauncherWindow.PageChanged(Sender:TObject);
begin
  if FRoot='' then Exit;
  StartButton.Default:=Pages.ActivePage<>ServerTab;
  if Pages.ActivePage=ServerTab then RefreshServer
  else if StartButton.Enabled then Status.SimpleText:='可以启动离线游戏。';
end;

procedure TLauncherWindow.ServerTimerTick(Sender:TObject);
begin
  ServerTimer.Enabled:=False;
  if Pages.ActivePage=ServerTab then RefreshServer;
end;

procedure TLauncherWindow.HostClick(Sender:TObject);
begin
  try
    StartGame(DirectoryEdit.Text,lmServer);
    HostButton.Enabled:=False;
    ServerState.Caption:='服务器启动中…';
    Status.SimpleText:='等待服务器就绪后，可在下方连接本机。';
    ServerTimer.Enabled:=True;
  except
    on E:Exception do begin
      RefreshServer;
      ShowError(E.Message);
    end;
  end;
end;

procedure TLauncherWindow.PanelClick(Sender:TObject);
begin
  if not OpenURL('http://127.0.0.1:10721/') then
    ShowError('请在本机浏览器打开 http://127.0.0.1:10721/。');
end;

procedure TLauncherWindow.AddressKeyDown(Sender:TObject; var Key:Word; Shift:TShiftState);
begin
  if (Key=VK_RETURN) and (Shift=[]) then begin
    Key:=0;
    if JoinButton.Enabled then JoinButton.Click;
  end;
end;

procedure TLauncherWindow.JoinClick(Sender:TObject);
begin
  try
    StartGame(DirectoryEdit.Text,lmJoin,AddressEdit.Text);
    Close;
  except
    on E:EConvertError do begin
      ShowError(E.Message);
      AddressEdit.SetFocus;
      AddressEdit.SelectAll;
    end;
    on E:Exception do begin
      RefreshServer;
      ShowError(E.Message);
    end;
  end;
end;

procedure TLauncherWindow.FilesContextPopup(Sender: TObject; MousePos: TPoint;
  var Handled: Boolean);
var Item: TListItem;
begin
  if MousePos.X = -1 then Item := FilesView.Selected
  else Item := FilesView.GetItemAt(MousePos.X, MousePos.Y);
  Handled := Item = nil;
  if Handled then Exit;
  FilesView.Selected := Item;
  Item.Focused := True;
  RevealFileItem.Enabled := HasGameFile(DirectoryEdit.Text, Item.SubItems[0]);
end;

procedure TLauncherWindow.RevealFileClick(Sender: TObject);
var
  Item: TListItem;
  Path: string;
  Id: LPITEMIDLIST;
  Res: HRESULT;
begin
  Item := FilesView.Selected;
  if Item = nil then Exit;
  if not HasGameFile(DirectoryEdit.Text, Item.SubItems[0]) then begin
    RefreshGame;
    Status.SimpleText := '找不到所选文件，已刷新列表。';
    Exit;
  end;
  Path := ExpandFileName(IncludeTrailingPathDelimiter(DirectoryEdit.Text) + Item.SubItems[0]);
  Id := nil;
  Res := SHParseDisplayName(PWideChar(UTF8Decode(Path)), nil, Id, 0, nil);
  if Res >= 0 then begin
    try
      Res := SHOpenFolderAndSelectItems(Id, 0, LPPCITEMIDLIST(nil), 0);
    finally
      CoTaskMemFree(Id);
    end;
  end;
  if Res < 0 then ShowError(Format('无法在资源管理器中定位文件（错误码 %.8x）。', [Cardinal(Res)]));
end;

procedure TLauncherWindow.DetectClick(Sender: TObject);
var Dir: string;
begin
  try
    Dir := FindInstalledGame;
    if Dir = '' then begin
      Status.SimpleText := '未检测到游戏目录，请点击「选择目录…」手动指定。';
      Exit;
    end;
    RememberGameDirectory(FRoot, Dir);
    DirectoryEdit.Text := Dir;
    RefreshGame;
  except on E: Exception do ShowError(E.Message) end;
end;
procedure TLauncherWindow.BrowseClick(Sender: TObject);
begin
  FolderDialog.InitialDir := DirectoryEdit.Text;
  if not FolderDialog.Execute then Exit;
  try
    RememberGameDirectory(FRoot,FolderDialog.FileName);
    DirectoryEdit.Text := FolderDialog.FileName;
    RefreshGame;
  except on E: Exception do ShowError(E.Message) end;
end;
procedure TLauncherWindow.RefreshClick(Sender: TObject);
begin
  RefreshGame;
end;
procedure TLauncherWindow.CopyProjectClick(Sender: TObject);
begin
  Clipboard.AsText := ProjectURL.Caption;
  Status.SimpleText := '已复制 GitHub 项目链接。';
end;

procedure TLauncherWindow.OpenProjectClick(Sender: TObject);
begin
  if not OpenURL(ProjectURL.Caption) then
    Status.SimpleText := '无法打开项目主页。请右键复制链接，在浏览器中打开。';
end;

procedure TLauncherWindow.GameplayClick(Sender: TObject);
begin
  try
    if EditGameplay(DirectoryEdit.Text, Self) then begin
      RefreshGame;
      Status.SimpleText := '玩法设置已保存到 config.txt。';
    end;
  except
    on E: Exception do ShowError(E.Message);
  end;
end;

procedure TLauncherWindow.NicknameClick(Sender: TObject);
begin
  try
    if EditNickname(DirectoryEdit.Text, Self) then begin
      RefreshGame;
      Status.SimpleText := '玩家昵称已保存到 config.txt。';
    end;
  except
    on E: Exception do ShowError(E.Message);
  end;
end;

procedure TLauncherWindow.StartClick(Sender: TObject);
begin
  try
    StartGame(DirectoryEdit.Text);
    Close;
  except on E: Exception do ShowError(E.Message) end;
end;
end.
