program testrep;
{ tvDMX-FP: exercise the text/CSV report writer over a small record store. }

{$mode objfpc}{$H-}

uses DmxTempl, DmxData, DmxRep, Classes, SysUtils;

var
  T: TDmxTemplate;
  D: TDmxData;
  rec: PByte;

procedure PutStr(r: PByte; off: Integer; const s: string);
begin r[off] := Length(s); if s <> '' then Move(s[1], r[off + 1], Length(s)); end;

procedure Seed(const nm: string; qty: Integer; price: Double);
var i: Integer;
begin
  i := D.Append; rec := D.Rec(i);
  PutStr(rec, T.Field(0).Offset, nm);
  T.StoreText(1, rec^, D.RecSize, IntToStr(qty));
  T.StoreText(2, rec^, D.RecSize, FloatToStr(price));
end;

procedure Dump(const fn: string);
var L: TStringList; i: Integer;
begin
  L := TStringList.Create; L.LoadFromFile(fn);
  for i := 0 to L.Count - 1 do WriteLn('  | ', L[i]);
  L.Free;
end;

begin
  T := TDmxTemplate.Create(' ~Item~sssssssssss| ~Qty~WWWWW|~Price~($rr,rrr.zz)');
  D := TDmxData.Create(T.RecordSize);
  Seed('Widget', 12, 3.50);
  Seed('Gadget', 4, 19.99);
  Seed('Sprocket', 144, 0.75);

  WriteLn('=== text report (with line numbers) ===');
  ReportToFile(T, D, 'report.txt', True);
  Dump('report.txt');

  WriteLn('=== CSV export ===');
  ReportToCsv(T, D, 'report.csv');
  Dump('report.csv');

  D.Free; T.Free;
end.
