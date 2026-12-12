unit BehaviorEditor;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes,SettingsDocuments;
procedure EditBehavior(const Root:string; Docs:TSettingsFiles; Owner:TComponent);
implementation
uses SysUtils,Forms,Controls,StdCtrls,ValEdit,Grids,Dialogs,fpjson,BehaviorRules,GameSettings;
procedure EditBehavior(const Root:string; Docs:TSettingsFiles; Owner:TComponent);
var D:TForm; Grid:TValueListEditor; Apply,Cancel:TButton; Model,Config,Modules,Ext,Fields,Values,Spec,Normalized:TJSONObject;
  M,K,V,Diff:string; I,J,R,N:Integer; Enabled:Boolean;
begin
  D:=TForm.CreateNew(Owner); Model:=nil; Config:=nil;
  try
    Model:=LoadJSON(Root+'/assets/behavior.json') as TJSONObject;
    Config:=ReadBehavior(Root,Model,Docs); Modules:=Model.Objects['modules']; Ext:=Model.Objects['extensions'];
    D.Caption:='行为模块与规则预览'; D.Position:=poOwnerFormCenter; D.SetBounds(100,100,760,530);
    Apply:=TButton.Create(D); Apply.Parent:=D; Apply.Align:=alBottom; Apply.Caption:='预览并载入草稿'; Apply.ModalResult:=mrOK;
    Cancel:=TButton.Create(D); Cancel.Parent:=D; Cancel.Align:=alBottom; Cancel.Caption:='取消'; Cancel.ModalResult:=mrCancel;
    Grid:=TValueListEditor.Create(D); Grid.Parent:=D; Grid.Align:=alClient; Grid.TitleCaptions[0]:='模块与参数'; Grid.TitleCaptions[1]:='值';
    for I:=0 to Modules.Count-1 do begin
      M:=Modules.Names[I]; Fields:=Modules.Objects[M].Objects['fields']; Values:=Config.Objects['modules'].Objects[M];
      for J:=0 to Fields.Count-1 do begin
        K:=Fields.Names[J]; Spec:=Fields.Objects[K];
        R:=Grid.InsertRow(Modules.Objects[M].Strings['title']+' · '+K,Values.Strings[K],True);
        if Spec.Strings['type']='enum' then begin
          Grid.ItemProps[R].EditStyle:=esPickList;
          for N:=0 to Spec.Arrays['choices'].Count-1 do Grid.ItemProps[R].PickList.Add(Spec.Arrays['choices'].Strings[N]);
        end else if Spec.Strings['type']='bool' then begin
          Grid.ItemProps[R].EditStyle:=esPickList; Grid.ItemProps[R].PickList.Add('True'); Grid.ItemProps[R].PickList.Add('False');
        end;
      end;
    end;
    for I:=0 to Ext.Count-1 do begin
      K:=Ext.Names[I]; Grid.InsertRow('扩展 · '+K,BoolToStr(Config.Objects['weapon_extensions'].Get(K,False),True),True);
    end;
    Grid.ColWidths[0]:=440;
    while D.ShowModal=mrOK do try
      Grid.EditorMode:=False; R:=1;
      for I:=0 to Modules.Count-1 do begin
        M:=Modules.Names[I]; Fields:=Modules.Objects[M].Objects['fields']; Values:=Config.Objects['modules'].Objects[M];
        for J:=0 to Fields.Count-1 do begin
          K:=Fields.Names[J]; Values.Strings[K]:=Grid.Cells[1,R]; Inc(R);
        end;
      end;
      for I:=0 to Ext.Count-1 do begin
        if not TryStrToBool(Grid.Cells[1,R],Enabled) then raise Exception.Create('扩展须为 True 或 False。');
        Config.Objects['weapon_extensions'].Booleans[Ext.Names[I]]:=Enabled; Inc(R);
      end;
      Normalized:=NormalizeBehavior(Model,Config);
      try
        Diff:=RuleDiff(Docs.Text(sfTable),CompileBehavior(Model,Normalized));
        if Diff='' then Diff:='规则行无变化。';
        if MessageDlg('行为规则差异',Diff,mtConfirmation,[mbOK,mbCancel],0)=mrOK then begin
          StageBehavior(Model,Normalized,Docs); Break;
        end;
      finally Normalized.Free end;
    except on E:Exception do MessageDlg('行为设置',E.Message,mtError,[mbOK],0) end;
  finally Config.Free; Model.Free; D.Free end;
end;
end.
