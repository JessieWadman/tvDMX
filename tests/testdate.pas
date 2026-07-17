program testdate;
{ tvDMX-FP: verify validated date/time sub-fields (SetDateFields/SetTimeFields):
  per-part range clamping on store and live keystroke rejection past the max. }

{$mode objfpc}{$H-}

uses DmxTempl, SysUtils;

var
  T: TDmxTemplate;
  rec: array[0..63] of Byte;

procedure ShowStore(fi: Integer; const name, val: string);
begin
  T.StoreText(fi, rec, SizeOf(rec), val);
  WriteLn('  store ', name, ' := "', val, '" -> "', TrimRight(T.EditText(fi, rec, SizeOf(rec))), '"');
end;

procedure ShowAccept(fi: Integer; const name, buf: string; c: Char);
begin
  WriteLn('  type "', c, '" after "', buf, '" in ', name, ' -> ',
          BoolToStr(T.AcceptsEdit(fi, buf, c, Length(buf)), 'accept', 'REJECT'));
end;

begin
  { month/day/year, then hour:min }
  T := TDmxTemplate.Create(' BB/BB/WWWW  BB:BB ');
  T.SetDateFields(0, 1, 2);   { fields 0,1,2 }
  T.SetTimeFields(3, 4);      { fields 3,4 }

  WriteLn('=== store + clamp ===');
  ShowStore(0, 'month', '3');    ShowStore(1, 'day', '7');   ShowStore(2, 'year', '1988');
  ShowStore(3, 'hour', '20');    ShowStore(4, 'min', '20');
  WriteLn('  render: [', T.Render(rec, SizeOf(rec)), ']');
  WriteLn('  clamp month 13 -> ', ''); ShowStore(0, 'month', '13');
  WriteLn('  clamp hour 99 -> ', '');   ShowStore(3, 'hour', '99');
  WriteLn('  render: [', T.Render(rec, SizeOf(rec)), ']');

  WriteLn('=== live keystroke range rejection ===');
  ShowAccept(0, 'month', '1', '2');   { 12 ok }
  ShowAccept(0, 'month', '1', '3');   { 13 rejected }
  ShowAccept(1, 'day', '3', '1');     { 31 ok }
  ShowAccept(1, 'day', '3', '2');     { 32 rejected }
  ShowAccept(3, 'hour', '2', '3');    { 23 ok }
  ShowAccept(3, 'hour', '2', '4');    { 24 rejected }

  T.Free;
end.
