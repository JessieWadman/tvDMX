unit DmxHex;
{ tvDMX-FP: TDmxHexView - a hex/ASCII view over a raw byte buffer, the modern
  replacement for tvDMX's Seg:Ofs memory hex window.

  The same view serves as both a read-only browser and a full editor: set
  ReadOnly to True for the classic scroll-only memory window, or False to allow
  overtype editing of the underlying bytes. In edit mode a cursor cell tracks
  the current byte; Tab flips between the hex and ASCII panes, hex digits patch
  the two nibbles of a byte in place, and printable characters overtype through
  the ASCII pane. The buffer is fixed length - editing never inserts or deletes,
  only overwrites. }

{$mode objfpc}{$H-}

interface

uses
  Objects, Drivers, Views, Dialogs, MsgBox;

const
  cmHexToggleEdit = 2020;   { command: toggle the focused hex view's edit mode }
  cmHexGoto       = 2021;   { command: prompt for an offset and jump to it }

type
  { A hex/ASCII viewer/editor over a raw byte buffer. }
  PDmxHexView = ^TDmxHexView;
  TDmxHexView = object(TView)
    Data: PByte;
    Len: Integer;
    Top: Integer;         { first visible 16-byte row }
    ReadOnly: Boolean;    { True: scroll-only viewer; False: overtype editor }
    Cur: Integer;         { cursor byte offset (edit mode) }
    InAscii: Boolean;     { cursor is in the ASCII pane rather than the hex pane }
    HiNibble: Boolean;    { editing the high nibble of the current byte }
    Modified: Boolean;
    constructor Init(var Bounds: TRect; AData: Pointer; ALen: Integer);
    function Rows: Integer;
    function DataRows: Integer;
    procedure EnsureVisible;
    procedure MoveCur(delta: Integer);
    procedure GotoOffset;   { prompt for a hex offset and move the cursor there }
    procedure Draw; virtual;
    procedure HandleEvent(var Event: TEvent); virtual;
  end;

implementation

const
  caNormal = $1F;   { white on blue }
  caHeader = $1E;   { yellow on blue }
  caCursor = $70;   { black on grey (current byte) }
  caOffset = $1B;   { cyan on blue (hex offsets) }
  caAscii  = $1A;   { green on blue (ascii pane) }

  HEX = '0123456789ABCDEF';

  hexX = 7;              { first column of the hex pane }
  ascX = 7 + 16 * 3 + 1; { first column of the ASCII pane }

{ Value of a hex digit, or -1 if the char is not one. }
function HexVal(c: Char): Integer;
begin
  case c of
    '0'..'9': Result := Ord(c) - Ord('0');
    'A'..'F': Result := Ord(c) - Ord('A') + 10;
    'a'..'f': Result := Ord(c) - Ord('a') + 10;
  else
    Result := -1;
  end;
end;

{ v as an uppercase hex string of exactly `digits` characters. }
function HexStr(v, digits: Integer): string;
var i: Integer;
begin
  SetLength(Result, digits);
  for i := digits downto 1 do
  begin
    Result[i] := HEX[(v and 15) + 1];
    v := v shr 4;
  end;
end;

{ Parse a hex string; returns True and the value, or False if empty/invalid. }
function ParseHex(const s: string; out v: Integer): Boolean;
var i, d: Integer;
begin
  v := 0; Result := False;
  for i := 1 to Length(s) do
  begin
    if s[i] = ' ' then Continue;
    d := HexVal(s[i]);
    if d < 0 then Exit(False);
    v := v * 16 + d;
    Result := True;
  end;
end;

constructor TDmxHexView.Init(var Bounds: TRect; AData: Pointer; ALen: Integer);
begin
  inherited Init(Bounds);
  Options := Options or ofSelectable or ofFirstClick;
  GrowMode := gfGrowHiX or gfGrowHiY;
  Data := PByte(AData);
  Len := ALen;
  Top := 0;
  ReadOnly := False;
  Cur := 0;
  InAscii := False;
  HiNibble := True;
  Modified := False;
end;

function TDmxHexView.Rows: Integer;
begin
  Result := (Len + 15) div 16;
end;

function TDmxHexView.DataRows: Integer;
begin
  Result := Size.Y - 1;   { one header row }
  if Result < 1 then Result := 1;
end;

procedure TDmxHexView.EnsureVisible;
var row: Integer;
begin
  row := Cur div 16;
  if row < Top then Top := row;
  if row >= Top + DataRows then Top := row - DataRows + 1;
  if Top < 0 then Top := 0;
  if Top > Rows - 1 then Top := Rows - 1;
  if Top < 0 then Top := 0;
end;

procedure TDmxHexView.MoveCur(delta: Integer);
begin
  Cur := Cur + delta;
  if Cur > Len - 1 then Cur := Len - 1;
  if Cur < 0 then Cur := 0;              { clamp low last (handles empty buffer) }
  HiNibble := True;
  EnsureVisible;
  DrawView;
end;

procedure TDmxHexView.Draw;
var
  B: TDrawBuffer;
  y, row, i, ofs: Integer;
  bt: Byte;
  hexPart, ascPart, s: string;
  focused, showCur: Boolean;
  cx: Integer;
begin
  focused := GetState(sfFocused);

  { header, with a live cursor-offset readout on the right while editing }
  MoveChar(B[0], ' ', caHeader, Size.X);
  MoveStr(B[0], ' Offset   0  1  2  3  4  5  6  7  8  9  A  B  C  D  E  F  0123456789ABCDEF', caHeader);
  if focused and not ReadOnly then
  begin
    s := '@ ' + HexStr(Cur, 6) + ' ';
    if Size.X - Length(s) > ascX then
      MoveStr(B[Size.X - Length(s)], s, caCursor);
  end;
  WriteLine(0, 0, Size.X, 1, B);

  for y := 1 to Size.Y - 1 do
  begin
    row := Top + (y - 1);
    ofs := row * 16;
    MoveChar(B[0], ' ', caNormal, Size.X);
    if ofs < Len then
    begin
      { offset column }
      s := ' ' + HEX[(ofs shr 12) and 15 + 1] + HEX[(ofs shr 8) and 15 + 1] +
                 HEX[(ofs shr 4) and 15 + 1] + HEX[ofs and 15 + 1] + '  ';
      MoveStr(B[0], s, caOffset);
      hexPart := '';
      ascPart := '';
      for i := 0 to 15 do
      begin
        if ofs + i < Len then
        begin
          bt := (Data + ofs + i)^;
          hexPart := hexPart + HEX[(bt shr 4) + 1] + HEX[(bt and 15) + 1] + ' ';
          if (bt >= 32) and (bt < 127) then
            ascPart := ascPart + Chr(bt)
          else
            ascPart := ascPart + '.';
        end
        else
        begin
          hexPart := hexPart + '   ';
          ascPart := ascPart + ' ';
        end;
      end;
      MoveStr(B[hexX], hexPart, caNormal);
      MoveStr(B[ascX], ascPart, caAscii);

      { highlight the current byte in edit mode }
      if focused and not ReadOnly and (Cur >= ofs) and (Cur < ofs + 16) then
      begin
        i := Cur - ofs;
        bt := (Data + Cur)^;
        MoveStr(B[hexX + i * 3], HEX[(bt shr 4) + 1] + HEX[(bt and 15) + 1], caCursor);
        if (bt >= 32) and (bt < 127) then s := Chr(bt) else s := '.';
        MoveStr(B[ascX + i], s, caCursor);
      end;
    end;
    WriteLine(0, y, Size.X, 1, B);
  end;

  { hardware caret at the active pane cell while editing }
  showCur := focused and not ReadOnly and
             (Cur div 16 >= Top) and (Cur div 16 < Top + DataRows);
  if showCur then
  begin
    i := Cur mod 16;
    if InAscii then
      cx := ascX + i
    else if HiNibble then
      cx := hexX + i * 3
    else
      cx := hexX + i * 3 + 1;
    SetCursor(cx, 1 + (Cur div 16 - Top));
    ShowCursor;
  end
  else
    HideCursor;
end;

procedure TDmxHexView.GotoOffset;
var s: string; v: Integer;
begin
  s := HexStr(Cur, 6);
  if InputBox('Go to offset', 'Hex offset:', s, 8) = cmOK then
    if ParseHex(s, v) then
    begin
      if v < 0 then v := 0;
      if v > Len - 1 then v := Len - 1;
      Cur := v;
      HiNibble := True;
      EnsureVisible;
      DrawView;
    end;
end;

procedure TDmxHexView.HandleEvent(var Event: TEvent);
var
  page, v: Integer;
  b: Byte;
  c: Char;
begin
  { toggle between view and edit mode when this view has focus }
  if (Event.What = evCommand) and (Event.Command = cmHexToggleEdit) and
     GetState(sfFocused) then
  begin
    ReadOnly := not ReadOnly;
    HiNibble := True;
    DrawView;
    ClearEvent(Event);
    Exit;
  end;

  { goto-offset works in both view and edit mode }
  if ((Event.What = evCommand) and (Event.Command = cmHexGoto) and GetState(sfFocused))
     or ((Event.What = evKeyDown) and (Event.KeyCode = kbCtrlG)) then
  begin
    GotoOffset;
    ClearEvent(Event);
    Exit;
  end;

  { --- read-only viewer: scroll only --- }
  if ReadOnly then
  begin
    if Event.What = evKeyDown then
    begin
      page := Size.Y - 1;
      case Event.KeyCode of
        kbUp:   if Top > 0 then Dec(Top);
        kbDown: if Top < Rows - 1 then Inc(Top);
        kbPgUp: Top := Top - page;
        kbPgDn: Top := Top + page;
        kbHome: Top := 0;
        kbEnd:  Top := Rows - 1;
      else
        begin inherited HandleEvent(Event); Exit; end;
      end;
      if Top < 0 then Top := 0;
      if Top > Rows - 1 then Top := Rows - 1;
      DrawView;
      ClearEvent(Event);
      Exit;
    end;
    inherited HandleEvent(Event);
    Exit;
  end;

  { --- editor: cursor navigation + overtype --- }
  if Event.What = evKeyDown then
  begin
    case Event.KeyCode of
      kbLeft:  begin MoveCur(-1);  ClearEvent(Event); Exit; end;
      kbRight: begin MoveCur(1);   ClearEvent(Event); Exit; end;
      kbUp:    begin MoveCur(-16); ClearEvent(Event); Exit; end;
      kbDown:  begin MoveCur(16);  ClearEvent(Event); Exit; end;
      kbPgUp:  begin MoveCur(-16 * DataRows); ClearEvent(Event); Exit; end;
      kbPgDn:  begin MoveCur(16 * DataRows);  ClearEvent(Event); Exit; end;
      kbHome:  begin MoveCur((Cur mod 16) * -1); ClearEvent(Event); Exit; end;
      kbEnd:
        begin
          MoveCur(15 - (Cur mod 16));  { clamps at Len-1 }
          ClearEvent(Event); Exit;
        end;
      kbTab:
        begin
          InAscii := not InAscii;
          HiNibble := True;
          DrawView; ClearEvent(Event); Exit;
        end;
    end;

    c := Event.CharCode;
    if InAscii then
    begin
      if (c >= ' ') and (Len > 0) then
      begin
        (Data + Cur)^ := Byte(c);
        Modified := True;
        if Cur < Len - 1 then Inc(Cur);
        EnsureVisible; DrawView;
        ClearEvent(Event); Exit;
      end;
    end
    else
    begin
      v := HexVal(c);
      if (v >= 0) and (Len > 0) then
      begin
        b := (Data + Cur)^;
        if HiNibble then
          b := (b and $0F) or (v shl 4)
        else
          b := (b and $F0) or v;
        (Data + Cur)^ := b;
        Modified := True;
        if HiNibble then
          HiNibble := False
        else
        begin
          HiNibble := True;
          if Cur < Len - 1 then Inc(Cur);
        end;
        EnsureVisible; DrawView;
        ClearEvent(Event); Exit;
      end;
    end;
  end;

  inherited HandleEvent(Event);
end;

end.
