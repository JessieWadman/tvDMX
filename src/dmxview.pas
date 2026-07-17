unit DmxView;
{ tvDMX-FP: TDmxBrowse - a scrolling record-browse view.

  Renders an array of fixed-size records through a TDmxTemplate: one record per
  row, the template supplying the columns. The current record/field cell is
  highlighted, and the view scrolls vertically (records) and horizontally (wide
  templates). Built directly on TView (not TListBox) for win64 reliability. }

{$mode objfpc}{$H-}

interface

uses
  Objects, Drivers, Views, DmxTempl, DmxData, DmxCalc;

const
  cmDmxAddRec = 2010;   { command: append/insert a record }
  cmDmxDelRec = 2011;   { command: delete the current record }

type
  PDmxBrowse = ^TDmxBrowse;
  TDmxBrowse = object(TView)
    Tmpl: TDmxTemplate;
    Data: TDmxData;       { the record store }
    RecSize: Integer;     { bytes per record }
    Header: string;       { optional column-header line (rendered at top) }
    Top: Integer;         { first visible record }
    HScroll: Integer;     { horizontal scroll offset (columns) }
    CurRec: Integer;      { selected record }
    CurField: Integer;    { selected field (column) }
    Editing: Boolean;
    EditBuf: string;
    EditPos: Integer;     { 0-based cursor within EditBuf }
    Modified: Boolean;
    Overtype: Boolean;    { Ins (while editing) toggles insert vs overtype }
    OnRecalc: TDmxRecalcProc;  { recompute derived fields after an edit/insert }
    constructor Init(var Bounds: TRect; ATmpl: TDmxTemplate; AData: TDmxData;
      const AHeader: string);
    function Count: Integer;
    function DataRows: Integer;
    function RecPtr(i: Integer): PByte;
    procedure EnsureVisible;
    procedure MoveRec(delta: Integer);
    procedure MoveField(delta: Integer);
    procedure BeginEdit(const StartCh: string);
    procedure CommitEdit;
    procedure CancelEdit;
    procedure InsertRec;
    procedure DeleteRec;
    { edit buffer windowed into `w` columns around the cursor, padded with
      `fill`, with ◄/► markers when clipped; scroll = window's left offset }
    function EditWindow(w: Integer; fill: Char; out scroll: Integer): string;
    procedure Draw; virtual;
    procedure HandleEvent(var Event: TEvent); virtual;
  end;

implementation

const
  caNormal = $1F;   { white on blue }
  caHeader = $1E;   { yellow on blue }
  caCursor = $70;   { black on grey (current cell) }
  caEdit   = $2F;   { white on green (cell being edited) }

constructor TDmxBrowse.Init(var Bounds: TRect; ATmpl: TDmxTemplate;
  AData: TDmxData; const AHeader: string);
begin
  inherited Init(Bounds);
  Options := Options or ofSelectable or ofFirstClick;
  GrowMode := gfGrowHiX or gfGrowHiY;
  EventMask := EventMask or evMouseDown;
  Tmpl := ATmpl;
  Data := AData;
  RecSize := AData.RecSize;
  Header := AHeader;
  Top := 0;
  HScroll := 0;
  CurRec := 0;
  CurField := 0;
end;

function TDmxBrowse.Count: Integer;
begin
  Result := Data.Count;
end;

function TDmxBrowse.DataRows: Integer;
begin
  Result := Size.Y;
  if Header <> '' then Dec(Result);
  if Result < 1 then Result := 1;
end;

function TDmxBrowse.RecPtr(i: Integer): PByte;
begin
  Result := PByte(Data.Rec(i));
end;

procedure TDmxBrowse.EnsureVisible;
var f: TDmxField;
begin
  { vertical }
  if CurRec < Top then Top := CurRec;
  if CurRec >= Top + DataRows then Top := CurRec - DataRows + 1;
  if Top < 0 then Top := 0;
  { horizontal: keep the current field in view }
  if (CurField >= 0) and (CurField < Tmpl.FieldCount) then
  begin
    f := Tmpl.Field(CurField);
    if f.DispX < HScroll then HScroll := f.DispX;
    if f.DispX + f.Width > HScroll + Size.X then
      HScroll := f.DispX + f.Width - Size.X;
    if HScroll < 0 then HScroll := 0;
  end;
end;

procedure TDmxBrowse.MoveRec(delta: Integer);
begin
  if Editing then CommitEdit;
  CurRec := CurRec + delta;
  if CurRec < 0 then CurRec := 0;
  if CurRec > Count - 1 then CurRec := Count - 1;
  EnsureVisible;
  DrawView;
end;

procedure TDmxBrowse.MoveField(delta: Integer);
begin
  if Editing then CommitEdit;
  CurField := CurField + delta;
  if CurField < 0 then CurField := 0;
  if CurField > Tmpl.FieldCount - 1 then CurField := Tmpl.FieldCount - 1;
  EnsureVisible;
  DrawView;
end;

procedure TDmxBrowse.BeginEdit(const StartCh: string);
begin
  if (Count = 0) or not Tmpl.IsEditable(CurField) then Exit;
  { enum & cluster fields are picked (Space / +/- / mnemonic), not text-edited }
  if Tmpl.IsEnumField(CurField) or Tmpl.IsClusterField(CurField) then Exit;
  Editing := True;
  if StartCh = '' then
    EditBuf := Tmpl.EditText(CurField, RecPtr(CurRec)^, RecSize)
  else
    EditBuf := StartCh;
  EditPos := Length(EditBuf);
  DrawView;
end;

procedure TDmxBrowse.CommitEdit;
begin
  if not Editing then Exit;
  Editing := False;
  { a numeric field entered as a formula is evaluated before storing }
  if Tmpl.IsNumericField(CurField) then
    EditBuf := EvalToText(EditBuf, Tmpl.Field(CurField).Decimals);
  Tmpl.StoreText(CurField, RecPtr(CurRec)^, RecSize, EditBuf);
  Modified := True;
  EditBuf := '';
  if Assigned(OnRecalc) then OnRecalc(Tmpl, RecPtr(CurRec), RecSize);
  DrawView;
end;

procedure TDmxBrowse.CancelEdit;
begin
  if not Editing then Exit;
  Editing := False;
  EditBuf := '';
  DrawView;
end;

procedure TDmxBrowse.InsertRec;
begin
  if Editing then CommitEdit;
  CurRec := Data.Append;     { new blank record at the end }
  Modified := True;
  EnsureVisible;
  DrawView;
end;

procedure TDmxBrowse.DeleteRec;
begin
  if Count = 0 then Exit;
  if Editing then CancelEdit;
  Data.DeleteAt(CurRec);
  if CurRec >= Count then CurRec := Count - 1;
  if CurRec < 0 then CurRec := 0;
  Modified := True;
  EnsureVisible;
  DrawView;
end;

function TDmxBrowse.EditWindow(w: Integer; fill: Char; out scroll: Integer): string;
const chLeft = #17; chRight = #16;   { ◄ ► }
begin
  if w < 1 then w := 1;
  scroll := 0;
  if EditPos >= w then scroll := EditPos - w + 1;   { keep the caret in view }
  Result := Copy(EditBuf, scroll + 1, w);
  while Length(Result) < w do Result := Result + fill;
  if scroll > 0 then Result[1] := chLeft;
  if Length(EditBuf) - scroll > w then Result[w] := chRight;
end;

procedure TDmxBrowse.Draw;
var
  B: TDrawBuffer;
  y, row, ri: Integer;
  line: string;
  f: TDmxField;
  cellText: string;
  fx, escroll: Integer;
  focused: Boolean;

  function Slice(const s: string): string;   { apply horizontal scroll }
  begin
    Result := Copy(s, HScroll + 1, Size.X);
  end;

begin
  focused := GetState(sfFocused);

  { header row }
  y := 0;
  if Header <> '' then
  begin
    MoveChar(B[0], ' ', caHeader, Size.X);
    MoveStr(B[0], Slice(Header), caHeader);
    WriteLine(0, 0, Size.X, 1, B);
    y := 1;
  end;

  for row := 0 to DataRows - 1 do
  begin
    ri := Top + row;
    MoveChar(B[0], ' ', caNormal, Size.X);
    if (ri >= 0) and (ri < Count) then
    begin
      line := Tmpl.Render(RecPtr(ri)^, RecSize);
      MoveStr(B[0], Slice(line), caNormal);
      { highlight / edit the current cell }
      if focused and (ri = CurRec) and
         (CurField >= 0) and (CurField < Tmpl.FieldCount) then
      begin
        f := Tmpl.Field(CurField);
        fx := f.DispX - HScroll;
        if Editing then
          cellText := EditWindow(f.Width, ' ', escroll)
        else
          cellText := Copy(line, f.DispX + 1, f.Width);
        if (fx + f.Width > 0) and (fx < Size.X) then
        begin
          if fx < 0 then
          begin
            cellText := Copy(cellText, 1 - fx, f.Width + fx);
            fx := 0;
          end;
          if Editing then MoveStr(B[fx], cellText, caEdit)
          else MoveStr(B[fx], cellText, caCursor);
        end;
      end;
    end;
    WriteLine(0, y + row, Size.X, 1, B);
  end;

  { hardware caret while editing }
  if Editing and (CurField >= 0) and (CurField < Tmpl.FieldCount) then
  begin
    f := Tmpl.Field(CurField);
    EditWindow(f.Width, ' ', escroll);
    fx := f.DispX - HScroll + escroll;
    row := CurRec - Top + (Size.Y - DataRows);   { +1 if a header is present }
    if (fx >= 0) and (fx < Size.X) then
    begin
      SetCursor(fx, row);
      ShowCursor;
      if Overtype then BlockCursor else NormalCursor;   { block = overtype }
    end
    else
      HideCursor;
  end
  else
    HideCursor;
end;

procedure TDmxBrowse.HandleEvent(var Event: TEvent);
var
  p: TPoint;
  ri, col, fi, hdr: Integer;
  c: Char;
begin
  if Event.What = evCommand then
  begin
    case Event.Command of
      cmDmxAddRec: begin InsertRec; ClearEvent(Event); Exit; end;
      cmDmxDelRec: begin DeleteRec; ClearEvent(Event); Exit; end;
    end;
  end;

  if Event.What = evMouseDown then
  begin
    if Editing then CommitEdit;
    MakeLocal(Event.Where, p);
    hdr := 0; if Header <> '' then hdr := 1;
    ri := Top + (p.Y - hdr);
    if (p.Y >= hdr) and (ri >= 0) and (ri < Count) then
    begin
      CurRec := ri;
      col := HScroll + p.X;
      fi := Tmpl.FieldAtDisplayCol(col);
      if fi >= 0 then CurField := fi;
      EnsureVisible;
      DrawView;
    end;
    ClearEvent(Event);
    Exit;
  end;

  if Event.What = evKeyDown then
  begin
    { --- editing mode --- }
    if Editing then
    begin
      case Event.KeyCode of
        kbEnter: begin CommitEdit; ClearEvent(Event); Exit; end;
        kbEsc:   begin CancelEdit; ClearEvent(Event); Exit; end;
        kbUp:    begin MoveRec(-1); ClearEvent(Event); Exit; end;
        kbDown:  begin MoveRec(1);  ClearEvent(Event); Exit; end;
        kbTab:   begin MoveField(1); ClearEvent(Event); Exit; end;
        kbLeft:  begin if EditPos > 0 then Dec(EditPos); DrawView; ClearEvent(Event); Exit; end;
        kbRight: begin if EditPos < Length(EditBuf) then Inc(EditPos); DrawView; ClearEvent(Event); Exit; end;
        kbHome:  begin EditPos := 0; DrawView; ClearEvent(Event); Exit; end;
        kbEnd:   begin EditPos := Length(EditBuf); DrawView; ClearEvent(Event); Exit; end;
        kbBack:
          begin
            if EditPos > 0 then
            begin
              Delete(EditBuf, EditPos, 1); Dec(EditPos);
            end;
            DrawView; ClearEvent(Event); Exit;
          end;
        kbDel:
          begin
            if EditPos < Length(EditBuf) then Delete(EditBuf, EditPos + 1, 1);
            DrawView; ClearEvent(Event); Exit;
          end;
        kbIns:
          begin Overtype := not Overtype; DrawView; ClearEvent(Event); Exit; end;
      end;
      c := Event.CharCode;
      if (c >= ' ') and Tmpl.AcceptsEdit(CurField, EditBuf, c, EditPos) and
         (Length(EditBuf) < Tmpl.MaxEditLen(CurField)) then
      begin
        if Overtype and (EditPos < Length(EditBuf)) then
          EditBuf[EditPos + 1] := c
        else
          Insert(c, EditBuf, EditPos + 1);
        Inc(EditPos);
        DrawView; ClearEvent(Event); Exit;
      end;
      ClearEvent(Event); Exit;   { swallow other keys while editing }
    end;

    { --- browse mode --- }
    case Event.KeyCode of
      kbUp:    begin MoveRec(-1); ClearEvent(Event); Exit; end;
      kbDown:  begin MoveRec(1);  ClearEvent(Event); Exit; end;
      kbLeft:  begin MoveField(-1); ClearEvent(Event); Exit; end;
      kbRight: begin MoveField(1);  ClearEvent(Event); Exit; end;
      kbTab:   begin MoveField(1);  ClearEvent(Event); Exit; end;
      kbPgUp:  begin MoveRec(-DataRows); ClearEvent(Event); Exit; end;
      kbPgDn:  begin MoveRec(DataRows);  ClearEvent(Event); Exit; end;
      kbHome:  begin CurRec := 0; EnsureVisible; DrawView; ClearEvent(Event); Exit; end;
      kbEnd:   begin CurRec := Count - 1; EnsureVisible; DrawView; ClearEvent(Event); Exit; end;
      kbIns:   begin InsertRec; ClearEvent(Event); Exit; end;
      kbEnter: begin BeginEdit(''); ClearEvent(Event); Exit; end;
      kbCtrlT:                       { zeroize current field }
        if Count > 0 then
        begin
          Tmpl.Zeroize(CurField, RecPtr(CurRec)^, RecSize); Modified := True;
          if Assigned(OnRecalc) then OnRecalc(Tmpl, RecPtr(CurRec), RecSize);
          DrawView; ClearEvent(Event); Exit;
        end;
      kbCtrlY:                       { zeroize whole record }
        if Count > 0 then
        begin
          Tmpl.ZeroizeRecord(RecPtr(CurRec)^, RecSize); Modified := True;
          if Assigned(OnRecalc) then OnRecalc(Tmpl, RecPtr(CurRec), RecSize);
          DrawView; ClearEvent(Event); Exit;
        end;
    end;
    c := Event.CharCode;
    { enum / cluster interaction (Space toggles/cycles; letter = mnemonic pick) }
    if (Count > 0) and Tmpl.IsClusterField(CurField) and (c = ' ') then
    begin
      Tmpl.ToggleCluster(CurField, RecPtr(CurRec)^, RecSize); Modified := True;
      DrawView; ClearEvent(Event); Exit;
    end;
    if (Count > 0) and Tmpl.IsEnumField(CurField) then
    begin
      if c in [' ', '+', '='] then
      begin
        Tmpl.CycleEnum(CurField, RecPtr(CurRec)^, RecSize, 1); Modified := True;
        DrawView; ClearEvent(Event); Exit;
      end;
      if c = '-' then
      begin
        Tmpl.CycleEnum(CurField, RecPtr(CurRec)^, RecSize, -1); Modified := True;
        DrawView; ClearEvent(Event); Exit;
      end;
      if UpCase(c) in ['A'..'Z', '0'..'9'] then
      begin
        fi := Tmpl.EnumMatch(CurField, RecPtr(CurRec)^, RecSize, c);
        if fi >= 0 then
        begin
          Tmpl.SetEnumIndex(CurField, RecPtr(CurRec)^, RecSize, fi); Modified := True;
          DrawView;
        end;
        ClearEvent(Event); Exit;
      end;
    end;
    if (c >= ' ') and Tmpl.IsEditable(CurField) and Tmpl.AcceptsChar(CurField, c, 0) then
    begin
      BeginEdit(c);
      ClearEvent(Event); Exit;
    end;
  end;

  inherited HandleEvent(Event);
end;

end.
