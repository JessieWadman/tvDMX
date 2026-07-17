program samples;
{ tvDMX-FP port of two windows from Randolph Beck's SAMPLES demo, both showing
  READ-ONLY fields that are recomputed by a recalc callback (OnRecalc):

    * Payroll (a browse grid) - edit Earnings and FICA / FITW / SITW update.
    * Invoice (an entry form)  - edit Quantity and Price / Total / Item update.

  The read-only columns are skipped during navigation but rewritten on every
  committed edit, so the derived values always track their inputs. }

{$mode objfpc}{$H-}

uses
  Objects, Drivers, Views, Menus, App, FVConsts,
  DmxTempl, DmxData, DmxView, DmxForm, DmxWin, ConMouse;

const
  cmPayroll = 2300;
  cmInvoice = 2301;

  { Payroll: Employee | ID | Earnings | FICA(ro) | FITW(ro) | SITW(ro) }
  PayrollTmpl = ' ssssssssssssssssssssss| ZZW |($rr,rrr.zz)|($r,rrr.zz)|($r,rrr.zz)|($r,rrr.zz)';
  PayrollHdr  = ' Employee                ID    Earnings      FICA       FITW       SITW  ';

  { Invoice form: derived Price/Total/Item from Quantity. Labels are PAIRED
    ~...~ captions; the field letters follow the closing tilde. Item is a byte
    field driven as an enum. }
  InvoiceTmpl =
    '~ Company:  ~ssssssssssssssssssssssss'#13#10 +
    '~ Quantity: ~IIIII'#13#10 +
    '~ Item:     ~BBBBBBBBBBBB'#13#10 +
    '~ Price:    ~$rr,rrr.zz'#13#10 +
    '~ Total:    ~$rr,rrr.zz';

  UnitPrice = 20.0;   { per registration }
  SitePrice = 50.0;   { flat site licence }

{ Double -> text with a '.' decimal (StoreText parses it back). }
function FloatToText(v: Double): string;
begin
  Str(v:0:2, Result);
end;

{ --- recalc callbacks (plain procedures matching TDmxRecalcProc) --- }

procedure PayrollRecalc(Tmpl: TDmxTemplate; Rec: PByte; RecLen: Integer);
var e: Double;
begin
  e := Tmpl.GetNumeric(2, Rec^, RecLen);      { Earnings }
  Tmpl.StoreText(3, Rec^, RecLen, FloatToText(e * 0.075));   { FICA }
  Tmpl.StoreText(4, Rec^, RecLen, FloatToText(e * 0.28));    { FITW }
  Tmpl.StoreText(5, Rec^, RecLen, FloatToText(e * 0.05));    { SITW }
end;

procedure InvoiceRecalc(Tmpl: TDmxTemplate; Rec: PByte; RecLen: Integer);
var q: Double;
begin
  q := Tmpl.GetNumeric(1, Rec^, RecLen);      { Quantity }
  if q <= 2 then
  begin
    Tmpl.StoreText(3, Rec^, RecLen, FloatToText(UnitPrice));
    Tmpl.StoreText(4, Rec^, RecLen, FloatToText(q * UnitPrice));
    Tmpl.SetEnumIndex(2, Rec^, RecLen, 0);    { Registration }
  end
  else
  begin
    Tmpl.StoreText(3, Rec^, RecLen, FloatToText(SitePrice));
    Tmpl.StoreText(4, Rec^, RecLen, FloatToText(SitePrice));
    Tmpl.SetEnumIndex(2, Rec^, RecLen, 1);    { SiteLicense }
  end;
end;

type
  TSampleApp = object(TApplication)
    PayTmpl, InvTmpl: TDmxTemplate;
    PayData: TDmxData;
    InvRec: array[0..127] of Byte;
    WinNum: Integer;
    constructor Init;
    destructor Done; virtual;
    procedure InitMenuBar; virtual;
    procedure InitStatusLine; virtual;
    procedure HandleEvent(var Event: TEvent); virtual;
    procedure PayrollWindow;
    procedure InvoiceWindow;
    procedure SeedPayroll(const AName: string; earnings: Double);
  end;

constructor TSampleApp.Init;
begin
  inherited Init;
  EnableConsoleMouse;

  PayTmpl := TDmxTemplate.Create(PayrollTmpl);
  PayTmpl.SetReadOnly(3, True);
  PayTmpl.SetReadOnly(4, True);
  PayTmpl.SetReadOnly(5, True);
  PayData := TDmxData.Create(PayTmpl.RecordSize);
  SeedPayroll('Alex Trebek',  5200);
  SeedPayroll('Pat Sajak',    4800);
  SeedPayroll('Vanna White',  6100);
  SeedPayroll('Merv Griffin', 4300);

  InvTmpl := TDmxTemplate.Create(InvoiceTmpl);
  InvTmpl.SetEnum(2, ['Registration', 'SiteLicense']);
  InvTmpl.SetReadOnly(2, True);
  InvTmpl.SetReadOnly(3, True);
  InvTmpl.SetReadOnly(4, True);
  FillChar(InvRec, SizeOf(InvRec), 0);
  InvTmpl.StoreText(1, InvRec, SizeOf(InvRec), '1');
  InvoiceRecalc(InvTmpl, @InvRec, SizeOf(InvRec));

  PayrollWindow;
end;

destructor TSampleApp.Done;
begin
  PayData.Free;
  InvTmpl.Free;
  PayTmpl.Free;
  inherited Done;
end;

procedure TSampleApp.SeedPayroll(const AName: string; earnings: Double);
var i: Integer; rec: PByte;
begin
  i := PayData.Append;
  rec := PByte(PayData.Rec(i));
  PayTmpl.StoreText(0, rec^, PayData.RecSize, AName);
  PayTmpl.StoreText(2, rec^, PayData.RecSize, FloatToText(earnings));
  PayrollRecalc(PayTmpl, rec, PayData.RecSize);
end;

procedure TSampleApp.PayrollWindow;
var R: TRect; W: PDmxBrowseWindow;
begin
  R.Assign(1, 1, 1 + Length(PayrollHdr) + 3, 16);
  Inc(WinNum);
  W := New(PDmxBrowseWindow, Init(R, 'Payroll', WinNum, PayTmpl, PayData, PayrollHdr));
  W^.Browse^.OnRecalc := @PayrollRecalc;
  DeskTop^.Insert(W);
end;

procedure TSampleApp.InvoiceWindow;
var R: TRect; W: PWindow; form: PDmxForm;
begin
  R.Assign(20, 4, 60, 13);
  Inc(WinNum);
  W := New(PWindow, Init(R, 'Invoice', WinNum));
  W^.GetClipRect(R); R.Grow(-1, -1);
  form := New(PDmxForm, Init(R, InvTmpl, @InvRec, SizeOf(InvRec)));
  form^.OnRecalc := @InvoiceRecalc;
  W^.Insert(form);
  DeskTop^.Insert(W);
end;

procedure TSampleApp.InitMenuBar;
var R: TRect;
begin
  GetExtent(R); R.B.Y := R.A.Y + 1;
  MenuBar := New(PMenuBar, Init(R, NewMenu(
    NewSubMenu('~S~amples', hcNoContext, NewMenu(
      NewItem('~P~ayroll', 'F2', kbF2, cmPayroll, hcNoContext,
      NewItem('~I~nvoice', 'F3', kbF3, cmInvoice, hcNoContext,
      NewLine(
      NewItem('e~X~it', 'Alt+X', kbAltX, cmQuit, hcNoContext,
      nil))))),
    NewSubMenu('~W~indow', hcNoContext, NewMenu(
      NewItem('~N~ext', 'F6', kbF6, cmNext, hcNoContext,
      NewItem('~C~lose', 'Alt+F3', kbAltF3, cmClose, hcNoContext,
      nil))),
    nil)))));
end;

procedure TSampleApp.InitStatusLine;
var R: TRect;
begin
  GetExtent(R); R.A.Y := R.B.Y - 1;
  StatusLine := New(PStatusLine, Init(R,
    NewStatusDef(0, $FFFF,
      NewStatusKey('~F2~ Payroll', kbF2, cmPayroll,
      NewStatusKey('~F3~ Invoice', kbF3, cmInvoice,
      NewStatusKey('~F6~ Next', kbF6, cmNext,
      NewStatusKey('~Alt+X~ Exit', kbAltX, cmQuit,
      nil)))), nil)));
end;

procedure TSampleApp.HandleEvent(var Event: TEvent);
begin
  inherited HandleEvent(Event);
  if Event.What = evCommand then
    case Event.Command of
      cmPayroll: begin PayrollWindow; ClearEvent(Event); end;
      cmInvoice: begin InvoiceWindow; ClearEvent(Event); end;
    end;
end;

var A: TSampleApp;
begin
  A.Init;
  A.Run;
  A.Done;
end.
