program BF1Native;
{$mode objfpc}{$H+}{$codepage utf8}
uses Interfaces, Forms, Dialogs, SysUtils, LazUTF8, LauncherCore, FrostyPacks, MainWindow;
{$R *.res}
var
  Root, GameDir, Arg, FrostyPack: string;
  I: Integer;
  Play, HasPack: Boolean;
begin
  RequireDerivedFormResource := True;
  Play:=False; HasPack:=False;
  FrostyPack := '';
  I := 1;
  while I <= ParamCount do begin
    Arg := ParamStrUTF8(I);
    if Arg = '--play' then Play := True
    else if ((Arg = '--launch-profile') or (Arg = '--frosty-pack')) and (I < ParamCount) then begin
      if HasPack then Halt(2);
      HasPack:=True;
      Inc(I);
      FrostyPack := ParamStrUTF8(I);
      if Trim(FrostyPack) = '' then Halt(2);
      if Arg='--launch-profile' then
        case FrostyPack of
          'none': FrostyPack:='';
          'auto': FrostyPack:=AutoPack;
          'frontline': FrostyPack:='BF1Bot-Frontline';
          'elite': FrostyPack:='BF1Bot-Elite-AI-PostSpawn';
          'elite-frontline': FrostyPack:='BF1Bot-Elite-AI-PostSpawn-Frontline';
          else Halt(2);
        end;
    end
    else if ((Arg = '--root') or (Arg = '--game-dir')) and (I < ParamCount) then begin
      Inc(I);
      if Arg = '--root' then Root := ParamStrUTF8(I) else GameDir := ParamStrUTF8(I);
    end else Halt(2);
    Inc(I);
  end;
  try
    if HasPack and not Play then Halt(2);
    Root := FindProjectRoot(Root);
    if Play then begin
      if GameDir = '' then GameDir := LoadGameDirectory(Root);
      if not HasPack then FrostyPack:=RememberedPack(Root,GameDir);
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
