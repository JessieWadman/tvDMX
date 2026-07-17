program timesheet;
{ tvDMX-FP demo:

  A Timesheet program where every dataset is a tvDMX record store:
    * Clients (Code, Name, Rate/h), Projects and Activities are editable
      TDmxBrowse grids - type into cells, Ins adds, F8 deletes, F2 saves.
    * The weekly time sheet is a browse grid (Client/Project/Activity + one
      column per weekday); the row Total is a read-only field kept in sync by
      the OnRecalc hook. PgUp/PgDn step weeks; a summary shows money per client.
    * The monthly report groups hours by client -> project -> activity, exports
      a .txt, and generates invoices.
    * Invoices are their own browse; view one and export it to CSV.

  Hours are decimal (2.5 = 2h30m). Data lives under ./tsdata as CSV. }

{$mode objfpc}{$H-}

uses
  SysUtils, Classes, DateUtils,
  Objects, Drivers, Views, Menus, Dialogs, App, MsgBox, FVConsts,
  DmxTempl, DmxData, DmxView, DmxWin, DmxGroupGrid, ConMouse, TsModel;

const
  cmClients   = 3100;
  cmProjects  = 3101;
  cmActivities= 3102;
  cmWeek      = 3103;
  cmPrevWeek  = 3104;
  cmNextWeek  = 3105;
  cmWeekSum   = 3106;
  cmReport    = 3107;
  cmInvoices  = 3108;
  cmSaveAll   = 3109;
  cmRepPrev   = 3110;
  cmRepNext   = 3111;
  cmRepExport = 3112;
  cmRepInvoice= 3113;
  cmInvView   = 3114;
  cmInvExport = 3115;
  cmThisWeek  = 3116;
  cmExpandAll = 3117;
  cmCollapse  = 3118;

var
  GDb: TTsStore;   { module-level store handle for the grid's label callback }

{ label for a week-grid group/leaf node: client / project / activity name }
function WeekLabel(level: Integer; const kv: string; rec: Integer): string;
var client: string;
begin
  case level of
    0: Result := GDb.ClientName(kv);
    1: begin
         client := GDb.GetS(GDb.WT, GDb.Week, rec, wClient);
         Result := GDb.ProjectName(client, kv);
       end;
    2: Result := GDb.ActivityName(kv);
  else
    Result := kv;
  end;
end;

{ ============ a simple scrolling read-only text view ============ }
type
  PTextView = ^TTextView;
  TTextView = object(TView)
    Lines: Classes.TStringList;   { referenced, not owned }
    Top: Integer;
    constructor Init(var Bounds: TRect; ALines: Classes.TStringList);
    procedure Draw; virtual;
    procedure HandleEvent(var Event: TEvent); virtual;
  end;

constructor TTextView.Init(var Bounds: TRect; ALines: Classes.TStringList);
begin
  inherited Init(Bounds);
  Options := Options or ofSelectable;
  GrowMode := gfGrowHiX or gfGrowHiY;
  Lines := ALines;
  Top := 0;
end;

procedure TTextView.Draw;
var B: TDrawBuffer; y, i: Integer; s: string;
begin
  for y := 0 to Size.Y - 1 do
  begin
    MoveChar(B[0], ' ', $1F, Size.X);
    i := Top + y;
    if (i >= 0) and (i < Lines.Count) then
    begin
      s := Lines[i];
      if Length(s) > Size.X then s := Copy(s, 1, Size.X);
      MoveStr(B[0], s, $1F);
    end;
    WriteLine(0, y, Size.X, 1, B);
  end;
end;

procedure TTextView.HandleEvent(var Event: TEvent);
var maxTop: Integer;
begin
  if Event.What = evKeyDown then
  begin
    maxTop := Lines.Count - Size.Y; if maxTop < 0 then maxTop := 0;
    case Event.KeyCode of
      kbUp:   if Top > 0 then Dec(Top);
      kbDown: if Top < maxTop then Inc(Top);
      kbPgUp: Dec(Top, Size.Y);
      kbPgDn: Inc(Top, Size.Y);
      kbHome: Top := 0;
      kbEnd:  Top := maxTop;
    else
      begin inherited HandleEvent(Event); Exit; end;
    end;
    if Top < 0 then Top := 0;
    if Top > maxTop then Top := maxTop;
    DrawView; ClearEvent(Event); Exit;
  end;
  inherited HandleEvent(Event);
end;

{ ============ report window (month navigation) ============ }
type
  PReportWin = ^TReportWin;
  TReportWin = object(TWindow)
    Db: TTsStore;
    Y, M: Integer;
    Lines, Csv: Classes.TStringList;
    TextV: PTextView;
    constructor Init(AStore: TTsStore; AY, AM: Integer);
    destructor Done; virtual;
    procedure Rebuild;
    procedure HandleEvent(var Event: TEvent); virtual;
  end;

constructor TReportWin.Init(AStore: TTsStore; AY, AM: Integer);
var R: TRect;
begin
  R.Assign(3, 1, 71, 23);
  inherited Init(R, 'Monthly report', 0);
  Db := AStore; Y := AY; M := AM;
  Lines := Classes.TStringList.Create;
  Csv := Classes.TStringList.Create;
  GetClipRect(R); R.Grow(-1, -1); Inc(R.A.Y, 2);
  TextV := New(PTextView, Init(R, Lines));
  Insert(TextV);
  Rebuild;
end;

destructor TReportWin.Done;
begin
  Lines.Free; Csv.Free;
  inherited Done;
end;

procedure TReportWin.Rebuild;
var gh, gm: Double; t: string;
begin
  Lines.Clear; Csv.Clear;
  Db.MonthlyReport(Y, M, Lines, Csv, gh, gm);
  TextV^.Top := 0;
  t := 'Report ' + MonthTag(Y, M) + '   (PgUp/PgDn month, F7/F8 export/invoice)';
  DisposeStr(Title); Title := NewStr(t);
  if Frame <> nil then Frame^.DrawView;
  TextV^.DrawView;
end;

procedure TReportWin.HandleEvent(var Event: TEvent);
var cc: string; ci, n: Integer; path: string;
begin
  if Event.What = evKeyDown then
    case Event.KeyCode of
      kbCtrlLeft, kbCtrlPgUp: begin Event.What := evCommand; Event.Command := cmRepPrev; end;
      kbCtrlRight, kbCtrlPgDn:begin Event.What := evCommand; Event.Command := cmRepNext; end;
      kbF7: begin Event.What := evCommand; Event.Command := cmRepExport; end;
      kbF8: begin Event.What := evCommand; Event.Command := cmRepInvoice; end;
    end;

  if Event.What = evCommand then
    case Event.Command of
      cmRepPrev:
        begin Dec(M); if M < 1 then begin M := 12; Dec(Y); end; Rebuild; ClearEvent(Event); Exit; end;
      cmRepNext:
        begin Inc(M); if M > 12 then begin M := 1; Inc(Y); end; Rebuild; ClearEvent(Event); Exit; end;
      cmRepExport:
        begin
          path := Db.DataDir + 'reports' + PathDelim + MonthTag(Y, M) + '.txt';
          ForceDirectories(ExtractFilePath(path));
          Lines.SaveToFile(path);
          MessageBox('Report written to:'#13 + path, nil, mfInformation or mfOKButton);
          ClearEvent(Event); Exit;
        end;
      cmRepInvoice:
        begin
          n := 0;
          for ci := 0 to Db.Clients.Count - 1 do
          begin
            cc := Db.GetS(Db.CT, Db.Clients, ci, cCode);
            if Db.GenerateInvoice(cc, Y, M) >= 0 then Inc(n);
          end;
          MessageBox(Format('Generated %d invoice(s) for %s.', [n, MonthTag(Y, M)]),
            nil, mfInformation or mfOKButton);
          ClearEvent(Event); Exit;
        end;
    end;
  inherited HandleEvent(Event);
end;

{ ============ the application ============ }
type
  TTimeApp = object(TApplication)
    Db: TTsStore;
    WeekGrid: PDmxGroupGrid;   { the currently open week grid, or nil }
    constructor Init;
    destructor Done; virtual;
    procedure InitMenuBar; virtual;
    procedure InitStatusLine; virtual;
    procedure HandleEvent(var Event: TEvent); virtual;
    procedure OpenMaster(T: TDmxTemplate; D: TDmxData; const title, hdr: string);
    procedure OpenWeek;
    procedure ReloadWeekTitle;
    procedure SetWeekHeaders;
    procedure ShowWeek;             { refresh grid after Db.LoadWeek }
    procedure StepWeek(delta: Integer);
    procedure StepThisWeek;
    procedure WeekSummary;
    procedure OpenInvoices;
    procedure ViewInvoice;
    procedure SaveAll;
  end;

var TheApp: TTimeApp;   { for status-line / helpers reaching the store }

constructor TTimeApp.Init;
var y, w: Word;
begin
  inherited Init;
  EnableConsoleMouse;
  Db := TTsStore.Create('tsdata');
  GDb := Db;
  Db.LoadAll;
  Db.SeedIfEmpty;
  WeekOfDate(Date, y, w);
  Db.LoadWeek(y, w);
  WeekGrid := nil;
end;

destructor TTimeApp.Done;
begin
  SaveAll;
  Db.Free;
  inherited Done;
end;

procedure TTimeApp.SaveAll;
begin
  Db.SaveMasters;
  Db.SaveInvoices;
  if Db.Week.Count >= 0 then Db.SaveWeek;
end;

procedure TTimeApp.OpenMaster(T: TDmxTemplate; D: TDmxData; const title, hdr: string);
var R: TRect; W: PDmxBrowseWindow;
begin
  R.Assign(2, 2, 2 + Length(hdr) + 3, 18);
  W := New(PDmxBrowseWindow, Init(R, title, 0, T, D, hdr));
  DeskTop^.Insert(W);
end;

procedure TTimeApp.ReloadWeekTitle;
begin
  if (WeekGrid = nil) or (WeekGrid^.Owner = nil) then Exit;
  DisposeStr(PWindow(WeekGrid^.Owner)^.Title);
  PWindow(WeekGrid^.Owner)^.Title := NewStr('Week ' + WeekRangeText(Db.CurY, Db.CurW));
  if PWindow(WeekGrid^.Owner)^.Frame <> nil then
    PWindow(WeekGrid^.Owner)^.Frame^.DrawView;
end;

procedure TTimeApp.SetWeekHeaders;
var i: Integer; mon: TDateTime;
begin
  if WeekGrid = nil then Exit;
  mon := MondayOf(Db.CurY, Db.CurW);
  for i := 0 to 6 do WeekGrid^.ValHeads[i] := FormatDateTime('ddd d', mon + i);
end;

procedure TTimeApp.OpenWeek;
var
  R: TRect; W: PWindow; g: PDmxGroupGrid;
  keys: array[0..2] of Integer; vals: array[0..6] of Integer; i: Integer;
begin
  DeskTop^.GetExtent(R); Inc(R.A.Y);        { full-width window under the menu }
  W := New(PWindow, Init(R, 'Week', 0));
  W^.Options := W^.Options or ofTileable;
  W^.GetClipRect(R); R.Grow(-1, -1);
  keys[0] := wClient; keys[1] := wProject; keys[2] := wActivity;
  for i := 0 to 6 do vals[i] := wMon + i;
  g := New(PDmxGroupGrid, Init(R, Db.WT, Db.Week, keys, vals));
  g^.LabelHead := 'Client / Project / Activity';
  g^.LabelWidth := 30;
  g^.ColWidth := 8;
  g^.OnLabel := @WeekLabel;
  WeekGrid := g;
  SetWeekHeaders;
  g^.Rebuild;
  W^.Insert(g);
  DeskTop^.Insert(W);
  ReloadWeekTitle;
end;

procedure TTimeApp.ShowWeek;
begin
  if WeekGrid = nil then Exit;
  SetWeekHeaders;
  WeekGrid^.Rebuild;
  WeekGrid^.CurVis := 0; WeekGrid^.Top := 0;
  WeekGrid^.DrawView;
  ReloadWeekTitle;
end;

procedure TTimeApp.StepWeek(delta: Integer);
var mon: TDateTime; y, w: Word;
begin
  Db.SaveWeek;                          { persist the week we're leaving }
  mon := MondayOf(Db.CurY, Db.CurW) + delta * 7;
  WeekOfDate(mon, y, w);
  Db.LoadWeek(y, w);
  ShowWeek;
end;

procedure TTimeApp.StepThisWeek;
var y, w: Word;
begin
  Db.SaveWeek;
  WeekOfDate(Date, y, w);
  Db.LoadWeek(y, w);
  ShowWeek;
end;

procedure TTimeApp.WeekSummary;
var ci, i, d: Integer; cc: string; minutes, money, rate: Double; s: string;
begin
  s := 'Week ' + WeekRangeText(Db.CurY, Db.CurW) + #13#13;
  for ci := 0 to Db.Clients.Count - 1 do
  begin
    cc := Db.GetS(Db.CT, Db.Clients, ci, cCode);
    rate := Db.GetN(Db.CT, Db.Clients, ci, cRate);
    minutes := 0;
    for i := 0 to Db.Week.Count - 1 do
      if SameText(Db.GetS(Db.WT, Db.Week, i, wClient), cc) then
        for d := wMon to wSun do
          minutes := minutes + Db.GetN(Db.WT, Db.Week, i, d);
    if minutes > 0 then
    begin
      money := (minutes / 60) * rate;
      s := s + Format('%-8s %8s  = %12.2f', [cc, FormatDuration(Round(minutes)), money]) + #13;
    end;
  end;
  MessageBox(s, nil, mfInformation or mfOKButton);
end;

procedure TTimeApp.OpenInvoices;
var R: TRect; W: PDmxBrowseWindow; hdr: string;
begin
  hdr := Db.IT.ColumnHeader(['Number', 'Client', 'Year', 'Mth', 'Hours', 'Amount']);
  R.Assign(4, 3, 4 + Length(hdr) + 3, 18);
  W := New(PDmxBrowseWindow, Init(R, 'Invoices  (Ctrl+V = view/export)', 0,
    Db.IT, Db.Invoices, hdr));
  DeskTop^.Insert(W);
end;

procedure TTimeApp.ViewInvoice;
var
  fw: PWindow; brw: PDmxBrowse; rec: Integer;
  path: string; sl: Classes.TStringList; R: TRect; D: PDialog; tv: PTextView;
begin
  { act only when an Invoices browse window is focused }
  if DeskTop = nil then Exit;
  fw := PWindow(DeskTop^.Current);
  if fw = nil then Exit;
  brw := PDmxBrowse(fw^.Current);
  if (brw = nil) or (brw^.Data <> Db.Invoices) then Exit;
  rec := brw^.CurRec;
  if (rec < 0) or (rec >= Db.Invoices.Count) then Exit;

  path := Db.DataDir + 'invoices' + PathDelim +
    Db.GetS(Db.IT, Db.Invoices, rec, iNumber) + '.csv';
  Db.ExportInvoiceCsv(rec, path);

  sl := Classes.TStringList.Create;
  sl.LoadFromFile(path);
  R.Assign(0, 0, 46, 12);
  D := New(PDialog, Init(R, 'Invoice ' + Db.GetS(Db.IT, Db.Invoices, rec, iNumber)));
  D^.Options := D^.Options or ofCentered;
  R.Assign(2, 2, 44, 8);
  tv := New(PTextView, Init(R, sl));
  D^.Insert(tv);
  R.Assign(17, 9, 29, 11);
  D^.Insert(New(PButton, Init(R, 'O~K~', cmOK, bfDefault)));
  DeskTop^.ExecView(D);
  Dispose(D, Done);
  sl.Free;
  MessageBox('Exported CSV to:'#13 + path, nil, mfInformation or mfOKButton);
end;

procedure TTimeApp.InitMenuBar;
var R: TRect;
begin
  GetExtent(R); R.B.Y := R.A.Y + 1;
  MenuBar := New(PMenuBar, Init(R, NewMenu(
    NewSubMenu('~F~ile', hcNoContext, NewMenu(
      NewItem('~S~ave all', 'Ctrl+S', kbCtrlS, cmSaveAll, hcNoContext,
      NewLine(
      NewItem('e~X~it', 'Alt+X', kbAltX, cmQuit, hcNoContext,
      nil)))),
    NewSubMenu('~W~eek', hcNoContext, NewMenu(
      NewItem('~W~eek sheet', 'F5', kbF5, cmWeek, hcNoContext,
      NewItem('~P~revious week', 'Ctrl+PgUp', kbCtrlPgUp, cmPrevWeek, hcNoContext,
      NewItem('~N~ext week', 'Ctrl+PgDn', kbCtrlPgDn, cmNextWeek, hcNoContext,
      NewItem('~T~his week', '', kbNoKey, cmThisWeek, hcNoContext,
      NewLine(
      NewItem('E~x~pand all', '', kbNoKey, cmExpandAll, hcNoContext,
      NewItem('~C~ollapse all', '', kbNoKey, cmCollapse, hcNoContext,
      NewItem('Week s~u~mmary', 'Ctrl+W', kbCtrlW, cmWeekSum, hcNoContext,
      nil))))))))),
    NewSubMenu('~M~anage', hcNoContext, NewMenu(
      NewItem('~C~lients', 'F2', kbF2, cmClients, hcNoContext,
      NewItem('~P~rojects', 'F3', kbF3, cmProjects, hcNoContext,
      NewItem('~A~ctivities', 'F4', kbF4, cmActivities, hcNoContext,
      nil)))),
    NewSubMenu('~R~eport', hcNoContext, NewMenu(
      NewItem('~M~onthly report', 'F9', kbF9, cmReport, hcNoContext,
      NewItem('~I~nvoices', '', kbNoKey, cmInvoices, hcNoContext,
      NewItem('~V~iew invoice', 'Ctrl+V', kbCtrlV, cmInvView, hcNoContext,
      nil)))),
    NewSubMenu('~W~indow', hcNoContext, NewMenu(
      NewItem('~N~ext', 'F6', kbF6, cmNext, hcNoContext,
      NewItem('~C~lose', 'Alt+F3', kbAltF3, cmClose, hcNoContext,
      nil))),
    nil))))))));
end;

procedure TTimeApp.InitStatusLine;
var R: TRect;
begin
  GetExtent(R); R.A.Y := R.B.Y - 1;
  StatusLine := New(PStatusLine, Init(R,
    NewStatusDef(0, $FFFF,
      NewStatusKey('~F5~ Week', kbF5, cmWeek,
      NewStatusKey('~Ctrl+PgUp/Dn~ Week', kbNoKey, 0,
      NewStatusKey('~F9~ Report', kbF9, cmReport,
      NewStatusKey('~F10~ Menu', kbNoKey, 0,
      NewStatusKey('~Alt+X~ Exit', kbAltX, cmQuit,
      nil))))), nil)));
end;

procedure TTimeApp.HandleEvent(var Event: TEvent);
begin
  inherited HandleEvent(Event);
  if Event.What = evCommand then
  begin
    case Event.Command of
      cmClients:    OpenMaster(Db.CT, Db.Clients, 'Clients',
                      Db.CT.ColumnHeader(['Code', 'Name', 'Rate/h']));
      cmProjects:   OpenMaster(Db.PT, Db.Projects, 'Projects',
                      Db.PT.ColumnHeader(['Client', 'Code', 'Name']));
      cmActivities: OpenMaster(Db.AT, Db.Activities, 'Activities',
                      Db.AT.ColumnHeader(['Code', 'Name']));
      cmWeek:       OpenWeek;
      cmPrevWeek:   StepWeek(-1);
      cmNextWeek:   StepWeek(1);
      cmThisWeek:   StepThisWeek;
      cmExpandAll:  if WeekGrid <> nil then WeekGrid^.ExpandAll;
      cmCollapse:   if WeekGrid <> nil then WeekGrid^.CollapseAll;
      cmWeekSum:    WeekSummary;
      cmSaveAll:    begin SaveAll; MessageBox('Saved.', nil, mfInformation or mfOKButton); end;
      cmInvoices:   OpenInvoices;
      cmInvView:    ViewInvoice;
      cmReport:     DeskTop^.Insert(New(PReportWin, Init(Db, YearOf(Date), MonthOf(Date))));
    else
      Exit;
    end;
    ClearEvent(Event);
  end;
end;

begin
  TheApp.Init;
  TheApp.Run;
  TheApp.Done;
end.
