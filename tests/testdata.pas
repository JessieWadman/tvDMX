program testdata;
{$mode objfpc}{$H-}

uses SysUtils, DmxData;

var d, d2: TDmxData; r: PByte; i, fails: Integer;

procedure Chk(const lbl: string; cond: Boolean);
begin 
  if cond then 
    WriteLn('ok   ',lbl) 
  else begin 
    WriteLn('FAIL ',lbl); 
    Inc(fails); 
  end; 
end;

begin
  fails := 0;
  d := TDmxData.Create(4);              { 4-byte records }
  
  for i := 0 to 4 do 
  begin 
    r := PByte(d.Rec(d.Append)); 
    PInteger(r)^ := 100 + i; 
  end;

  Chk('count=5', d.Count = 5);
  Chk('rec2=102', PInteger(d.Rec(2))^ = 102);
  d.DeleteAt(1);                        { remove 101 }
  Chk('after delete count=4', d.Count = 4);
  Chk('rec1 now 102', PInteger(d.Rec(1))^ = 102);
  r := PByte(d.Rec(d.InsertAt(0))); PInteger(r)^ := 999;
  Chk('insert at 0', PInteger(d.Rec(0))^ = 999);
  Chk('count=5 again', d.Count = 5);
  d.SaveToFile('_t.dat');
  d2 := TDmxData.Create(4);
  d2.LoadFromFile('_t.dat');
  Chk('reload count=5', d2.Count = 5);
  Chk('reload rec0=999', PInteger(d2.Rec(0))^ = 999);
  Chk('reload rec4=104', PInteger(d2.Rec(4))^ = 104);
  d.Free; d2.Free; DeleteFile('_t.dat');
  WriteLn;
  if fails=0 then 
    WriteLn('ALL DATA TESTS PASSED') 
  else 
    WriteLn(fails,' FAILED');
  Halt(fails);
end.