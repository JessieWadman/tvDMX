unit DmxForm;
{ tvDMX-FP: TDmxForm - a single-record data-entry form.

  Lays one record out in two dimensions per a multi-line template: literal text
  is the label/mask, field runs are the entry slots. The current field is always
  in edit mode (type straight into it); Tab / Enter / arrows move between fields.
  Built on TView (win64-safe). Reuses the engine's per-type edit/validate. }

{$mode objfpc}{$H-}

interface

uses
  Objects, Drivers, Views, Dialogs, MsgBox, DmxTempl, DmxCalc;

type
  PDmxForm = ^TDmxForm;
  TDmxForm = object(TView)
    Tmpl: TDmxTemplate;
    Data: PByte;          { the (single) record buffer }
    RecLen: Integer;
    Top: Integer;         { first visible form row }
    CurField: Integer;
    Editing: Boolean;
    EditBuf: string;
    EditPos: Integer;
    Modified: Boolean;
    FirstKey: Boolean;    { next typed char replaces the value (numeric fields) }
    Overtype: Boolean;    { Ins toggles insert vs overtype editing }
    ReleaseAtEnds: Boolean; { Tab past the last/first field yields focus to the
                             owner (so the form sits naturally inside a dialog) }
    OnRecalc: TDmxRecalcProc;  { recompute derived fields after a committed edit }
    constructor Init(var Bounds: TRect; ATmpl: TDmxTemplate; AData: Pointer;
      ARecLen: Integer);
    procedure FirstEditable;
    function NextEditable(from, dir: Integer): Integer;
    procedure GotoField(fi: Integer);
    procedure BeginEdit;
    procedure CommitEdit;
    procedure CancelEdit;
    procedure EnsureVisible;
    function FieldDisplay(fi: Integer): string;
    { the edit buffer windowed into `w` columns around the cursor, padded with
      `fill`, with ◄/► markers when text is clipped; caretCol = cursor column }
    function EditWindow(w: Integer; fill: Char; out caretCol: Integer): string;
    { pop up a roomy single-field editor (up to 255 chars) for the current field }
    procedure PopupEdit;
    procedure Draw; virtual;
    procedure HandleEvent(var Event: TEvent); virtual;
    procedure SetState(AState: Word; Enable: Boolean); virtual;
  end;

implementation

const
  caLabel  = $1F;   { white on blue  - literal labels }
  caField  = $1E;   { yellow on blue - other field values }
  caCursor = $70;   { black on grey  - current field, not editing }
  caEdit   = $2F;   { white on green - current field being edited }

constructor TDmxForm.Init(var Bounds: TRect; ATmpl: TDmxTemplate;
  AData: Pointer; ARecLen: Integer);
begin
  inherited Init(Bounds);
  Options := Options or ofSelectable or ofFirstClick;
  GrowMode := gfGrowHiX or gfGrowHiY;
  EventMask := EventMask or evMouseDown;
  Tmpl := ATmpl;
  Data := PByte(AData);
  RecLen := ARecLen;
  Top := 0;
  CurField := 0;
  Editing := False;
  FirstEditable;
end;

function TDmxForm.NextEditable(from, dir: Integer): Integer;
var i: Integer;
begin
  i := from;
  repeat
    i := i + dir;
  until (i < 0) or (i >= Tmpl.FieldCount) or Tmpl.IsEditable(i);
  if (i >= 0) and (i < Tmpl.FieldCount) and Tmpl.IsEditable(i) then
    Result := i
  else
    Result := from;
end;

procedure TDmxForm.FirstEditable;
var i: Integer;
begin
  for i := 0 to Tmpl.FieldCount - 1 do
    if Tmpl.IsEditable(i) then
    begin
      CurField := i;
      EnsureVisible;
      BeginEdit;
      Exit;
    end;
end;

procedure TDmxForm.EnsureVisible;
var y: Integer;
begin
  if (CurField < 0) or (CurField >= Tmpl.FieldCount) then Exit;
  y := Tmpl.Field(CurField).DispY;
  if y < Top then Top := y;
  if y >= Top + Size.Y then Top := y - Size.Y + 1;
  if Top < 0 then Top := 0;
end;

procedure TDmxForm.BeginEdit;
begin
  Editing := False;
  if not Tmpl.IsEditable(CurField) then Exit;
  { enum & cluster fields are changed with Space, not text-edited }
  if Tmpl.IsEnumField(CurField) or Tmpl.IsClusterField(CurField) then Exit;
  Editing := True;
  EditBuf := Tmpl.EditText(CurField, Data^, RecLen);
  EditPos := Length(EditBuf);
  { first keystroke into a numeric/hex field replaces the loaded value }
  FirstKey := Tmpl.ClearsOnFirstKey(CurField);
end;

procedure TDmxForm.CommitEdit;
begin
  if not Editing then Exit;
  Editing := False;
  { a numeric field entered as a formula is evaluated before storing }
  if Tmpl.IsNumericField(CurField) then
    EditBuf := EvalToText(EditBuf, Tmpl.Field(CurField).Decimals);
  Tmpl.StoreText(CurField, Data^, RecLen, EditBuf);
  Modified := True;
  EditBuf := '';
  if Assigned(OnRecalc) then OnRecalc(Tmpl, Data, RecLen);
end;

procedure TDmxForm.CancelEdit;
begin
  Editing := False;
  EditBuf := '';
end;

procedure TDmxForm.PopupEdit;
var s, cap: string;
begin
  if not Tmpl.IsEditable(CurField) then Exit;
  if Tmpl.IsEnumField(CurField) or Tmpl.IsClusterField(CurField) then Exit;
  if Editing then CommitEdit;
  s := Tmpl.EditText(CurField, Data^, RecLen);
  cap := Tmpl.Field(CurField).Name;
  if cap = '' then cap := 'Value:';
  if InputBox('Edit field', cap, s, 255) = cmOK then
  begin
    if Tmpl.IsNumericField(CurField) then
      s := EvalToText(s, Tmpl.Field(CurField).Decimals);
    Tmpl.StoreText(CurField, Data^, RecLen, s);
    Modified := True;
  end;
  BeginEdit;
  DrawView;
end;

{ commit the in-progress edit when focus leaves the form (e.g. clicking a
  dialog button) so nothing typed is lost }
procedure TDmxForm.SetState(AState: Word; Enable: Boolean);
begin
  if (AState and sfFocused <> 0) and not Enable and Editing then CommitEdit;
  inherited SetState(AState, Enable);
end;

procedure TDmxForm.GotoField(fi: Integer);
begin
  if Editing then CommitEdit;
  CurField := fi;
  EnsureVisible;
  BeginEdit;
  DrawView;
end;

function TDmxForm.FieldDisplay(fi: Integer): string;
var
  s: string;
  i: Integer;
  k: TDmxKind;
begin
  s := Tmpl.FormatField(fi, Data^, RecLen);
  k := Tmpl.Field(fi).Kind;
  if k in [dkString, dkChar] then
    for i := 1 to Length(s) do
      if s[i] = ' ' then s[i] := '_';   { entry-slot look }
  Result := s;
end;

function TDmxForm.EditWindow(w: Integer; fill: Char; out caretCol: Integer): string;
const chLeft = #17; chRight = #16;   { ◄ ► }
var scroll: Integer;
begin
  if w < 1 then w := 1;
  scroll := 0;
  if EditPos >= w then scroll := EditPos - w + 1;   { keep the caret in view }
  Result := Copy(EditBuf, scroll + 1, w);
  while Length(Result) < w do Result := Result + fill;
  if scroll > 0 then Result[1] := chLeft;                     { more to the left }
  if Length(EditBuf) - scroll > w then Result[w] := chRight;  { more to the right }
  caretCol := EditPos - scroll;
end;

procedure TDmxForm.Draw;
var
  B: TDrawBuffer;
  y, row, si, x: Integer;
  seg: TDmxSegment;
  f: TDmxField;
  txt: string;
  focused: Boolean;
  caret: Integer;

  procedure Put(col: Integer; const s: string; a: Byte);
  var start, cut: Integer; t: string;
  begin
    t := s; start := col;
    if start < 0 then begin cut := 1 - start; t := Copy(t, cut + 1, Length(t)); start := 0; end;
    if (start < Size.X) and (t <> '') then
    begin
      if start + Length(t) > Size.X then t := Copy(t, 1, Size.X - start);
      if t <> '' then MoveStr(B[start], t, a);
    end;
  end;

begin
  focused := GetState(sfFocused);
  for y := 0 to Size.Y - 1 do
  begin
    row := Top + y;
    MoveChar(B[0], ' ', caLabel, Size.X);
    for si := 0 to Tmpl.SegCount - 1 do
    begin
      seg := Tmpl.Seg(si);
      if seg.Row <> row then Continue;
      case seg.Kind of
        skLiteral: Put(seg.X, seg.Text, caLabel);
        skDelim:   Put(seg.X, seg.Text, caLabel);
        skField:
          begin
            f := Tmpl.Field(seg.Field);
            if Editing and (seg.Field = CurField) then
            begin
              txt := EditWindow(f.Width, '_', caret);
              Put(seg.X, txt, caEdit);
            end
            else if focused and (seg.Field = CurField) then
              Put(seg.X, Copy(FieldDisplay(seg.Field), 1, f.Width), caCursor)
            else
              Put(seg.X, Copy(FieldDisplay(seg.Field), 1, f.Width), caField);
          end;
      end;
    end;
    WriteLine(0, y, Size.X, 1, B);
  end;

  { caret while editing }
  if Editing and (CurField >= 0) and (CurField < Tmpl.FieldCount) then
  begin
    f := Tmpl.Field(CurField);
    EditWindow(f.Width, '_', caret);   { windowed caret column }
    x := f.DispX + caret;
    y := f.DispY - Top;
    if (x >= 0) and (x < Size.X) and (y >= 0) and (y < Size.Y) then
    begin
      SetCursor(x, y);
      ShowCursor;
      if Overtype then BlockCursor else NormalCursor;   { block = overtype }
    end
    else
      HideCursor;
  end
  else
    HideCursor;
end;

procedure TDmxForm.HandleEvent(var Event: TEvent);
var
  p: TPoint;
  si, fi: Integer;
  seg: TDmxSegment;
  c: Char;
begin
  if Event.What = evMouseDown then
  begin
    MakeLocal(Event.Where, p);
    fi := -1;
    for si := 0 to Tmpl.SegCount - 1 do
    begin
      seg := Tmpl.Seg(si);
      if (seg.Kind = skField) and (seg.Row = Top + p.Y) and
         (p.X >= seg.X) and (p.X < seg.X + Tmpl.Field(seg.Field).Width) and
         Tmpl.IsEditable(seg.Field) then
      begin
        fi := seg.Field; Break;
      end;
    end;
    if fi >= 0 then GotoField(fi);
    ClearEvent(Event);
    Exit;
  end;

  if Event.What = evKeyDown then
  begin
    case Event.KeyCode of
      kbEnter, kbTab, kbDown:
        begin
          fi := NextEditable(CurField, 1);
          if (fi <> CurField) or (Event.KeyCode = kbDown) then
            begin GotoField(fi); ClearEvent(Event); Exit; end;
          if ReleaseAtEnds then   { at last field: hand Tab/Enter to the dialog }
            begin CommitEdit; inherited HandleEvent(Event); Exit; end;
          GotoField(fi); ClearEvent(Event); Exit;
        end;
      kbShiftTab, kbUp:
        begin
          fi := NextEditable(CurField, -1);
          if (fi <> CurField) or (Event.KeyCode = kbUp) then
            begin GotoField(fi); ClearEvent(Event); Exit; end;
          if ReleaseAtEnds then
            begin CommitEdit; inherited HandleEvent(Event); Exit; end;
          GotoField(fi); ClearEvent(Event); Exit;
        end;
      kbEsc:
        begin CancelEdit; BeginEdit; DrawView; ClearEvent(Event); Exit; end;
      kbLeft:
        begin if EditPos > 0 then Dec(EditPos); DrawView; ClearEvent(Event); Exit; end;
      kbRight:
        begin if EditPos < Length(EditBuf) then Inc(EditPos); DrawView; ClearEvent(Event); Exit; end;
      kbHome:
        begin EditPos := 0; DrawView; ClearEvent(Event); Exit; end;
      kbEnd:
        begin EditPos := Length(EditBuf); DrawView; ClearEvent(Event); Exit; end;
      kbBack:
        begin
          if Editing and (EditPos > 0) then begin Delete(EditBuf, EditPos, 1); Dec(EditPos); end;
          DrawView; ClearEvent(Event); Exit;
        end;
      kbDel:
        begin
          if Editing and (EditPos < Length(EditBuf)) then Delete(EditBuf, EditPos + 1, 1);
          DrawView; ClearEvent(Event); Exit;
        end;
      kbIns:
        begin Overtype := not Overtype; DrawView; ClearEvent(Event); Exit; end;
      kbCtrlF:   { pop up a roomy editor for the current field }
        begin PopupEdit; ClearEvent(Event); Exit; end;
      kbCtrlT:   { zeroize the current field }
        begin
          CancelEdit;
          Tmpl.Zeroize(CurField, Data^, RecLen); Modified := True;
          BeginEdit; DrawView; ClearEvent(Event); Exit;
        end;
      kbCtrlY:   { zeroize the whole record }
        begin
          CancelEdit;
          Tmpl.ZeroizeRecord(Data^, RecLen); Modified := True;
          BeginEdit; DrawView; ClearEvent(Event); Exit;
        end;
    end;
    c := Event.CharCode;
    { enum / cluster: Space changes the value in place; a letter jumps to the
      matching choice (mnemonic pick) }
    if not Editing then
    begin
      if Tmpl.IsClusterField(CurField) and (c = ' ') then
      begin
        Tmpl.ToggleCluster(CurField, Data^, RecLen); Modified := True;
        DrawView; ClearEvent(Event); Exit;
      end;
      if Tmpl.IsEnumField(CurField) and (c in [' ', '+', '=']) then
      begin
        Tmpl.CycleEnum(CurField, Data^, RecLen, 1); Modified := True;
        DrawView; ClearEvent(Event); Exit;
      end;
      if Tmpl.IsEnumField(CurField) and (c = '-') then
      begin
        Tmpl.CycleEnum(CurField, Data^, RecLen, -1); Modified := True;
        DrawView; ClearEvent(Event); Exit;
      end;
      if Tmpl.IsEnumField(CurField) and (UpCase(c) in ['A'..'Z', '0'..'9']) then
      begin
        fi := Tmpl.EnumMatch(CurField, Data^, RecLen, c);
        if fi >= 0 then
        begin
          Tmpl.SetEnumIndex(CurField, Data^, RecLen, fi); Modified := True;
          DrawView;
        end;
        ClearEvent(Event); Exit;
      end;
    end;
    if Editing and (c >= ' ') and Tmpl.AcceptsEdit(CurField, EditBuf, c, EditPos) then
    begin
      { first keystroke into a numeric field clears the loaded value }
      if FirstKey then
      begin
        FirstKey := False;
        if c in ['0'..'9', '-', '.'] then begin EditBuf := ''; EditPos := 0; end;
      end;
      if Length(EditBuf) < Tmpl.MaxEditLen(CurField) then
      begin
        if Overtype and (EditPos < Length(EditBuf)) then
          EditBuf[EditPos + 1] := c
        else
          Insert(c, EditBuf, EditPos + 1);
        Inc(EditPos);
        DrawView;
      end;
      ClearEvent(Event); Exit;
    end;
    FirstKey := False;
    if c >= ' ' then begin ClearEvent(Event); Exit; end;   { swallow stray keys }
  end;

  inherited HandleEvent(Event);
end;

end.
