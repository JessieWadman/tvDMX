program testedit;
{$mode objfpc}{$H-}
uses SysUtils, DmxTempl;

var
  buf: array[0..255] of Byte;
  fails: Integer = 0;

procedure Check(const lbl, got, exp: string);
begin
  if got <> exp then
  begin 
    WriteLn('FAIL ', lbl, ': got [', got, '] exp [', exp, ']'); Inc(fails); 
  end
  else
    WriteLn('ok   ', lbl, ' = [', got, ']');
end;

var
  t: TDmxTemplate;
begin
  { fields: 0 string(10)  1 real money  2 word(5)  3 hex(4) }
  t := TDmxTemplate.Create(' ssssssssss |($rr,rrr.zz)| WWWWW | HHHH ');
  FillChar(buf, SizeOf(buf), 0);

  t.StoreText(0, buf, SizeOf(buf), 'Widget');
  Check('string round-trip', t.EditText(0, buf, SizeOf(buf)), 'Widget');

  t.StoreText(1, buf, SizeOf(buf), '1234.5');
  Check('real round-trip', t.EditText(1, buf, SizeOf(buf)), '1234.50');
  WriteLn('     real render : [', t.FormatField(1, buf, SizeOf(buf)), ']');

  t.StoreText(1, buf, SizeOf(buf), '-9.99');
  WriteLn('     -9.99 render: [', t.FormatField(1, buf, SizeOf(buf)), ']');

  t.StoreText(2, buf, SizeOf(buf), '99');
  Check('word round-trip', t.EditText(2, buf, SizeOf(buf)), '99');

  t.StoreText(2, buf, SizeOf(buf), '99999');
  Check('word clamp >65535', t.EditText(2, buf, SizeOf(buf)), '65535');

  t.StoreText(3, buf, SizeOf(buf), 'beef');
  Check('hex round-trip (uc)', t.EditText(3, buf, SizeOf(buf)), 'BEEF');
  WriteLn('     hex render  : [', t.FormatField(3, buf, SizeOf(buf)), ']');

  WriteLn('     full record : [', t.Render(buf, SizeOf(buf)), ']');
  WriteLn;
  if fails = 0 then WriteLn('ALL EDIT TESTS PASSED')
  else WriteLn(fails, ' EDIT TEST(S) FAILED');
  t.Free;
  Halt(fails);
end.
