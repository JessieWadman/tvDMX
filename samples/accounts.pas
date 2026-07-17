program accounts;
{ tvDMX-FP demo: reproduces the classic tvDMX "Accounts" browse window - a list
  of records rendered through one picture template (name, SSN mask, money, date,
  WW:WW time, index). Run with:  accounts.exe --dump <file>  to capture a frame. }

{$mode objfpc}{$H-}

uses
  Objects, Drivers, Views, Menus, Dialogs, App, FVConsts, SysUtils, Video,
  DmxTempl, DmxView, DmxHex, DmxWin, DmxData, ConMouse;

const
  DATA_FILE = 'accounts.dat';

const
  ACCT_TMPL = ' ssssssssssssssssss | 000-00-0000 |($r,rrr,rrr.zz)| sssssssssss | WW:ZW | WWW ';

type
  TAcct = record
    Name: string; SSN: string; Bal: Double; Dat: string; H, M, Idx: Word;
  end;

const
  Sample: array[0..9] of TAcct = (
    (Name: 'Abigail Adams';   SSN: '000000000'; Bal: 374.65;    Dat: 'Dec-28-1988'; H:20; M:20; Idx:0),
    (Name: 'Betty Boop';      SSN: '069983666'; Bal: 12312.00;  Dat: 'Jul-21-1990'; H:22; M:21; Idx:1),
    (Name: 'Cindy Crawford';  SSN: '065097142'; Bal: 46.36;     Dat: 'Dec-03-1990'; H:15; M:29; Idx:2),
    (Name: 'Dana Delaney';    SSN: '822690955'; Bal: 132.64;    Dat: 'Aug-17-1990'; H:10; M:33; Idx:3),
    (Name: 'Eve Easton';      SSN: '208877963'; Bal: 28.80;     Dat: 'Oct-25-1988'; H:15; M:16; Idx:4),
    (Name: 'Farrah Fawcett';  SSN: '342342343'; Bal: 191.89;    Dat: 'Nov-02-1991'; H:10; M:12; Idx:5),
    (Name: 'Ginger Grant';    SSN: '785581927'; Bal: 47.43;     Dat: 'Dec-11-1990'; H:10; M:55; Idx:6),
    (Name: 'Holly Hunter';    SSN: '161873797'; Bal: 10.01;     Dat: 'Jul-17-1990'; H:5;  M:2;  Idx:7),
    (Name: 'Ida Inman';       SSN: '173712355'; Bal: 21.17;     Dat: 'Aug-16-1988'; H:0;  M:47; Idx:8),
    (Name: 'Janet Jackson';   SSN: '667835843'; Bal: 62.41;     Dat: 'Jan-02-1988'; H:20; M:56; Idx:9));

var
  Tmpl: TDmxTemplate;
  Data: TDmxData;
  Header: string;

procedure PutStr(rec: PByte; off: Integer; const s: string);
var p: PByte;
begin p := rec + off; p^ := Length(s); if s <> '' then Move(s[1], p[1], Length(s)); end;

procedure PutChars(rec: PByte; off, w: Integer; const s: string);
var p: PByte; i: Integer;
begin
  p := rec + off;
  for i := 0 to w - 1 do
    if i < Length(s) then p[i] := Byte(s[i + 1]) else p[i] := Byte(' ');
end;

procedure PutDbl(rec: PByte; off: Integer; v: Double);
begin Move(v, (rec + off)^, SizeOf(Double)); end;

procedure PutWord(rec: PByte; off: Integer; v: Word);
begin Move(v, (rec + off)^, 2); end;

procedure LoadOrSeed;
var i: Integer; rec: PByte;
begin
  Data := TDmxData.Create(Tmpl.RecordSize);
  Data.LoadFromFile(DATA_FILE);
  if Data.Count > 0 then Exit;               { existing data on disk }
  for i := 0 to High(Sample) do              { first run: seed samples }
  begin
    rec := PByte(Data.Rec(Data.Append));
    PutStr  (rec, Tmpl.Field(0).Offset, Sample[i].Name);
    PutChars(rec, Tmpl.Field(1).Offset, 3, Copy(Sample[i].SSN, 1, 3));
    PutChars(rec, Tmpl.Field(2).Offset, 2, Copy(Sample[i].SSN, 4, 2));
    PutChars(rec, Tmpl.Field(3).Offset, 4, Copy(Sample[i].SSN, 6, 4));
    PutDbl  (rec, Tmpl.Field(4).Offset, Sample[i].Bal);
    PutStr  (rec, Tmpl.Field(5).Offset, Sample[i].Dat);
    PutWord (rec, Tmpl.Field(6).Offset, Sample[i].H);
    PutWord (rec, Tmpl.Field(7).Offset, Sample[i].M);
    PutWord (rec, Tmpl.Field(8).Offset, Sample[i].Idx);
  end;
end;

procedure Place(var h: string; x: Integer; const s: string);
var i: Integer;
begin
  for i := 1 to Length(s) do
    if (x + i) <= Length(h) then h[x + i] := s[i];
end;

procedure BuildHeader;
begin
  Header := StringOfChar(' ', Tmpl.DisplayWidth);
  Place(Header, Tmpl.Field(0).DispX, 'Name');
  Place(Header, Tmpl.Field(1).DispX, 'SSN');
  Place(Header, Tmpl.Field(4).DispX, 'Balance');
  Place(Header, Tmpl.Field(5).DispX, 'Start Date');
  Place(Header, Tmpl.Field(6).DispX, 'Time');
  Place(Header, Tmpl.Field(8).DispX, '<A>');
end;

const
  cmHexView = 2001;
  hcHexWindow = 1000;   { help context: hex window focused }

type
  TAcctApp = object(TApplication)
    constructor Init;
    procedure InitMenuBar; virtual;
    procedure InitStatusLine; virtual;
    procedure HandleEvent(var Event: TEvent); virtual;
    procedure OpenHex;
  end;

var
  Browse: PDmxBrowse;   { kept for the headless --dumpedit demo }

constructor TAcctApp.Init;
var R: TRect; W: PWindow;
begin
  inherited Init;
  R.Assign(0, 1, 80, 22);
  W := New(PWindow, Init(R, 'Accounts', wnNoNumber));
  W^.GetClipRect(R); R.Grow(-1, -1);
  Browse := New(PDmxBrowse, Init(R, Tmpl, Data, Header));
  W^.Insert(Browse);
  DeskTop^.Insert(W);
end;

procedure TAcctApp.InitMenuBar;
var R: TRect;
begin
  GetExtent(R); R.B.Y := R.A.Y + 1;
  MenuBar := New(PMenuBar, Init(R, NewMenu(
    NewSubMenu('~R~ecord', hcNoContext, NewMenu(
      NewItem('~A~dd', 'Ins', kbIns, cmDmxAddRec, hcNoContext,
      NewItem('~D~elete', 'F8', kbF8, cmDmxDelRec, hcNoContext,
      NewLine(
      NewItem('E~x~it', 'Alt+X', kbAltX, cmQuit, hcNoContext,
      nil))))),
    NewSubMenu('~V~iew', hcNoContext, NewMenu(
      NewItem('~H~ex window', 'F2', kbF2, cmHexView, hcNoContext,
      nil)),
    nil)))));
end;

procedure TAcctApp.OpenHex;
var R: TRect; W: PDmxHexWindow;
begin
  R.Assign(4, 3, 76, 20);
  { one call wires the window, frame inset, and hex view (view-only) }
  W := New(PDmxHexWindow, Init(R, 'Hex Window', wnNoNumber,
    Data.Base, Data.TotalBytes, True));
  W^.Hex^.HelpCtx := hcHexWindow;   { surfaces the F4/^G status-line hints }
  DeskTop^.Insert(W);
end;

procedure TAcctApp.HandleEvent(var Event: TEvent);
begin
  inherited HandleEvent(Event);
  if (Event.What = evCommand) and (Event.Command = cmHexView) then
  begin
    OpenHex;
    ClearEvent(Event);
  end;
end;

procedure TAcctApp.InitStatusLine;
var R: TRect;
begin
  GetExtent(R); R.A.Y := R.B.Y - 1;
  StatusLine := New(PStatusLine, Init(R,
    { hex window focused: expose F4 (toggle edit) and ^G (goto offset) }
    NewStatusDef(hcHexWindow, hcHexWindow,
      NewStatusKey('~F4~ Edit', kbF4, cmHexToggleEdit,
      NewStatusKey('~^G~ Goto', kbCtrlG, cmHexGoto,
      NewStatusKey('~F2~ Hex', kbF2, cmHexView,
      NewStatusKey('~F6~ Next', kbF6, cmNext,
      NewStatusKey('~Alt+X~ Exit', kbAltX, cmQuit,
      nil))))),
    { everything else: no F4 hint }
    NewStatusDef(0, $FFFF,
      NewStatusKey('~Ins~ Add', kbIns, cmDmxAddRec,
      NewStatusKey('~F8~ Del', kbF8, cmDmxDelRec,
      NewStatusKey('~F2~ Hex', kbF2, cmHexView,
      NewStatusKey('~F6~ Next', kbF6, cmNext,
      NewStatusKey('~Alt+X~ Exit', kbAltX, cmQuit,
      nil))))), nil))));
end;

procedure DumpScreen(const FileName: string);
var f: Text; x, y: Integer; line: string; cell: Word;
begin
  Assign(f, FileName); Rewrite(f);
  for y := 0 to Video.ScreenHeight - 1 do
  begin
    line := '';
    for x := 0 to Video.ScreenWidth - 1 do
    begin
      cell := Video.VideoBuf^[y * Video.ScreenWidth + x];
      line := line + Chr(cell and $FF);
    end;
    WriteLn(f, TrimRight(line));
  end;
  Close(f);
end;

var
  MyApp: TAcctApp;
begin
  Tmpl := TDmxTemplate.Create(ACCT_TMPL);
  LoadOrSeed;
  BuildHeader;
  if (ParamCount >= 1) and (ParamStr(1) = '--dump') then
  begin
    MyApp.Init;
    MyApp.Redraw;
    DumpScreen(ParamStr(2));
    MyApp.Done;
    Halt(0);
  end;
  if (ParamCount >= 1) and (ParamStr(1) = '--dumphex') then
  begin
    MyApp.Init;
    MyApp.OpenHex;
    MyApp.Redraw;
    DumpScreen(ParamStr(2));
    MyApp.Done;
    Halt(0);
  end;
  if (ParamCount >= 1) and (ParamStr(1) = '--dumpedit') then
  begin
    MyApp.Init;
    Browse^.CurRec := 1;            { Betty Boop }
    Browse^.CurField := 4;          { Balance }
    Browse^.BeginEdit('9876.54');   { simulate typing a new balance }
    MyApp.Redraw;
    DumpScreen(ParamStr(2));
    MyApp.Done;
    Halt(0);
  end;
  MyApp.Init;
  EnableConsoleMouse;   { FreeVision/FPC leave QuickEdit on, muzzling the mouse }
  MyApp.Run;
  MyApp.Done;
  Data.SaveToFile(DATA_FILE);   { persist edits, adds and deletes }
  Data.Free;
  Tmpl.Free;
end.
