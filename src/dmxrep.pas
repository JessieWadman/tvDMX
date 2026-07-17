unit DmxRep;
{ tvDMX-FP: a plain-text / CSV report writer over a TDmxData record store.

  The modern, DOS-free descendant of tvDMX's TVDMXREP: it reuses the picture
  template as the report's column layout instead of any printer hardware. Two
  output shapes:

    * a tabular text report - the same columns you see in the browse grid, with
      a label header, a rule, optional line numbers, and page breaks;
    * a CSV/TSV export - one field per column, values un-formatted, quoted only
      when needed.

  Output goes to a file, or to any TStream, or (via ReportToStrings) to a
  TStrings you own. Page-start / page-end callbacks let a caller stamp titles
  and page numbers without the unit knowing anything about paper. }

{$mode objfpc}{$H-}

interface

uses
  SysUtils, Classes, DmxTempl, DmxData;

type
  TDmxReport = class;

  { fired at the top/bottom of each page; return text to emit (may be empty) }
  TReportPageEvent = function(Sender: TDmxReport; PageNo: Integer): string of object;

  TDmxReport = class
  private
    FTmpl: TDmxTemplate;
    FData: TDmxData;
    FLineNumbers: Boolean;
    FPageSize: Integer;         { data rows per page; 0 = no pagination }
    FShowHeader: Boolean;
    FHeaderText: string;        { if set, used verbatim as the caption row }
    FOnPageStart: TReportPageEvent;
    FOnPageEnd: TReportPageEvent;
    function HeaderLine: string;
    function RuleLine: string;
    function NumPrefix(recNo: Integer): string;
    function NumPad: string;
  public
    constructor Create(ATmpl: TDmxTemplate; AData: TDmxData);
    { tabular text report }
    procedure ToStream(S: TStream);
    procedure ToStrings(L: TStrings);
    procedure ToFile(const FileName: string);
    { CSV/TSV export (Sep = ',' or #9) }
    procedure CsvToStream(S: TStream; Sep: Char = ',');
    procedure CsvToFile(const FileName: string; Sep: Char = ',');

    property LineNumbers: Boolean read FLineNumbers write FLineNumbers;
    property PageSize: Integer read FPageSize write FPageSize;
    property ShowHeader: Boolean read FShowHeader write FShowHeader;
    { a caller-supplied caption row (e.g. the same one used by the browse grid);
      when empty, captions fall back to each field's ~name~ or Fn }
    property HeaderText: string read FHeaderText write FHeaderText;
    property OnPageStart: TReportPageEvent read FOnPageStart write FOnPageStart;
    property OnPageEnd: TReportPageEvent read FOnPageEnd write FOnPageEnd;
  end;

{ one-call helpers }
procedure ReportToFile(Tmpl: TDmxTemplate; Data: TDmxData; const FileName: string;
  LineNumbers: Boolean = False);
procedure ReportToCsv(Tmpl: TDmxTemplate; Data: TDmxData; const FileName: string;
  Sep: Char = ',');

{ CSV import: read a CSV file into a record store (the inverse of CsvToFile).
  Each line becomes one appended record, its comma-separated, optionally
  double-quoted fields StoreText'd into the template's fields in order. The
  store is cleared first. HasHeader skips the first line. Missing files are a
  no-op (the store is simply emptied). }
procedure CsvFromFile(Tmpl: TDmxTemplate; Data: TDmxData; const FileName: string;
  HasHeader: Boolean = True; Sep: Char = ',');

implementation

const
  EOL = #13#10;

constructor TDmxReport.Create(ATmpl: TDmxTemplate; AData: TDmxData);
begin
  inherited Create;
  FTmpl := ATmpl;
  FData := AData;
  FLineNumbers := False;
  FPageSize := 0;
  FShowHeader := True;
end;

function TDmxReport.NumPad: string;
begin
  if FLineNumbers then Result := '     ' else Result := '';   { 5-col gutter }
end;

function TDmxReport.NumPrefix(recNo: Integer): string;
begin
  if not FLineNumbers then Exit('');
  Result := IntToStr(recNo);
  while Length(Result) < 4 do Result := ' ' + Result;
  Result := Result + ' ';
end;

function TDmxReport.HeaderLine: string;
var
  i, k, col: Integer;
  f: TDmxField;
  cap, buf: string;
begin
  { lay each field's caption into a blank line at that field's display column }
  if FHeaderText <> '' then Exit(TrimRight(NumPad + FHeaderText));
  buf := StringOfChar(' ', FTmpl.DisplayWidth);
  for i := 0 to FTmpl.FieldCount - 1 do
  begin
    f := FTmpl.Field(i);
    col := f.DispX;
    cap := TrimRight(f.Name);
    if cap = '' then cap := 'F' + IntToStr(i);
    if Length(cap) > f.Width then cap := Copy(cap, 1, f.Width);
    for k := 1 to Length(cap) do
      if col + k <= Length(buf) then buf[col + k] := cap[k];
  end;
  Result := TrimRight(NumPad + buf);
end;

function TDmxReport.RuleLine: string;
var n, i: Integer;
begin
  n := FTmpl.DisplayWidth + Length(NumPad);
  SetLength(Result, n);
  for i := 1 to n do Result[i] := '-';
end;

procedure TDmxReport.ToStrings(L: TStrings);
var
  i, pageNo, rowOnPage: Integer;

  procedure StartPage;
  var s: string;
  begin
    Inc(pageNo);
    rowOnPage := 0;
    if Assigned(FOnPageStart) then
    begin
      s := FOnPageStart(Self, pageNo);
      if s <> '' then L.Add(s);
    end;
    if FShowHeader then
    begin
      L.Add(HeaderLine);
      L.Add(RuleLine);
    end;
  end;

  procedure EndPage;
  var s: string;
  begin
    if Assigned(FOnPageEnd) then
    begin
      s := FOnPageEnd(Self, pageNo);
      if s <> '' then L.Add(s);
    end;
  end;

begin
  pageNo := 0;
  rowOnPage := 0;
  StartPage;
  for i := 0 to FData.Count - 1 do
  begin
    if (FPageSize > 0) and (rowOnPage >= FPageSize) then
    begin
      EndPage;
      StartPage;
    end;
    L.Add(NumPrefix(i + 1) + TrimRight(FTmpl.Render(FData.Rec(i)^, FData.RecSize)));
    Inc(rowOnPage);
  end;
  EndPage;
end;

procedure TDmxReport.ToStream(S: TStream);
var L: TStringList; i: Integer; line: string;
begin
  L := TStringList.Create;
  try
    ToStrings(L);
    for i := 0 to L.Count - 1 do
    begin
      line := L[i] + EOL;
      S.WriteBuffer(line[1], Length(line));
    end;
  finally
    L.Free;
  end;
end;

procedure TDmxReport.ToFile(const FileName: string);
var fs: TFileStream;
begin
  fs := TFileStream.Create(FileName, fmCreate);
  try ToStream(fs); finally fs.Free; end;
end;

{ ---- CSV ---- }

function CsvQuote(const s: string; Sep: Char): string;
var needQuote: Boolean;
begin
  Result := s;
  needQuote := (Pos(Sep, s) > 0) or (Pos('"', s) > 0) or
               (Pos(#13, s) > 0) or (Pos(#10, s) > 0);
  if Pos('"', Result) > 0 then Result := StringReplace(Result, '"', '""', [rfReplaceAll]);
  if needQuote then Result := '"' + Result + '"';
end;

procedure TDmxReport.CsvToStream(S: TStream; Sep: Char = ',');
var
  i, j: Integer;
  line, cell: string;

  procedure Emit(const t: string);
  var u: string;
  begin u := t + EOL; S.WriteBuffer(u[1], Length(u)); end;

begin
  { header row of captions }
  if FShowHeader then
  begin
    line := '';
    for j := 0 to FTmpl.FieldCount - 1 do
    begin
      cell := TrimRight(FTmpl.Field(j).Name);
      if cell = '' then cell := 'F' + IntToStr(j);
      if j > 0 then line := line + Sep;
      line := line + CsvQuote(cell, Sep);
    end;
    Emit(line);
  end;
  for i := 0 to FData.Count - 1 do
  begin
    line := '';
    for j := 0 to FTmpl.FieldCount - 1 do
    begin
      cell := TrimRight(FTmpl.EditText(j, FData.Rec(i)^, FData.RecSize));
      if j > 0 then line := line + Sep;
      line := line + CsvQuote(cell, Sep);
    end;
    Emit(line);
  end;
end;

procedure TDmxReport.CsvToFile(const FileName: string; Sep: Char = ',');
var fs: TFileStream;
begin
  fs := TFileStream.Create(FileName, fmCreate);
  try CsvToStream(fs, Sep); finally fs.Free; end;
end;

{ ---- one-call helpers ---- }

procedure ReportToFile(Tmpl: TDmxTemplate; Data: TDmxData; const FileName: string;
  LineNumbers: Boolean = False);
var r: TDmxReport;
begin
  r := TDmxReport.Create(Tmpl, Data);
  try r.LineNumbers := LineNumbers; r.ToFile(FileName); finally r.Free; end;
end;

procedure ReportToCsv(Tmpl: TDmxTemplate; Data: TDmxData; const FileName: string;
  Sep: Char = ',');
var r: TDmxReport;
begin
  r := TDmxReport.Create(Tmpl, Data);
  try r.CsvToFile(FileName, Sep); finally r.Free; end;
end;

{ Split one CSV line into fields, honouring "" quoting. }
procedure CsvSplitLine(const line: string; Sep: Char; fields: TStrings);
var i, n: Integer; cur: string; q: Boolean;
begin
  fields.Clear; cur := ''; q := False; i := 1; n := Length(line);
  while i <= n do
  begin
    if q then
    begin
      if line[i] = '"' then
      begin
        if (i < n) and (line[i + 1] = '"') then begin cur := cur + '"'; Inc(i); end
        else q := False;
      end
      else cur := cur + line[i];
    end
    else if line[i] = '"' then q := True
    else if line[i] = Sep then begin fields.Add(cur); cur := ''; end
    else cur := cur + line[i];
    Inc(i);
  end;
  fields.Add(cur);
end;

procedure CsvFromFile(Tmpl: TDmxTemplate; Data: TDmxData; const FileName: string;
  HasHeader: Boolean = True; Sep: Char = ',');
var sl, f: TStringList; li, fi, rec, first: Integer;
begin
  Data.Clear;
  if not FileExists(FileName) then Exit;
  sl := TStringList.Create; f := TStringList.Create;
  try
    sl.LoadFromFile(FileName);
    if HasHeader then first := 1 else first := 0;
    for li := first to sl.Count - 1 do
    begin
      if Trim(sl[li]) = '' then Continue;
      CsvSplitLine(sl[li], Sep, f);
      rec := Data.Append;
      for fi := 0 to Tmpl.FieldCount - 1 do
        if fi < f.Count then
          Tmpl.StoreText(fi, Data.Rec(rec)^, Data.RecSize, f[fi]);
    end;
  finally
    f.Free; sl.Free;
  end;
end;

end.
