unit MainWindow;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils, Forms, Controls, StdCtrls, ComCtrls, ExtCtrls, Dialogs, Menus,
  LauncherCore, ScenarioStore, ProxyDeployment;
type
  TLauncherWindow = class(TForm)
    DirectoryBox: TGroupBox;
    HistoryButton, ConquestButton:TButton;
    FrostyGroup, ConquestGroup: TGroupBox;
    PackLabel, ResolvedPackLabel, ResolvedPackText, PackStatusLabel, PackStatusText, PackHelp: TLabel;
    TargetLabel, TargetText, ConquestHelp: TLabel;
    RefreshResourcesButton: TButton;
    PackList: TComboBox;
    DirectoryEdit, SearchEdit: TEdit;
    BrowseButton, DetectButton, StartButton, RefreshButton: TButton;
    Pages: TPageControl;
    OverviewTab, PresetsTab, ResourcesTab, NamesTab: TTabSheet;
    GameplayButton, AccountButton: TButton;
    DiagnosticTab, AboutTab: TTabSheet;
    ProjectBar: TPanel;
    ProjectURL: TLabel;
    ProjectMenu: TPopupMenu;
    CopyProjectItem: TMenuItem;
    OpenProjectButton: TButton;
    LicenseGroup, CreditsGroup: TGroupBox;
    LicenseText, CreditsText: TMemo;
    DiagnosticText: TMemo;
    AnalyzeButton, ExportButton, SelectLogButton: TButton;
    NamesActions, PresetActions, DiagnosticActions: TPanel;
    FilesView: TListView;
    ProxyGroup:TGroupBox;
    ProxyStatus:TLabel;
    ProxyButton, RestoreProxyButton, ProxyHistoryButton, ProxyInfoButton:TButton;
    FilesMenu: TPopupMenu;
    RevealFileItem: TMenuItem;
    ImportPresetButton,ExportPresetButton:TButton;
    PresetsList: TListBox;
    LoadPresetButton, SavePresetButton, DeletePresetButton: TButton;
    PresetInfo: TMemo;
    SearchLabel, NameTotal: TLabel;
    NameList: TListBox;
    ImportNamesButton, SaveNamesButton: TButton;
    Status: TStatusBar;
    FolderDialog: TSelectDirectoryDialog;
    procedure FilesContextPopup(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
    procedure RevealFileClick(Sender: TObject);
    procedure ImportNamesClick(Sender: TObject);
    procedure SaveNamesClick(Sender: TObject);
    procedure ScenarioClick(Sender:TObject);
    procedure OpenProjectClick(Sender: TObject);
    procedure CopyProjectClick(Sender: TObject);
    procedure DiagnosticsClick(Sender:TObject);
    procedure GameplayClick(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure DetectClick(Sender: TObject);
    procedure BrowseClick(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure PageChanged(Sender: TObject);
    procedure RefreshResourcesClick(Sender: TObject);
    procedure PackChanged(Sender: TObject);
    procedure ConquestClick(Sender:TObject);
    procedure ProxyClick(Sender:TObject);
    procedure HistoryClick(Sender:TObject);
    procedure AccountClick(Sender: TObject);
    procedure StartClick(Sender: TObject);
    procedure PresetChanged(Sender: TObject);
    procedure FilterChanged(Sender: TObject);
  private
    FRoot, FPackGameDir, FRuntimeLog, FPackSummary: string;
    FNames: TStringList;
    FNamesImported, FLoadingPacks: Boolean;
    FPresets: TPresetList;
    FPrimary:TOperation;
    FPending:Boolean;
    procedure RefreshProxy;
    function ChooseSnapshot(const State:TProxyState):string;
    procedure SnapshotChanged(Sender:TObject);
    function ShowProxyText(const Title,Body:string; Confirm:Boolean):Boolean;
    function SelectedPack: string;
    procedure RefreshPacks;
    procedure RefreshConquestTarget;
    procedure UpdatePackStatus(const Actual, Detail, Summary: string; Valid: Boolean);
    procedure UpdateLaunchAvailability(PackValid: Boolean);
    procedure RefreshGame(IncludeTarget: Boolean = True);
    procedure LoadCatalogs;
    procedure ShowError(const Msg: string);
  public
    procedure OpenProject(const Root, ExplicitGameDir: string);
  end;
var LauncherWindow: TLauncherWindow;
implementation
uses LCLIntf, Clipbrd, SettingsDocuments, FrostyPacks, DiagnosticExport, AccountEditor, GameplayEditor, InstallationReport, BotNames, LocalFiles, GameInstallation, Windows, ShlObj, ActiveX, ProxyFiles, ProxyStorage;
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
  FNames := TStringList.Create;
  try
    if ExplicitGameDir <> '' then DirectoryEdit.Text := ExplicitGameDir
    else DirectoryEdit.Text := LoadGameDirectory(Root);
  except on E: Exception do ShowError(E.Message) end;
  RefreshGame;
  LoadCatalogs;
end;
procedure TLauncherWindow.LoadCatalogs;
var Preset: TPresetInfo;
begin
  try
    FNamesImported:=False;
    if HasGameFile(DirectoryEdit.Text,'bf1bot_names.txt') then
      ImportNames(GameFile(DirectoryEdit.Text,'bf1bot_names.txt'),FNames)
    else ReadNames(FRoot,FNames);
    FilterChanged(nil);
    FPresets := ReadPresets(FRoot);
    PresetsList.Clear;
    for Preset in FPresets do PresetsList.Items.Add(Preset.Title);
    if PresetsList.Count > 0 then PresetsList.ItemIndex := 0;
    PresetChanged(nil);
  except on E: Exception do ShowError(E.Message) end;
end;
procedure TLauncherWindow.FormDestroy(Sender: TObject);
begin
  FNames.Free;
end;
procedure TLauncherWindow.ShowError(const Msg: string);
begin
  RecordEvent(FRoot,leError);
  Status.SimpleText := Msg;
  MessageDlg('BF1BOT 参数控制台',Msg,mtError,[mbOK],0);
end;
procedure TLauncherWindow.RefreshGame(IncludeTarget: Boolean);
const Assets: array[0..6] of string =
  ('bf1.exe','BF1OFFLINE.exe','bf1bot.dll','dinput8.dll','bf1bot_patches.txt','bf1bot_tweaks.ini','bf1bot_spot.ini');
  Roles: array[0..6] of string =
  ('原版游戏','离线启动程序','MSK 原件副本','离线入口','行为补丁表','玩法参数','标记设置');
var I: Integer; Item: TListItem; Dir: string;
begin
  Dir := DirectoryEdit.Text;
  AccountButton.Enabled := HasGameFile(Dir, 'bf1.exe') or HasGameFile(Dir, 'BF1OFFLINE.exe');
  if FPackGameDir<>Dir then FRuntimeLog:='';
  FilesView.Items.BeginUpdate;
  try
    FilesView.Clear;
    for I := Low(Assets) to High(Assets) do begin
      Item := FilesView.Items.Add;
      Item.Caption := Roles[I];
      Item.SubItems.Add(Assets[I]);
      Item.SubItems.Add(ComponentStatus(Dir,Assets[I]));
    end;
  finally FilesView.Items.EndUpdate end;
  RefreshProxy;
  RefreshPacks;
  if IncludeTarget then RefreshConquestTarget;
end;

procedure TLauncherWindow.RefreshProxy;
var S:TProxyState; Msg:string;
begin
  S:=InspectProxy(FRoot,DirectoryEdit.Text);
  FPending:=S.Pending;
  FPrimary:=S.Primary;
  ProxyButton.Caption:=ActionTitles[FPrimary];
  if S.Current then ProxyButton.Caption:='已是当前版本';
  ProxyButton.Enabled:=FPrimary<>opNone;
  RestoreProxyButton.Enabled:=S.CanRestore;
  ProxyHistoryButton.Enabled:=(S.Key<>'') and not FPending;
  ProxyInfoButton.Enabled:=DirectoryEdit.Text<>'';
  Msg:=S.Summary;
  if S.Reason<>'' then Msg:=Msg+'  ·  '+S.Reason;
  ProxyStatus.Caption:=Msg;
  ProxyStatus.Hint:=Msg;
  if IsOriginal(S.Files[entry]) then begin
    FilesView.Items[3].Caption:='MSK 原版入口';
    if S.Files[original].Kind=dkMissing then FilesView.Items[2].SubItems[1]:='尚未创建';
  end else if S.Files[entry].Kind=dkProxy then FilesView.Items[3].Caption:='补丁代理';
end;

function TLauncherWindow.ShowProxyText(const Title,Body:string; Confirm:Boolean):Boolean;
var D:TForm; Memo:TMemo; Buttons:TPanel; Btn:TButton;
begin
  D:=TForm.CreateNew(Self);
  try
    D.Caption:=Title;
    D.Position:=poOwnerFormCenter;
    D.Font.Assign(Font);
    D.SetBounds(0,0,Scale96ToForm(672),Scale96ToForm(410));
    Buttons:=TPanel.Create(D);
    Buttons.Parent:=D; Buttons.Align:=alBottom;
    Buttons.Height:=Scale96ToForm(42); Buttons.BevelOuter:=bvNone;
    Memo:=TMemo.Create(D);
    Memo.Parent:=D; Memo.Align:=alClient; Memo.BorderSpacing.Around:=Scale96ToForm(10);
    Memo.ReadOnly:=True; Memo.ScrollBars:=ssAutoVertical; Memo.WordWrap:=True;
    Memo.Text:=Body; Memo.SelStart:=0;
    Btn:=TButton.Create(D);
    Btn.Parent:=Buttons; Btn.Align:=alRight; Btn.BorderSpacing.Around:=Scale96ToForm(6);
    Btn.Width:=Scale96ToForm(100); Btn.Caption:='关闭'; Btn.ModalResult:=mrCancel;
    Btn.Cancel:=True; Btn.Default:=True; D.ActiveControl:=Btn;
    if Confirm then begin
      Btn.Caption:='取消';
      Btn:=TButton.Create(D);
      Btn.Parent:=Buttons; Btn.Align:=alRight; Btn.BorderSpacing.Around:=Scale96ToForm(6);
      Btn.Width:=Scale96ToForm(156); Btn.Caption:='确认'+Title; Btn.ModalResult:=mrOK;
    end;
    Result:=D.ShowModal=mrOK;
  finally D.Free end;
end;

procedure TLauncherWindow.SnapshotChanged(Sender:TObject);
var List:TListBox;
begin
  List:=TListBox(Sender);
  TButton(List.Owner.FindComponent('RevertButton')).Enabled:=(List.ItemIndex>=0) and
    (List.Items.Objects[List.ItemIndex]<>nil);
end;

function TLauncherWindow.ChooseSnapshot(const State:TProxyState):string;
var D:TForm; List:TListBox; Btn:TButton; Ids:TStringList; Id,LabelText:string; B:TSnapshot;
  Eligible:Boolean; First:Integer;
begin
  Result:='';
  Ids:=TStringList.Create;
  D:=TForm.CreateNew(Self);
  try
    ListSnapshots(State.Dir,Ids);
    if Ids.Count=0 then begin
      MessageDlg('代理备份','该目录尚无已完成的代理操作。',mtInformation,[mbOK],0);
      Exit;
    end;
    D.Caption:='代理备份 · 操作前的文件'; D.Position:=poOwnerFormCenter; D.SetBounds(100,100,640,320);
    Btn:=TButton.Create(D); Btn.Parent:=D; Btn.Align:=alBottom; Btn.Height:=36;
    Btn.Name:='RevertButton'; Btn.Caption:='回到所选代理…'; Btn.ModalResult:=mrOK;
    List:=TListBox.Create(D); List.Parent:=D; List.Align:=alClient;
    First:=-1;
    for Id in Ids do begin
      Eligible:=False;
      try
        B:=LoadSnapshot(State.Dir,Id);
        Eligible:=State.Ready and State.CanRestore and (State.Files[entry].Kind=dkProxy) and
          (B.Prior[entry].Kind=dkProxy) and (B.Prior[entry].Hash<>State.Files[entry].Hash) and
          (B.Prior[original].Hash=State.Files[original].Hash);
        LabelText:=B.Action+'前  ·  '+B.Prior[entry].Description+'  '+Copy(B.Prior[entry].Hash,1,12);
      except on E:Exception do LabelText:='备份不可用，无法恢复' end;
      if Eligible then begin
        if First<0 then First:=List.Items.Count;
        List.Items.AddObject(Id+'    '+LabelText+'  ·  可回退',Btn);
      end else List.Items.Add(Id+'    '+LabelText);
    end;
    if First<0 then First:=0;
    List.ItemIndex:=First;
    List.OnClick:=@SnapshotChanged;
    SnapshotChanged(List);
    if (D.ShowModal=mrOK) and (List.ItemIndex>=0) then Result:=Ids[List.ItemIndex];
  finally D.Free; Ids.Free end;
end;

procedure TLauncherWindow.ProxyClick(Sender:TObject);
var S:TProxyState; P:TProxyPlan; Op:TOperation; Archive,Id,Msg:string; D:TOpenDialog;
begin
  try
    S:=InspectProxy(FRoot,DirectoryEdit.Text);
    if Sender=ProxyInfoButton then begin
      ShowProxyText('AI 行为补丁详情',ProxyDetails(S),False);
      Exit;
    end;
    Op:=FPrimary; Id:=''; Archive:='';
    if Sender=RestoreProxyButton then Op:=opRestore
    else if Sender=ProxyHistoryButton then begin
      Id:=ChooseSnapshot(S);
      if Id='' then Exit;
      Op:=opPrevious;
    end;
    if S.NeedZip then begin
      D:=TOpenDialog.Create(Self);
      try
        D.Title:='选择原始 MSK 压缩包'; D.Filter:='MSK 原始包 (*.zip)|*.zip';
        D.Options:=[ofFileMustExist,ofPathMustExist,ofNoChangeDir];
        if not D.Execute then Exit;
        Archive:=D.FileName;
      finally D.Free end;
    end;
    P:=PlanProxy(FRoot,S.Dir,Op,Id,Archive);
    if (P.Warning<>'') and (MessageDlg('请核实 MSK 原件来源',P.Warning+LineEnding+
      '确认信任此原件并继续？',mtWarning,[mbYes,mbNo],0,mbNo)<>mrYes) then Exit;
    if not ShowProxyText(ActionTitles[Op],P.Summary,True) then Exit;
    Msg:=ExecuteProxy(P);
    RefreshGame(False);
    Status.SimpleText:=Msg;
  except on E:Exception do begin RefreshGame(False); ShowError(E.Message) end end;
end;

procedure TLauncherWindow.PageChanged(Sender: TObject);
begin
  if FPackSummary<>'' then Status.SimpleText:=FPackSummary;
end;

procedure TLauncherWindow.RefreshResourcesClick(Sender: TObject);
begin
  RefreshPacks;
end;
function TLauncherWindow.SelectedPack: string;
begin
  if PackList.ItemIndex = 1 then Exit(AutoPack);
  if PackList.ItemIndex > 1 then Result := PackList.Items[PackList.ItemIndex]
  else Result := '';
end;

procedure TLauncherWindow.RefreshPacks;
var PreviousPack: string; Index: Integer;
begin
  if (PackList.ItemIndex >= 0) and SameText(FPackGameDir,DirectoryEdit.Text) then
    PreviousPack := SelectedPack
  else PreviousPack := RememberedPack(FRoot, DirectoryEdit.Text);
  FLoadingPacks := True;
  FPackGameDir := DirectoryEdit.Text;
  PackList.Items.BeginUpdate;
  try
    ListFrostyPacks(FPackGameDir, PackList.Items);
    Index := PackList.Items.IndexOf(PreviousPack);
    PackList.Items.Insert(0, '原版资源');
    PackList.Items.Insert(1, '自动匹配精英兵');
    if PreviousPack = AutoPack then PackList.ItemIndex := 1
    else if PreviousPack = '' then PackList.ItemIndex := 0
    else if Index >= 0 then PackList.ItemIndex := Index + 2
    else PackList.ItemIndex := PackList.Items.Add(PreviousPack);
  finally PackList.Items.EndUpdate; FLoadingPacks := False end;
  PackChanged(nil);
end;

procedure TLauncherWindow.UpdateLaunchAvailability(PackValid: Boolean);
begin
  StartButton.Enabled:=not FPending and PackValid and HasGameFile(DirectoryEdit.Text,'BF1OFFLINE.exe');
end;

procedure TLauncherWindow.UpdatePackStatus(const Actual, Detail, Summary: string; Valid: Boolean);
begin
  ResolvedPackText.Caption:=Actual;
  ResolvedPackText.Hint:=Actual;
  PackStatusText.Caption:=Detail;
  PackStatusText.Hint:=Detail;
  FPackSummary:=Summary;
  Status.SimpleText:=Summary;
  UpdateLaunchAvailability(Valid);
end;

procedure TLauncherWindow.PackChanged(Sender: TObject);
var Choice,Resolved,Actual,Detail,Summary:string;
begin
  if FLoadingPacks then Exit;
  PackList.Hint:=PackList.Text;
  if DirectoryEdit.Text='' then begin
    UpdatePackStatus('未检测','请先选择游戏目录。','请选择战地 1 游戏目录。',False);
    Exit;
  end;
  Choice:=SelectedPack;
  try
    Resolved:=FrostyDataPath(DirectoryEdit.Text,Choice);
    if Sender<>nil then RememberPack(FRoot,DirectoryEdit.Text,Choice);
  except
    on E:Exception do begin
      UpdatePackStatus('暂不可用',E.Message,E.Message,False);
      Exit;
    end;
  end;
  if Resolved='' then begin
    Actual:='原版资源';
    Summary:='使用原版资源。';
    if Choice=AutoPack then Detail:='当前配置无需精英兵模组。'
    else Detail:='无需加载 Frosty 模组。';
  end else begin
    Actual:=ExtractFileName(Resolved);
    Summary:='Frosty 方案：'+Actual;
    if Choice=AutoPack then Detail:='已匹配当前精英兵配置。'
    else Detail:='资源方案校验通过。';
  end;
  UpdatePackStatus(Actual,Detail,Summary,True);
end;

procedure TLauncherWindow.RefreshConquestTarget;
var IsDefault:Boolean; Target:Integer;
begin
  try
    Target:=ReadConquestTarget(IsDefault);
    if IsDefault then TargetText.Caption:=IntToStr(Target)+'（默认）'
    else TargetText.Caption:=IntToStr(Target);
  except
    on E:EConvertError do TargetText.Caption:='配置无效，请重新设置。';
    on E:Exception do TargetText.Caption:='无法读取目标分。';
  end;
end;

procedure TLauncherWindow.ConquestClick(Sender:TObject);
var S:string; Target,I:Integer;
begin
  try
    try S:=IntToStr(ConquestTarget) except on E:Exception do S:='' end;
    if not InputQuery('Frosty 征服胜分','征服目标分（1 至 100000）',S) then Exit;
    S:=Trim(S);
    for I:=1 to Length(S) do if not (S[I] in ['0'..'9']) then
      raise Exception.Create('请输入 1 至 100000 之间的整数。');
    if not TryStrToInt(S,Target) then raise Exception.Create('请输入有效目标分。');
    SaveConquestTarget(Target);
    RefreshConquestTarget;
    Status.SimpleText:='目标分已保存。请在 Frosty Editor 导出征服胜分模组，再用 Mod Manager 应用。';
  except on E:Exception do ShowError(E.Message) end;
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
    LoadCatalogs;
    Status.SimpleText := '文件已不存在，请检查游戏目录。';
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
      Status.SimpleText := '未找到原版游戏，可点击「选择目录」手动指定。';
      Exit;
    end;
    RememberGameDirectory(FRoot, Dir);
    DirectoryEdit.Text := Dir;
    RefreshGame;
    LoadCatalogs;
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
    LoadCatalogs;
  except on E: Exception do ShowError(E.Message) end;
end;
procedure TLauncherWindow.RefreshClick(Sender: TObject);
begin
  RefreshGame;
  LoadCatalogs;
end;
procedure TLauncherWindow.CopyProjectClick(Sender: TObject);
begin
  Clipboard.AsText := ProjectURL.Caption;
  Status.SimpleText := '已复制 GitHub 项目链接。';
end;

procedure TLauncherWindow.OpenProjectClick(Sender: TObject);
begin
  if not OpenURL(ProjectURL.Caption) then
    Status.SimpleText := '无法打开默认浏览器，请复制项目地址到浏览器中打开。';
end;

procedure TLauncherWindow.DiagnosticsClick(Sender:TObject);
var D:TSaveDialog; OpenLog:TOpenDialog; ReportDir:string;
begin
  try
    if Sender=AnalyzeButton then FRuntimeLog:='';
    if Sender=SelectLogButton then begin
      OpenLog:=TOpenDialog.Create(Self);
      try
        OpenLog.InitialDir:=IncludeTrailingPathDelimiter(DirectoryEdit.Text)+'reports';
        OpenLog.Filter:='对局遥测 (runtime_*.log)|runtime_*.log';
        if not OpenLog.Execute then Exit;
        FRuntimeLog:=OpenLog.FileName;
      finally OpenLog.Free end;
    end;
    ReportDir:=DirectoryEdit.Text;
    if SameText(ExtractFileName(ExtractFileDir(FRuntimeLog)),'reports') then
      ReportDir:=ExtractFileDir(ExtractFileDir(FRuntimeLog));
    BuildReport(FRoot,ReportDir,DiagnosticText.Lines,FRuntimeLog);
    if Sender<>ExportButton then Exit;
    D:=TSaveDialog.Create(Self);
    try
      D.Filter:='诊断包 (*.zip)|*.zip'; D.DefaultExt:='zip';
      D.FileName:='BF1-diagnostics.zip'; D.Options:=[ofOverwritePrompt,ofPathMustExist];
      if D.Execute then ExportReport(FRoot,ReportDir,D.FileName,FRuntimeLog);
    finally D.Free end;
  except on E:Exception do ShowError(E.Message) end;
end;
procedure TLauncherWindow.GameplayClick(Sender: TObject);
begin
  try EditGameplay(FRoot,DirectoryEdit.Text,Self); RefreshGame(False); LoadCatalogs
  except on E: Exception do ShowError(E.Message) end;
end;
procedure TLauncherWindow.HistoryClick(Sender:TObject);
var D:TForm; L:TListBox; B:TButton; Id:string;
begin
  D:=TForm.CreateNew(Self);
  try
    D.Caption:='配置备份历史'; D.Position:=poOwnerFormCenter; D.SetBounds(100,100,420,320);
    B:=TButton.Create(D); B.Parent:=D; B.Align:=alBottom; B.Caption:='恢复所选备份'; B.ModalResult:=mrOK;
    L:=TListBox.Create(D); L.Parent:=D; L.Align:=alClient;
    try
      ListBackups(DirectoryEdit.Text,L.Items);
      if L.Items.Count=0 then begin Status.SimpleText:='当前游戏目录尚无配置备份。'; Exit end;
      L.ItemIndex:=0;
      if (D.ShowModal<>mrOK) or (L.ItemIndex<0) then Exit;
      Id:=L.Items[L.ItemIndex];
      if MessageDlg('恢复备份','恢复 '+Id+' 的文件状态？',mtConfirmation,[mbYes,mbNo],0)<>mrYes then Exit;
      if RestoreBackup(FRoot,DirectoryEdit.Text,Id) then
        MessageDlg('配置备份','已跳过旧备份中的 DLL。请在「概览」单独管理代理。',mtInformation,[mbOK],0);
      RefreshClick(nil);
      Status.SimpleText:='已恢复配置备份 '+Id;
    except on E:Exception do ShowError(E.Message) end;
  finally D.Free end;
end;

procedure TLauncherWindow.AccountClick(Sender: TObject);
begin
  try
    if EditAccount(DirectoryEdit.Text, Self) then
      Status.SimpleText := '账号设置已保存到游戏目录的 config.txt。';
  except
    on E: Exception do ShowError(E.Message);
  end;
end;

procedure TLauncherWindow.StartClick(Sender: TObject);
begin
  try
    StartGame(DirectoryEdit.Text, SelectedPack);
    RecordEvent(FRoot,leLaunch);
    Close;
  except on E: Exception do ShowError(E.Message) end;
end;
procedure TLauncherWindow.ScenarioClick(Sender:TObject);
var I:Integer; Title:string; Dialog:TOpenDialog;
begin
  I:=PresetsList.ItemIndex;
  try
    if (Sender=ImportPresetButton) or (Sender=ExportPresetButton) then begin
      if Sender=ImportPresetButton then Dialog:=TOpenDialog.Create(Self)
      else begin
        if I<0 then Exit;
        Dialog:=TSaveDialog.Create(Self); Dialog.Options:=[ofOverwritePrompt,ofPathMustExist];
      end;
      try
        Dialog.Filter:='v0.5.21 预设 (*.json)|*.json'; Dialog.DefaultExt:='json';
        if not Dialog.Execute then Exit;
        if Sender=ImportPresetButton then ImportLegacyPreset(FRoot,Dialog.FileName)
        else ExportLegacyPreset(FRoot,Dialog.FileName,FPresets[I]);
      finally Dialog.Free end;
    end else if Sender=SavePresetButton then begin
      Title:='';
      if not InputQuery('保存当前游戏配置','个人预设名称',Title) then Exit;
      if FNamesImported then SavePersonal(FRoot,DirectoryEdit.Text,Title,FNames)
      else SavePersonal(FRoot,DirectoryEdit.Text,Title);
    end else begin
      if (I<0) or (I>=Length(FPresets)) then Exit;
      if Sender=LoadPresetButton then begin
        EditGameplay(FRoot,DirectoryEdit.Text,Self,@FPresets[I]); RefreshGame(False); LoadCatalogs; Exit;
      end;
      if MessageDlg('删除个人预设',FPresets[I].Title,mtConfirmation,[mbYes,mbNo],0)<>mrYes then Exit;
      DeletePersonal(FRoot,FPresets[I]);
    end;
    LoadCatalogs;
  except on E:Exception do ShowError(E.Message) end;
end;
procedure TLauncherWindow.PresetChanged(Sender: TObject);
var I: Integer;
begin
  I := PresetsList.ItemIndex;
  DeletePresetButton.Enabled := (I>=0) and (I<Length(FPresets)) and FPresets[I].Personal;
  if (I >= 0) and (I < Length(FPresets)) then PresetInfo.Text := FPresets[I].Description
  else PresetInfo.Clear;
end;
procedure TLauncherWindow.ImportNamesClick(Sender: TObject);
var D: TOpenDialog;
begin
  D := TOpenDialog.Create(Self);
  try
    D.Filter := '呼号名单 (*.txt)|*.txt|所有文件|*.*';
    if not D.Execute then Exit;
    try
      ImportNames(D.FileName,FNames);
      FNamesImported:=True;
      SearchEdit.Clear;
      FilterChanged(nil);
      Status.SimpleText := '名单已导入，点击「写入游戏」保存。';
    except on E: Exception do ShowError(E.Message) end;
  finally D.Free end;
end;
procedure TLauncherWindow.SaveNamesClick(Sender: TObject);
begin
  try
    if MessageDlg('写入呼号名单',Format('将 %d 个呼号写入当前游戏目录？',[FNames.Count]),
      mtConfirmation,[mbYes,mbNo],0)<>mrYes then Exit;
    SaveNames(DirectoryEdit.Text,FNames);
    RecordEvent(FRoot,leNames);
    Status.SimpleText := '已保存 bf1bot_names.txt。';
  except on E: Exception do ShowError(E.Message) end;
end;
procedure TLauncherWindow.FilterChanged(Sender: TObject);
var BotName, Query: string;
begin
  if FNames = nil then Exit;
  Query := LowerCase(Trim(SearchEdit.Text));
  NameList.Items.BeginUpdate;
  try
    NameList.Clear;
    for BotName in FNames do
      if (Trim(BotName) <> '') and ((Query = '') or (Pos(Query,LowerCase(BotName)) > 0)) then NameList.Items.Add(BotName);
  finally NameList.Items.EndUpdate end;
  NameTotal.Caption := Format('显示 %d / %d 个名称',[NameList.Count,FNames.Count]);
end;
end.
