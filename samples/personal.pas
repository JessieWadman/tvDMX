program personal;
{ tvDMX-FP demo: a single-record data-entry FORM (the "EDIT RECORD" screen).
  One multi-line template lays out labels + input masks; the current field is
  always in edit mode. Tab/Enter/arrows move between fields; the mouse works. }

{$mode objfpc}{$H-}

uses
  Objects, Drivers, Views, Menus, App, FVConsts, SysUtils, Video,
  DmxTempl, DmxForm, ConMouse;

const
  NL = #13#10;

var
  Tmpl: TDmxTemplate;
  Buf: PByte;
  RecLen: Integer;

function BuildTemplate: AnsiString;
begin
  Result :=
    '~  PERSONAL INFORMATION~' + NL +
    '~  --------------------~' + NL +
    '' + NL +
    '~  First Name : ~ssssssssssssssssssss' + NL +
    '~  Middle     : ~ssssssssssssssssssss' + NL +
    '~  Last Name  : ~ssssssssssssssssssss' + NL +
    '~  Address    : ~ssssssssssssssssssssssssssss' + NL +
    '~  City       : ~ssssssssssssssss~   State: ~CC~   Zip: ~00000-0000' + NL +
    '~  Home Phone : ~(000) 000-0000~     Business: ~(000) 000-0000' + NL +
    '~  SSN        : ~000-00-0000~     Birth Date: ~00-00-0000' + NL +
    '~  Dependents : ~BB~    U.S. Citizen: ~BBB' + NL +
    '' + NL +
    '~  Interests  : ~[KA]~ Reading  ~[KA]~ Travel  ~[KA]~ Music~' + NL +
    '~  Status     : ~(kB)~ Single  ~(kB)~ Married  ~(kB)~ Other~';
end;

procedure PutStr(off: Integer; const s: string);
var p: PByte;
begin p := Buf + off; p^ := Length(s); if s <> '' then Move(s[1], p[1], Length(s)); end;

procedure PutChars(off, w: Integer; const s: string);
var i: Integer;
begin
  for i := 0 to w - 1 do
    if i < Length(s) then Buf[off + i] := Byte(s[i + 1]) else Buf[off + i] := Byte(' ');
end;

function FindCitizen: Integer;   { the U.S. Citizen enum field }
var i: Integer;
begin
  { it's the 3-wide byte field on the Dependents line (the second dkByte) }
  Result := -1;
  for i := 0 to Tmpl.FieldCount - 1 do
    if (Tmpl.Field(i).Kind = dkByte) and (Tmpl.Field(i).Width = 3) then Exit(i);
end;

procedure Seed;
var ci, i: Integer; f: TDmxField;
begin
  ci := FindCitizen;
  if ci >= 0 then Tmpl.SetEnum(ci, ['?', 'No', 'Yes']);

  RecLen := Tmpl.RecordSize;
  Buf := GetMem(RecLen);
  FillChar(Buf^, RecLen, 0);
  { pre-fill a few fields; the rest show as entry slots }
  PutStr(Tmpl.Field(0).Offset, 'Grace');       { First Name }
  PutStr(Tmpl.Field(2).Offset, 'Hopper');      { Last Name  }
  PutStr(Tmpl.Field(4).Offset, 'Arlington');   { City }
  PutChars(Tmpl.Field(5).Offset, 2, 'VA');     { State }
  if ci >= 0 then Buf[Tmpl.Field(ci).Offset] := 2;   { Citizen = Yes }
  { pre-check Reading (checkbox bit 0) and Married (radio bit 1) }
  for i := 0 to Tmpl.FieldCount - 1 do
  begin
    f := Tmpl.Field(i);
    if (f.Kind = dkCluster) and (not f.IsRadio) and (f.Bit = 0) then
      PWord(Buf + f.Offset)^ := PWord(Buf + f.Offset)^ or $01;
    if (f.Kind = dkCluster) and f.IsRadio and (f.Bit = 1) then
      PWord(Buf + f.Offset)^ := PWord(Buf + f.Offset)^ or $02;
  end;
end;

type
  TFormApp = object(TApplication)
    constructor Init;
    procedure InitStatusLine; virtual;
  end;

constructor TFormApp.Init;
var R: TRect; W: PWindow; fm: PDmxForm;
begin
  inherited Init;
  R.Assign(2, 1, 74, 20);
  W := New(PWindow, Init(R, 'Edit Record', wnNoNumber));
  W^.GetClipRect(R); R.Grow(-1, -1);
  fm := New(PDmxForm, Init(R, Tmpl, Buf, RecLen));
  W^.Insert(fm);
  DeskTop^.Insert(W);
end;

procedure TFormApp.InitStatusLine;
var R: TRect;
begin
  GetExtent(R); R.A.Y := R.B.Y - 1;
  StatusLine := New(PStatusLine, Init(R,
    NewStatusDef(0, $FFFF,
      NewStatusKey('~Tab/Enter~ Next', kbNoKey, 0,
      NewStatusKey('~Space~ Toggle', kbNoKey, 0,
      NewStatusKey('~Alt+X~ Exit', kbAltX, cmQuit,
      nil))), nil)));
end;

procedure DumpScreen(const FileName: string);
var f: Text; x, y: Integer; line: string; cell: Word;
begin
  Assign(f, FileName); Rewrite(f);
  for y := 0 to Video.ScreenHeight - 1 do
  begin
    line := '';
    for x := 0 to Video.ScreenWidth - 1 do
    begin
      cell := Video.VideoBuf^[y * Video.ScreenWidth + x];
      line := line + Chr(cell and $FF);
    end;
    WriteLn(f, TrimRight(line));
  end;
  Close(f);
end;

var
  MyApp: TFormApp;
begin
  Tmpl := TDmxTemplate.Create(BuildTemplate);
  Seed;
  if (ParamCount >= 1) and (ParamStr(1) = '--dump') then
  begin
    MyApp.Init;
    MyApp.Redraw;
    DumpScreen(ParamStr(2));
    MyApp.Done;
    Halt(0);
  end;
  MyApp.Init;
  EnableConsoleMouse;
  MyApp.Run;
  MyApp.Done;
  FreeMem(Buf);
  Tmpl.Free;
end.
