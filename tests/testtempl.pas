program testtempl;
{$mode objfpc}{$H-}
uses SysUtils, DmxTempl;

var buf: array[0..255] of Byte;

procedure SetStr(off: Integer; const s: string);
var p: PByte;
begin p := @buf[off]; p^ := Length(s); if Length(s) > 0 then Move(s[1], p[1], Length(s)); end;

procedure SetDbl(off: Integer; v: Double);
begin Move(v, buf[off], SizeOf(Double)); end;

procedure SetWord(off: Integer; v: Word);
begin Move(v, buf[off], 2); end;

procedure Dump(const title, tmpl: string);
var t: TDmxTemplate; i: Integer;
begin
  WriteLn('=== ', title, ' ===');
  WriteLn('template: [', tmpl, ']');
  t := TDmxTemplate.Create(tmpl);
  WriteLn('RecordSize=', t.RecordSize, '  DisplayWidth=', t.DisplayWidth,
          '  Fields=', t.FieldCount);
  for i := 0 to t.FieldCount - 1 do
    WriteLn(Format('  f%d kind=%d width=%d off=%d size=%d pic="%s"',
      [i, Ord(t.Field(i).Kind), t.Field(i).Width, t.Field(i).Offset,
       t.Field(i).Size, t.Field(i).Picture]));
  t.Free;
end;

var
  t: TDmxTemplate;
begin
  { --- FILEDEMO: Name + two money columns (from screenshot 1) --- }
  Dump('FILEDEMO', ' ssssssssssssssssssss|($rr,rrr.zz)|($rr,rrr.zz)|');
  t := TDmxTemplate.Create(' ssssssssssssssssssss|($rr,rrr.zz)|($rr,rrr.zz)|');
  FillChar(buf, SizeOf(buf), 0);
  SetStr(t.Field(0).Offset, 'asdfasdf');
  SetDbl(t.Field(1).Offset, 24.00);
  SetDbl(t.Field(2).Offset, 31.00);
  WriteLn('render : [', t.Render(buf, SizeOf(buf)), ']');
  t.Free;
  WriteLn;

  { --- money formatting corner cases --- }
  Dump('MONEY', ' ($rr,rrr.zz) ');
  t := TDmxTemplate.Create(' ($rr,rrr.zz) ');
  FillChar(buf, SizeOf(buf), 0); SetDbl(t.Field(0).Offset, 12312.00);
  WriteLn('12312.00 -> [', t.Render(buf, SizeOf(buf)), ']');
  FillChar(buf, SizeOf(buf), 0); SetDbl(t.Field(0).Offset, 0.73);
  WriteLn('    0.73 -> [', t.Render(buf, SizeOf(buf)), ']');
  FillChar(buf, SizeOf(buf), 0); SetDbl(t.Field(0).Offset, -42.50);
  WriteLn('  -42.50 -> [', t.Render(buf, SizeOf(buf)), ']');
  t.Free;
  WriteLn;

  { --- word + hex (from the Accounts / Seg:Ofs demo) --- }
  Dump('WORD+HEX', ' WWWWW  HHHH:HHHH ');
  t := TDmxTemplate.Create(' WWWWW  HHHH:HHHH ');
  FillChar(buf, SizeOf(buf), 0);
  SetWord(t.Field(0).Offset, 42);
  SetWord(t.Field(1).Offset, $1A2B);
  SetWord(t.Field(2).Offset, $0004);
  WriteLn('render : [', t.Render(buf, SizeOf(buf)), ']');
  t.Free;
end.
