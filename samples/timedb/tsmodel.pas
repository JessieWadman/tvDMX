unit TsModel;
{ tvDMX-FP timesheet demo - the data model, reimagined tvDMX-native.

  Every dataset is a TDmxData record store described by a picture template, so
  the same records drive the on-screen browse grids, the reports and the CSV
  persistence. Day hours are decimal (2.5 = two and a half hours). Weeks are ISO
  weeks (Monday first); a week that straddles a month is stored once and the
  monthly report counts only the days that fall inside the chosen month. }

{$mode objfpc}{$H-}

interface

uses
  SysUtils, Classes, DateUtils, DmxTempl, DmxData, DmxRep;

const
  { field indexes, per template }
  cCode = 0; cName = 1; cRate = 2;                    { Clients }
  pClient = 0; pCode = 1; pName = 2;                  { Projects }
  aCode = 0; aName = 1;                               { Activities }
  wClient = 0; wProject = 1; wActivity = 2;           { Week rows }
  wMon = 3; wSun = 9; wTotal = 10;                    { Mon..Sun + Total }
  iNumber = 0; iClient = 1; iYear = 2; iMonth = 3; iHours = 4; iAmount = 5;

  ClientTmpl   = ' ssssssss| ssssssssssssssssssssssss|($rr,rrr.zz)';
  ClientHdr    = ' Code     Name                     Rate/h';
  ProjectTmpl  = ' ssssssss| ssssssss| ssssssssssssssssssssssss';
  ProjectHdr   = ' Client   Code     Name';
  ActivityTmpl = ' ssssssss| ssssssssssssssssssssssss';
  ActivityHdr  = ' Code     Name';
  { day + total columns are durations (minutes), shown/typed as 2h30m }
  WeekTmpl     = ' ssssssss| ssssssss| ssssssss|DDDDDD|DDDDDD|DDDDDD|DDDDDD|DDDDDD|DDDDDD|DDDDDD|DDDDDDD';
  WeekHdr      = ' Client   Project  Activity   Mon   Tue   Wed   Thu   Fri   Sat   Sun    Total';
  InvoiceTmpl  = ' ssssssssss| ssssssss|WWWW|BB|RRRR.ZZ|($r,rrr,rrr.zz)';
  InvoiceHdr   = ' Number     Client   Year Mth   Hours  Amount';

type
  TTsStore = class
  public
    Clients, Projects, Activities, Week, Invoices: TDmxData;
    CT, PT, AT, WT, IT: TDmxTemplate;
    DataDir: string;
    CurY, CurW: Word;                { the currently-loaded ISO week }
    constructor Create(const ADataDir: string);
    destructor Destroy; override;

    { --- generic field access over any (template, store) --- }
    function GetS(T: TDmxTemplate; D: TDmxData; rec, fi: Integer): string;
    function GetN(T: TDmxTemplate; D: TDmxData; rec, fi: Integer): Double;
    procedure SetS(T: TDmxTemplate; D: TDmxData; rec, fi: Integer; const v: string);
    procedure SetN(T: TDmxTemplate; D: TDmxData; rec, fi: Integer; v: Double);

    { --- lookups --- }
    function ClientRate(const code: string): Double;
    function ClientName(const code: string): string;
    function ActivityName(const code: string): string;
    function ProjectName(const client, code: string): string;

    { --- persistence --- }
    procedure LoadAll;
    procedure SaveMasters;
    procedure SaveInvoices;
    procedure LoadWeek(y, w: Word);
    procedure SaveWeek;
    procedure RecalcWeekRow(rec: Integer);   { Total := sum(Mon..Sun) }
    function WeekRowOf(const c, p, a: string): Integer;
    procedure EnsureWeekRows;                { scaffold all client/project/activity rows }
    procedure SeedIfEmpty;

    { --- reporting --- }
    procedure MonthlyReport(y, m: Integer; disp, csv: TStrings;
      out grandHours, grandMoney: Double);
    { total hours for a client across a month (for invoicing) }
    function ClientMonthHours(const clientCode: string; y, m: Integer): Double;
    { append an invoice for a client/month; returns its index or -1 if 0 hours }
    function GenerateInvoice(const clientCode: string; y, m: Integer): Integer;
    procedure ExportInvoiceCsv(rec: Integer; const path: string);
  end;

{ ISO-week helpers }
function MondayOf(y, w: Word): TDateTime;
procedure WeekOfDate(const d: TDateTime; out y, w: Word);
function WeekRangeText(y, w: Word): string;
function MonthTag(y, m: Integer): string;

implementation

{ ===================== CSV helpers ===================== }

function CsvEsc(const s: string): string;
begin
  if (Pos(',', s) > 0) or (Pos('"', s) > 0) or (Pos(#10, s) > 0) then
    Result := '"' + StringReplace(s, '"', '""', [rfReplaceAll]) + '"'
  else
    Result := s;
end;

{ Write every record of a store as CSV (header + fields via EditText).
  (Import is handled by the library's DmxRep.CsvFromFile.) }
procedure StoreToCsv(T: TDmxTemplate; D: TDmxData; const header, path: string);
var sl: TStringList; i, fi: Integer; line: string;
begin
  sl := TStringList.Create;
  try
    sl.Add(header);
    for i := 0 to D.Count - 1 do
    begin
      line := '';
      for fi := 0 to T.FieldCount - 1 do
      begin
        if fi > 0 then line := line + ',';
        line := line + CsvEsc(TrimRight(T.EditText(fi, D.Rec(i)^, D.RecSize)));
      end;
      sl.Add(line);
    end;
    ForceDirectories(ExtractFilePath(path));
    sl.SaveToFile(path);
  finally
    sl.Free;
  end;
end;

{ ===================== ISO week ===================== }

function MondayOf(y, w: Word): TDateTime;
begin
  Result := EncodeDateWeek(y, w, 1);
end;

procedure WeekOfDate(const d: TDateTime; out y, w: Word);
var dow: Word;
begin
  DecodeDateWeek(d, y, w, dow);
end;

function WeekRangeText(y, w: Word): string;
var mon: TDateTime;
begin
  mon := MondayOf(y, w);
  Result := Format('W%.2d %d  (%s - %s)',
    [w, y, FormatDateTime('ddd dd mmm', mon), FormatDateTime('ddd dd mmm', mon + 6)]);
end;

function MonthTag(y, m: Integer): string;
begin
  Result := Format('%.4d-%.2d', [y, m]);
end;

{ ===================== TTsStore ===================== }

constructor TTsStore.Create(const ADataDir: string);
var i: Integer;
begin
  inherited Create;
  { use a '.' decimal everywhere (matches tvDMX's default money rendering and
    keeps CSV values from colliding with the field separator) }
  DefaultFormatSettings.DecimalSeparator := '.';
  DefaultFormatSettings.ThousandSeparator := #0;
  DataDir := IncludeTrailingPathDelimiter(ADataDir);
  ForceDirectories(DataDir);
  ForceDirectories(DataDir + 'weeks');

  CT := TDmxTemplate.Create(ClientTmpl);
  PT := TDmxTemplate.Create(ProjectTmpl);
  AT := TDmxTemplate.Create(ActivityTmpl);
  WT := TDmxTemplate.Create(WeekTmpl);
  { the row key and the total are filled by the app, not typed }
  WT.SetReadOnly(wClient, True);
  WT.SetReadOnly(wProject, True);
  WT.SetReadOnly(wActivity, True);
  WT.SetReadOnly(wTotal, True);
  { blank out zero hours so an empty sheet reads cleanly }
  for i := wMon to wTotal do WT.SetShowZeroes(i, False);
  IT := TDmxTemplate.Create(InvoiceTmpl);
  for i := 0 to IT.FieldCount - 1 do IT.SetReadOnly(i, True);  { generated, view-only }

  Clients    := TDmxData.Create(CT.RecordSize);
  Projects   := TDmxData.Create(PT.RecordSize);
  Activities := TDmxData.Create(AT.RecordSize);
  Week       := TDmxData.Create(WT.RecordSize);
  Invoices   := TDmxData.Create(IT.RecordSize);
end;

destructor TTsStore.Destroy;
begin
  Clients.Free; Projects.Free; Activities.Free; Week.Free; Invoices.Free;
  CT.Free; PT.Free; AT.Free; WT.Free; IT.Free;
  inherited Destroy;
end;

function TTsStore.GetS(T: TDmxTemplate; D: TDmxData; rec, fi: Integer): string;
begin
  if (rec < 0) or (rec >= D.Count) then Exit('');
  Result := TrimRight(T.EditText(fi, D.Rec(rec)^, D.RecSize));
end;

function TTsStore.GetN(T: TDmxTemplate; D: TDmxData; rec, fi: Integer): Double;
begin
  if (rec < 0) or (rec >= D.Count) then Exit(0);
  Result := T.GetNumeric(fi, D.Rec(rec)^, D.RecSize);
end;

procedure TTsStore.SetS(T: TDmxTemplate; D: TDmxData; rec, fi: Integer; const v: string);
begin
  if (rec >= 0) and (rec < D.Count) then T.StoreText(fi, D.Rec(rec)^, D.RecSize, v);
end;

procedure TTsStore.SetN(T: TDmxTemplate; D: TDmxData; rec, fi: Integer; v: Double);
var s: string;
begin
  case T.Field(fi).Kind of
    dkReal:     Str(v:0:2, s);                { real: keep decimals }
    dkDuration: s := FormatDuration(Round(v)); { v is minutes -> "2h30m" }
  else
    s := IntToStr(Round(v));                  { byte/word/int: whole number }
  end;
  SetS(T, D, rec, fi, s);
end;

function TTsStore.ClientRate(const code: string): Double;
var i: Integer;
begin
  Result := 0;
  for i := 0 to Clients.Count - 1 do
    if SameText(GetS(CT, Clients, i, cCode), code) then
      Exit(GetN(CT, Clients, i, cRate));
end;

function TTsStore.ClientName(const code: string): string;
var i: Integer;
begin
  Result := code;
  for i := 0 to Clients.Count - 1 do
    if SameText(GetS(CT, Clients, i, cCode), code) then
      Exit(GetS(CT, Clients, i, cName));
end;

function TTsStore.ActivityName(const code: string): string;
var i: Integer;
begin
  Result := code;
  for i := 0 to Activities.Count - 1 do
    if SameText(GetS(AT, Activities, i, aCode), code) then
      Exit(GetS(AT, Activities, i, aName));
end;

function TTsStore.ProjectName(const client, code: string): string;
var i: Integer;
begin
  Result := code;
  for i := 0 to Projects.Count - 1 do
    if SameText(GetS(PT, Projects, i, pClient), client) and
       SameText(GetS(PT, Projects, i, pCode), code) then
      Exit(GetS(PT, Projects, i, pName));
end;

procedure TTsStore.LoadAll;
begin
  CsvFromFile(CT, Clients, DataDir + 'clients.csv');
  CsvFromFile(PT, Projects, DataDir + 'projects.csv');
  CsvFromFile(AT, Activities, DataDir + 'activities.csv');
  CsvFromFile(IT, Invoices, DataDir + 'invoices.csv');
end;

procedure TTsStore.SaveMasters;
begin
  StoreToCsv(CT, Clients, ClientHdr, DataDir + 'clients.csv');
  StoreToCsv(PT, Projects, ProjectHdr, DataDir + 'projects.csv');
  StoreToCsv(AT, Activities, ActivityHdr, DataDir + 'activities.csv');
end;

procedure TTsStore.SaveInvoices;
begin
  StoreToCsv(IT, Invoices, InvoiceHdr, DataDir + 'invoices.csv');
end;

procedure TTsStore.RecalcWeekRow(rec: Integer);
var d: Integer; sum: Double;
begin
  sum := 0;
  for d := wMon to wSun do sum := sum + GetN(WT, Week, rec, d);
  SetN(WT, Week, rec, wTotal, sum);
end;

function TTsStore.WeekRowOf(const c, p, a: string): Integer;
var i: Integer;
begin
  Result := -1;
  for i := 0 to Week.Count - 1 do
    if SameText(GetS(WT, Week, i, wClient), c) and
       SameText(GetS(WT, Week, i, wProject), p) and
       SameText(GetS(WT, Week, i, wActivity), a) then Exit(i);
end;

{ Ensure the grid shows a row for every client/project/activity combination, so
  the week is a ready-to-fill scaffold; saved hours are merged in, empty
  scaffold rows are dropped on save. }
procedure TTsStore.EnsureWeekRows;
var ci, pj, ai, r: Integer; cc, pc, ac: string;
begin
  for ci := 0 to Clients.Count - 1 do
  begin
    cc := GetS(CT, Clients, ci, cCode);
    for pj := 0 to Projects.Count - 1 do
    begin
      if not SameText(GetS(PT, Projects, pj, pClient), cc) then Continue;
      pc := GetS(PT, Projects, pj, pCode);
      for ai := 0 to Activities.Count - 1 do
      begin
        ac := GetS(AT, Activities, ai, aCode);
        if WeekRowOf(cc, pc, ac) < 0 then
        begin
          r := Week.Append;
          SetS(WT, Week, r, wClient, cc);
          SetS(WT, Week, r, wProject, pc);
          SetS(WT, Week, r, wActivity, ac);
          RecalcWeekRow(r);
        end;
      end;
    end;
  end;
end;

procedure TTsStore.LoadWeek(y, w: Word);
var i: Integer;
begin
  CurY := y; CurW := w;
  CsvFromFile(WT, Week, DataDir + 'weeks' + PathDelim + Format('%.4d-W%.2d.csv', [y, w]));
  for i := 0 to Week.Count - 1 do RecalcWeekRow(i);
  EnsureWeekRows;
end;

procedure TTsStore.SaveWeek;
var sl: TStringList; i, fi: Integer; line, path: string;
begin
  sl := TStringList.Create;
  try
    sl.Add(WeekHdr);
    for i := 0 to Week.Count - 1 do
    begin
      RecalcWeekRow(i);                                 { refresh Total from days }
      if GetN(WT, Week, i, wTotal) = 0 then Continue;   { drop empty scaffold rows }
      line := '';
      for fi := 0 to WT.FieldCount - 1 do
      begin
        if fi > 0 then line := line + ',';
        line := line + CsvEsc(TrimRight(WT.EditText(fi, Week.Rec(i)^, Week.RecSize)));
      end;
      sl.Add(line);
    end;
    path := DataDir + 'weeks' + PathDelim + Format('%.4d-W%.2d.csv', [CurY, CurW]);
    ForceDirectories(ExtractFilePath(path));
    sl.SaveToFile(path);
  finally
    sl.Free;
  end;
end;

procedure TTsStore.SeedIfEmpty;
var rec: Integer;
begin
  if (Clients.Count = 0) and (Projects.Count = 0) and (Activities.Count = 0) then
  begin
    rec := Clients.Append; SetS(CT, Clients, rec, cCode, 'ACME');
      SetS(CT, Clients, rec, cName, 'Acme Corporation'); SetN(CT, Clients, rec, cRate, 950);
    rec := Clients.Append; SetS(CT, Clients, rec, cCode, 'GLOBEX');
      SetS(CT, Clients, rec, cName, 'Globex Inc.'); SetN(CT, Clients, rec, cRate, 1200);

    rec := Projects.Append; SetS(PT, Projects, rec, pClient, 'ACME');
      SetS(PT, Projects, rec, pCode, 'WEB'); SetS(PT, Projects, rec, pName, 'Website revamp');
    rec := Projects.Append; SetS(PT, Projects, rec, pClient, 'ACME');
      SetS(PT, Projects, rec, pCode, 'SUP'); SetS(PT, Projects, rec, pName, 'Support & maintenance');
    rec := Projects.Append; SetS(PT, Projects, rec, pClient, 'GLOBEX');
      SetS(PT, Projects, rec, pCode, 'MIG'); SetS(PT, Projects, rec, pName, 'Cloud migration');

    rec := Activities.Append; SetS(AT, Activities, rec, aCode, 'DEV');
      SetS(AT, Activities, rec, aName, 'Development');
    rec := Activities.Append; SetS(AT, Activities, rec, aCode, 'MTG');
      SetS(AT, Activities, rec, aName, 'Meetings');
    rec := Activities.Append; SetS(AT, Activities, rec, aCode, 'ADM');
      SetS(AT, Activities, rec, aName, 'Admin');
    SaveMasters;
  end;
end;

{ ---- reporting ---- }

function TTsStore.ClientMonthHours(const clientCode: string; y, m: Integer): Double;
var
  firstDay, lastDay, dt: TDateTime;
  iy, iw, dow: Word;
  curKey: string; loadedKey: string;
  tmp: TDmxData;
  i, dayIdx: Integer;
begin
  Result := 0;
  firstDay := EncodeDate(y, m, 1);
  lastDay := EndOfTheMonth(firstDay);
  tmp := TDmxData.Create(WT.RecordSize);
  try
    loadedKey := '';
    dt := firstDay;
    while dt <= lastDay do
    begin
      DecodeDateWeek(dt, iy, iw, dow);
      curKey := Format('%.4d-W%.2d', [iy, iw]);
      if curKey <> loadedKey then
      begin
        CsvFromFile(WT, tmp, DataDir + 'weeks' + PathDelim + curKey + '.csv');
        loadedKey := curKey;
      end;
      dayIdx := wMon + (dow - 1);
      for i := 0 to tmp.Count - 1 do
        if SameText(GetS(WT, tmp, i, wClient), clientCode) then
          Result := Result + GetN(WT, tmp, i, dayIdx);   { minutes }
      dt := dt + 1;
    end;
    Result := Result / 60.0;   { minutes -> hours }
  finally
    tmp.Free;
  end;
end;

procedure TTsStore.MonthlyReport(y, m: Integer; disp, csv: TStrings;
  out grandHours, grandMoney: Double);
var
  firstDay, lastDay, dt: TDateTime;
  iy, iw, dow: Word;
  loadedKey, curKey, cCodeS, pCodeS, aCodeS: string;
  tmp: TDmxData;
  i, dayIdx, ci, pi, ai: Integer;
  { aggregation: parallel arrays keyed by client/project/activity }
  keyC, keyP, keyA: array of string;
  hrs: array of Double;
  k, idx: Integer;
  cTotal, cMoney, rate: Double;
  clientHours, grandMinutes: Double;

  function KeyIndex(const c, p, a: string): Integer;
  var j: Integer;
  begin
    for j := 0 to High(keyC) do
      if SameText(keyC[j], c) and SameText(keyP[j], p) and SameText(keyA[j], a) then
        Exit(j);
    j := Length(keyC);
    SetLength(keyC, j + 1); SetLength(keyP, j + 1);
    SetLength(keyA, j + 1); SetLength(hrs, j + 1);
    keyC[j] := c; keyP[j] := p; keyA[j] := a; hrs[j] := 0;
    Result := j;
  end;

begin
  grandHours := 0; grandMoney := 0;
  firstDay := EncodeDate(y, m, 1);
  lastDay := EndOfTheMonth(firstDay);
  tmp := TDmxData.Create(WT.RecordSize);
  try
    loadedKey := '';
    dt := firstDay;
    while dt <= lastDay do
    begin
      DecodeDateWeek(dt, iy, iw, dow);
      curKey := Format('%.4d-W%.2d', [iy, iw]);
      if curKey <> loadedKey then
      begin
        CsvFromFile(WT, tmp, DataDir + 'weeks' + PathDelim + curKey + '.csv');
        loadedKey := curKey;
      end;
      dayIdx := wMon + (dow - 1);
      for i := 0 to tmp.Count - 1 do
      begin
        if GetN(WT, tmp, i, dayIdx) = 0 then Continue;
        idx := KeyIndex(GetS(WT, tmp, i, wClient), GetS(WT, tmp, i, wProject),
                        GetS(WT, tmp, i, wActivity));
        hrs[idx] := hrs[idx] + GetN(WT, tmp, i, dayIdx);
      end;
      dt := dt + 1;
    end;
  finally
    tmp.Free;
  end;

  { hrs[] holds minutes; display as durations, bill as hours (minutes/60) }
  csv.Add('Client,ClientName,Project,Activity,Hours,Rate,Amount');
  disp.Add(Format('Monthly report  -  %s', [MonthTag(y, m)]));
  disp.Add(StringOfChar('=', 58));

  grandMinutes := 0;
  for ci := 0 to Clients.Count - 1 do
  begin
    cCodeS := GetS(CT, Clients, ci, cCode);
    rate := GetN(CT, Clients, ci, cRate);
    cTotal := 0;                 { client minutes }
    clientHours := 0;
    for k := 0 to High(keyC) do if SameText(keyC[k], cCodeS) then clientHours := clientHours + hrs[k];
    if clientHours = 0 then Continue;

    disp.Add('');
    disp.Add(Format('%s  (%s)  @ %.2f/h', [GetS(CT, Clients, ci, cName), cCodeS, rate]));
    for pi := 0 to Projects.Count - 1 do
    begin
      if not SameText(GetS(PT, Projects, pi, pClient), cCodeS) then Continue;
      pCodeS := GetS(PT, Projects, pi, pCode);
      clientHours := 0;          { project minutes }
      for k := 0 to High(keyC) do
        if SameText(keyC[k], cCodeS) and SameText(keyP[k], pCodeS) then clientHours := clientHours + hrs[k];
      if clientHours = 0 then Continue;
      disp.Add(Format('  %-8s %s', [pCodeS, GetS(PT, Projects, pi, pName)]));
      for ai := 0 to Activities.Count - 1 do
      begin
        aCodeS := GetS(AT, Activities, ai, aCode);
        for k := 0 to High(keyC) do
          if SameText(keyC[k], cCodeS) and SameText(keyP[k], pCodeS) and SameText(keyA[k], aCodeS)
             and (hrs[k] > 0) then
          begin
            disp.Add(Format('      %-10s %8s', [aCodeS, FormatDuration(Round(hrs[k]))]));
            csv.Add(Format('%s,%s,%s,%s,%.2f,%.2f,%.2f',
              [cCodeS, CsvEsc(GetS(CT, Clients, ci, cName)), pCodeS, aCodeS,
               hrs[k] / 60, rate, hrs[k] / 60 * rate]));
            cTotal := cTotal + hrs[k];
          end;
      end;
      disp.Add(Format('    Project total %20s', [FormatDuration(Round(clientHours))]));
    end;
    cMoney := (cTotal / 60) * rate;
    disp.Add(Format('  CLIENT TOTAL %10s   = %12.2f', [FormatDuration(Round(cTotal)), cMoney]));
    grandMinutes := grandMinutes + cTotal;
    grandMoney := grandMoney + cMoney;
  end;

  grandHours := grandMinutes / 60;
  if grandMinutes = 0 then disp.Add('  (no time recorded this month)');
  disp.Add('');
  disp.Add(StringOfChar('=', 58));
  disp.Add(Format('GRAND TOTAL %11s   = %12.2f', [FormatDuration(Round(grandMinutes)), grandMoney]));
end;

function TTsStore.GenerateInvoice(const clientCode: string; y, m: Integer): Integer;
var hours, rate: Double; rec, seq: Integer; num: string;
begin
  Result := -1;
  hours := ClientMonthHours(clientCode, y, m);
  if hours <= 0 then Exit;
  rate := ClientRate(clientCode);
  seq := Invoices.Count + 1;
  num := Format('INV%.4d', [seq]);
  rec := Invoices.Append;
  SetS(IT, Invoices, rec, iNumber, num);
  SetS(IT, Invoices, rec, iClient, clientCode);
  SetN(IT, Invoices, rec, iYear, y);
  SetN(IT, Invoices, rec, iMonth, m);
  SetN(IT, Invoices, rec, iHours, hours);
  SetN(IT, Invoices, rec, iAmount, hours * rate);
  SaveInvoices;
  Result := rec;
end;

procedure TTsStore.ExportInvoiceCsv(rec: Integer; const path: string);
var sl: TStringList; cc: string; y, m: Integer;
begin
  if (rec < 0) or (rec >= Invoices.Count) then Exit;
  cc := GetS(IT, Invoices, rec, iClient);
  y := Round(GetN(IT, Invoices, rec, iYear));
  m := Round(GetN(IT, Invoices, rec, iMonth));
  sl := TStringList.Create;
  try
    sl.Add('Invoice,' + GetS(IT, Invoices, rec, iNumber));
    sl.Add('Client,' + cc + ',' + CsvEsc(ClientName(cc)));
    sl.Add('Period,' + MonthTag(y, m));
    sl.Add('Rate,' + Format('%.2f', [ClientRate(cc)]));
    sl.Add('Hours,' + Format('%.2f', [GetN(IT, Invoices, rec, iHours)]));
    sl.Add('Amount,' + Format('%.2f', [GetN(IT, Invoices, rec, iAmount)]));
    ForceDirectories(ExtractFilePath(path));
    sl.SaveToFile(path);
  finally
    sl.Free;
  end;
end;

end.
