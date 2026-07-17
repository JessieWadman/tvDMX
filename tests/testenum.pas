program testenum; 
{$mode objfpc}{$H-}

uses SysUtils, DmxTempl;

var t: TDmxTemplate; buf: array[0..63] of Byte; fails: Integer = 0;

procedure Chk(const l: string; c: Boolean); 
begin 
  if c then 
    WriteLn('ok   ',l) 
  else 
  begin 
    WriteLn('FAIL ',l); 
    Inc(fails); 
  end; 
end;

var ci, ri, i: Integer; f: TDmxField;

begin
  t := TDmxTemplate.Create('~Sex: ~BBB  [KA] ~A~ [KA] ~B~  (kC) ~X~ (kC) ~Y~');
  { fields: 0 BBB(enum), 1-2 checkbox bank A, 3-4 radio bank C }
  t.SetEnum(0, ['M','F','?']);
  FillChar(buf, SizeOf(buf), 0);
  Chk('enum starts M', Trim(t.FormatField(0, buf, SizeOf(buf))) = 'M');
  t.CycleEnum(0, buf, SizeOf(buf), 1);
  Chk('enum cycles to F', Trim(t.FormatField(0, buf, SizeOf(buf))) = 'F');
  t.CycleEnum(0, buf, SizeOf(buf), -1);
  Chk('enum back to M', Trim(t.FormatField(0, buf, SizeOf(buf))) = 'M');
  Chk('field1 is cluster', t.IsClusterField(1));
  t.ToggleCluster(1, buf, SizeOf(buf));
  Chk('checkbox1 now X', t.FormatField(1, buf, SizeOf(buf)) = 'X');
  t.ToggleCluster(1, buf, SizeOf(buf));
  Chk('checkbox1 off', t.FormatField(1, buf, SizeOf(buf)) = ' ');
  t.ToggleCluster(3, buf, SizeOf(buf));   { radio X }
  t.ToggleCluster(4, buf, SizeOf(buf));   { radio Y -> clears X }
  Chk('radio X cleared by Y', t.FormatField(3, buf, SizeOf(buf)) = ' ');
  Chk('radio Y set', t.FormatField(4, buf, SizeOf(buf)) = #7);
  t.Free;
  WriteLn; if fails=0 then WriteLn('ALL ENUM/CLUSTER TESTS PASSED') else WriteLn(fails,' FAILED');
  Halt(fails);
end.
