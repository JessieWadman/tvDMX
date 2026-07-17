unit DmxCalc;
{ tvDMX-FP: a small arithmetic-expression evaluator.

  Recreates the "type a formula into a numeric field" convenience from tvDMX's
  INPUTWIN (CalcVal): a data-entry field, instead of a bare number, may hold an
  expression like  (3+4)*2  or  1200/12  or  |−5|  and have it evaluated on
  commit. The same evaluator powers the pop-up calculator (see DmxMCalc).

  Grammar (recursive descent, all in Double):
      expr    -> term    [ (+ | -) term ]...
      term    -> power   [ (* | / | %) power ]...
      power   -> unary   [ ^ unary ]...          (right-associative)
      unary   -> (+ | -) unary | primary
      primary -> number | pi | ( expr ) | | expr |
  '%' is modulo. Whitespace is ignored. }

{$mode objfpc}{$H-}

interface

type
  { Evaluate s; on success returns True and sets value. On any syntax error or
    division by zero returns False (and errPos gets the 1-based offending
    position, or 0). }
  TCalcResult = record
    Ok: Boolean;
    Value: Double;
    ErrPos: Integer;
  end;

function EvalExpr(const s: string): TCalcResult;

{ Convenience: if s parses as an expression, return the numeric result rendered
  with `decimals` places; otherwise return s unchanged (so plain numbers and
  non-numeric text pass through untouched). }
function EvalToText(const s: string; decimals: Integer): string;

{ True if s contains an arithmetic operator (worth evaluating as a formula). }
function LooksLikeExpr(const s: string): Boolean;

implementation

uses SysUtils, Math;

type
  TParser = record
    S: string;
    P: Integer;     { 1-based cursor }
    Err: Integer;   { first error position, 0 = none }
  end;

procedure SkipWs(var Pr: TParser);
begin
  while (Pr.P <= Length(Pr.S)) and (Pr.S[Pr.P] = ' ') do Inc(Pr.P);
end;

function Peek(var Pr: TParser): Char;
begin
  SkipWs(Pr);
  if Pr.P <= Length(Pr.S) then Result := Pr.S[Pr.P] else Result := #0;
end;

function ParseExpr(var Pr: TParser): Double; forward;

function ParsePrimary(var Pr: TParser): Double;
var startP: Integer; numStr: string; c: Char; code: Integer;
begin
  Result := 0;
  c := Peek(Pr);
  if c = '(' then
  begin
    Inc(Pr.P);
    Result := ParseExpr(Pr);
    if Peek(Pr) = ')' then Inc(Pr.P)
    else if Pr.Err = 0 then Pr.Err := Pr.P;
    Exit;
  end;
  if c = '|' then          { |x| = absolute value }
  begin
    Inc(Pr.P);
    Result := Abs(ParseExpr(Pr));
    if Peek(Pr) = '|' then Inc(Pr.P)
    else if Pr.Err = 0 then Pr.Err := Pr.P;
    Exit;
  end;
  { pi }
  if (UpCase(c) = 'P') and (Pr.P + 1 <= Length(Pr.S)) and (UpCase(Pr.S[Pr.P + 1]) = 'I') then
  begin
    Inc(Pr.P, 2);
    Result := Pi;
    Exit;
  end;
  { number: digits, one dot }
  if (c in ['0'..'9']) or (c = '.') then
  begin
    startP := Pr.P;
    while (Pr.P <= Length(Pr.S)) and (Pr.S[Pr.P] in ['0'..'9', '.']) do Inc(Pr.P);
    numStr := Copy(Pr.S, startP, Pr.P - startP);
    Val(numStr, Result, code);
    if code <> 0 then begin if Pr.Err = 0 then Pr.Err := startP; Result := 0; end;
    Exit;
  end;
  if Pr.Err = 0 then Pr.Err := Pr.P;   { unexpected char }
end;

function ParseUnary(var Pr: TParser): Double;
var c: Char;
begin
  c := Peek(Pr);
  if c = '-' then begin Inc(Pr.P); Result := -ParseUnary(Pr); Exit; end;
  if c = '+' then begin Inc(Pr.P); Result := ParseUnary(Pr); Exit; end;
  Result := ParsePrimary(Pr);
end;

function ParsePower(var Pr: TParser): Double;
var base, ex: Double;
begin
  base := ParseUnary(Pr);
  if Peek(Pr) = '^' then
  begin
    Inc(Pr.P);
    ex := ParsePower(Pr);        { right-associative }
    try
      base := Power(base, ex);
      if IsNan(base) or IsInfinite(base) then
        if Pr.Err = 0 then Pr.Err := Pr.P;
    except
      if Pr.Err = 0 then Pr.Err := Pr.P;
    end;
  end;
  Result := base;
end;

function ParseTerm(var Pr: TParser): Double;
var c: Char; rhs: Double;
begin
  Result := ParsePower(Pr);
  c := Peek(Pr);
  while c in ['*', '/', '%'] do
  begin
    Inc(Pr.P);
    rhs := ParsePower(Pr);
    case c of
      '*': Result := Result * rhs;
      '/': if rhs = 0 then begin if Pr.Err = 0 then Pr.Err := Pr.P; Result := 0; end
                       else Result := Result / rhs;
      '%': if rhs = 0 then begin if Pr.Err = 0 then Pr.Err := Pr.P; Result := 0; end
                       else Result := Result - Int(Result / rhs) * rhs;
    end;
    c := Peek(Pr);
  end;
end;

function ParseExpr(var Pr: TParser): Double;
var c: Char; rhs: Double;
begin
  Result := ParseTerm(Pr);
  c := Peek(Pr);
  while (c = '+') or (c = '-') do
  begin
    Inc(Pr.P);
    rhs := ParseTerm(Pr);
    if c = '+' then Result := Result + rhs else Result := Result - rhs;
    c := Peek(Pr);
  end;
end;

function EvalExpr(const s: string): TCalcResult;
var Pr: TParser;
begin
  Pr.S := s; Pr.P := 1; Pr.Err := 0;
  Result.Value := ParseExpr(Pr);
  if (Pr.Err = 0) and (Peek(Pr) <> #0) then Pr.Err := Pr.P;   { trailing junk }
  Result.Ok := Pr.Err = 0;
  Result.ErrPos := Pr.Err;
  if not Result.Ok then Result.Value := 0;
end;

function LooksLikeExpr(const s: string): Boolean;
var i: Integer; seenDigit: Boolean;
begin
  Result := False;
  seenDigit := False;
  for i := 1 to Length(s) do
  begin
    case s[i] of
      '0'..'9': seenDigit := True;
      '+', '*', '/', '%', '^', '(', ')', '|':
        begin Result := True; Exit; end;
      '-': if seenDigit then begin Result := True; Exit; end;  { leading - is a sign }
    end;
  end;
end;

function EvalToText(const s: string; decimals: Integer): string;
var r: TCalcResult;
begin
  if not LooksLikeExpr(s) then Exit(s);
  r := EvalExpr(s);
  if not r.Ok then Exit(s);        { leave bad formulas for the field to reject }
  Str(r.Value:0:decimals, Result);
end;

end.
