unit DmxTempl;
{ tvDMX-FP: a clean reimplementation of the tvDMX picture-template engine.

  A "template" is a picture string that describes a record as a sequence of
  typed fields interleaved with literal display text, e.g.

      ' SSSSSSSSSSSSSSSS| ($rr,rrr.zz)|($rr,rrr.zz)|'

  Each run of a field-code letter is one field; the letters give the type and
  the run width, and surrounding punctuation ($ , . ( ) etc.) is the display
  picture. This unit parses such a string into field descriptors laid out in a
  record byte buffer, and formats a field's value for display.

  Faithful to Randolph Beck's tvDMX (1992-98); reference sources live under
  ../reference. This is an original reimplementation, not a line port. }

{$mode objfpc}{$H-}

interface

uses
  SysUtils;

type
  TDmxKind = (
    dkString,     { s S # : shortstring }
    dkChar,       { c C 0 : array of char }
    dkBool,       { X     : boolean }
    dkByte,       { B }
    dkShortInt,   { J }
    dkWord,       { W }
    dkInteger,    { I }
    dkLongInt,    { L }
    dkReal,       { R : double }
    dkHex,        { H : unsigned, shown in hex }
    dkDuration,   { D : minutes stored as LongInt, shown/typed as 2h30m }
    dkCluster);   { K / k : checkbox / radio bit in a bank word }

  TStrArray = array of string;

  TDmxField = record
    Kind: TDmxKind;
    Picture: string;    { the field's picture run, e.g. '$rr,rrr.zz' or 'WWWWW' }
    Width: Integer;     { display width (length of Picture) }
    Decimals: Integer;  { real: digit positions after '.' }
    Upper: Boolean;     { S / C : force upper case }
    NumOnly: Boolean;   { # / 0 : digits only }
    NoNeg: Boolean;     { upper-case numeric code : no negatives }
    ZeroFill: Boolean;  { Z present in integer picture : leading zeroes }
    TrailZero: Boolean; { z present in real picture : keep trailing zeroes }
    Parens: Boolean;    { real picture wrapped in ( ) : parens if negative }
    ShowZeroes: Boolean;{ render a zero value (False -> blank cell). Default True }
    Hidden: Boolean;
    ReadOnly: Boolean;
    Skip: Boolean;
    { --- live numeric range (SetRange): interim entry is rejected past MaxVal,
      and StoreText clamps into [MinVal,MaxVal]. e.g. a month field 1..12 --- }
    HasRange: Boolean;
    MinVal, MaxVal: Int64;
    Offset: Integer;    { byte offset of this field's data in the record }
    Size: Integer;      { bytes occupied in the record }
    DispX: Integer;     { start column of this field on its line }
    DispY: Integer;     { display row (0 for single-line browse templates) }
    ShownWidth: Integer;{ visible width in a cell; < Width means the value
                          scrolls inside the cell with ◄/► markers (contraction) }
    Name: string;       { optional caption from a ~...~ run just before it }
    { --- enum (app-designated pick list over a byte/word index) --- }
    IsEnum: Boolean;
    Choices: TStrArray;
    { --- cluster (checkbox/radio); Offset points at the shared bank word --- }
    Bank: Char;
    Bit: Integer;
    IsRadio: Boolean;
  end;

  { A parsed template: an ordered mix of literals and fields, plus the derived
    record layout. Segments render left to right to reproduce the picture. }
  TDmxSegKind = (skLiteral, skField, skDelim);

  TDmxSegment = record
    Kind: TDmxSegKind;
    Text: string;       { literal text, or delimiter char }
    Field: Integer;     { index into Fields (skField only) }
    Row: Integer;       { display row }
    X: Integer;         { display column }
  end;

  TDmxTemplate = class
  private
    FSegs: array of TDmxSegment;
    FFields: array of TDmxField;
    FRecordSize: Integer;
    FDisplayWidth: Integer;
    FDisplayHeight: Integer;
    FCurRow: Integer;
    FCurCol: Integer;
    procedure NoteExtent;
    procedure AddLiteral(const S: string);
    procedure AddDelim(C: Char);
    function AddField(const F: TDmxField): Integer;
  public
    constructor Create(const Template: AnsiString);
    property RecordSize: Integer read FRecordSize;
    property DisplayWidth: Integer read FDisplayWidth;
    property DisplayHeight: Integer read FDisplayHeight;
    function FieldCount: Integer;
    function Field(i: Integer): TDmxField;
    function SegCount: Integer;
    function Seg(i: Integer): TDmxSegment;
    { A column-header line aligned to this template: each caption is placed at
      its field's display column (right-aligned for numeric fields), and the
      template's delimiter bars are drawn so the header lines up with the rows.
      Captions map to fields in order; extra fields/captions are ignored. }
    function ColumnHeader(const Captions: array of string): string;
    { field index whose display columns contain col, else -1 }
    function FieldAtDisplayCol(col: Integer): Integer;
    { Render the whole record buffer to a display line (picture with values). }
    function Render(const Rec; RecLen: Integer): string;
    { Format a single field's value from the record buffer. }
    function FormatField(fi: Integer; const Rec; RecLen: Integer): string;

    { --- editing --- }
    function IsEditable(fi: Integer): Boolean;
    { the field's current value as plain editable text (numbers un-formatted) }
    function EditText(fi: Integer; const Rec; RecLen: Integer): string;
    { parse text and write it back into the record buffer }
    procedure StoreText(fi: Integer; var Rec; RecLen: Integer; const s: string);
    { may char c be typed at cursor position pos (0-based) of an edit buffer? }
    function AcceptsChar(fi: Integer; c: Char; pos: Integer): Boolean;
    { as AcceptsChar, but also enforces the field's numeric range against the
      resulting buffer (rejects e.g. a 2nd digit that would exceed MaxVal) }
    function AcceptsEdit(fi: Integer; const buf: string; c: Char; pos: Integer): Boolean;
    { max characters accepted while editing this field }
    function MaxEditLen(fi: Integer): Integer;
    { does the first keystroke into this field clear it first (numeric/hex)? }
    function ClearsOnFirstKey(fi: Integer): Boolean;

    { --- field configuration (call after Create) --- }
    { live numeric range: reject entry past max, clamp on store into [min,max] }
    procedure SetRange(fi: Integer; AMin, AMax: Int64);
    { validated date/time entry: configure a run of adjacent numeric fields with
      the right per-part ranges and zero-fill. Give the field index of the first
      sub-field; the parts follow in the template's field order. These build on
      SetRange, so out-of-range keys are rejected live and clamped on commit. }
    procedure SetDateFields(monthFi, dayFi, yearFi: Integer);
    procedure SetTimeFields(hourFi, minFi: Integer; secFi: Integer = -1);
    { render a zero value as blank (show=False) or as '0' (show=True, default) }
    procedure SetShowZeroes(fi: Integer; show: Boolean);
    { contract the visible cell width; the value scrolls inside with ◄/► markers }
    procedure SetShownWidth(fi: Integer; w: Integer);
    { clear one field / the whole record to blank/zero (honours ReadOnly) }
    procedure Zeroize(fi: Integer; var Rec; RecLen: Integer);
    procedure ZeroizeRecord(var Rec; RecLen: Integer);

    { enum: index of the next choice whose first letter matches c (case-
      insensitive), searching forward from the current stored index; -1 if none }
    function EnumMatch(fi: Integer; const Rec; RecLen: Integer; c: Char): Integer;
    procedure SetEnumIndex(fi: Integer; var Rec; RecLen, idx: Integer);

    { --- enum & cluster (changed interactively, not via text entry) --- }
    procedure SetEnum(fi: Integer; const AChoices: array of string);
    function IsEnumField(fi: Integer): Boolean;
    function IsClusterField(fi: Integer): Boolean;
    { a byte/int/word/long/real field (accepts typed arithmetic expressions) }
    function IsNumericField(fi: Integer): Boolean;
    { read any numeric field's current value as a Double (0 if not numeric) }
    function GetNumeric(fi: Integer; const Rec; RecLen: Integer): Double;
    { mark a field read-only (skipped in navigation, still written by recalc) }
    procedure SetReadOnly(fi: Integer; ro: Boolean);
    { enum: step the stored index (dir +1/-1, wrapping) }
    procedure CycleEnum(fi: Integer; var Rec; RecLen, dir: Integer);
    { cluster: toggle a checkbox, or select a radio (clearing its bank-mates) }
    procedure ToggleCluster(fi: Integer; var Rec; RecLen: Integer);
  end;

  { A record-recalc callback: recompute derived (read-only) fields from the
    edited ones. Assigned to a browse/form, it fires after each committed edit
    and on record insert, so totals / computed columns stay in sync. }
  TDmxRecalcProc = procedure(Tmpl: TDmxTemplate; Rec: PByte; RecLen: Integer);

var
  { Locale/i18n display symbols (the equivalent of tvDMX's showDecPt/showComma
    typed constants in DMXGIZMA). These change how numbers are *rendered* only;
    the picture is still written with '.' and ',', and editing still accepts a
    '.' decimal. Set e.g. DmxDecimalChar := ','; DmxThousandChar := '.'; for
    European grouping. }
  DmxDecimalChar:  Char = '.';   { decimal point shown in formatted numbers }
  DmxThousandChar: Char = ',';   { thousands-grouping char shown in numbers }
  { display glyphs (also from DMXGIZMA's show* constants) }
  DmxBoolTrue:  Char = 'Y';      { boolean TRUE glyph }
  DmxBoolFalse: Char = 'N';      { boolean FALSE glyph }
  DmxCheckChar: Char = 'X';      { checkbox / set-radio ON glyph (checkbox) }
  DmxRadioChar: Char = #7;       { set-radio ON glyph (•) }
  { minutes per 'd' unit when parsing durations (a work day). Default 8h. }
  DmxDurationDayMinutes: LongInt = 480;

{ Map a field-code letter to a kind; returns False for non-field chars. }
function DmxKindOf(C: Char; out Kind: TDmxKind): Boolean;

{ Duration (minutes) helpers, also usable directly by callers. }
function FormatDuration(minutes: LongInt): string;
function ParseDuration(const s: string; out minutes: LongInt): Boolean;

implementation

const
  DELIM_BAR = #179;   { '|' renders as a solid vertical line }

function Pow10(n: Integer): Int64;
begin
  Result := 1;
  while n > 0 do begin Result := Result * 10; Dec(n); end;
end;

function DmxKindOf(C: Char; out Kind: TDmxKind): Boolean;
begin
  Result := True;
  case UpCase(C) of
    'S', '#': Kind := dkString;
    'C', '0': Kind := dkChar;
    'X':      Kind := dkBool;
    'B':      Kind := dkByte;
    'J':      Kind := dkShortInt;
    'W':      Kind := dkWord;
    'I':      Kind := dkInteger;
    'L':      Kind := dkLongInt;
    'R':      Kind := dkReal;
    'H':      Kind := dkHex;
    'D':      Kind := dkDuration;
  else
    Result := False;
  end;
end;

{ ---- duration (minutes) formatting & human-friendly parsing ---- }

{ minutes -> compact "2h30m" / "45m" / "12h" (hours may exceed 24; days are an
  input convenience only). Zero yields '' so empty cells read cleanly. }
function FormatDuration(minutes: LongInt): string;
var h, m: LongInt;
begin
  if minutes <= 0 then Exit('');
  h := minutes div 60;
  m := minutes mod 60;
  if (h > 0) and (m > 0) then Result := IntToStr(h) + 'h' + IntToStr(m) + 'm'
  else if h > 0 then Result := IntToStr(h) + 'h'
  else Result := IntToStr(m) + 'm';
end;

{ Parse "2h 30m", "2h30m", "45m", "1:30", "2", "2.5", "3d 4h 25m" -> minutes.
  Bare numbers are hours; 'd' uses DmxDurationDayMinutes. Empty -> 0. }
function ParseDuration(const s: string; out minutes: LongInt): Boolean;
var
  t: string;
  i, len, code: Integer;
  num: string;
  d: Double;
  hh, mm: LongInt;
  consumed: Boolean;

  function TakeNum: string;
  begin
    Result := '';
    while (i <= len) and (t[i] in ['0'..'9', '.']) do
    begin Result := Result + t[i]; Inc(i); end;
  end;

begin
  minutes := 0;
  Result := True;
  t := LowerCase(Trim(s));
  if t = '' then Exit;
  t := StringReplace(t, ' ', '', [rfReplaceAll]);
  t := StringReplace(t, ',', '.', [rfReplaceAll]);
  len := Length(t);

  { colon form H:M }
  if Pos(':', t) > 0 then
  begin
    i := 1; num := TakeNum; hh := StrToIntDef(num, 0);
    mm := 0;
    if (i <= len) and (t[i] = ':') then begin Inc(i); mm := StrToIntDef(TakeNum, 0); end;
    minutes := hh * 60 + mm;
    Exit;
  end;

  i := 1; consumed := False;
  while i <= len do
  begin
    num := TakeNum;
    if num = '' then begin Result := False; minutes := 0; Exit; end;
    Val(num, d, code);
    if code <> 0 then begin Result := False; minutes := 0; Exit; end;
    if i > len then
    begin
      { trailing bare number: hours (whole or decimal) }
      minutes := minutes + Round(d * 60);
      consumed := True;
      Break;
    end;
    case t[i] of
      'd': minutes := minutes + Round(d * DmxDurationDayMinutes);
      'h': minutes := minutes + Round(d * 60);
      'm': minutes := minutes + Round(d);
    else
      begin Result := False; minutes := 0; Exit; end;
    end;
    Inc(i);
    consumed := True;
  end;
  if not consumed then begin Result := False; minutes := 0; end;
end;

function KindSize(K: TDmxKind; Width, HexDigits: Integer): Integer;
begin
  case K of
    dkString:   Result := Width + 1;        { shortstring[Width] }
    dkChar:     Result := Width;            { array[1..Width] of char }
    dkBool:     Result := 1;
    dkByte, dkShortInt: Result := 1;
    dkWord, dkInteger:  Result := 2;
    dkLongInt:  Result := 4;
    dkReal:     Result := SizeOf(Double);
    dkHex:      begin
                  Result := (HexDigits + 1) div 2;   { 2 hex digits per byte }
                  if Result < 1 then Result := 1;
                end;
    dkDuration: Result := 4;                { minutes as LongInt }
  else
    Result := 0;
  end;
end;

{ ---- decimal / grouping-aware number formatting into a picture ---- }

{ Count digit positions in a numeric picture (field-code letters + z/Z), split
  into integer- and decimal-side counts. }
procedure CountDigits(const Pic: string; out intDigits, decDigits: Integer);
var
  i: Integer;
  afterDot: Boolean;
  c: Char;
begin
  intDigits := 0;
  decDigits := 0;
  afterDot := False;
  for i := 1 to Length(Pic) do
  begin
    c := Pic[i];
    if c = '.' then
      afterDot := True
    else if (c in ['0'..'9']) or (UpCase(c) in ['R', 'W', 'I', 'L', 'B', 'J', 'H', 'Z', 'N']) then
    begin
      if afterDot then Inc(decDigits) else Inc(intDigits);
    end;
  end;
end;

{ Render an integer/real value into its picture. digitsStr holds the value's
  digits (no sign, no separators); we walk the picture right-to-left filling
  digit positions, honouring grouping commas, the decimal point, a fixed '$',
  optional leading zeroes and parentheses for negatives. }
function FillPicture(const Pic: string; const digitsStr: string;
  intDigits, decDigits: Integer; negative, zeroFill, parens: Boolean): string;
var
  i, dpos: Integer;
  c: Char;
  buf: string;
  usedInt: Integer;      { integer digits actually consumed so far (from right) }
begin
  SetLength(buf, Length(Pic));
  { number of integer digits available in digitsStr }
  dpos := Length(digitsStr);        { consume from the right }
  usedInt := 0;
  for i := Length(Pic) downto 1 do
  begin
    c := Pic[i];
    if (c in ['0'..'9']) or (UpCase(c) in ['R', 'W', 'I', 'L', 'B', 'J', 'Z', 'N']) then
    begin
      if dpos >= 1 then
      begin
        buf[i] := digitsStr[dpos];
        Dec(dpos);
        { count integer-side digits consumed to know grouping context }
        Inc(usedInt);
      end
      else if zeroFill then
        buf[i] := '0'
      else
        buf[i] := ' ';
    end
    else if c = '.' then
      buf[i] := DmxDecimalChar
    else if c = ',' then
    begin
      { grouping comma: show only if more digits remain to the left }
      if dpos >= 1 then buf[i] := DmxThousandChar else buf[i] := ' ';
    end
    else if c = '$' then
      buf[i] := '$'
    else if (c = '(') then
      buf[i] := ' '     { handled via parens below }
    else if (c = ')') then
      buf[i] := ' '
    else
      buf[i] := c;      { any other literal shows through }
  end;

  { parentheses for negative values }
  if parens and negative then
  begin
    if Length(buf) >= 1 then buf[1] := '(';
    buf[Length(buf)] := ')';
  end
  else if negative then
  begin
    { place a '-' just left of the first significant digit }
    i := Pos(digitsStr[Length(digitsStr)], buf);
    { simplest: find first non-space and put '-' before it }
    i := 1;
    while (i <= Length(buf)) and (buf[i] = ' ') do Inc(i);
    if i > 1 then buf[i - 1] := '-';
  end;

  Result := buf;
end;

function FormatNumber(const Pic: string; value: Int64; isReal: Boolean;
  realVal: Double; zeroFill, trailZero, parens: Boolean): string;
var
  intDigits, decDigits: Integer;
  negative: Boolean;
  scaled: Int64;
  digits: string;
begin
  CountDigits(Pic, intDigits, decDigits);
  if isReal then
  begin
    negative := realVal < 0;
    scaled := Round(Abs(realVal) * Pow10(decDigits));
    digits := IntToStr(scaled);
    { ensure at least decDigits+1 digits so the decimal point has a leading 0 }
    while Length(digits) < decDigits + 1 do
      digits := '0' + digits;
  end
  else
  begin
    negative := value < 0;
    digits := IntToStr(Abs(value));
  end;
  Result := FillPicture(Pic, digits, intDigits, decDigits, negative, zeroFill, parens);
end;

{ ===================== TDmxTemplate ===================== }

procedure TDmxTemplate.NoteExtent;
begin
  if FCurCol > FDisplayWidth then FDisplayWidth := FCurCol;
  if FCurRow + 1 > FDisplayHeight then FDisplayHeight := FCurRow + 1;
end;

procedure TDmxTemplate.AddLiteral(const S: string);
var n: Integer;
begin
  if S = '' then Exit;
  n := Length(FSegs);
  SetLength(FSegs, n + 1);
  FSegs[n].Kind := skLiteral;
  FSegs[n].Text := S;
  FSegs[n].Row := FCurRow;
  FSegs[n].X := FCurCol;
  Inc(FCurCol, Length(S));
  NoteExtent;
end;

procedure TDmxTemplate.AddDelim(C: Char);
var n: Integer;
begin
  n := Length(FSegs);
  SetLength(FSegs, n + 1);
  FSegs[n].Kind := skDelim;
  FSegs[n].Text := C;
  FSegs[n].Row := FCurRow;
  FSegs[n].X := FCurCol;
  Inc(FCurCol);
  NoteExtent;
end;

function TDmxTemplate.AddField(const F: TDmxField): Integer;
var n: Integer;
begin
  n := Length(FFields);
  SetLength(FFields, n + 1);
  FFields[n] := F;
  FFields[n].DispX := FCurCol;
  FFields[n].DispY := FCurRow;
  Result := n;

  n := Length(FSegs);
  SetLength(FSegs, n + 1);
  FSegs[n].Kind := skField;
  FSegs[n].Field := Result;
  FSegs[n].Row := FCurRow;
  FSegs[n].X := FCurCol;
  Inc(FCurCol, F.Width);
  NoteExtent;
end;

{ Chars that can appear inside a numeric/real picture besides field letters. }
function IsDecoration(c: Char): Boolean;
begin
  Result := c in ['$', '(', ')', ',', '.', 'z', 'Z'];
end;

function IsPicChar(c: Char): Boolean;
var k: TDmxKind;
begin
  Result := DmxKindOf(c, k) or IsDecoration(c);
end;

constructor TDmxTemplate.Create(const Template: AnsiString);
var
  i, len: Integer;
  c: Char;
  lit: string;
  fieldKind: TDmxKind;
  banks: array of record ch: Char; ofs, bits: Integer; end;

  procedure FlushLit;
  begin
    AddLiteral(lit);
    lit := '';
  end;

  { K<bank> = checkbox, k<bank> = radio; fields sharing a bank share one word,
    one bit each. }
  procedure ParseCluster(code: Char);
  var bank: Char; bi, kk: Integer; found: Boolean; f: TDmxField;
  begin
    if i < len then begin Inc(i); bank := Template[i]; end else bank := '?';
    found := False; bi := 0;
    for kk := 0 to High(banks) do
      if banks[kk].ch = bank then begin bi := kk; found := True; Break; end;
    if not found then
    begin
      bi := Length(banks); SetLength(banks, bi + 1);
      banks[bi].ch := bank; banks[bi].ofs := FRecordSize; banks[bi].bits := 0;
      Inc(FRecordSize, 2);           { one word per bank }
    end;
    FillChar(f, SizeOf(f), 0);
    f.Kind := dkCluster;
    f.IsRadio := (code = 'k');
    f.Bank := bank;
    f.Bit := banks[bi].bits;
    Inc(banks[bi].bits);
    f.Offset := banks[bi].ofs;       { shared bank word }
    f.Size := 0;                     { word already counted when the bank opened }
    f.Width := 1;
    f.ShownWidth := 1;
    f.Picture := code;
    AddField(f);
    lit := '';
  end;

  { scan a maximal run of picture chars; classify it as a field (if it contains
    a field letter) or fall back to literal text. }
  procedure ScanPicRun;
  var
    run: string;
    fam, k: TDmxKind;
    haveFam, isNumeric: Boolean;
    j, dotPos: Integer;
    famChar: Char;
    f: TDmxField;
  begin
    { look ahead for the family (first field letter) without consuming, so we
      know whether leading decoration ($ ( , .) belongs to the field }
    haveFam := False;
    fam := dkString;
    famChar := ' ';
    j := i;
    while (j <= len) and IsPicChar(Template[j]) do
    begin
      if DmxKindOf(Template[j], k) then
      begin fam := k; famChar := Template[j]; haveFam := True; Break; end;
      Inc(j);
    end;
    if not haveFam then
    begin
      { decoration with no field letter ahead — treat as literal }
      lit := lit + Template[i];
      Exit;
    end;

    isNumeric := fam in [dkByte, dkShortInt, dkWord, dkInteger, dkLongInt, dkReal];
    run := '';
    if isNumeric then
    begin
      { numeric/real fields absorb their $ ( ) , . z Z decoration }
      while (i <= len) and IsPicChar(Template[i]) do
      begin run := run + Template[i]; Inc(i); end;
      Dec(i);
    end
    else
    begin
      { string/char/hex/bool: decoration is NOT part of the field. A leading
        decoration char (e.g. the '(' of a phone mask) is a literal. }
      if not DmxKindOf(Template[i], k) then
      begin lit := lit + Template[i]; Exit; end;
      while (i <= len) and DmxKindOf(Template[i], k) and (k = fam) do
      begin run := run + Template[i]; Inc(i); end;
      Dec(i);
    end;

    FillChar(f, SizeOf(f), 0);
    f.Kind := fam;
    f.Picture := run;
    f.Width := Length(run);
    f.ShownWidth := f.Width;
    f.ShowZeroes := True;
    f.Upper := (UpCase(famChar) in ['S', 'C']) and (famChar = UpCase(famChar));
    f.NumOnly := (famChar = '#') or (famChar = '0');
    f.NoNeg := (UpCase(famChar) in ['B', 'J', 'W', 'I', 'L', 'R']) and (famChar = UpCase(famChar));
    f.ZeroFill := Pos('Z', run) > 0;
    f.Parens := Pos('(', run) > 0;
    if fam = dkReal then
    begin
      f.TrailZero := Pos('z', run) > 0;
      dotPos := Pos('.', run);
      if dotPos > 0 then
      begin
        f.Decimals := 0;
        for j := dotPos + 1 to Length(run) do
          if IsPicChar(run[j]) and (run[j] <> '.') and (run[j] <> ')') then Inc(f.Decimals);
      end;
    end;
    f.Name := lit;
    if fam = dkHex then
      f.Size := KindSize(fam, f.Width, f.Width)
    else
      f.Size := KindSize(fam, f.Width, 0);
    f.Offset := FRecordSize;
    Inc(FRecordSize, f.Size);
    AddField(f);
    lit := '';
  end;

begin
  inherited Create;
  SetLength(FSegs, 0);
  SetLength(FFields, 0);
  FRecordSize := 0;
  FDisplayWidth := 0;
  FDisplayHeight := 0;
  FCurRow := 0;
  FCurCol := 0;
  lit := '';
  i := 1;
  len := Length(Template);
  while i <= len do
  begin
    c := Template[i];
    if c = #13 then
      { ignore CR; LF advances the row }
    else if c = #10 then
    begin
      FlushLit;
      Inc(FCurRow);
      FCurCol := 0;
    end
    else if c = '~' then
    begin
      { literal text until the next '~' (never crossing a line) }
      Inc(i);
      while (i <= len) and (Template[i] <> '~') and (Template[i] <> #10)
            and (Template[i] <> #13) do
      begin
        lit := lit + Template[i];
        Inc(i);
      end;
      if (i <= len) and ((Template[i] = #10) or (Template[i] = #13)) then
        Dec(i);   { let the main loop handle the newline }
    end
    else if (c = '|') or (c = DELIM_BAR) then
    begin
      FlushLit;
      AddDelim(DELIM_BAR);
    end
    else if (c = 'K') or (c = 'k') then
    begin
      { cluster: K<bank>=checkbox, k<bank>=radio }
      if lit <> '' then FlushLit;
      ParseCluster(c);
    end
    else if IsPicChar(c) and (DmxKindOf(c, fieldKind)
            or (c in ['$', '(', 'Z', 'z'])) then
    begin
      { a field letter, or a decoration ($ ( Z z) that may lead a field }
      if lit <> '' then FlushLit;
      ScanPicRun;
    end
    else
      lit := lit + c;
    Inc(i);
  end;
  FlushLit;
end;

function TDmxTemplate.FieldCount: Integer;
begin
  Result := Length(FFields);
end;

function TDmxTemplate.Field(i: Integer): TDmxField;
begin
  Result := FFields[i];
end;

function TDmxTemplate.ColumnHeader(const Captions: array of string): string;
var buf, cap: string; i, k, col: Integer; f: TDmxField;
begin
  buf := StringOfChar(' ', FDisplayWidth);
  { delimiter bars, so the header lines up with the grid's │ separators }
  for i := 0 to High(FSegs) do
    if (FSegs[i].Kind = skDelim) and (FSegs[i].Text <> '') and
       (FSegs[i].X >= 0) and (FSegs[i].X < Length(buf)) then
      buf[FSegs[i].X + 1] := FSegs[i].Text[1];
  { captions at each field's display column }
  for i := 0 to High(FFields) do
  begin
    if i > High(Captions) then Break;
    cap := Captions[i];
    if cap = '' then Continue;
    f := FFields[i];
    col := f.DispX;
    { numeric values render right-aligned, so right-align their captions too }
    if (f.Kind in [dkByte, dkShortInt, dkWord, dkInteger, dkLongInt, dkReal, dkHex])
       and (Length(cap) < f.Width) then
      col := f.DispX + f.Width - Length(cap);
    if Length(cap) > f.Width then cap := Copy(cap, 1, f.Width);
    for k := 1 to Length(cap) do
      if (col + k >= 1) and (col + k <= Length(buf)) then buf[col + k] := cap[k];
  end;
  Result := buf;
end;

function TDmxTemplate.FieldAtDisplayCol(col: Integer): Integer;
var i: Integer;
begin
  for i := 0 to High(FFields) do
    if (col >= FFields[i].DispX) and (col < FFields[i].DispX + FFields[i].Width) then
      Exit(i);
  Result := -1;
end;

function TDmxTemplate.SegCount: Integer;
begin
  Result := Length(FSegs);
end;

function TDmxTemplate.Seg(i: Integer): TDmxSegment;
begin
  Result := FSegs[i];
end;

function TDmxTemplate.FormatField(fi: Integer; const Rec; RecLen: Integer): string;
var
  f: TDmxField;
  bytes: PByte;
  s: shortstring;
  n: Integer;
  bv: Byte; sv: ShortInt; wv: Word; iv: SmallInt; lv: LongInt; rv: Double;
  hexv: QWord;
  numeric, zero: Boolean;
begin
  f := FFields[fi];
  bytes := PByte(@Rec) + f.Offset;
  Result := '';
  if f.Offset + f.Size > RecLen then Exit;
  numeric := False; zero := False;

  if f.IsEnum then
  begin
    n := 0; Move(bytes^, n, f.Size);         { index in a byte/word slot }
    if (n >= 0) and (n <= High(f.Choices)) then Result := f.Choices[n];
    while Length(Result) < f.Width do Result := Result + ' ';
    if Length(Result) > f.Width then Result := Copy(Result, 1, f.Width);
    Exit;
  end;

  case f.Kind of
    dkCluster:
      begin
        wv := 0; Move(bytes^, wv, 2);          { the shared bank word }
        if (wv and (Word(1) shl f.Bit)) <> 0 then
        begin
          if f.IsRadio then Result := DmxRadioChar else Result := DmxCheckChar;
        end
        else
          Result := ' ';
      end;
    dkString:
      begin
        n := bytes^;                         { length byte }
        if n > f.Width then n := f.Width;
        SetString(s, PChar(bytes + 1), n);
        Result := s;
        if f.Upper then Result := UpperCase(Result);
        while Length(Result) < f.Width do Result := Result + ' ';
      end;
    dkChar:
      begin
        SetString(s, PChar(bytes), f.Width);
        for n := 1 to Length(s) do if s[n] = #0 then s[n] := ' ';
        Result := s;
        if f.Upper then Result := UpperCase(Result);
      end;
    dkBool:
      if bytes^ <> 0 then Result := DmxBoolTrue else Result := DmxBoolFalse;
    dkByte:     begin bv := bytes^; numeric := True; zero := bv = 0; Result := FormatNumber(f.Picture, bv, False, 0, f.ZeroFill, f.TrailZero, f.Parens); end;
    dkShortInt: begin sv := ShortInt(bytes^); numeric := True; zero := sv = 0; Result := FormatNumber(f.Picture, sv, False, 0, f.ZeroFill, f.TrailZero, f.Parens); end;
    dkWord:     begin Move(bytes^, wv, 2); numeric := True; zero := wv = 0; Result := FormatNumber(f.Picture, wv, False, 0, f.ZeroFill, f.TrailZero, f.Parens); end;
    dkInteger:  begin Move(bytes^, iv, 2); numeric := True; zero := iv = 0; Result := FormatNumber(f.Picture, iv, False, 0, f.ZeroFill, f.TrailZero, f.Parens); end;
    dkLongInt:  begin Move(bytes^, lv, 4); numeric := True; zero := lv = 0; Result := FormatNumber(f.Picture, lv, False, 0, f.ZeroFill, f.TrailZero, f.Parens); end;
    dkReal:     begin Move(bytes^, rv, SizeOf(Double)); numeric := True; zero := rv = 0; Result := FormatNumber(f.Picture, 0, True, rv, f.ZeroFill, f.TrailZero, f.Parens); end;
    dkHex:
      begin
        hexv := 0;
        Move(bytes^, hexv, f.Size);
        Result := UpperCase(IntToHex(hexv, f.Width));
        Result := Copy(Result, Length(Result) - f.Width + 1, f.Width);
      end;
    dkDuration:
      begin
        Move(bytes^, lv, 4);
        Result := FormatDuration(lv);              { '' when zero }
        while Length(Result) < f.Width do Result := ' ' + Result;   { right-align }
        if Length(Result) > f.Width then Result := Copy(Result, Length(Result) - f.Width + 1, f.Width);
      end;
  end;

  { blank-zero display: a zero value renders as an empty (padded) cell }
  if numeric and zero and (not f.ShowZeroes) then
  begin
    Result := '';
    while Length(Result) < f.Width do Result := Result + ' ';
  end;
end;

function TDmxTemplate.Render(const Rec; RecLen: Integer): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(FSegs) do
    case FSegs[i].Kind of
      skLiteral: Result := Result + FSegs[i].Text;
      skDelim:   Result := Result + FSegs[i].Text;
      skField:   Result := Result + FormatField(FSegs[i].Field, Rec, RecLen);
    end;
end;

{ ===================== editing ===================== }

function TDmxTemplate.IsEditable(fi: Integer): Boolean;
begin
  Result := (fi >= 0) and (fi <= High(FFields)) and
            (not FFields[fi].Hidden) and (not FFields[fi].ReadOnly);
end;

function TDmxTemplate.MaxEditLen(fi: Integer): Integer;
var f: TDmxField;
begin
  f := FFields[fi];
  case f.Kind of
    dkString, dkChar: Result := f.Width;
    dkHex:            Result := f.Width;
    dkBool:           Result := 1;
    dkDuration:       Result := 14;   { e.g. "999h59m" plus room }
  else
    Result := 40;   { signed value or a typed arithmetic expression }
  end;
end;

procedure TDmxTemplate.SetEnum(fi: Integer; const AChoices: array of string);
var i: Integer;
begin
  if (fi < 0) or (fi > High(FFields)) then Exit;
  FFields[fi].IsEnum := True;
  SetLength(FFields[fi].Choices, Length(AChoices));
  for i := 0 to High(AChoices) do FFields[fi].Choices[i] := AChoices[i];
end;

function TDmxTemplate.IsEnumField(fi: Integer): Boolean;
begin
  Result := (fi >= 0) and (fi <= High(FFields)) and FFields[fi].IsEnum;
end;

function TDmxTemplate.IsClusterField(fi: Integer): Boolean;
begin
  Result := (fi >= 0) and (fi <= High(FFields)) and (FFields[fi].Kind = dkCluster);
end;

function TDmxTemplate.IsNumericField(fi: Integer): Boolean;
begin
  Result := (fi >= 0) and (fi <= High(FFields)) and
    (FFields[fi].Kind in [dkByte, dkShortInt, dkWord, dkInteger, dkLongInt, dkReal]);
end;

function TDmxTemplate.GetNumeric(fi: Integer; const Rec; RecLen: Integer): Double;
var code: Integer; v: Double; lv: LongInt;
begin
  Result := 0;
  if (fi < 0) or (fi > High(FFields)) then Exit;
  if FFields[fi].Kind = dkDuration then   { read the stored minutes directly }
  begin
    if FFields[fi].Offset + 4 > RecLen then Exit;
    Move((PByte(@Rec) + FFields[fi].Offset)^, lv, 4);
    Exit(lv);
  end;
  if not IsNumericField(fi) then Exit;
  Val(EditText(fi, Rec, RecLen), v, code);
  if code = 0 then Result := v;
end;

procedure TDmxTemplate.SetReadOnly(fi: Integer; ro: Boolean);
begin
  if (fi >= 0) and (fi <= High(FFields)) then FFields[fi].ReadOnly := ro;
end;

procedure TDmxTemplate.CycleEnum(fi: Integer; var Rec; RecLen, dir: Integer);
var f: TDmxField; bytes: PByte; n: Integer;
begin
  f := FFields[fi];
  if not f.IsEnum then Exit;
  if Length(f.Choices) = 0 then Exit;
  bytes := PByte(@Rec) + f.Offset;
  n := 0; Move(bytes^, n, f.Size);
  n := (n + dir + Length(f.Choices)) mod Length(f.Choices);
  Move(n, bytes^, f.Size);
end;

procedure TDmxTemplate.ToggleCluster(fi: Integer; var Rec; RecLen: Integer);
var
  f, g: TDmxField;
  bytes: PByte;
  wv: Word;
  j: Integer;
begin
  f := FFields[fi];
  if f.Kind <> dkCluster then Exit;
  bytes := PByte(@Rec) + f.Offset;
  Move(bytes^, wv, 2);
  if f.IsRadio then
  begin
    { select this bit, clear the other radio bits in the same bank }
    for j := 0 to High(FFields) do
    begin
      g := FFields[j];
      if (g.Kind = dkCluster) and g.IsRadio and (g.Bank = f.Bank) then
        wv := wv and not (Word(1) shl g.Bit);
    end;
    wv := wv or (Word(1) shl f.Bit);
  end
  else
    wv := wv xor (Word(1) shl f.Bit);   { checkbox toggles }
  Move(wv, bytes^, 2);
end;

function TDmxTemplate.EditText(fi: Integer; const Rec; RecLen: Integer): string;
var
  f: TDmxField;
  bytes: PByte;
  s: shortstring;
  n: Integer;
  wv: Word; iv: SmallInt; lv: LongInt; rv: Double; hexv: QWord;
begin
  Result := '';
  f := FFields[fi];
  bytes := PByte(@Rec) + f.Offset;
  if f.Offset + f.Size > RecLen then Exit;
  case f.Kind of
    dkString:
      begin
        n := bytes^; if n > f.Width then n := f.Width;
        SetString(s, PChar(bytes + 1), n); Result := TrimRight(s);
      end;
    dkChar:
      begin
        SetString(s, PChar(bytes), f.Width);
        for n := 1 to Length(s) do if s[n] = #0 then s[n] := ' ';
        Result := TrimRight(s);
      end;
    dkBool:     if bytes^ <> 0 then Result := 'Y' else Result := 'N';
    dkByte:     Result := IntToStr(bytes^);
    dkShortInt: Result := IntToStr(ShortInt(bytes^));
    dkWord:     begin Move(bytes^, wv, 2); Result := IntToStr(wv); end;
    dkInteger:  begin Move(bytes^, iv, 2); Result := IntToStr(iv); end;
    dkLongInt:  begin Move(bytes^, lv, 4); Result := IntToStr(lv); end;
    dkReal:     begin Move(bytes^, rv, SizeOf(Double)); Str(rv:0:f.Decimals, Result); end;
    dkHex:
      begin
        hexv := 0; Move(bytes^, hexv, f.Size);
        Result := UpperCase(IntToHex(hexv, f.Width));
      end;
    dkDuration:
      begin
        Move(bytes^, lv, 4);
        Result := FormatDuration(lv);   { editable friendly form, e.g. 2h30m }
      end;
  end;
end;

procedure TDmxTemplate.StoreText(fi: Integer; var Rec; RecLen: Integer; const s: string);
var
  f: TDmxField;
  bytes: PByte;
  t: string;
  n, code: Integer;
  i64: Int64;
  wv: Word; iv: SmallInt; lv: LongInt; rv: Double; hexv: QWord;
begin
  f := FFields[fi];
  bytes := PByte(@Rec) + f.Offset;
  if f.Offset + f.Size > RecLen then Exit;
  t := s;
  case f.Kind of
    dkString:
      begin
        if f.Upper then t := UpperCase(t);
        if Length(t) > f.Width then t := Copy(t, 1, f.Width);
        bytes^ := Length(t);
        if Length(t) > 0 then Move(t[1], (bytes + 1)^, Length(t));
      end;
    dkChar:
      begin
        if f.Upper then t := UpperCase(t);
        for n := 0 to f.Width - 1 do
          if n < Length(t) then bytes[n] := Byte(t[n + 1]) else bytes[n] := Byte(' ');
      end;
    dkBool:
      if (t <> '') and (UpCase(t[1]) in ['Y', 'T', '1']) then bytes^ := 1 else bytes^ := 0;
    dkByte, dkShortInt, dkWord, dkInteger, dkLongInt:
      begin
        Val(t, i64, code); if code <> 0 then i64 := 0;
        if f.HasRange then
        begin
          if i64 < f.MinVal then i64 := f.MinVal;
          if i64 > f.MaxVal then i64 := f.MaxVal;
        end;
        case f.Kind of
          dkByte:     begin if i64 < 0 then i64 := 0; if i64 > 255 then i64 := 255; bytes^ := i64; end;
          dkShortInt: begin if i64 < -128 then i64 := -128; if i64 > 127 then i64 := 127; bytes^ := Byte(ShortInt(i64)); end;
          dkWord:     begin if i64 < 0 then i64 := 0; if i64 > 65535 then i64 := 65535; wv := i64; Move(wv, bytes^, 2); end;
          dkInteger:  begin if i64 < -32768 then i64 := -32768; if i64 > 32767 then i64 := 32767; iv := i64; Move(iv, bytes^, 2); end;
          dkLongInt:  begin lv := LongInt(i64); Move(lv, bytes^, 4); end;
        end;
      end;
    dkReal:
      begin
        t := StringReplace(t, ',', '.', [rfReplaceAll]);
        Val(t, rv, code); if code <> 0 then rv := 0;
        Move(rv, bytes^, SizeOf(Double));
      end;
    dkHex:
      begin
        if t = '' then t := '0';
        Val('$' + t, i64, code); if code <> 0 then i64 := 0;
        hexv := QWord(i64); Move(hexv, bytes^, f.Size);
      end;
    dkDuration:
      begin
        if not ParseDuration(t, lv) then lv := 0;
        Move(lv, bytes^, 4);
      end;
  end;
end;

function TDmxTemplate.AcceptsChar(fi: Integer; c: Char; pos: Integer): Boolean;
var f: TDmxField;
begin
  f := FFields[fi];
  case f.Kind of
    dkString, dkChar:
      if f.NumOnly then Result := (c in ['0'..'9', ' '])
      else Result := c >= ' ';
    { numeric fields also accept arithmetic-expression characters, so a value
      may be typed as a formula (e.g. (3+4)*2); it is evaluated on commit. }
    dkByte, dkWord:
      Result := (c in ['0'..'9']) or (c in ['+', '-', '*', '/', '%', '^', '(', ')', '|', ' ']);
    dkShortInt, dkInteger, dkLongInt:
      Result := (c in ['0'..'9']) or (c in ['+', '-', '*', '/', '%', '^', '(', ')', '|', ' ']);
    dkReal:
      Result := (c in ['0'..'9', '.']) or (c in ['+', '-', '*', '/', '%', '^', '(', ')', '|', ' ']);
    dkHex:
      Result := UpCase(c) in ['0'..'9', 'A'..'F'];
    dkDuration:
      Result := UpCase(c) in ['0'..'9', 'D', 'H', 'M', ':', '.', ' '];
    dkBool:
      Result := UpCase(c) in ['Y', 'N', 'T', 'F', '0', '1'];
  else
    Result := False;
  end;
end;

function TDmxTemplate.AcceptsEdit(fi: Integer; const buf: string; c: Char; pos: Integer): Boolean;
var
  f: TDmxField;
  cand: string;
  code: Integer;
  i64: Int64;
begin
  Result := AcceptsChar(fi, c, pos);
  if not Result then Exit;
  f := FFields[fi];
  { live upper-limit check: reject a keystroke that pushes the value past MaxVal.
    (MinVal cannot be enforced mid-entry — a partial value may be below it — so
    it is applied by StoreText on commit.) }
  if f.HasRange and (f.Kind in [dkByte, dkShortInt, dkWord, dkInteger, dkLongInt]) then
  begin
    cand := Copy(buf, 1, pos) + c + Copy(buf, pos + 1, Length(buf));
    if (cand <> '') and (cand <> '-') then
    begin
      Val(cand, i64, code);
      if (code = 0) and (i64 > f.MaxVal) then Result := False;
    end;
  end;
end;

function TDmxTemplate.ClearsOnFirstKey(fi: Integer): Boolean;
begin
  Result := (fi >= 0) and (fi <= High(FFields)) and
    (FFields[fi].Kind in [dkByte, dkShortInt, dkWord, dkInteger, dkLongInt, dkReal, dkHex, dkDuration]);
end;

procedure TDmxTemplate.SetRange(fi: Integer; AMin, AMax: Int64);
begin
  if (fi < 0) or (fi > High(FFields)) then Exit;
  FFields[fi].HasRange := True;
  FFields[fi].MinVal := AMin;
  FFields[fi].MaxVal := AMax;
end;

procedure TDmxTemplate.SetDateFields(monthFi, dayFi, yearFi: Integer);
begin
  SetRange(monthFi, 1, 12);
  SetRange(dayFi, 1, 31);
  if yearFi >= 0 then SetRange(yearFi, 0, 9999);
  { dates read best fully zero-filled: 03/07/1988, not  3/ 7/1988 }
  if (monthFi >= 0) and (monthFi <= High(FFields)) then FFields[monthFi].ZeroFill := True;
  if (dayFi >= 0) and (dayFi <= High(FFields)) then FFields[dayFi].ZeroFill := True;
  if (yearFi >= 0) and (yearFi <= High(FFields)) then FFields[yearFi].ZeroFill := True;
end;

procedure TDmxTemplate.SetTimeFields(hourFi, minFi: Integer; secFi: Integer = -1);
begin
  SetRange(hourFi, 0, 23);
  SetRange(minFi, 0, 59);
  if secFi >= 0 then SetRange(secFi, 0, 59);
  if (hourFi >= 0) and (hourFi <= High(FFields)) then FFields[hourFi].ZeroFill := True;
  if (minFi >= 0) and (minFi <= High(FFields)) then FFields[minFi].ZeroFill := True;
  if (secFi >= 0) and (secFi <= High(FFields)) then FFields[secFi].ZeroFill := True;
end;

procedure TDmxTemplate.SetShowZeroes(fi: Integer; show: Boolean);
begin
  if (fi < 0) or (fi > High(FFields)) then Exit;
  FFields[fi].ShowZeroes := show;
end;

procedure TDmxTemplate.SetShownWidth(fi: Integer; w: Integer);
begin
  if (fi < 0) or (fi > High(FFields)) then Exit;
  if w < 1 then w := 1;
  if w > FFields[fi].Width then w := FFields[fi].Width;
  FFields[fi].ShownWidth := w;
end;

procedure TDmxTemplate.Zeroize(fi: Integer; var Rec; RecLen: Integer);
var f: TDmxField; bytes: PByte; wv: Word;
begin
  if (fi < 0) or (fi > High(FFields)) then Exit;
  f := FFields[fi];
  if f.ReadOnly then Exit;
  bytes := PByte(@Rec) + f.Offset;
  if f.Offset + f.Size > RecLen then Exit;
  if f.Kind = dkCluster then
  begin
    { clear only this field's bit in the shared bank word }
    Move(bytes^, wv, 2);
    wv := wv and not (Word(1) shl f.Bit);
    Move(wv, bytes^, 2);
    Exit;
  end;
  if f.Size > 0 then FillChar(bytes^, f.Size, 0);
  { a range field zeroes to its minimum, not below it }
  if f.HasRange and (f.MinVal > 0) then StoreText(fi, Rec, RecLen, IntToStr(f.MinVal));
end;

procedure TDmxTemplate.ZeroizeRecord(var Rec; RecLen: Integer);
var i: Integer;
begin
  for i := 0 to High(FFields) do
    if not FFields[i].ReadOnly then Zeroize(i, Rec, RecLen);
end;

function TDmxTemplate.EnumMatch(fi: Integer; const Rec; RecLen: Integer; c: Char): Integer;
var f: TDmxField; bytes: PByte; n, i, cur: Integer;
begin
  Result := -1;
  f := FFields[fi];
  if not f.IsEnum then Exit;
  if Length(f.Choices) = 0 then Exit;
  bytes := PByte(@Rec) + f.Offset;
  cur := 0; Move(bytes^, cur, f.Size);
  { search forward from the choice after the current one, wrapping, so repeated
    presses cycle through all choices sharing the same first letter }
  for i := 1 to Length(f.Choices) do
  begin
    n := (cur + i) mod Length(f.Choices);
    if (f.Choices[n] <> '') and (UpCase(f.Choices[n][1]) = UpCase(c)) then
      Exit(n);
  end;
end;

procedure TDmxTemplate.SetEnumIndex(fi: Integer; var Rec; RecLen, idx: Integer);
var f: TDmxField; bytes: PByte;
begin
  f := FFields[fi];
  if not f.IsEnum then Exit;
  if (idx < 0) or (idx > High(f.Choices)) then Exit;
  bytes := PByte(@Rec) + f.Offset;
  Move(idx, bytes^, f.Size);
end;

end.
