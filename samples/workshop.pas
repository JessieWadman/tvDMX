program workshop;
{ tvDMX-FP port of Randolph Beck's WORKSHOP demo.

  A generic browse "workshop": edit the two strings xTemplate / xLabels and the
  toolkit does the rest - it parses the template into typed columns and gives you
  an editable, scrolling grid over a blank record store. Open a window (F4),
  type into cells, add rows (Ins), print to a text file (F9). }

{$mode objfpc}{$H-}

uses
  Objects, Drivers, Views, Menus, App, FVConsts,
  DmxTempl, DmxData, DmxView, DmxWin, DmxRep, ConMouse;

const
  cmOpenWin = 2100;
  cmPrint   = 2101;

  { --- edit these two lines to describe any record you like --- }
  xLabels   = ' String Field            +Real         Real      Word   Seg : Ofs ';
  xTemplate = ' ssssssssssssssssssss|RRRRRRR.ZZZR|($rr,rrr.zz)|WWWWW | HHHH:HHHH ';

type
  TWorkApp = object(TApplication)
    Tmpl: TDmxTemplate;
    Data: TDmxData;
    WinNum: Integer;
    constructor Init;
    destructor Done; virtual;
    procedure InitMenuBar; virtual;
    procedure InitStatusLine; virtual;
    procedure HandleEvent(var Event: TEvent); virtual;
    procedure OpenWindow;
    procedure Print;
  end;

constructor TWorkApp.Init;
var i: Integer;
begin
  inherited Init;
  EnableConsoleMouse;
  Tmpl := TDmxTemplate.Create(xTemplate);
  Data := TDmxData.Create(Tmpl.RecordSize);
  for i := 0 to 7 do Data.Append;     { a few blank rows to edit }
  OpenWindow;
end;

destructor TWorkApp.Done;
begin
  Data.Free;
  Tmpl.Free;
  inherited Done;
end;

procedure TWorkApp.OpenWindow;
var R: TRect; W: PDmxBrowseWindow;
begin
  R.Assign(2, 1, 2 + Length(xLabels) + 3, 20);
  Inc(WinNum);
  W := New(PDmxBrowseWindow, Init(R, 'Work Window', WinNum,
    Tmpl, Data, xLabels));
  DeskTop^.Insert(W);
end;

procedure TWorkApp.Print;
begin
  ReportToFile(Tmpl, Data, 'workshop.txt', True);
end;

procedure TWorkApp.InitMenuBar;
var R: TRect;
begin
  GetExtent(R); R.B.Y := R.A.Y + 1;
  MenuBar := New(PMenuBar, Init(R, NewMenu(
    NewSubMenu('tv~DMX~', hcNoContext, NewMenu(
      NewItem('~O~pen', 'F4', kbF4, cmOpenWin, hcNoContext,
      NewItem('~P~rint', 'F9', kbF9, cmPrint, hcNoContext,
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

procedure TWorkApp.InitStatusLine;
var R: TRect;
begin
  GetExtent(R); R.A.Y := R.B.Y - 1;
  StatusLine := New(PStatusLine, Init(R,
    NewStatusDef(0, $FFFF,
      NewStatusKey('~F4~ Open', kbF4, cmOpenWin,
      NewStatusKey('~F9~ Print', kbF9, cmPrint,
      NewStatusKey('~Ins~ Add row', kbIns, cmDmxAddRec,
      NewStatusKey('~Alt+X~ Exit', kbAltX, cmQuit,
      nil)))), nil)));
end;

procedure TWorkApp.HandleEvent(var Event: TEvent);
begin
  inherited HandleEvent(Event);
  if Event.What = evCommand then
    case Event.Command of
      cmOpenWin: begin OpenWindow; ClearEvent(Event); end;
      cmPrint:   begin Print; ClearEvent(Event); end;
    end;
end;

var A: TWorkApp;
begin
  A.Init;
  A.Run;
  A.Done;
end.
