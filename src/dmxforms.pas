unit DmxForms;
{ tvDMX-FP: one-call modal record entry, the modern take on tvDMX's EntryBox.

  EntryBox builds a centred dialog sized to the template, drops a TDmxForm on a
  working copy of the record, adds OK / Cancel, runs it modally, and — only on
  OK — commits the working copy back over the caller's record. Cancel leaves the
  record untouched (transaction semantics).

  Inside the dialog the form yields Tab/Enter at its last/first field (see
  TDmxForm.ReleaseAtEnds), so Tab walks from the fields to the buttons and Enter
  on the default OK button closes the dialog; Esc cancels. }

{$mode objfpc}{$H-}

interface

uses
  Objects, Drivers, Views, Dialogs, App, DmxTempl, DmxForm;

{ Edit Rec through Title's dialog. Returns cmOK or cmCancel; on cmOK the edits
  are written back into Rec. }
function EntryBox(const Title: string; Tmpl: TDmxTemplate; var Rec; RecLen: Integer): Word;

implementation

function EntryBox(const Title: string; Tmpl: TDmxTemplate; var Rec; RecLen: Integer): Word;
var
  D: PDialog;
  form: PDmxForm;
  R: TRect;
  work: PByte;
  w, h, cx: Integer;
begin
  { edit a private working copy; only OK writes it back }
  GetMem(work, RecLen);
  Move(Rec, work^, RecLen);

  w := Tmpl.DisplayWidth + 8;
  if w < 34 then w := 34;
  h := Tmpl.DisplayHeight + 6;   { frame + fields + button row }

  R.Assign(0, 0, w, h);
  D := New(PDialog, Init(R, Title));
  D^.Options := D^.Options or ofCentered;

  { form occupies the interior above the button row }
  R.Assign(3, 2, w - 3, 2 + Tmpl.DisplayHeight);
  form := New(PDmxForm, Init(R, Tmpl, work, RecLen));
  form^.ReleaseAtEnds := True;
  D^.Insert(form);

  { OK (default) and Cancel, centred on the last interior row }
  cx := w div 2;
  R.Assign(cx - 12, h - 3, cx - 2, h - 1);
  D^.Insert(New(PButton, Init(R, '~O~K', cmOK, bfDefault)));
  R.Assign(cx + 1, h - 3, cx + 12, h - 1);
  D^.Insert(New(PButton, Init(R, 'Cancel', cmCancel, bfNormal)));

  D^.SelectNext(False);
  Result := DeskTop^.ExecView(D);
  if Result = cmOK then Move(work^, Rec, RecLen);

  Dispose(D, Done);
  FreeMem(work, RecLen);
end;

end.
