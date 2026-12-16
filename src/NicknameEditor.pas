unit NicknameEditor;
{$mode objfpc}{$H+}{$codepage utf8}
interface

uses Classes, Forms, StdCtrls, SettingsDocuments;

type
  TNicknameForm = class(TForm)
    NameLabel, StorageNote: TLabel;
    NameEdit: TEdit;
    SaveButton, CancelButton: TButton;
    procedure SaveClick(Sender: TObject);
  private
    Documents: TSettingsFiles;
  end;

function EditNickname(const Dir: string; Owner: TComponent): Boolean;

implementation

uses SysUtils, Controls, Dialogs;
{$R *.lfm}

procedure TNicknameForm.SaveClick(Sender: TObject);
begin
  try
    Documents.SaveNickname(NameEdit.Text);
    ModalResult := mrOK;
  except
    on E: Exception do MessageDlg('无法保存昵称', E.Message, mtError, [mbOK], 0);
  end;
end;

function EditNickname(const Dir: string; Owner: TComponent): Boolean;
var
  Form: TNicknameForm;
begin
  Form := TNicknameForm.Create(Owner);
  try
    Form.Documents := TSettingsFiles.Create(Dir);
    Form.NameEdit.Text := Form.Documents.ReadNickname;
    Form.NameEdit.SelectAll;
    Result := Form.ShowModal = mrOK;
  finally
    Form.Documents.Free;
    Form.Free;
  end;
end;

end.
