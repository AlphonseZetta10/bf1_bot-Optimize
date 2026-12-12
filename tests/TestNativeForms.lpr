program TestNativeFlow;
{$mode objfpc}{$H+}{$codepage utf8}
uses Interfaces,Forms,Controls,ExtCtrls,SysUtils,MainWindow,GameplayEditor,
  LocalFiles,FrostyPacks,Classes,LazUTF8;
type TProbe=class
  Clock:TTimer;
  Seen,Failed:Boolean;
  procedure Inspect(Sender:TObject);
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
var W:TLauncherWindow; Runner:TProbe; Root,Game:string; I:Integer;
begin
  try
  Root:=ParamStrUTF8(1); Game:=ParamStrUTF8(2);
  RequireDerivedFormResource:=True;
  Application.Initialize; Application.CreateForm(TLauncherWindow,W);
  W.OpenProject(Root,Game); W.Show; Application.ProcessMessages;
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
  Runner.Clock:=TTimer.Create(W); Runner.Clock.Interval:=100; Runner.Clock.OnTimer:=@Runner.Inspect;
  Runner.Clock.Enabled:=True;
  W.LoadPresetButton.Click;
  if not Runner.Seen or Runner.Failed then Halt(11);
  if Pos('player_damage_taken_percent=25',ReadBytes(Game+'/bf1bot_tweaks.ini'))=0 then Halt(12);
  W.Pages.ActivePage:=W.DiagnosticTab; W.AnalyzeButton.Click;
  if Pos('preset',W.DiagnosticText.Text)=0 then Halt(13);
  Runner.Clock.Free; Runner.Free;
  except on E:Exception do begin WriteBytesAtomic(Root+'/gui-error.txt',E.ClassName+': '+E.Message); Halt(45) end end;
end.
