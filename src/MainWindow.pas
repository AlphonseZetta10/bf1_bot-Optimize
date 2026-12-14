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
    GameplayButton, HistoryButton, AccountButton: TButton;
    Pages: TPageControl;
    OverviewTab, AboutTab: TTabSheet;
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
    procedure GameplayClick(Sender: TObject);
    procedure DetectClick(Sender: TObject);
    procedure BrowseClick(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure HistoryClick(Sender:TObject);
    procedure AccountClick(Sender: TObject);
    procedure StartClick(Sender: TObject);
  private
    FRoot: string;
    procedure RefreshGame;
    procedure ShowError(const Msg: string);
  public
    procedure OpenProject(const Root, ExplicitGameDir: string);
  end;
var LauncherWindow: TLauncherWindow;
implementation
uses LCLIntf, Clipbrd, SettingsDocuments, AccountEditor, GameplayEditor,
  InstallationReport, LocalFiles, GameInstallation, Windows, ShlObj, ActiveX;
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
  AccountButton.Enabled := HasGameFile(Dir,'bf1.exe') or HasGameFile(Dir,'BF1OFFLINE.exe');
  GameplayButton.Enabled := AccountButton.Enabled;
  HistoryButton.Enabled := AccountButton.Enabled;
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
  try EditGameplay(FRoot,DirectoryEdit.Text,Self); RefreshGame
  except on E: Exception do ShowError(E.Message) end;
end;
procedure TLauncherWindow.HistoryClick(Sender:TObject);
var D:TForm; L:TListBox; B:TButton; Id:string;
begin
  D:=TForm.CreateNew(Self);
  try
    D.Caption:='配置备份'; D.Position:=poOwnerFormCenter; D.SetBounds(100,100,420,320);
    B:=TButton.Create(D); B.Parent:=D; B.Align:=alBottom; B.Caption:='恢复所选备份'; B.ModalResult:=mrOK;
    L:=TListBox.Create(D); L.Parent:=D; L.Align:=alClient;
    try
      ListBackups(DirectoryEdit.Text,L.Items);
      if L.Items.Count=0 then begin Status.SimpleText:='暂无备份。保存玩法或地图更改时会自动备份。'; Exit end;
      L.ItemIndex:=0;
      if (D.ShowModal<>mrOK) or (L.ItemIndex<0) then Exit;
      Id:=L.Items[L.ItemIndex];
      if MessageDlg('恢复备份',Format('要恢复备份 %s 中的设置吗？当前账号信息将保留。',[Id]),mtConfirmation,[mbYes,mbNo],0)<>mrYes then Exit;
      RestoreBackup(FRoot,DirectoryEdit.Text,Id);
      RefreshClick(nil);
      Status.SimpleText:=Format('已恢复备份 %s。',[Id]);
    except on E:Exception do ShowError(E.Message) end;
  finally D.Free end;
end;

procedure TLauncherWindow.AccountClick(Sender: TObject);
begin
  try
    if EditAccount(DirectoryEdit.Text, Self) then begin
      RefreshGame;
      Status.SimpleText := '账号设置已保存到 config.txt。';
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
