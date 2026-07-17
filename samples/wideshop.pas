program wideshop;
{ tvDMX-FP port of Randolph Beck's WIDESHOP demo.

  A deliberately very wide record - a name, a checkbox, a byte, two words and 21
  currency columns - to exercise horizontal scrolling. The window is ordinary
  width; the grid scrolls sideways as you Tab across columns, and long values
  show ◄/► markers. (The original built this template by splicing five
  sub-templates; here the same wide picture is written out in one string.) }

{$mode objfpc}{$H-}

uses
  Objects, Drivers, Views, Menus, App, FVConsts,
  DmxTempl, DmxData, DmxView, DmxWin, DmxRep, ConMouse;

const
  cmOpenWin = 2200;
  cmPrint   = 2201;

  MONEY5 = '|($rr,rrr.zz)|($rr,rrr.zz)|($rr,rrr.zz)|($rr,rrr.zz)|($rr,rrr.zz)';
  xHeader =
    ' Name                 X  Byt  Word1  Word2   $F ... (21 currency columns) ...';

type
  TWideApp = object(TApplication)
    Tmpl: TDmxTemplate;
    Data: TDmxData;
    WinNum: Integer;
    constructor Init;
    destructor Done; virtual;
    procedure InitMenuBar; virtual;
    procedure InitStatusLine; virtual;
    procedure HandleEvent(var Event: TEvent); virtual;
    procedure OpenWindow;
  end;

constructor TWideApp.Init;
var i: Integer; t: AnsiString;
begin
  inherited Init;
  EnableConsoleMouse;
  { name, [checkbox], byte, two words, then 21 currency columns (F..Z).
    Built as an AnsiString since the whole picture is well over 255 chars. }
  t := ' ssssssssssssssssssss[X]|BBB |WW,WWW |WW,WWW ';
  t := t + MONEY5 + MONEY5 + MONEY5;
  t := t + '|($rr,rrr.zz)|($rr,rrr.zz)|($rr,rrr.zz)|($rr,rrr.zz)|($rr,rrr.zz)|($rr,rrr.zz)';
  Tmpl := TDmxTemplate.Create(t);
  Data := TDmxData.Create(Tmpl.RecordSize);
  for i := 0 to 19 do Data.Append;
  OpenWindow;
end;

destructor TWideApp.Done;
begin
  Data.Free;
  Tmpl.Free;
  inherited Done;
end;

procedure TWideApp.OpenWindow;
var R: TRect; W: PDmxBrowseWindow;
begin
  R.Assign(0, 1, 79, 22);
  Inc(WinNum);
  W := New(PDmxBrowseWindow, Init(R, 'Wide Window', WinNum, Tmpl, Data, xHeader));
  DeskTop^.Insert(W);
end;

procedure TWideApp.InitMenuBar;
var R: TRect;
begin
  GetExtent(R); R.B.Y := R.A.Y + 1;
  MenuBar := New(PMenuBar, Init(R, NewMenu(
    NewSubMenu('tv~DMX~', hcNoContext, NewMenu(
      NewItem('~O~pen', 'F4', kbF4, cmOpenWin, hcNoContext,
      NewItem('~P~rint (CSV)', 'F9', kbF9, cmPrint, hcNoContext,
      NewLine(
      NewItem('e~X~it', 'Alt+X', kbAltX, cmQuit, hcNoContext,
      nil))))),
    NewSubMenu('~W~indow', hcNoContext, NewMenu(
      NewItem('~N~ext', 'F6', kbF6, cmNext, hcNoContext,
      NewItem('~Z~oom', 'F5', kbF5, cmZoom, hcNoContext,
      NewItem('~C~lose', 'Alt+F3', kbAltF3, cmClose, hcNoContext,
      nil)))),
    nil)))));
end;

procedure TWideApp.InitStatusLine;
var R: TRect;
begin
  GetExtent(R); R.A.Y := R.B.Y - 1;
  StatusLine := New(PStatusLine, Init(R,
    NewStatusDef(0, $FFFF,
      NewStatusKey('~Tab~ Next col', kbTab, 0,
      NewStatusKey('~F9~ CSV', kbF9, cmPrint,
      NewStatusKey('~Ins~ Add row', kbIns, cmDmxAddRec,
      NewStatusKey('~Alt+X~ Exit', kbAltX, cmQuit,
      nil)))), nil)));
end;

procedure TWideApp.HandleEvent(var Event: TEvent);
begin
  inherited HandleEvent(Event);
  if Event.What = evCommand then
    case Event.Command of
      cmOpenWin: begin OpenWindow; ClearEvent(Event); end;
      cmPrint:   begin ReportToCsv(Tmpl, Data, 'wideshop.csv'); ClearEvent(Event); end;
    end;
end;

var A: TWideApp;
begin
  A.Init;
  A.Run;
  A.Done;
end.
