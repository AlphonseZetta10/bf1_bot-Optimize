unit AccountEditor;
{$mode objfpc}{$H+}{$codepage utf8}
interface

uses Classes, Forms, StdCtrls, SettingsDocuments;

type
  TAccountForm = class(TForm)
    EmailLabel, PasswordLabel, NameLabel, StorageNote: TLabel;
    EmailEdit, PasswordEdit, NameEdit: TEdit;
    ShowPassword: TCheckBox;
    SaveButton, CancelButton: TButton;
    procedure ShowPasswordClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
  private
    Documents: TSettingsFiles;
  end;

function EditAccount(const Dir: string; Owner: TComponent): Boolean;

implementation

uses SysUtils, Controls, Dialogs;
{$R *.lfm}

procedure TAccountForm.ShowPasswordClick(Sender: TObject);
begin
  if ShowPassword.Checked then PasswordEdit.PasswordChar := #0
  else PasswordEdit.PasswordChar := '*';
end;

procedure TAccountForm.SaveClick(Sender: TObject);
begin
  try
    Documents.SaveAccount(EmailEdit.Text, PasswordEdit.Text, NameEdit.Text);
    ModalResult := mrOK;
  except
    on E: Exception do MessageDlg('无法保存账号设置', E.Message, mtError, [mbOK], 0);
  end;
end;

function EditAccount(const Dir: string; Owner: TComponent): Boolean;
var
  Form: TAccountForm;
  Email, PlayerName: string;
  HasPassword: Boolean;
begin
  Form := TAccountForm.Create(Owner);
  try
    Form.Documents := TSettingsFiles.Create(Dir);
    Form.Documents.ReadAccount(Email, PlayerName, HasPassword);
    Form.EmailEdit.Text := Email;
    Form.NameEdit.Text := PlayerName;
    if HasPassword then Form.PasswordEdit.TextHint := '留空则保留原密码';
    Result := Form.ShowModal = mrOK;
  finally
    Form.Documents.Free;
    Form.Free;
  end;
end;

end.
