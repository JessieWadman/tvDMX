unit DmxMCalc;
{ tvDMX-FP: a pop-up desktop calculator, the modern cousin of tvDMX's MCALC.

  A modeless dialog with an expression line (type any formula the DmxCalc
  evaluator understands: (3+4)*2, 1200/12, 2^10, |x|, pi, %), an Enter/"=" to
  evaluate, a running result display, a memory (M+ / MR / MC), and a √ key. It
  hides rather than closes, so one instance lives on the desktop and is summoned
  again with cmCalcPop. }

{$mode objfpc}{$H-}

interface

uses
  Objects, Drivers, Views, Dialogs, App;

const
  cmCalcPop = 3010;   { broadcast/command: show (or wake) the calculator }

type
  { the running result / memory readout }
  PCalcDisplay = ^TCalcDisplay;
  TCalcDisplay = object(TView)
    Text: string;
    HasMem: Boolean;
    constructor Init(var Bounds: TRect);
    procedure Draw; virtual;
  end;

  PDmxCalc = ^TDmxCalc;
  TDmxCalc = object(TDialog)
    Inp: PInputLine;
    Disp: PCalcDisplay;
    Mem, LastVal: Double;
    constructor Init;
    procedure Eval;
    procedure ShowResult(v: Double; ok: Boolean);
    procedure HandleEvent(var Event: TEvent); virtual;
  end;

{ Insert a calculator on the desktop (or wake the hidden one). Keeps a single
  shared instance. }
procedure OpenCalc;

implementation

uses SysUtils, DmxCalc;

const
  cmEval   = 3011;
  cmClrIn  = 3012;
  cmMemAdd = 3013;
  cmMemRcl = 3014;
  cmMemClr = 3015;
  cmSqrt   = 3016;

var
  TheCalc: PDmxCalc = nil;   { the one shared instance }

{ --- TCalcDisplay --- }

constructor TCalcDisplay.Init(var Bounds: TRect);
begin
  inherited Init(Bounds);
  Text := '0';
  HasMem := False;
end;

procedure TCalcDisplay.Draw;
var B: TDrawBuffer; s: string;
begin
  MoveChar(B[0], ' ', $70, Size.X);      { black on grey, like an LCD }
  s := Text;
  if Length(s) > Size.X - 2 then s := Copy(s, Length(s) - (Size.X - 3), Size.X - 2);
  { right-align the number }
  MoveStr(B[Size.X - 1 - Length(s)], s, $70);
  if HasMem then MoveStr(B[1], 'M', $74);   { red-ish M marker }
  WriteLine(0, 0, Size.X, 1, B);
end;

{ --- TDmxCalc --- }

constructor TDmxCalc.Init;
var R: TRect; y: Integer;

  procedure Btn(x1, y1, x2, y2: Integer; const t: string; cmd: Word);
  var RB: TRect;
  begin
    RB.Assign(x1, y1, x2, y2);
    Insert(New(PButton, Init(RB, t, cmd, bfNormal)));
  end;

begin
  R.Assign(0, 0, 32, 13);
  inherited Init(R, 'Calculator');
  Options := Options or ofCentered;

  R.Assign(2, 2, 30, 3);
  Disp := New(PCalcDisplay, Init(R));
  Insert(Disp);

  R.Assign(2, 4, 30, 5);
  Inp := New(PInputLine, Init(R, 80));
  Insert(Inp);

  { button grid }
  y := 6;
  Btn(2,  y, 10, y + 2, '~=~ Eval', cmEval);
  Btn(11, y, 19, y + 2, '~C~lear', cmClrIn);
  Btn(20, y, 30, y + 2, '~S~qrt', cmSqrt);
  y := 9;
  Btn(2,  y, 10, y + 2, 'M~+~', cmMemAdd);
  Btn(11, y, 19, y + 2, 'M~R~', cmMemRcl);
  Btn(20, y, 30, y + 2, 'M~C~', cmMemClr);

  Mem := 0; LastVal := 0;
  SelectNext(False);
end;

procedure TDmxCalc.ShowResult(v: Double; ok: Boolean);
begin
  if ok then
  begin
    LastVal := v;
    if v = Int(v) then Disp^.Text := IntToStr(Trunc(v))
    else Disp^.Text := FloatToStrF(v, ffGeneral, 12, 0);
  end
  else
    Disp^.Text := 'ERROR';
  Disp^.HasMem := Mem <> 0;
  Disp^.DrawView;
end;

procedure TDmxCalc.Eval;
var r: TCalcResult;
begin
  if Inp^.Data^ = '' then Exit;
  r := EvalExpr(Inp^.Data^);
  ShowResult(r.Value, r.Ok);
end;

procedure TDmxCalc.HandleEvent(var Event: TEvent);
begin
  { Enter anywhere evaluates the current expression }
  if (Event.What = evKeyDown) and (Event.KeyCode = kbEnter) then
  begin Eval; ClearEvent(Event); Exit; end;

  inherited HandleEvent(Event);

  if Event.What = evCommand then
  begin
    case Event.Command of
      cmEval:   begin Eval; ClearEvent(Event); end;
      cmClrIn:  begin Inp^.Data^ := ''; Inp^.DrawView; Inp^.Select; ClearEvent(Event); end;
      cmSqrt:   begin Eval; if LastVal >= 0 then ShowResult(Sqrt(LastVal), True)
                       else ShowResult(0, False); ClearEvent(Event); end;
      cmMemAdd: begin Eval; Mem := Mem + LastVal; Disp^.HasMem := Mem <> 0;
                      Disp^.DrawView; ClearEvent(Event); end;
      cmMemRcl: begin Inp^.Data^ := FloatToStr(Mem); Inp^.DrawView; Inp^.Select;
                      ShowResult(Mem, True); ClearEvent(Event); end;
      cmMemClr: begin Mem := 0; Disp^.HasMem := False; Disp^.DrawView; ClearEvent(Event); end;
    end;
  end;
end;

{ --- singleton wake-up --- }

procedure OpenCalc;
begin
  if TheCalc = nil then
  begin
    TheCalc := New(PDmxCalc, Init);
    DeskTop^.Insert(TheCalc);
  end
  else
  begin
    TheCalc^.Show;
    TheCalc^.Select;
  end;
end;

end.
