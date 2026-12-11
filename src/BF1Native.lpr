program BF1Native;
{$mode objfpc}{$H+}{$codepage utf8}
uses Interfaces, Forms, Dialogs, SysUtils, LazUTF8, LauncherCore, MainWindow;
{$R *.res}
var
  Root, GameDir, Arg, FrostyPack: string;
  I: Integer;
  Play: Boolean;
begin
  RequireDerivedFormResource := True;
  FrostyPack := '';
  I := 1;
  while I <= ParamCount do begin
    Arg := ParamStrUTF8(I);
    if Arg = '--play' then Play := True
    else if (Arg = '--frosty-pack') and (I < ParamCount) then begin
      if FrostyPack <> '' then Halt(2);
      Inc(I);
      FrostyPack := ParamStrUTF8(I);
      if Trim(FrostyPack) = '' then Halt(2);
    end
    else if ((Arg = '--root') or (Arg = '--game-dir')) and (I < ParamCount) then begin
      Inc(I);
      if Arg = '--root' then Root := ParamStrUTF8(I) else GameDir := ParamStrUTF8(I);
    end else Halt(2);
    Inc(I);
  end;
  try
    if (FrostyPack <> '') and not Play then Halt(2);
    Root := FindProjectRoot(Root);
    if Play then begin
      if GameDir = '' then GameDir := LoadGameDirectory(Root);
      StartGame(GameDir, FrostyPack);
      Halt(0);
    end;
    Application.Scaled := True;
    Application.Initialize;
    Application.Title := Format('BF1BOT 参数控制台 %s',[ReadVersion(Root)]);
    Application.CreateForm(TLauncherWindow,LauncherWindow);
    LauncherWindow.OpenProject(Root, GameDir);
    Application.Run;
  except
    on E: Exception do begin
      if not Play then MessageDlg('BF1BOT 参数控制台',E.Message,mtError,[mbOK],0);
      Halt(1);
    end;
  end;
end.
