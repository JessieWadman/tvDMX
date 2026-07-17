program testforms;
{ tvDMX-FP: smoke-test the EntryBox modal record editor. F2 opens the box on a
  small record; OK writes back and the title bar shows the new values. Alt+X to
  exit. (Also exercises Ctrl+F field pop-up and formula entry inside the form.) }

{$mode objfpc}{$H-}

uses
  Objects, Drivers, Views, Menus, App, FVConsts,
  DmxTempl, DmxForms, DmxMCalc, SysUtils;

const
  cmEntry = 3000;
  ITEM_TMPL =
    '~ Name  ~ssssssssssssssssssss'#13#10 +
    '~ Qty   ~WWWWW'#13#10 +
    '~ Price ~($rr,rrr.zz)';

type
  TFormsApp = object(TApplication)
    Tmpl: TDmxTemplate;
    rec: array[0..63] of Byte;
    constructor Init;
    destructor Done; virtual;
    procedure InitMenuBar; virtual;
    procedure HandleEvent(var Event: TEvent); virtual;
  end;

constructor TFormsApp.Init;
begin
  inherited Init;
  Tmpl := TDmxTemplate.Create(ITEM_TMPL);
  FillChar(rec, SizeOf(rec), 0);
end;

destructor TFormsApp.Done;
begin
  Tmpl.Free;
  inherited Done;
end;

procedure TFormsApp.InitMenuBar;
var R: TRect;
begin
  GetExtent(R); R.B.Y := R.A.Y + 1;
  MenuBar := New(PMenuBar, Init(R, NewMenu(
    NewItem('~E~ntry (F2)', 'F2', kbF2, cmEntry, hcNoContext,
    NewItem('~C~alc (F4)', 'F4', kbF4, cmCalcPop, hcNoContext,
    NewItem('e~X~it', 'Alt+X', kbAltX, cmQuit, hcNoContext,
    nil))))));
end;

procedure TFormsApp.HandleEvent(var Event: TEvent);
begin
  inherited HandleEvent(Event);
  if Event.What = evCommand then
    case Event.Command of
      cmEntry:
        begin EntryBox('Edit item', Tmpl, rec, SizeOf(rec)); ClearEvent(Event); end;
      cmCalcPop:
        begin OpenCalc; ClearEvent(Event); end;
    end;
end;

var A: TFormsApp;
begin
  A.Init;
  A.Run;
  A.Done;
end.
