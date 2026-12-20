program BF1Native;
{$mode objfpc}{$H+}{$codepage utf8}
uses Interfaces, Forms, Dialogs, SysUtils, LazUTF8, LauncherCore, MainWindow;
{$R *.res}
var
  Root, GameDir, Arg, Address: string;
  I: Integer;
  DirectLaunch: Boolean;
  Mode: TLaunchMode;
begin
  RequireDerivedFormResource := True;
  DirectLaunch:=False;
  Mode:=lmPlay;
  I := 1;
  while I <= ParamCount do begin
    Arg := ParamStrUTF8(I);
    if (Arg='--play') or (Arg='--server') or (Arg='--join') then begin
      if DirectLaunch then Halt(2);
      DirectLaunch:=True;
      if Arg='--server' then Mode:=lmServer
      else if Arg='--join' then begin
        Mode:=lmJoin;
        if I=ParamCount then Halt(2);
        Inc(I);
        try Address:=ServerAddress(ParamStrUTF8(I))
        except on E:EConvertError do Halt(2) end;
      end;
    end
    else if ((Arg = '--root') or (Arg = '--game-dir')) and (I < ParamCount) then begin
      Inc(I);
      if Arg = '--root' then Root := ParamStrUTF8(I) else GameDir := ParamStrUTF8(I);
    end else Halt(2);
    Inc(I);
  end;
  try
    Root := FindProjectRoot(Root);
    if DirectLaunch then begin
      if GameDir = '' then GameDir := LoadGameDirectory(Root);
      StartGame(GameDir, Mode, Address);
      Halt(0);
    end;
    Application.Scaled := True;
    Application.Initialize;
    Application.Title := Format('BF1BOT Lite · MSK 离线启动器 %s',[ReadVersion(Root)]);
    Application.CreateForm(TLauncherWindow,LauncherWindow);
    LauncherWindow.OpenProject(Root, GameDir);
    Application.Run;
  except
    on E: Exception do begin
      if not DirectLaunch then MessageDlg('BF1BOT Lite · MSK 离线启动器',E.Message,mtError,[mbOK],0);
      Halt(1);
    end;
  end;
end.
