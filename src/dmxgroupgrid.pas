unit DmxGroupGrid;
{ tvDMX-FP: TDmxGroupGrid - a grouped matrix view over a TDmxData record store.

  Records are grouped into an outline tree by one or more key fields, a set of
  value columns is rolled up (summed) into the group rows, and the whole thing
  is drawn with a frozen label column on the left, the value columns in the
  middle (horizontally scrollable), a frozen per-row Total on the right, and a
  pinned grand-totals footer along the bottom.

  It is powered by the picture template: value cells are formatted and parsed by
  their template fields (so e.g. dkDuration cells show 2h30m and accept "2h 30m"),
  and leaf cells are editable in place with the roll-ups recomputed live. Group
  rows collapse/expand. The underlying store stays a flat list of leaf records,
  so persistence and reporting are unaffected. }

{$mode objfpc}{$H-}

interface

uses
  SysUtils, Objects, Drivers, Views, DmxTempl, DmxData;

type
  { supplies a display label for a key value at grouping `level`, given a
    representative record (so e.g. a project name can be looked up with its
    client, read from the record) }
  TDmxGroupLabel = function(level: Integer; const keyValue: string; rec: Integer): string;
  { notified after an edit changes the data }
  TDmxGridNotify = procedure;

  TGGNode = record
    Level: Integer;            { 0..High(KeyFields); the last is the leaf }
    Indent: Integer;           { display indent (columns) }
    RecIdx: Integer;           { leaf: record index in Data; group: -1 }
    Caption: string;
    Vals: array of Double;     { rolled-up value per value column }
    Total: Double;
    Parent: Integer;           { node index, -1 for a top group }
    HasKids: Boolean;
    Collapsed: Boolean;
    Hidden: Boolean;           { inside a collapsed ancestor }
  end;

  PDmxGroupGrid = ^TDmxGroupGrid;
  TDmxGroupGrid = object(TView)
    Tmpl: TDmxTemplate;
    Data: TDmxData;
    KeyFields: array of Integer;   { grouping columns, outer..inner (last=leaf) }
    ValFields: array of Integer;   { value columns to show + roll up }
    ValHeads: array of string;     { captions for the value columns }
    LabelHead: string;             { caption for the frozen label column }
    LabelWidth: Integer;
    ColWidth: Integer;
    OnLabel: TDmxGroupLabel;
    OnChanged: TDmxGridNotify;
    { runtime state }
    Nodes: array of TGGNode;
    Vis: array of Integer;         { node indexes currently visible, in order }
    Grand: array of Double;        { column grand totals }
    GrandTotal: Double;
    CurVis: Integer;               { cursor row (index into Vis) }
    CurCol: Integer;               { cursor value column (index into ValFields) }
    Top, HCol: Integer;            { vertical / horizontal scroll }
    Editing: Boolean;
    EditBuf: string;
    EditPos: Integer;
    constructor Init(var Bounds: TRect; ATmpl: TDmxTemplate; AData: TDmxData;
      const AKeys, AVals: array of Integer);
    function DataRows: Integer;     { visible node rows (Size.Y minus header+footer) }
    function VisCols: Integer;      { value columns that fit }
    function LeafField: Integer;    { the innermost key field (leaf label) }
    procedure Rebuild;             { rebuild the whole tree from Data }
    procedure Recompute;           { re-sum roll-ups without rebuilding the tree }
    procedure RebuildVisible;      { flatten the tree honouring collapse }
    procedure EnsureVisible;
    procedure MoveCur(dRow, dCol: Integer);
    procedure ToggleCollapse;
    procedure ExpandAll;
    procedure CollapseAll;
    procedure BeginEdit(const startCh: string);
    procedure CommitEdit;
    procedure CancelEdit;
    procedure Draw; virtual;
    procedure HandleEvent(var Event: TEvent); virtual;
  end;

implementation

const
  caHeader   = $30;   { black on cyan }
  caGroup0   = $1F;   { bright white on blue }
  caGroup1   = $1B;   { cyan on blue }
  caLeaf     = $1F;   { white on blue }
  caGroupVal = $1A;   { green on blue - roll-up figures }
  caLeafVal  = $1F;   { white }
  caTotalCol = $1E;   { yellow - the Total column }
  caCursor   = $70;   { black on grey - current editable cell }
  caEdit     = $2F;   { white on green - cell being edited }
  caFooter   = $4F;   { white on red - the TOTAL band }

constructor TDmxGroupGrid.Init(var Bounds: TRect; ATmpl: TDmxTemplate;
  AData: TDmxData; const AKeys, AVals: array of Integer);
var i: Integer;
begin
  inherited Init(Bounds);
  Options := Options or ofSelectable or ofFirstClick;
  GrowMode := gfGrowHiX or gfGrowHiY;
  EventMask := EventMask or evMouseDown;
  Tmpl := ATmpl;
  Data := AData;
  SetLength(KeyFields, Length(AKeys));
  for i := 0 to High(AKeys) do KeyFields[i] := AKeys[i];
  SetLength(ValFields, Length(AVals));
  SetLength(ValHeads, Length(AVals));
  for i := 0 to High(AVals) do ValFields[i] := AVals[i];
  SetLength(Grand, Length(AVals));
  LabelWidth := 24;
  ColWidth := 8;
  LabelHead := '';
  CurVis := 0; CurCol := 0; Top := 0; HCol := 0;
  Editing := False;
  Rebuild;
end;

function TDmxGroupGrid.LeafField: Integer;
begin
  Result := KeyFields[High(KeyFields)];
end;

function TDmxGroupGrid.DataRows: Integer;
begin
  Result := Size.Y - 2;         { header + footer }
  if Result < 1 then Result := 1;
end;

function TDmxGroupGrid.VisCols: Integer;
begin
  Result := (Size.X - LabelWidth - ColWidth) div ColWidth;   { minus Total col }
  if Result < 1 then Result := 1;
end;

{ read a record's key value at grouping `lvl` }
function KeyAt(G: PDmxGroupGrid; rec, lvl: Integer): string;
begin
  Result := '';
  if (rec < 0) or (rec >= G^.Data.Count) then Exit;
  Result := Trim(G^.Tmpl.EditText(G^.KeyFields[lvl], G^.Data.Rec(rec)^, G^.Data.RecSize));
end;

{ full key tuple as a sortable string }
function KeyStr(G: PDmxGroupGrid; rec: Integer): string;
var i: Integer;
begin
  Result := '';
  for i := 0 to High(G^.KeyFields) do
    Result := Result + KeyAt(G, rec, i) + #1;
end;

procedure TDmxGroupGrid.Rebuild;
var
  order: array of Integer;
  i, j, tmp, lvl, n: Integer;
  self0: PDmxGroupGrid;
  prevKeys: array of string;
  lastAt: array of Integer;      { last group node index at each level }
  forceNew: Boolean;
  kv: string;
begin
  self0 := @Self;
  { collect + insertion-sort record indexes by key tuple }
  SetLength(order, Data.Count);
  for i := 0 to Data.Count - 1 do order[i] := i;
  for i := 1 to High(order) do
  begin
    tmp := order[i]; j := i - 1;
    while (j >= 0) and (KeyStr(self0, order[j]) > KeyStr(self0, tmp)) do
    begin order[j + 1] := order[j]; Dec(j); end;
    order[j + 1] := tmp;
  end;

  SetLength(Nodes, 0);
  SetLength(prevKeys, Length(KeyFields));
  SetLength(lastAt, Length(KeyFields));
  for i := 0 to High(prevKeys) do prevKeys[i] := #0;
  for i := 0 to High(lastAt) do lastAt[i] := -1;

  for i := 0 to High(order) do
  begin
    forceNew := False;
    { group levels 0..High-1 }
    for lvl := 0 to High(KeyFields) - 1 do
    begin
      kv := KeyAt(self0, order[i], lvl);
      if forceNew or (kv <> prevKeys[lvl]) then
      begin
        forceNew := True;
        n := Length(Nodes); SetLength(Nodes, n + 1);
        Nodes[n].Level := lvl;
        Nodes[n].Indent := lvl * 2;
        Nodes[n].RecIdx := -1;
        SetLength(Nodes[n].Vals, Length(ValFields));
        Nodes[n].HasKids := True;
        Nodes[n].Collapsed := False;
        if lvl = 0 then Nodes[n].Parent := -1 else Nodes[n].Parent := lastAt[lvl - 1];
        if Assigned(OnLabel) then Nodes[n].Caption := OnLabel(lvl, kv, order[i]) else Nodes[n].Caption := kv;
        lastAt[lvl] := n;
      end;
      prevKeys[lvl] := kv;
    end;
    { leaf node }
    n := Length(Nodes); SetLength(Nodes, n + 1);
    lvl := High(KeyFields);
    Nodes[n].Level := lvl;
    Nodes[n].Indent := lvl * 2;
    Nodes[n].RecIdx := order[i];
    SetLength(Nodes[n].Vals, Length(ValFields));
    Nodes[n].HasKids := False;
    kv := KeyAt(self0, order[i], lvl);
    if lvl = 0 then Nodes[n].Parent := -1 else Nodes[n].Parent := lastAt[lvl - 1];
    if Assigned(OnLabel) then Nodes[n].Caption := OnLabel(lvl, kv, order[i]) else Nodes[n].Caption := kv;
  end;

  Recompute;
  RebuildVisible;
end;

procedure TDmxGroupGrid.Recompute;
var i, c, p: Integer; v: Double;
begin
  for i := 0 to High(Nodes) do
  begin
    for c := 0 to High(ValFields) do Nodes[i].Vals[c] := 0;
    Nodes[i].Total := 0;
  end;
  for c := 0 to High(ValFields) do Grand[c] := 0;
  GrandTotal := 0;
  { sum each leaf into itself and up its ancestor chain }
  for i := 0 to High(Nodes) do
    if Nodes[i].RecIdx >= 0 then
      for c := 0 to High(ValFields) do
      begin
        v := Tmpl.GetNumeric(ValFields[c], Data.Rec(Nodes[i].RecIdx)^, Data.RecSize);
        if v = 0 then Continue;
        p := i;
        while p >= 0 do
        begin
          Nodes[p].Vals[c] := Nodes[p].Vals[c] + v;
          Nodes[p].Total := Nodes[p].Total + v;
          p := Nodes[p].Parent;
        end;
        Grand[c] := Grand[c] + v;
        GrandTotal := GrandTotal + v;
      end;
end;

procedure TDmxGroupGrid.RebuildVisible;
var i, p: Integer; hidden: Boolean;
begin
  { mark hidden = has a collapsed ancestor }
  for i := 0 to High(Nodes) do
  begin
    hidden := False;
    p := Nodes[i].Parent;
    while p >= 0 do
    begin
      if Nodes[p].Collapsed then begin hidden := True; Break; end;
      p := Nodes[p].Parent;
    end;
    Nodes[i].Hidden := hidden;
  end;
  SetLength(Vis, 0);
  for i := 0 to High(Nodes) do
    if not Nodes[i].Hidden then
    begin
      SetLength(Vis, Length(Vis) + 1);
      Vis[High(Vis)] := i;
    end;
  if CurVis > High(Vis) then CurVis := High(Vis);
  if CurVis < 0 then CurVis := 0;
end;

procedure TDmxGroupGrid.EnsureVisible;
begin
  if CurVis < Top then Top := CurVis;
  if CurVis >= Top + DataRows then Top := CurVis - DataRows + 1;
  if Top < 0 then Top := 0;
  if CurCol < HCol then HCol := CurCol;
  if CurCol >= HCol + VisCols then HCol := CurCol - VisCols + 1;
  if HCol < 0 then HCol := 0;
end;

procedure TDmxGroupGrid.MoveCur(dRow, dCol: Integer);
begin
  if Editing then CommitEdit;
  CurVis := CurVis + dRow;
  if CurVis < 0 then CurVis := 0;
  if CurVis > High(Vis) then CurVis := High(Vis);
  CurCol := CurCol + dCol;
  if CurCol < 0 then CurCol := 0;
  if CurCol > High(ValFields) then CurCol := High(ValFields);
  EnsureVisible;
  DrawView;
end;

procedure TDmxGroupGrid.ToggleCollapse;
var node: Integer;
begin
  if (CurVis < 0) or (CurVis > High(Vis)) then Exit;
  node := Vis[CurVis];
  if not Nodes[node].HasKids then Exit;
  Nodes[node].Collapsed := not Nodes[node].Collapsed;
  RebuildVisible;
  EnsureVisible;
  DrawView;
end;

procedure TDmxGroupGrid.ExpandAll;
var i: Integer;
begin
  for i := 0 to High(Nodes) do Nodes[i].Collapsed := False;
  RebuildVisible; EnsureVisible; DrawView;
end;

procedure TDmxGroupGrid.CollapseAll;
var i: Integer;
begin
  { collapse the innermost group level so leaves hide but top groups show }
  for i := 0 to High(Nodes) do
    Nodes[i].Collapsed := Nodes[i].HasKids;
  RebuildVisible; EnsureVisible; DrawView;
end;

procedure TDmxGroupGrid.BeginEdit(const startCh: string);
var node: Integer;
begin
  if (CurVis < 0) or (CurVis > High(Vis)) then Exit;
  node := Vis[CurVis];
  if Nodes[node].RecIdx < 0 then Exit;   { only leaf cells are editable }
  Editing := True;
  if startCh = '' then
    EditBuf := Trim(Tmpl.EditText(ValFields[CurCol], Data.Rec(Nodes[node].RecIdx)^, Data.RecSize))
  else
    EditBuf := startCh;
  EditPos := Length(EditBuf);
  DrawView;
end;

procedure TDmxGroupGrid.CommitEdit;
var node: Integer;
begin
  if not Editing then Exit;
  Editing := False;
  node := Vis[CurVis];
  if Nodes[node].RecIdx >= 0 then
    Tmpl.StoreText(ValFields[CurCol], Data.Rec(Nodes[node].RecIdx)^, Data.RecSize, EditBuf);
  EditBuf := '';
  Recompute;
  if Assigned(OnChanged) then OnChanged;
  DrawView;
end;

procedure TDmxGroupGrid.CancelEdit;
begin
  Editing := False; EditBuf := '';
  DrawView;
end;

procedure TDmxGroupGrid.Draw;
var
  B: TDrawBuffer;
  y, vi, node, c, sx, cursorRow: Integer;
  attr: Byte;
  s, marker: string;

  procedure PutCell(x, w: Integer; cs: string; a: Byte; right: Boolean);
  begin
    if w < 1 then Exit;
    if Length(cs) > w then cs := Copy(cs, 1, w);
    if right then while Length(cs) < w do cs := ' ' + cs
    else while Length(cs) < w do cs := cs + ' ';
    if (x >= 0) and (x < Size.X) then
    begin
      if x + Length(cs) > Size.X then cs := Copy(cs, 1, Size.X - x);
      if cs <> '' then MoveStr(B[x], cs, a);
    end;
  end;

  { screen x of value column c (may be off-screen) }
  function ColX(cc: Integer): Integer;
  begin ColX := LabelWidth + (cc - HCol) * ColWidth; end;

begin
  cursorRow := CurVis;

  { ---- header ---- }
  MoveChar(B[0], ' ', caHeader, Size.X);
  PutCell(0, LabelWidth, ' ' + LabelHead, caHeader, False);
  for c := HCol to HCol + VisCols - 1 do
    if c <= High(ValFields) then PutCell(ColX(c), ColWidth, ValHeads[c], caHeader, True);
  PutCell(Size.X - ColWidth, ColWidth, 'Total', caHeader, True);
  WriteLine(0, 0, Size.X, 1, B);

  { ---- data rows ---- }
  for y := 0 to DataRows - 1 do
  begin
    MoveChar(B[0], ' ', caLeaf, Size.X);
    vi := Top + y;
    if vi <= High(Vis) then
    begin
      node := Vis[vi];
      { label with indent + collapse marker }
      if not Nodes[node].HasKids then marker := ' '
      else if Nodes[node].Collapsed then marker := '+'
      else marker := '-';
      s := StringOfChar(' ', Nodes[node].Indent) + marker + ' ' + Nodes[node].Caption;
      case Nodes[node].Level of
        0: attr := caGroup0;
        1: attr := caGroup1;
      else attr := caLeaf;
      end;
      PutCell(0, LabelWidth, s, attr, False);
      { value cells }
      for c := HCol to HCol + VisCols - 1 do
      begin
        if c > High(ValFields) then Break;
        if Nodes[node].RecIdx >= 0 then attr := caLeafVal else attr := caGroupVal;
        if Editing and (vi = cursorRow) and (c = CurCol) then
        begin
          PutCell(ColX(c), ColWidth, EditBuf, caEdit, True);
        end
        else
        begin
          s := FormatDuration(Round(Nodes[node].Vals[c]));
          if (vi = cursorRow) and (c = CurCol) and (Nodes[node].RecIdx >= 0) then
            PutCell(ColX(c), ColWidth, s, caCursor, True)
          else
            PutCell(ColX(c), ColWidth, s, attr, True);
        end;
      end;
      { total }
      PutCell(Size.X - ColWidth, ColWidth, FormatDuration(Round(Nodes[node].Total)),
        caTotalCol, True);
    end;
    WriteLine(0, y + 1, Size.X, 1, B);
  end;

  { ---- footer: grand totals ---- }
  MoveChar(B[0], ' ', caFooter, Size.X);
  PutCell(0, LabelWidth, ' TOTAL', caFooter, False);
  for c := HCol to HCol + VisCols - 1 do
    if c <= High(ValFields) then
      PutCell(ColX(c), ColWidth, FormatDuration(Round(Grand[c])), caFooter, True);
  PutCell(Size.X - ColWidth, ColWidth, FormatDuration(Round(GrandTotal)), caFooter, True);
  WriteLine(0, Size.Y - 1, Size.X, 1, B);

  { ---- caret ---- }
  if Editing and (CurVis >= Top) and (CurVis < Top + DataRows) then
  begin
    sx := ColX(CurCol) + ColWidth - 1;   { right edge of the edit cell }
    if (sx >= 0) and (sx < Size.X) then
    begin
      SetCursor(sx, CurVis - Top + 1);
      ShowCursor;
    end
    else HideCursor;
  end
  else HideCursor;
end;

procedure TDmxGroupGrid.HandleEvent(var Event: TEvent);
var p: TPoint; node: Integer; c: Char;
begin
  if Event.What = evMouseDown then
  begin
    if Editing then CommitEdit;
    MakeLocal(Event.Where, p);
    { click on a data row selects it; click on the label toggles a group }
    if (p.Y >= 1) and (p.Y <= DataRows) and (Top + p.Y - 1 <= High(Vis)) then
    begin
      CurVis := Top + p.Y - 1;
      if p.X >= LabelWidth then
      begin
        c := Chr(0);
        CurCol := HCol + (p.X - LabelWidth) div ColWidth;
        if CurCol > High(ValFields) then CurCol := High(ValFields);
      end
      else
        ToggleCollapse;
      EnsureVisible; DrawView;
    end;
    ClearEvent(Event); Exit;
  end;

  if Event.What = evKeyDown then
  begin
    if Editing then
    begin
      case Event.KeyCode of
        kbEnter: begin CommitEdit; ClearEvent(Event); Exit; end;
        kbEsc:   begin CancelEdit; ClearEvent(Event); Exit; end;
        kbUp:    begin CommitEdit; MoveCur(-1, 0); ClearEvent(Event); Exit; end;
        kbDown:  begin CommitEdit; MoveCur(1, 0);  ClearEvent(Event); Exit; end;
        kbTab:   begin CommitEdit; MoveCur(0, 1);  ClearEvent(Event); Exit; end;
        kbLeft:  begin if EditPos > 0 then Dec(EditPos); DrawView; ClearEvent(Event); Exit; end;
        kbRight: begin if EditPos < Length(EditBuf) then Inc(EditPos); DrawView; ClearEvent(Event); Exit; end;
        kbHome:  begin EditPos := 0; DrawView; ClearEvent(Event); Exit; end;
        kbEnd:   begin EditPos := Length(EditBuf); DrawView; ClearEvent(Event); Exit; end;
        kbBack:  begin if EditPos > 0 then begin Delete(EditBuf, EditPos, 1); Dec(EditPos); end; DrawView; ClearEvent(Event); Exit; end;
        kbDel:   begin if EditPos < Length(EditBuf) then Delete(EditBuf, EditPos + 1, 1); DrawView; ClearEvent(Event); Exit; end;
      end;
      c := Event.CharCode;
      if (c >= ' ') and Tmpl.AcceptsChar(ValFields[CurCol], c, EditPos) and
         (Length(EditBuf) < Tmpl.MaxEditLen(ValFields[CurCol])) then
      begin
        Insert(c, EditBuf, EditPos + 1); Inc(EditPos); DrawView;
      end;
      ClearEvent(Event); Exit;
    end;

    { --- browse mode --- }
    case Event.KeyCode of
      kbUp:    begin MoveCur(-1, 0); ClearEvent(Event); Exit; end;
      kbDown:  begin MoveCur(1, 0);  ClearEvent(Event); Exit; end;
      kbLeft:  begin MoveCur(0, -1); ClearEvent(Event); Exit; end;
      kbRight, kbTab: begin MoveCur(0, 1); ClearEvent(Event); Exit; end;
      kbPgUp:  begin MoveCur(-DataRows, 0); ClearEvent(Event); Exit; end;
      kbPgDn:  begin MoveCur(DataRows, 0); ClearEvent(Event); Exit; end;
      kbHome:  begin CurVis := 0; EnsureVisible; DrawView; ClearEvent(Event); Exit; end;
      kbEnd:   begin CurVis := High(Vis); EnsureVisible; DrawView; ClearEvent(Event); Exit; end;
    end;
    if (CurVis >= 0) and (CurVis <= High(Vis)) then
    begin
      node := Vis[CurVis];
      case Event.KeyCode of
        kbEnter:
          begin
            if Nodes[node].HasKids then ToggleCollapse
            else BeginEdit('');
            ClearEvent(Event); Exit;
          end;
        kbDel:
          if Nodes[node].RecIdx >= 0 then
          begin
            Tmpl.StoreText(ValFields[CurCol], Data.Rec(Nodes[node].RecIdx)^, Data.RecSize, '');
            Recompute; if Assigned(OnChanged) then OnChanged; DrawView; ClearEvent(Event); Exit;
          end;
      end;
      c := Event.CharCode;
      if (c >= ' ') and (Nodes[node].RecIdx >= 0) and
         Tmpl.AcceptsChar(ValFields[CurCol], c, 0) then
      begin
        BeginEdit(c); ClearEvent(Event); Exit;
      end
      else if (c = '+') and Nodes[node].HasKids then
      begin Nodes[node].Collapsed := False; RebuildVisible; DrawView; ClearEvent(Event); Exit; end
      else if (c = '-') and Nodes[node].HasKids then
      begin Nodes[node].Collapsed := True; RebuildVisible; DrawView; ClearEvent(Event); Exit; end;
    end;
  end;

  inherited HandleEvent(Event);
end;

end.
