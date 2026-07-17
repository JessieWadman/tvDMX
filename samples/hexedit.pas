program hexedit;
{ tvDMX-FP demo: a general file hex editor.

  Open any file (F3) into a memory buffer, edit it in the hex/ASCII editor
  (Tab switches panes, hex digits or printable chars overtype, Ctrl-G jumps to
  an offset, F4 toggles view/edit), then Save (F2) or Save As. Editing is fixed
  length - bytes are overwritten in place, never inserted or removed.

  Built on the reusable TDmxHexWindow / TDmxHexView from the toolkit. }

{$mode objfpc}{$H-}

uses
  SysUtils, Classes, Dos,
  Objects, Drivers, Views, Menus, Dialogs, StdDlg, App, FVConsts, MsgBox,
  DmxHex, DmxWin, ConMouse;

const
  cmFileOpen   = 2400;
  cmFileSave   = 2401;
  cmFileSaveAs = 2402;

type
  THexApp = object(TApplication)
    HexWin: PDmxHexWindow;
    Buf: PByte;
    Len: Integer;
    FileName: string;
    constructor Init;
    destructor Done; virtual;
    procedure InitMenuBar; virtual;
    procedure InitStatusLine; virtual;
    procedure HandleEvent(var Event: TEvent); virtual;
    procedure EnsureWindow;
    procedure UpdateTitle;
    procedure LoadFile(const fn: string);
    procedure SaveFile(const fn: string);
    procedure DoOpen;
    procedure DoSave;
    procedure DoSaveAs;
  end;

constructor THexApp.Init;
begin
  inherited Init;
  EnableConsoleMouse;
  HexWin := nil;
  Buf := nil;
  Len := 0;
  FileName := '';
  EnsureWindow;
end;

destructor THexApp.Done;
begin
  if Buf <> nil then FreeMem(Buf);
  inherited Done;
end;

procedure THexApp.EnsureWindow;
var R: TRect;
begin
  if HexWin <> nil then Exit;
  R.Assign(1, 1, 76, 22);
  HexWin := New(PDmxHexWindow, Init(R, 'Hex Editor', 0, Buf, Len, False));
  { keep a single editor window - can't be closed out from under the buffer }
  HexWin^.Flags := HexWin^.Flags and not wfClose;
  DeskTop^.Insert(HexWin);
end;

procedure THexApp.UpdateTitle;
var t: string;
begin
  if HexWin = nil then Exit;
  if FileName = '' then t := 'Hex Editor  (no file - press F3 to open)'
  else t := 'Hex Editor - ' + ExtractFileName(FileName) +
            ' [' + IntToStr(Len) + ' bytes]';
  if HexWin^.Hex^.Modified then t := t + ' *';
  DisposeStr(HexWin^.Title);
  HexWin^.Title := NewStr(t);
  HexWin^.Frame^.DrawView;
end;

procedure THexApp.LoadFile(const fn: string);
var
  fs: TFileStream;
  nb, ob: PByte;
  n: Integer;
begin
  nb := nil;
  n := 0;
  try
    fs := TFileStream.Create(fn, fmOpenRead or fmShareDenyWrite);
    try
      n := fs.Size;
      if n < 0 then n := 0;
      if n > 0 then
      begin
        GetMem(nb, n);
        fs.ReadBuffer(nb^, n);
      end;
    finally
      fs.Free;
    end;
  except
    MessageBox('Cannot open file:'#13 + fn, nil, mfError or mfOKButton);
    if nb <> nil then FreeMem(nb, n);
    Exit;
  end;

  EnsureWindow;
  { swap the view onto the new buffer, then release the old one }
  ob := Buf;
  Buf := nb;
  Len := n;
  FileName := fn;
  HexWin^.Hex^.Data := Buf;
  HexWin^.Hex^.Len := Len;
  HexWin^.Hex^.Cur := 0;
  HexWin^.Hex^.Top := 0;
  HexWin^.Hex^.Modified := False;
  if ob <> nil then FreeMem(ob);
  UpdateTitle;
  HexWin^.Hex^.DrawView;
  HexWin^.Select;
end;

procedure THexApp.SaveFile(const fn: string);
var fs: TFileStream;
begin
  try
    fs := TFileStream.Create(fn, fmCreate);
    try
      if Len > 0 then fs.WriteBuffer(Buf^, Len);
    finally
      fs.Free;
    end;
  except
    MessageBox('Cannot write file:'#13 + fn, nil, mfError or mfOKButton);
    Exit;
  end;
  FileName := fn;
  if HexWin <> nil then HexWin^.Hex^.Modified := False;
  UpdateTitle;
  MessageBox('Saved ' + IntToStr(Len) + ' bytes to'#13 + fn, nil,
    mfInformation or mfOKButton);
end;

procedure THexApp.DoOpen;
var D: PFileDialog; fn: PathStr;
begin
  D := New(PFileDialog, Init('*.*', 'Open file', '~N~ame', fdOpenButton, 100));
  if DeskTop^.ExecView(D) <> cmCancel then
  begin
    D^.GetFileName(fn);
    LoadFile(fn);
  end;
  Dispose(D, Done);
end;

procedure THexApp.DoSaveAs;
var D: PFileDialog; fn: PathStr;
begin
  D := New(PFileDialog, Init('*.*', 'Save file as', '~N~ame', fdOKButton, 101));
  if DeskTop^.ExecView(D) <> cmCancel then
  begin
    D^.GetFileName(fn);
    SaveFile(fn);
  end;
  Dispose(D, Done);
end;

procedure THexApp.DoSave;
begin
  if Len = 0 then
  begin
    MessageBox('No file is open.', nil, mfInformation or mfOKButton);
    Exit;
  end;
  if FileName = '' then DoSaveAs else SaveFile(FileName);
end;

procedure THexApp.InitMenuBar;
var R: TRect;
begin
  GetExtent(R); R.B.Y := R.A.Y + 1;
  MenuBar := New(PMenuBar, Init(R, NewMenu(
    NewSubMenu('~F~ile', hcNoContext, NewMenu(
      NewItem('~O~pen...', 'F3', kbF3, cmFileOpen, hcNoContext,
      NewItem('~S~ave', 'F2', kbF2, cmFileSave, hcNoContext,
      NewItem('Save ~a~s...', '', kbNoKey, cmFileSaveAs, hcNoContext,
      NewLine(
      NewItem('e~X~it', 'Alt+X', kbAltX, cmQuit, hcNoContext,
      nil)))))),
    NewSubMenu('~E~dit', hcNoContext, NewMenu(
      NewItem('~V~iew / Edit toggle', 'F4', kbF4, cmHexToggleEdit, hcNoContext,
      NewItem('~G~oto offset', 'Ctrl+G', kbCtrlG, cmHexGoto, hcNoContext,
      nil))),
    nil)))));
end;

procedure THexApp.InitStatusLine;
var R: TRect;
begin
  GetExtent(R); R.A.Y := R.B.Y - 1;
  StatusLine := New(PStatusLine, Init(R,
    NewStatusDef(0, $FFFF,
      NewStatusKey('~F3~ Open', kbF3, cmFileOpen,
      NewStatusKey('~F2~ Save', kbF2, cmFileSave,
      NewStatusKey('~F4~ Edit/View', kbF4, cmHexToggleEdit,
      NewStatusKey('~^G~ Goto', kbCtrlG, cmHexGoto,
      NewStatusKey('~Alt+X~ Exit', kbAltX, cmQuit,
      nil))))), nil)));
end;

procedure THexApp.HandleEvent(var Event: TEvent);
begin
  inherited HandleEvent(Event);
  if Event.What = evCommand then
    case Event.Command of
      cmFileOpen:   begin DoOpen; ClearEvent(Event); end;
      cmFileSave:   begin DoSave; ClearEvent(Event); end;
      cmFileSaveAs: begin DoSaveAs; ClearEvent(Event); end;
    end;
end;

var A: THexApp;
begin
  A.Init;
  A.Run;
  A.Done;
end.
